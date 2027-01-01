MAX_POINT_LIGHTS :: 16;

Point_Light :: struct {
  position: Vector3;
  radius: float;
  color: Vector3;
  pad: float;
};

Lighting_Constants :: struct {
  to_sun: Vector3;
  point_light_count: u32;
  sun_color: Vector3;
  pad0: float;
  sky_color: Vector3;
  shadow_texel_uv: float;
  ground_color: Vector3;
  shadow_normal_offset: float;

  sun_view_projection: Matrix4;
  point_lights: [MAX_POINT_LIGHTS] Point_Light;
};

#assert size_of(Point_Light) == 32;
#assert size_of(Lighting_Constants) == 128 + 32 * MAX_POINT_LIGHTS;

lighting := Lighting_Constants.{
  to_sun       = .{-0.35, -0.60, 0.72},
  sun_color    = .{0.90, 0.84, 0.72},
  sky_color    = .{0.32, 0.38, 0.48},
  ground_color = .{0.16, 0.13, 0.10},
};

collect_point_lights :: (center: Vector3) {
  distances: [MAX_POINT_LIGHTS] float;
  count := 0;

  for * instance: model_instances {
    light := instance.light;
    strength := ifx light.night_only then night_strength else 1.0;
    if light.radius <= 0 || strength <= 0 continue;

    position := instance.position + light.offset;
    distance := length(position - center);

    // Keep the list sorted, nearest first.
    slot := count;
    while slot > 0 && distances[slot - 1] > distance  slot -= 1;
    if slot >= MAX_POINT_LIGHTS continue;

    if count < MAX_POINT_LIGHTS count += 1;
    i := count - 1;
    while i > slot {
      distances[i] = distances[i - 1];
      lighting.point_lights[i] = lighting.point_lights[i - 1];
      i -= 1;
    }

    distances[slot] = distance;
    lighting.point_lights[slot] = .{position = position, radius = light.radius, color = light.color * strength};
  }

  lighting.point_light_count = xx count;
}


// Call once per frame, before drawing anything lit. Shadows are drawn inside the
// circle on the ground given by shadow_center and shadow_radius.
upload_lighting :: (r: *Renderer, shadow_center: Vector3, shadow_radius: float) {
  lighting.to_sun = normalize(lighting.to_sun);
  lighting.sun_view_projection = make_sun_view_projection(lighting.to_sun, shadow_center, shadow_radius);
  lighting.shadow_texel_uv = 1.0 / SHADOW_MAP_SIZE;
  lighting.shadow_normal_offset = 1.5 * (2 * shadow_radius / SHADOW_MAP_SIZE);
  renderer_set_frame_constants(r, *lighting, size_of(Lighting_Constants));
}

make_sun_view_projection :: (to_sun: Vector3, center: Vector3, radius: float) -> Matrix4 {
  up := ifx abs(to_sun.z) > 0.99 then Vector3.{1, 0, 0} else Vector3.{0, 0, 1};
  view := make_look_at_matrix(to_sun, .{0, 0, 0}, up, x_is_forward = false);

  // Move in whole shadow map texels, or shadow edges flicker while the camera pans.
  c := view * Vector4.{center.x, center.y, center.z, 1};
  texel := 2 * radius / SHADOW_MAP_SIZE;
  x := floor(c.x / texel) * texel;
  y := floor(c.y / texel) * texel;

  depth := -c.z;
  range := radius + SHADOW_DEPTH_MARGIN;
  return orthographic_projection_matrix(x - radius, x + radius, y - radius, y + radius, depth - range, depth + range, depth_range_01 = true) * view;
}

// The part of the ground the active camera sees, as a circle.
active_shadow_area :: (aspect: float) -> center: Vector3, radius: float {
  if camera_mode == .FREE {
    forward := free_camera_forward(free_camera);
    center := free_camera.position + forward * (FREE_CAMERA_SHADOW_RADIUS * 0.7);
    center.z = 0;
    return center, FREE_CAMERA_SHADOW_RADIUS;
  }

  half_width := main_camera.zoom * aspect;
  half_depth := main_camera.zoom / sin(main_camera.pitch);
  return main_camera.target, sqrt(half_width * half_width + half_depth * half_depth) + 2;
}

SHADOW_DEPTH_MARGIN       :: 20.0;
FREE_CAMERA_SHADOW_RADIUS :: 30.0;
