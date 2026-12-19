// Debug-development UI
//
// Windows and their window buttons. A window button sits in the window's frame
// (close, resize) and acts on the window itself. Regular buttons, placed inside
// a window's body, are a separate type and don't share this code.

UI_COLOR_BORDER_LIT     :: float.[1.0,   0.949, 0];
UI_COLOR_BORDER_SHADE   :: float.[0.709, 0.901, 0.113];
UI_COLOR_BODY           :: float.[0.133, 0.694, 0.309];

UI_COLOR_WINDOW_BUTTON_OUTLINE     :: float.[1,     0.788, 0.054];
UI_COLOR_WINDOW_BUTTON_OUTLINE_HOT :: float.[1, 1, 1];
UI_COLOR_WINDOW_BUTTON_CLOSE       :: float.[0.900, 0.200, 0.150];
UI_COLOR_WINDOW_BUTTON_RESIZE      :: float.[0.784, 0.749, 0.905];

UI_WINDOW_BUTTON_HOVER_LIGHTEN   :: 0.35;
UI_WINDOW_BUTTON_PRESSED_LIGHTEN :: 0.6;

UI_ALPHA :: 0.9;

UI_BORDER :: 5.0;
UI_WINDOW_BUTTON_MARGIN  :: 1.0;
UI_WINDOW_BUTTON_SIZE    :: 12.0;
UI_WINDOW_BUTTON_OUTLINE :: 1.0;

UI_WINDOW_MIN_SIZE :: 2 * (UI_BORDER + UI_WINDOW_BUTTON_MARGIN + UI_WINDOW_BUTTON_SIZE);

UI_MAIN_WINDOW_X :: 40.0;
UI_MAIN_WINDOW_Y :: 60.0;
UI_MAIN_WINDOW_WIDTH :: 320.0;
UI_MAIN_WINDOW_HEIGHT :: 600.0;

UI_MAX_WINDOWS :: 32;
UI_NUM_OF_WINDOW_BUTTONS :: #run enum_names(Ui_Window_Button).count;
UI_QUADS_PER_WINDOW :: 4 + 5 + UI_NUM_OF_WINDOW_BUTTONS * 5 + UI_MAX_BUTTONS_PER_WINDOW * 5;
UI_VERTEX_COUNT :: UI_MAX_WINDOWS * UI_QUADS_PER_WINDOW * 6;

Ui_Window :: struct {
  x: float;
  y: float;
  width: float;
  height: float;
  is_main: bool;

  buttons: [UI_MAX_BUTTONS_PER_WINDOW] Ui_Button;
  button_count: int;

  labels: [UI_MAX_LABELS_PER_WINDOW] Ui_Label_Text;
  label_count: int;
}

ui_windows: [..] Ui_Window;

ui_has_mouse: bool;

ui_init :: (r: *Renderer) -> bool {
  ok: bool;

  ui_buffer, ok = renderer_create_dynamic_vertex_buffer(r, UI_VERTEX_COUNT, size_of(Vertex_NDC));
  if !ok return false;
  ui_text_buffer, ok = renderer_create_dynamic_vertex_buffer(r, UI_TEXT_VERTEX_COUNT, size_of(Vertex_Text));
  if !ok return false;

  array_reserve(*ui_vertices, UI_VERTEX_COUNT);
  array_reserve(*ui_text_vertices, UI_TEXT_VERTEX_COUNT);

  return true;
}

ui_shutdown :: (r: *Renderer) {
  array_reset(*ui_windows);
  array_reset(*ui_vertices);
  array_reset(*ui_text_vertices);
  renderer_destroy_dynamic_vertex_buffer(r, *ui_text_buffer);
  renderer_destroy_dynamic_vertex_buffer(r, *ui_buffer);
}

