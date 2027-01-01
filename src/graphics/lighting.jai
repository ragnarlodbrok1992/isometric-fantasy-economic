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

add_point_light :: (position: Vector3, radius: float, color: Vector3) -> bool {
  if lighting.point_light_count >= MAX_POINT_LIGHTS {
    log_error("add_point_light: all % lights are in use.", MAX_POINT_LIGHTS);
    return false;
  }

  lighting.point_lights[lighting.point_light_count] = .{position = position, radius = radius, color = color};
  lighting.point_light_count += 1;
  return true;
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
