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

  zoom_min: float = 0.5;
  zoom_max: float = 50.0;
  pan_speed: float = 1.0;
}

main_camera: Camera;

Camera_Mode :: enum u8 {
  ISOMETRIC;
  FREE;
}

camera_mode: Camera_Mode = .ISOMETRIC;

Free_Camera :: struct {
  position: Vector3;
  yaw: float = 45.0 * DEGREES;
  pitch: float = ISO_PITCH_DIMETRIC;
  move_speed: float = 10.0;

  look_sensitivity: float = 0.0025;
  max_pitch: float = 89.0 * DEGREES;

  fov: float = 60.0 * DEGREES;
  fov_min: float = 20.0 * DEGREES;
  fov_max: float = 100.0 * DEGREES;
  fov_step: float = 5.0 * DEGREES;

  near: float = 0.1;
  far: float = 1000.0;
}

free_camera: Free_Camera;

isometric_camera_update :: (c: *Camera, dt: float, cursor_x: float, cursor_y: float, screen_w: float, screen_h: float, use_mouse: bool) {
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

  if use_mouse && Input.mouse_delta_z != 0 {
    notches := cast(float) Input.mouse_delta_z / WHEEL_NOTCH;
    old_zoom := c.zoom;
    new_zoom := clamp(old_zoom * cast(float) pow(0.9, notches), c.zoom_min, c.zoom_max);

    ground, ok := camera_screen_to_ground(c.*, cursor_x, cursor_y, screen_w, screen_h);
    if ok c.target += (ground - c.target) * (1 - new_zoom / old_zoom);

    c.zoom = new_zoom;
  }

  for Input.events_this_frame {
    if it.type != .KEYBOARD || !it.key_pressed || it.repeat || console_has_keyboard() continue;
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

screen_to_ray :: (view_projection: Matrix4, x: float, y: float, screen_w: float, screen_h: float) -> origin: Vector3, direction: Vector3, ok: bool {
  if screen_w <= 0 || screen_h <= 0 return .{}, .{}, false;

  ok, inverse_vp := inverse(view_projection);
  if !ok return .{}, .{}, false;

  ndc_x := 2 * x / screen_w - 1;
  ndc_y := 1 - 2 * y / screen_h;

  near_point := unproject(inverse_vp, ndc_x, ndc_y, 0);
  far_point := unproject(inverse_vp, ndc_x, ndc_y, 1);
  return near_point, far_point - near_point, true;
}

active_screen_to_ray :: (x: float, y: float, screen_w: float, screen_h: float) -> origin: Vector3, direction: Vector3, ok: bool {
  if screen_w <= 0 || screen_h <= 0 return .{}, .{}, false;
  origin, direction, ok := screen_to_ray(active_view_projection(screen_w / screen_h), x, y, screen_w, screen_h);
  return origin, direction, ok;
}

ray_hit_ground :: (origin: Vector3, direction: Vector3) -> point: Vector3, t: float, ok: bool {
  if abs(direction.z) < 0.0001 return .{}, 0, false;

  t := -origin.z / direction.z;
  if t < 0 return .{}, 0, false;

  return origin + direction * t, t, true;
}

camera_screen_to_ground :: (c: Camera, x: float, y: float, screen_w: float, screen_h: float) -> Vector3, bool {
  if screen_w <= 0 || screen_h <= 0 return .{}, false;

  origin, direction, ok := screen_to_ray(camera_view_projection(c, screen_w / screen_h), x, y, screen_w, screen_h);
  if !ok return .{}, false;

  point, t, hit := ray_hit_ground(origin, direction);
  return point, hit;
}

WORLD_UP :: Vector3.{0, 0, 1};

free_camera_forward :: (c: Free_Camera) -> Vector3 {
  return .{cos(c.pitch) * cos(c.yaw), cos(c.pitch) * sin(c.yaw), -sin(c.pitch)};
}

free_camera_right :: (c: Free_Camera) -> Vector3 {
  return unit_vector(cross(free_camera_forward(c), WORLD_UP));
}

free_camera_up :: (c: Free_Camera) -> Vector3 {
  return cross(free_camera_right(c), free_camera_forward(c));
}

free_camera_view :: (c: Free_Camera) -> Matrix4 {
  return make_look_at_matrix(c.position, c.position + free_camera_forward(c), WORLD_UP, x_is_forward = false);
}

free_camera_projection :: (c: Free_Camera, aspect: float) -> Matrix4 {
  return make_projection_matrix(c.fov, aspect, c.near, c.far, depth_range_01 = true);
}

free_camera_view_projection :: (c: Free_Camera, aspect: float) -> Matrix4 {
  return free_camera_projection(c, aspect) * free_camera_view(c);
}

free_camera_update :: (c: *Free_Camera, dt: float, use_mouse: bool) {
  if use_mouse && key_down(.MOUSE_BUTTON_LEFT) {
    c.yaw -= cast(float) Input.mouse_delta_x * c.look_sensitivity;
    c.pitch += cast(float) Input.mouse_delta_y * c.look_sensitivity;
    c.pitch = clamp(c.pitch, -c.max_pitch, c.max_pitch);
  }

  if use_mouse && Input.mouse_delta_z != 0 {
    notches := cast(float) Input.mouse_delta_z / WHEEL_NOTCH;
    c.fov = clamp(c.fov - notches * c.fov_step, c.fov_min, c.fov_max);
  }

  forward := free_camera_forward(c);
  right := free_camera_right(c);
  up := free_camera_up(c);

  move: Vector3;

  if key_down(#char "E") || key_down(.ARROW_UP) move += up;
  if key_down(#char "Q") || key_down(.ARROW_DOWN) move -= up;
  if key_down(#char "D") || key_down(.ARROW_RIGHT) move += right;
  if key_down(#char "A") || key_down(.ARROW_LEFT) move -= right;
  if key_down(#char "W") move += forward;
  if key_down(#char "S") move -= forward;

  if move.x != 0 || move.y != 0 || move.z != 0 {
    c.position += normalize(move) * (c.move_speed * dt);
  }
}

free_camera_enter :: (c: *Free_Camera, iso: Camera) {
  c.yaw = iso.yaw;
  c.pitch = iso.pitch;

  distance := iso.zoom / tan(c.fov * 0.5);
  c.position = iso.target - free_camera_forward(c) * distance;
}

camera_handle_mode_switch :: () {
  for Input.events_this_frame {
    if it.type != .KEYBOARD || !it.key_pressed || it.repeat || console_has_keyboard() continue;
    if it.key_code != xx #char "C" continue;

    camera_toggle_mode();
  }
}

camera_toggle_mode :: () {
  if camera_mode == .ISOMETRIC {
    free_camera_enter(*free_camera, main_camera);
    camera_mode = .FREE;
  } else {
    camera_mode = .ISOMETRIC;
  }
}

active_view :: () -> Matrix4 {
  if camera_mode == .FREE return free_camera_view(free_camera);
  return camera_view(main_camera);
}

active_view_projection :: (aspect: float) -> Matrix4 {
  if camera_mode == .FREE return free_camera_view_projection(free_camera, aspect);
  return camera_view_projection(main_camera, aspect);
}

#scope_file

WHEEL_NOTCH :: 120.0; // Windows things

unproject :: (inverse_vp: Matrix4, ndc_x: float, ndc_y: float, depth: float) -> Vector3 {
  v := inverse_vp * Vector4.{ndc_x, ndc_y, depth, 1};
  return .{v.x / v.w, v.y / v.w, v.z / v.w};
}

key_down :: (key: Input.Key_Code) -> bool {
  is_mouse_button := key == .MOUSE_BUTTON_LEFT || key == .MOUSE_BUTTON_MIDDLE || key == .MOUSE_BUTTON_RIGHT;
  if console_has_keyboard() && !is_mouse_button return false;
  return (Input.input_button_states[key] & .DOWN) != 0;
}

key_down :: (key: u8) -> bool {
  return key_down(cast(Input.Key_Code) key);
}