ui_open_main_window :: (screen_width: float, screen_height: float) {
  for ui_windows if it.is_main return;
  if ui_windows.count >= UI_MAX_WINDOWS return;

  if ui_main_window_closed_valid {
    array_add(*ui_windows, ui_main_window_closed);
    return;
  }

  w: Ui_Window;
  w.is_main = true;
  w.width  = max(min(UI_MAIN_WINDOW_WIDTH,  screen_width  - UI_MAIN_WINDOW_X), UI_WINDOW_MIN_SIZE);
  w.height = max(min(UI_MAIN_WINDOW_HEIGHT, screen_height - UI_MAIN_WINDOW_Y), UI_WINDOW_MIN_SIZE);
  w.x = UI_MAIN_WINDOW_X;
  w.y = UI_MAIN_WINDOW_Y;

  ui_window_add_button(*w, "Switch camera projection", camera_toggle_mode);

  ui_window_add_label(*w, () -> string {
    return ifx camera_mode == .FREE then "Camera: Free" else "Camera: Isometric";
  });

  ui_window_add_label(*w, () -> string {
    if camera_mode == .FREE return tprint("Position: %", ui_vector3_text(free_camera.position));
    return tprint("Target: %", ui_vector3_text(main_camera.target));
  });

  ui_window_add_label(*w, () -> string {
    if camera_mode == .FREE return tprint("FOV: % deg", ui_float_text(free_camera.fov / DEGREES));
    return tprint("Zoom: % (% - %)", ui_float_text(main_camera.zoom), ui_float_text(main_camera.zoom_min), ui_float_text(main_camera.zoom_max));
  });

  ui_window_add_label(*w, () -> string {
    yaw := ifx camera_mode == .FREE then free_camera.yaw else main_camera.yaw;
    pitch := ifx camera_mode == .FREE then free_camera.pitch else main_camera.pitch;
    return tprint("Yaw: % deg  Pitch: % deg", ui_float_text(yaw / DEGREES), ui_float_text(pitch / DEGREES));
  });

  ui_window_add_label(*w, () -> string { return selection_label(0); });
  ui_window_add_label(*w, () -> string { return selection_label(1); });
  ui_window_add_label(*w, () -> string { return selection_label(2); });
  ui_window_add_label(*w, () -> string { return selection_label(3); });

  array_add(*ui_windows, w);
}

ui_update :: (mouse_x: float, mouse_y: float, screen_width: float, screen_height: float, mouse_blocked := false) {
  if screen_width <= 0 || screen_height <= 0 {
    ui_has_mouse = false;
    return;
  }

  ui_follow_screen_resize(screen_width, screen_height);

  if mouse_blocked {
    mouse_x = -1;
    mouse_y = -1;
  }

  left := Input.input_button_states[Input.Key_Code.MOUSE_BUTTON_LEFT];
  pressed := (left & .START) != 0 && !mouse_blocked;
  held := (left & .DOWN) != 0;

  if !held {
    action: Ui_Button_Action;
    if ui_window_action != .NONE action = ui_release_window_action(mouse_x, mouse_y);
    ui_window_action = .NONE;
    ui_world_has_mouse = false;

    if action action();
  }

  hovered := ui_window_at(mouse_x, mouse_y);

  if pressed {
    if hovered < 0  ui_world_has_mouse = true;
    else            ui_press_window(hovered, mouse_x, mouse_y);
  }

  // The window being dragged or resized was brought to the front by ui_press_window.
  if ui_window_action == .DRAG {
    w := *ui_windows[ui_windows.count - 1];
    w.x = mouse_x - ui_grab.x;
    w.y = mouse_y - ui_grab.y;
  } else if ui_window_action == .RESIZE {
    w := *ui_windows[ui_windows.count - 1];
    w.width  = clamp(mouse_x + ui_grab.x - w.x, UI_WINDOW_MIN_SIZE, max(screen_width  - w.x, UI_WINDOW_MIN_SIZE));
    w.height = clamp(mouse_y + ui_grab.y - w.y, UI_WINDOW_MIN_SIZE, max(screen_height - w.y, UI_WINDOW_MIN_SIZE));
  }

  for * ui_windows ui_clamp_to_screen(it, screen_width, screen_height);

  ui_update_hot_window_button(mouse_x, mouse_y);
  ui_update_hot_button(mouse_x, mouse_y);

  ui_has_mouse = ui_window_action != .NONE || (!ui_world_has_mouse && hovered >= 0);
}

