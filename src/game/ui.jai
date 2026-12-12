// Debug-development UI

UI_COLOR_BORDER_LIT     :: float.[1.0,   0.949, 0];
UI_COLOR_BORDER_SHADE   :: float.[0.709, 0.901, 0.113];
UI_COLOR_BODY           :: float.[0.133, 0.694, 0.309];
UI_COLOR_BUTTON_OUTLINE :: float.[1,     0.788, 0.054];
UI_COLOR_CLOSE          :: float.[0.900, 0.200, 0.150];
UI_COLOR_RESIZE         :: float.[0.784, 0.749, 0.905];
UI_COLOR_BUTTON_OUTLINE_HOT :: float.[1, 1, 1];

UI_BUTTON_HOVER_LIGHTEN   :: 0.35;
UI_BUTTON_PRESSED_LIGHTEN :: 0.6;

UI_ALPHA :: 0.9;

UI_BORDER :: 5.0;
UI_BUTTON_MARGIN :: 1.0;
UI_BUTTON_SIZE :: 12.0;
UI_BUTTON_OUTLINE :: 1.0;

UI_WINDOW_MIN_SIZE :: 2 * (UI_BORDER + UI_BUTTON_MARGIN + UI_BUTTON_SIZE);

UI_MAIN_WINDOW_X :: 40.0;
UI_MAIN_WINDOW_Y :: 60.0;
UI_MAIN_WINDOW_WIDTH :: 300.0;
UI_MAIN_WINDOW_HEIGHT :: 600.0;

UI_MAX_WINDOWS :: 32;
UI_NUM_OF_WINDOWS_BUTTONS :: #run enum_names(Ui_Button).count;
UI_QUADS_PER_WINDOW :: 4 + 5 + UI_NUM_OF_WINDOWS_BUTTONS * 5;
UI_VERTEX_COUNT :: UI_MAX_WINDOWS * UI_QUADS_PER_WINDOW * 6;

Ui_Window :: struct {
  x: float;
  y: float;
  width: float;
  height: float;
  is_main: bool;
}

ui_windows: [..] Ui_Window;

ui_has_mouse: bool;

ui_init :: (r: *Renderer) -> bool {
  ok: bool;
  ui_buffer, ok = renderer_create_dynamic_vertex_buffer(r, UI_VERTEX_COUNT, size_of(Vertex_NDC));
  if !ok return false;

  array_reserve(*ui_vertices, UI_VERTEX_COUNT);
  return true;
}

ui_shutdown :: (r: *Renderer) {
  array_reset(*ui_windows);
  array_reset(*ui_vertices);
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
  array_add(*ui_windows, w);
}

// Mouse position in client pixels, y down. Call once per frame, before the camera.
ui_update :: (mouse_x: float, mouse_y: float, screen_width: float, screen_height: float) {
  if screen_width <= 0 || screen_height <= 0 {
    ui_has_mouse = false;
    return;
  }

  ui_follow_screen_resize(screen_width, screen_height);

  left := Input.input_button_states[Input.Key_Code.MOUSE_BUTTON_LEFT];
  pressed := (left & .START) != 0;
  held := (left & .DOWN) != 0;

  if !held {
    if ui_action == .CLOSE {
      w := ui_windows[ui_windows.count - 1];
      if ui_point_on_button(w, .CLOSE, mouse_x, mouse_y) ui_close_top_window();
    }
    ui_action = .NONE;
    ui_world_has_mouse = false;
  }

  hovered := ui_window_at(mouse_x, mouse_y);

  if pressed {
    if hovered < 0  ui_world_has_mouse = true;
    else            ui_press(hovered, mouse_x, mouse_y);
  }

  // The window being dragged or resized was brought to the front by ui_press.
  if ui_action == .DRAG {
    w := *ui_windows[ui_windows.count - 1];
    w.x = mouse_x - ui_grab.x;
    w.y = mouse_y - ui_grab.y;
  } else if ui_action == .RESIZE {
    w := *ui_windows[ui_windows.count - 1];
    w.width  = clamp(mouse_x + ui_grab.x - w.x, UI_WINDOW_MIN_SIZE, max(screen_width  - w.x, UI_WINDOW_MIN_SIZE));
    w.height = clamp(mouse_y + ui_grab.y - w.y, UI_WINDOW_MIN_SIZE, max(screen_height - w.y, UI_WINDOW_MIN_SIZE));
  }

  for * ui_windows ui_clamp_to_screen(it, screen_width, screen_height);

  ui_update_hot_button(mouse_x, mouse_y);

  ui_has_mouse = ui_action != .NONE || (!ui_world_has_mouse && hovered >= 0);
}

