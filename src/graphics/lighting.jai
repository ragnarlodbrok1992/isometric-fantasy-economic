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
  pad1: float;
  ground_color: Vector3;
  pad2: float;

  point_lights: [MAX_POINT_LIGHTS] Point_Light;
};

#assert size_of(Point_Light) == 32;
#assert size_of(Lighting_Constants) == 64 + 32 * MAX_POINT_LIGHTS;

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

upload_lighting :: (r: *Renderer) {
  constants := lighting;
  constants.to_sun = normalize(constants.to_sun);
  renderer_set_frame_constants(r, *constants, size_of(Lighting_Constants));
}