draw_ui :: (r: *Renderer) {
  if r.width == 0 || r.height == 0 || ui_windows.count == 0 return;

  screen := Vector2.{cast(float) r.width, cast(float) r.height};

  ui_vertices.count = 0;
  ui_text_vertices.count = 0;

  ranges: [UI_MAX_WINDOWS] Ui_Draw_Range;
  for ui_windows {
    range := *ranges[it_index];
    range.first_vertex      = cast(u32) ui_vertices.count;
    range.first_text_vertex = cast(u32) ui_text_vertices.count;

    ui_add_window(it, screen, it_index);

    range.vertex_count      = cast(u32) ui_vertices.count      - range.first_vertex;
    range.text_vertex_count = cast(u32) ui_text_vertices.count - range.first_text_vertex;
  }

  vb := renderer_write_dynamic_vertices(r, *ui_buffer, ui_vertices.data, cast(u32) ui_vertices.count);
  text_vb: Vertex_Buffer;
  if ui_text_vertices.count {
    text_vb = renderer_write_dynamic_vertices(r, *ui_text_buffer, ui_text_vertices.data, cast(u32) ui_text_vertices.count);
  }

  font := get_font(UI_BUTTON_FONT);
  for 0..ui_windows.count - 1 {
    range := ranges[it];
    draw_ndc_mesh_alpha_range(r, vb, range.first_vertex, range.vertex_count, UI_ALPHA);
    if range.text_vertex_count {
      draw_text_vertices_range(r, text_vb, range.first_text_vertex, range.text_vertex_count, *font.gpu);
    }
  }
}

#scope_file

ui_buffer: Dynamic_Vertex_Buffer;
ui_vertices: [..] Vertex_NDC;

ui_text_buffer: Dynamic_Vertex_Buffer;
ui_text_vertices: [..] Vertex_Text;

Ui_Draw_Range :: struct {
  first_vertex:      u32;
  vertex_count:      u32;
  first_text_vertex: u32;
  text_vertex_count: u32;
}

// What the left mouse button is doing to the top window while it is held.
Ui_Window_Action :: enum u8 {
  NONE;
  DRAG;    // grabbed by the body or the frame
  CLOSE;   // pressed the close button; closes on release over it
  RESIZE;  // dragging the resize button
  BUTTON;  // pressed regular button; action on release!
}

ui_window_action: Ui_Window_Action;
ui_grab: Vector2;
ui_world_has_mouse: bool;
ui_screen: Vector2;

ui_main_window_closed: Ui_Window;
ui_main_window_closed_valid: bool;

ui_close_top_window :: () {
  w := ui_windows[ui_windows.count - 1];
  if w.is_main {
    ui_main_window_closed = w;
    ui_main_window_closed_valid = true;
  }
  ui_windows.count -= 1;
}

ui_follow_screen_resize :: (screen_width: float, screen_height: float) {
  if ui_screen.x > 0 && ui_screen.y > 0 && (screen_width != ui_screen.x || screen_height != ui_screen.y) {
    scale_x := screen_width / ui_screen.x;
    scale_y := screen_height / ui_screen.y;

    for * ui_windows ui_scale_window(it, scale_x, scale_y);

    if ui_main_window_closed_valid ui_scale_window(*ui_main_window_closed, scale_x, scale_y);
  }
  ui_screen = .{screen_width, screen_height};
}

ui_scale_window :: (w: *Ui_Window, scale_x: float, scale_y: float) {
  w.x *= scale_x;
  w.width *= scale_x;
  w.y *= scale_y;
  w.height *= scale_y;
}

