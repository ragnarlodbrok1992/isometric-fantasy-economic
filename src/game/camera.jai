#import "Math";

DEGREES :: PI / 180.0;

ISO_PITCH_DIMETRIC :: 30.0 * DEGREES;
ISO_PITCH_TRUE :: 35.26439 * DEGREES;

Camera :: struct {
  target: Vector3;
  yaw: float = 45.0 * DEGREES;
  pitch: float = ISO_PITCH_DIMETRIC;
  distance: float = 100.0;
  zoom: float = 10.0;

  near: float = 1.0;
  far: float = 200.0;

  zoom_min: float = 2.0;
  zoom_max: float = 50.0;
  pan_speed: float = 1.0;
}

main_camera: Camera;

camera_update :: (c: *Camera, dt: float) {
  forward := Vector3.{cos(c.yaw), sin(c.yaw), 0};
  right := Vector3.{sin(c.yaw), -cos(c.yaw), 0};

  move: Vector3;

  if key_down(#char "W") || key_down(.ARROW_UP) move += forward;
  if key_down(#char "S") || key_down(.ARROW_DOWN) move -= forward;
  if key_down(#char "D") || key_down(.ARROW_RIGHT) move += right;
  if key_down(#char "A") || key_down(.ARROW_LEFT) move -= right;
  if move.x != 0 || move.y != 0 {
    c.target += normalize(move) * (c.pan_speed * 2 * c.zoom * dt);
  }

  if Input.mouse_delta_z != 0 {
    notches := cast(float) Input.mouse_delta_z / WHEEL_NOTCH;
    c.zoom *= cast(float) pow(0.9, notches);
    c.zoom = clamp(c.zoom, c.zoom_min, c.zoom_max);
  }

  for Input.events_this_frame {
    if it.type != .KEYBOARD || !it.key_pressed || it.repeat continue;
    if it.key_code == xx #char "Q" c.yaw -= 90 * DEGREES;
    if it.key_code == xx #char "E" c.yaw += 90 * DEGREES;
  }
}

camera_eye :: (c: Camera) -> Vector3 {
  look := Vector3.{cos(c.pitch) * cos(c.yaw), cos(c.pitch) * sin(c.yaw), -sin(c.pitch)};
  return c.target - look * c.distance;
}

camera_view :: (c: Camera) -> Matrix4 {
  return make_look_at_matrix(camera_eye(c), c.target, .{0, 0, 1}, x_is_forward = false);
}

camera_projection :: (c: Camera, aspect: float) -> Matrix4 {
  half_h := c.zoom;
  half_w := c.zoom * aspect;

  return orthographic_projection_matrix(-half_w, half_w, -half_h, half_h, c.near, c.far, depth_range_01 = true);
}

camera_view_projection :: (c: Camera, aspect: float) -> Matrix4 {
  return camera_projection(c, aspect) * camera_view(c);
}

#scope_file

WHEEL_NOTCH :: 12.0; // Windows things

key_down :: (key: Input.Key_Code) -> bool {
  return (Input.input_button_states[key] & .DOWN) != 0;
}

key_down :: (key: u8) -> bool {
  return key_down(cast(Input.Key_Code) key);
}