draw_ui :: (r: *Renderer) {
  if r.width == 0 || r.height == 0 || ui_windows.count == 0 return;

  screen := Vector2.{cast(float) r.width, cast(float) r.height};

  ui_vertices.count = 0;
  for ui_windows ui_add_window(it, screen, it_index);

  vb := renderer_write_dynamic_vertices(r, *ui_buffer, ui_vertices.data, cast(u32) ui_vertices.count);
  draw_ndc_mesh_alpha(r, vb, UI_ALPHA);
}

#scope_file

ui_buffer: Dynamic_Vertex_Buffer;
ui_vertices: [..] Vertex_NDC;

Ui_Action :: enum u8 {
  NONE;
  CLOSE;
  DRAG;
  RESIZE;
}

Ui_Button :: enum u8 {
  CLOSE;
  RESIZE;
}

ui_action: Ui_Action;
ui_grab: Vector2;
ui_world_has_mouse: bool;

Ui_Button_State :: enum u8 {
  IDLE;
  HOVER;
  PRESSED;
}

ui_hot_window  := -1;   // index into ui_windows, -1 = nothing lit
ui_hot_button:  Ui_Button;
ui_hot_pressed: bool;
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

ui_press :: (index: int, mouse_x: float, mouse_y: float) {
  pressed_window := ui_windows[index];
  array_ordered_remove_by_index(*ui_windows, index);
  array_add(*ui_windows, pressed_window);
  w := *ui_windows[ui_windows.count - 1];

  if ui_point_on_button(w, .CLOSE, mouse_x, mouse_y) {
    ui_action = .CLOSE;
  } else if ui_point_on_button(w, .RESIZE, mouse_x, mouse_y) {
    ui_action = .RESIZE;
    ui_grab = .{w.x + w.width - mouse_x, w.y + w.height - mouse_y};
  } else {
    ui_action = .DRAG;
    ui_grab = .{mouse_x - w.x, mouse_y - w.y};
  }
}

ui_clamp_to_screen :: (w: *Ui_Window, screen_width: float, screen_height: float) {
  w.width  = clamp(w.width,  UI_WINDOW_MIN_SIZE, max(screen_width,  UI_WINDOW_MIN_SIZE));
  w.height = clamp(w.height, UI_WINDOW_MIN_SIZE, max(screen_height, UI_WINDOW_MIN_SIZE));
  w.x = clamp(w.x, 0, max(screen_width  - w.width,  0));
  w.y = clamp(w.y, 0, max(screen_height - w.height, 0));
}

ui_button_position :: (w: Ui_Window, button: Ui_Button) -> x: float, y: float {
  inset := UI_BORDER + UI_BUTTON_MARGIN;
  top := w.y + inset;
  right := w.x + w.width - inset - UI_BUTTON_SIZE;
  bottom := w.y + w.height - inset - UI_BUTTON_SIZE;

  if #complete button == {
    case .CLOSE;  return right, top;
    case .RESIZE; return right, bottom;
  }
  return 0, 0;
}

ui_point_on_button :: (w: Ui_Window, button: Ui_Button, x: float, y: float) -> bool {
  bx, by := ui_button_position(w, button);
  return ui_point_in_rect(x, y, bx, by, UI_BUTTON_SIZE, UI_BUTTON_SIZE);
}

ui_point_in_rect :: (px: float, py: float, x: float, y: float, width: float, height: float) -> bool {
  return px >= x && px < x + width && py >= y && py < y + height;
}