// Index of the front-most window under the point, or -1.
ui_window_at :: (x: float, y: float) -> int {
  for < ui_windows {
    if ui_point_in_rect(x, y, it.x, it.y, it.width, it.height) return it_index;
  }
  return -1;
}

ui_press_window :: (index: int, mouse_x: float, mouse_y: float) {
  pressed_window := ui_windows[index];
  array_ordered_remove_by_index(*ui_windows, index);
  array_add(*ui_windows, pressed_window);
  w := ui_windows[ui_windows.count - 1];

  found, button := ui_window_button_at(w, mouse_x, mouse_y);
  if found {
    ui_press_window_button(w, button, mouse_x, mouse_y);
    return;
  }

  regular_button := ui_button_at(w, mouse_x, mouse_y);
  if regular_button >= 0 {
    ui_window_action = .BUTTON;
    ui_active_button = regular_button;
    return;
  }

  ui_window_action = .DRAG;
  ui_grab = .{mouse_x - w.x, mouse_y - w.y};
}

ui_release_window_action :: (mouse_x: float, mouse_y: float) -> Ui_Button_Action {
  w := ui_windows[ui_windows.count - 1];
  if ui_window_action == .CLOSE && ui_point_on_window_button(w, .CLOSE, mouse_x, mouse_y) {
    ui_close_top_window();
  }
  if ui_window_action == .BUTTON && ui_button_at(w, mouse_x, mouse_y) == ui_active_button {
    return w.buttons[ui_active_button].action;
  }
  return null;
}

ui_clamp_to_screen :: (w: *Ui_Window, screen_width: float, screen_height: float) {
  w.width  = clamp(w.width,  UI_WINDOW_MIN_SIZE, max(screen_width,  UI_WINDOW_MIN_SIZE));
  w.height = clamp(w.height, UI_WINDOW_MIN_SIZE, max(screen_height, UI_WINDOW_MIN_SIZE));
  w.x = clamp(w.x, 0, max(screen_width  - w.width,  0));
  w.y = clamp(w.y, 0, max(screen_height - w.height, 0));
}

ui_point_in_rect :: (px: float, py: float, x: float, y: float, width: float, height: float) -> bool {
  return px >= x && px < x + width && py >= y && py < y + height;
}

// Moves each channel toward white by `amount` (0 = unchanged, 1 = white).
ui_lighten :: (color: [3] float, amount: float) -> [3] float {
  result: [3] float;
  for color  result[it_index] = lerp(it, 1.0, amount);
  return result;
}

ui_add_window :: (w: Ui_Window, screen: Vector2, index: int) {
  B :: UI_BORDER;
  M :: UI_WINDOW_BUTTON_MARGIN;
  S :: UI_WINDOW_BUTTON_SIZE;

  ui_add_rect(screen, w.x, w.y, w.width - B, B, UI_COLOR_BORDER_LIT);
  ui_add_rect(screen, w.x, w.y + B, B, w.height - 2 * B, UI_COLOR_BORDER_LIT);
  ui_add_rect(screen, w.x + w.width - B, w.y, B, w.height, UI_COLOR_BORDER_SHADE);
  ui_add_rect(screen, w.x, w.y + w.height - B, w.width - B, B, UI_COLOR_BORDER_SHADE);

  // The body, with a column on the right left open for the window buttons.
  inner_x := w.x + B;
  inner_y := w.y + B;
  inner_height := w.height - 2 * B;
  column_x := w.x + w.width - B - M - S;

  ui_add_rect(screen, inner_x, inner_y, column_x - inner_x, inner_height, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y, S + M, M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y + inner_height - M, S + M, M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x + S, inner_y + M, M, inner_height - 2 * M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y + M + S, S, inner_height - 2 * M - 2 * S, UI_COLOR_BODY);

  for enum_values_as_s64(Ui_Window_Button) {
    button := cast(Ui_Window_Button) it;
    ui_add_window_button(screen, w, button, ui_window_button_state(index, button));
  }

  for 0..w.button_count - 1 ui_add_button(screen, w, it, ui_button_state(index, it));
  ui_add_labels(w);
}

ui_add_rect :: (screen: Vector2, x: float, y: float, width: float, height: float, color: [3] float) {
  x0 := 2 * x / screen.x - 1;
  x1 := 2 * (x + width) / screen.x - 1;
  y0 := 1 - 2 * y / screen.y;
  y1 := 1 - 2 * (y + height) / screen.y;

  array_add(*ui_vertices,
    .{.[x0, y0], color},
    .{.[x1, y0], color},
    .{.[x1, y1], color},
    .{.[x0, y0], color},
    .{.[x1, y1], color},
    .{.[x0, y1], color},
  );
}

// ---- Window buttons ----
// Buttons in a window's frame. Each one starts a Ui_Window_Action on its window.
// To add one: add it to Ui_Window_Button, then give it a case in
// ui_window_button_position, ui_window_button_color and ui_press_window_button.

Ui_Window_Button :: enum u8 {
  CLOSE;
  RESIZE;
}

Ui_Window_Button_State :: enum u8 {
  IDLE;
  HOVER;
  PRESSED;
}

ui_hot_window := -1;   // index into ui_windows of the window with the lit button, -1 = nothing lit
ui_hot_window_button:         Ui_Window_Button;
ui_hot_window_button_pressed: bool;

ui_window_button_position :: (w: Ui_Window, button: Ui_Window_Button) -> x: float, y: float {
  inset := UI_BORDER + UI_WINDOW_BUTTON_MARGIN;
  top := w.y + inset;
  right := w.x + w.width - inset - UI_WINDOW_BUTTON_SIZE;
  bottom := w.y + w.height - inset - UI_WINDOW_BUTTON_SIZE;

  if #complete button == {
    case .CLOSE;  return right, top;
    case .RESIZE; return right, bottom;
  }
  return 0, 0;
}

ui_window_button_color :: (button: Ui_Window_Button) -> [3] float {
  if #complete button == {
    case .CLOSE;  return UI_COLOR_WINDOW_BUTTON_CLOSE;
    case .RESIZE; return UI_COLOR_WINDOW_BUTTON_RESIZE;
  }
  return UI_COLOR_WINDOW_BUTTON_CLOSE;
}

// Starts the window action of a pressed window button. `w` is the top window.
ui_press_window_button :: (w: Ui_Window, button: Ui_Window_Button, mouse_x: float, mouse_y: float) {
  if #complete button == {
    case .CLOSE;
      ui_window_action = .CLOSE;
    case .RESIZE;
      ui_window_action = .RESIZE;
      ui_grab = .{w.x + w.width - mouse_x, w.y + w.height - mouse_y};
  }
}

ui_point_on_window_button :: (w: Ui_Window, button: Ui_Window_Button, x: float, y: float) -> bool {
  bx, by := ui_window_button_position(w, button);
  return ui_point_in_rect(x, y, bx, by, UI_WINDOW_BUTTON_SIZE, UI_WINDOW_BUTTON_SIZE);
}

// The window button of `w` under the point, if any.
ui_window_button_at :: (w: Ui_Window, x: float, y: float) -> found: bool, button: Ui_Window_Button {
  for enum_values_as_s64(Ui_Window_Button) {
    button := cast(Ui_Window_Button) it;
    if ui_point_on_window_button(w, button, x, y) return true, button;
  }
  return false, .CLOSE;
}