// Which button the cursor lights up this frame, if any.
ui_update_hot_button :: (mouse_x: float, mouse_y: float) {
  ui_hot_window  = -1;
  ui_hot_pressed = false;
  if ui_windows.count == 0 return;

  top := ui_windows.count - 1;

  if ui_action == .CLOSE {
    // Stay lit only while releasing would still close the window.
    if ui_point_on_button(ui_windows[top], .CLOSE, mouse_x, mouse_y) {
      ui_hot_window  = top;
      ui_hot_button  = .CLOSE;
      ui_hot_pressed = true;
    }
    return;
  }

  if ui_action == .RESIZE {
    ui_hot_window  = top;
    ui_hot_button  = .RESIZE;
    ui_hot_pressed = true;
    return;
  }

  // No hover while dragging a window or the camera.
  if ui_action != .NONE || ui_world_has_mouse return;

  index := ui_window_at(mouse_x, mouse_y);
  if index < 0 return;

  w := ui_windows[index];
  if ui_point_on_button(w, .CLOSE, mouse_x, mouse_y) {
    ui_hot_window = index;
    ui_hot_button = .CLOSE;
  } else if ui_point_on_button(w, .RESIZE, mouse_x, mouse_y) {
    ui_hot_window = index;
    ui_hot_button = .RESIZE;
  }
}

ui_button_state :: (index: int, button: Ui_Button) -> Ui_Button_State {
  if index != ui_hot_window || button != ui_hot_button return .IDLE;
  if ui_hot_pressed return .PRESSED;
  return .HOVER;
}

// Moves each channel toward white by `amount` (0 = unchanged, 1 = white).
ui_lighten :: (color: [3] float, amount: float) -> [3] float {
  result: [3] float;
  for color  result[it_index] = lerp(it, 1.0, amount);
  return result;
}

ui_add_window :: (w: Ui_Window, screen: Vector2, index: int) {
  B :: UI_BORDER;
  M :: UI_BUTTON_MARGIN;
  S :: UI_BUTTON_SIZE;

  ui_add_rect(screen, w.x, w.y, w.width - B, B, UI_COLOR_BORDER_LIT);
  ui_add_rect(screen, w.x, w.y + B, B, w.height - 2 * B, UI_COLOR_BORDER_LIT);
  ui_add_rect(screen, w.x + w.width - B, w.y, B, w.height, UI_COLOR_BORDER_SHADE);
  ui_add_rect(screen, w.x, w.y + w.height - B, w.width - B, B, UI_COLOR_BORDER_SHADE);

  inner_x := w.x + B;
  inner_y := w.y + B;
  inner_height := w.height - 2 * B;
  column_x := w.x + w.width - B - M - S;

  ui_add_rect(screen, inner_x, inner_y, column_x - inner_x, inner_height, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y, S + M, M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y + inner_height - M, S + M, M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x + S, inner_y + M, M, inner_height - 2 * M, UI_COLOR_BODY);
  ui_add_rect(screen, column_x, inner_y + M + S, S, inner_height - 2 * M - 2 * S, UI_COLOR_BODY);

  ui_add_button(screen, w, .CLOSE,  UI_COLOR_CLOSE,  ui_button_state(index, .CLOSE));
  ui_add_button(screen, w, .RESIZE, UI_COLOR_RESIZE, ui_button_state(index, .RESIZE));
}

ui_add_button :: (screen: Vector2, w: Ui_Window, button: Ui_Button, color: [3] float, state: Ui_Button_State) {
  x, y := ui_button_position(w, button);
  O :: UI_BUTTON_OUTLINE;
  S :: UI_BUTTON_SIZE;

  fill    := color;
  outline := UI_COLOR_BUTTON_OUTLINE;
  if state == {
    case .HOVER;
      fill    = ui_lighten(color, UI_BUTTON_HOVER_LIGHTEN);
      outline = UI_COLOR_BUTTON_OUTLINE_HOT;
    case .PRESSED;
      fill    = ui_lighten(color, UI_BUTTON_PRESSED_LIGHTEN);
      outline = UI_COLOR_BUTTON_OUTLINE_HOT;
  }

  ui_add_rect(screen, x, y, S, O, outline);
  ui_add_rect(screen, x, y + S - O, S, O, outline);
  ui_add_rect(screen, x, y + O, O, S - 2 * O, outline);
  ui_add_rect(screen, x + S - O, y + O, O, S - 2 * O, outline);
  ui_add_rect(screen, x + O, y + O, S - 2 * O, S - 2 * O, fill);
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