// Which window button the cursor lights up this frame, if any.
ui_update_hot_window_button :: (mouse_x: float, mouse_y: float) {
  ui_hot_window = -1;
  ui_hot_window_button_pressed = false;
  if ui_windows.count == 0 return;

  top := ui_windows.count - 1;

  if ui_window_action == .CLOSE {
    // Stay lit only while releasing would still close the window.
    if ui_point_on_window_button(ui_windows[top], .CLOSE, mouse_x, mouse_y) {
      ui_hot_window = top;
      ui_hot_window_button = .CLOSE;
      ui_hot_window_button_pressed = true;
    }
    return;
  }

  if ui_window_action == .RESIZE {
    ui_hot_window = top;
    ui_hot_window_button = .RESIZE;
    ui_hot_window_button_pressed = true;
    return;
  }

  // No hover while dragging a window or the camera.
  if ui_window_action != .NONE || ui_world_has_mouse return;

  index := ui_window_at(mouse_x, mouse_y);
  if index < 0 return;

  found, button := ui_window_button_at(ui_windows[index], mouse_x, mouse_y);
  if found {
    ui_hot_window = index;
    ui_hot_window_button = button;
  }
}

ui_window_button_state :: (index: int, button: Ui_Window_Button) -> Ui_Window_Button_State {
  if index != ui_hot_window || button != ui_hot_window_button return .IDLE;
  if ui_hot_window_button_pressed return .PRESSED;
  return .HOVER;
}

ui_add_window_button :: (screen: Vector2, w: Ui_Window, button: Ui_Window_Button, state: Ui_Window_Button_State) {
  x, y := ui_window_button_position(w, button);
  O :: UI_WINDOW_BUTTON_OUTLINE;
  S :: UI_WINDOW_BUTTON_SIZE;

  color   := ui_window_button_color(button);
  fill    := color;
  outline := UI_COLOR_WINDOW_BUTTON_OUTLINE;
  if state == {
    case .HOVER;
      fill    = ui_lighten(color, UI_WINDOW_BUTTON_HOVER_LIGHTEN);
      outline = UI_COLOR_WINDOW_BUTTON_OUTLINE_HOT;
    case .PRESSED;
      fill    = ui_lighten(color, UI_WINDOW_BUTTON_PRESSED_LIGHTEN);
      outline = UI_COLOR_WINDOW_BUTTON_OUTLINE_HOT;
  }

  ui_add_rect(screen, x, y, S, O, outline);
  ui_add_rect(screen, x, y + S - O, S, O, outline);
  ui_add_rect(screen, x, y + O, O, S - 2 * O, outline);
  ui_add_rect(screen, x + S - O, y + O, O, S - 2 * O, outline);
  ui_add_rect(screen, x + O, y + O, S - 2 * O, S - 2 * O, fill);
}

// Regular buttons as an UI element
UI_COLOR_BUTTON       :: float.[0.200, 0.450, 0.750];
UI_COLOR_BUTTON_LIT   :: float.[0.550, 0.750, 0.950];
UI_COLOR_BUTTON_SHADE :: float.[0.080, 0.200, 0.400];
UI_COLOR_BUTTON_LABEL :: float.[1, 1, 1, 1];

UI_BUTTON_HOT_LIGHTEN :: 0.25;

UI_MAX_BUTTONS_PER_WINDOW :: 16;

UI_BUTTON_MIN_HEIGHT     :: 28.0;
UI_BUTTON_MAX_HEIGHT     :: 48.0;
UI_BUTTON_OUTLINE        :: 2.0;
UI_BUTTON_SPACING        :: 4.0;
UI_BUTTON_PADDING        :: 6.0;
UI_BUTTON_LABEL_PADDING  :: 4.0;
UI_BUTTON_PRESSED_OFFSET :: 1.0;

UI_BUTTON_FONT :: Font_Id.UI;
UI_MAX_LABEL_GLYPHS :: 4096;
UI_TEXT_VERTEX_COUNT :: UI_MAX_LABEL_GLYPHS * 6;

Ui_Button_Action :: #type ();

Ui_Button :: struct {
  label: string;
  height: float;
  action: Ui_Button_Action;
}

// TODO: Make the button list have scrollbar if the height of buttons is higher than total window height.
ui_window_add_button :: (w: *Ui_Window, label: string, action: Ui_Button_Action, height := UI_BUTTON_MAX_HEIGHT) -> bool {
  if w.button_count >= UI_MAX_BUTTONS_PER_WINDOW return false;

  w.buttons[w.button_count] = .{
    label  = label,
    height = clamp(height, UI_BUTTON_MIN_HEIGHT, UI_BUTTON_MAX_HEIGHT),
    action = action,
  };
  w.button_count += 1;
  return true;
}

ui_button_area :: (w: Ui_Window) -> x: float, y: float, width: float, height: float {
  column_x := w.x + w.width - UI_BORDER - UI_WINDOW_BUTTON_MARGIN - UI_WINDOW_BUTTON_SIZE;

  x := w.x + UI_BORDER + UI_BUTTON_PADDING;
  y := w.y + UI_BORDER + UI_BUTTON_PADDING;
  width  := column_x - UI_BUTTON_PADDING - x;
  height := w.y + w.height - UI_BORDER - UI_BUTTON_PADDING - y;
  return x, y, width, height;
}

ui_button_rect :: (w: Ui_Window, index: int) -> x: float, y: float, width: float, height: float, visible: bool {
  area_x, area_y, area_width, area_height := ui_button_area(w);

  y := area_y;
  for 0..index - 1  y += w.buttons[it].height + UI_BUTTON_SPACING;
  height := w.buttons[index].height;

  visible := area_width > 2 * UI_BUTTON_OUTLINE && y + height <= area_y + area_height;
  return area_x, y, area_width, height, visible;
}

ui_active_button: int;

ui_hot_button_window := -1;
ui_hot_button:         int;
ui_hot_button_pressed: bool;

ui_button_at :: (w: Ui_Window, x: float, y: float) -> int {
  for 0..w.button_count - 1 {
    bx, by, bw, bh, visible := ui_button_rect(w, it);
    if visible && ui_point_in_rect(x, y, bx, by, bw, bh) return it;
  }
  return -1;
}

ui_update_hot_button :: (mouse_x: float, mouse_y: float) {
  ui_hot_button_window = -1;
  ui_hot_button_pressed = false;
  if ui_windows.count == 0 return;

  top := ui_windows.count - 1;

  if ui_window_action == .BUTTON {
    if ui_button_at(ui_windows[top], mouse_x, mouse_y) == ui_active_button {
      ui_hot_button_window  = top;
      ui_hot_button         = ui_active_button;
      ui_hot_button_pressed = true;
    }
    return;
  }

  if ui_window_action != .NONE || ui_world_has_mouse return;

  index := ui_window_at(mouse_x, mouse_y);
  if index < 0 return;

  button := ui_button_at(ui_windows[index], mouse_x, mouse_y);
  if button >= 0 {
    ui_hot_button_window = index;
    ui_hot_button        = button;
  }
}

ui_button_state :: (window: int, button: int) -> Ui_Window_Button_State {
  if window != ui_hot_button_window || button != ui_hot_button return .IDLE;
  if ui_hot_button_pressed return .PRESSED;
  return .HOVER;
}

ui_add_button :: (screen: Vector2, w: Ui_Window, index: int, state: Ui_Window_Button_State) {
  x, y, width, height, visible := ui_button_rect(w, index);
  if !visible return;
  O :: UI_BUTTON_OUTLINE;

  fill  := UI_COLOR_BUTTON;
  lit   := UI_COLOR_BUTTON_LIT;
  shade := UI_COLOR_BUTTON_SHADE;
  if state != .IDLE {
    fill  = ui_lighten(fill,  UI_BUTTON_HOT_LIGHTEN);
    lit   = ui_lighten(lit,   UI_BUTTON_HOT_LIGHTEN);
    shade = ui_lighten(shade, UI_BUTTON_HOT_LIGHTEN);
  }
  if state == .PRESSED {
    lit, shade = shade, lit;
  }

  ui_add_rect(screen, x, y, width - O, O, lit);
  ui_add_rect(screen, x, y + O, O, height - 2 * O, lit);
  ui_add_rect(screen, x + width - O, y, O, height, shade);
  ui_add_rect(screen, x, y + height - O, width - O, O, shade);
  ui_add_rect(screen, x + O, y + O, width - 2 * O, height - 2 * O, fill);
  ui_add_button_label(w.buttons[index].label, x, y, width, height, state == .PRESSED);
}

ui_add_button_label :: (label: string, x: float, y: float, width: float, height: float, pressed: bool) {
  ELLIPSIS :: "...";
  font := get_font(UI_BUTTON_FONT);
  max_width := width - 2 * (UI_BUTTON_OUTLINE + UI_BUTTON_LABEL_PADDING);

  text := label;
  ellipsis := "";
  text_w := text_width(font, text);
  if text_w > max_width {
    ellipsis = ELLIPSIS;
    room := max_width - text_width(font, ELLIPSIS);
    if room < 0 return;

    text_w = 0;
    text.count = 0;
    while text.count < label.count {
      advance := cast(float) get_glyph(font, label[text.count]).advance;
      if text_w + advance > room break;
      text_w += advance;
      text.count += 1;
    }
  }

  if ui_text_vertices.count + (text.count + ellipsis.count) * 6 > UI_TEXT_VERTEX_COUNT return;

  tx := x + (width  - text_w - text_width(font, ellipsis)) / 2;
  ty := y + (height - font.line_height) / 2;
  if pressed {
    tx += UI_BUTTON_PRESSED_OFFSET;
    ty += UI_BUTTON_PRESSED_OFFSET;
  }

  add_text_vertices(*ui_text_vertices, font, text, tx, ty, UI_COLOR_BUTTON_LABEL);
  if ellipsis  add_text_vertices(*ui_text_vertices, font, ellipsis, tx + text_w, ty, UI_COLOR_BUTTON_LABEL);
}

// Labels

UI_COLOR_LABEL :: float.[1, 1, 1, 1];
UI_MAX_LABELS_PER_WINDOW :: 16;
UI_LABEL_SPACING :: 2.0;

Ui_Label_Text :: #type () -> string;

ui_window_add_label :: (w: *Ui_Window, text: Ui_Label_Text) -> bool {
  if w.label_count >= UI_MAX_LABELS_PER_WINDOW return false;

  w.labels[w.label_count] = text;
  w.label_count += 1;
  return true;
}

ui_float_text :: (value: float) -> string {
  return tprint("%", FormatFloat.{value = value, trailing_width = 2, zero_removal = .NO});
}

ui_vector3_text :: (v: Vector3) -> string {
  return tprint("%, %, %", ui_float_text(v.x), ui_float_text(v.y), ui_float_text(v.z));
}

ui_add_labels :: (w: Ui_Window) {
  if w.label_count == 0 return;

  font := get_font(UI_BUTTON_FONT);
  line_height := cast(float) font.line_height;
  area_x, area_y, area_width, area_height := ui_button_area(w);

  y := area_y;
  for 0..w.button_count - 1 y += w.buttons[it].height + UI_BUTTON_SPACING;

  for 0..w.label_count - 1 {
    if y + line_height > area_y + area_height return;

    text := w.labels[it]();
    text_w: float;
    fit := 0;
    while fit < text.count {
      advance := cast(float) get_glyph(font, text[fit]).advance;
      if text_w + advance > area_width break;
      text_w += advance;
      fit += 1;
    }
    text.count = fit;

    if ui_text_vertices.count + text.count * 6 > UI_TEXT_VERTEX_COUNT return;
    add_text_vertices(*ui_text_vertices, font, text, area_x, y, UI_COLOR_LABEL);

    y += line_height + UI_LABEL_SPACING;
  }
}
