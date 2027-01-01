// Developer console

CONSOLE_FONT :: Font_Id.CONSOLE;

CONSOLE_COLOR_BACKGROUND   :: float.[0.050, 0.060, 0.080];
CONSOLE_COLOR_BORDER_LIT   :: float.[0.550, 0.750, 0.950];
CONSOLE_COLOR_BORDER_SHADE :: float.[0.080, 0.200, 0.400];
CONSOLE_COLOR_INPUT_BAR    :: float.[0.120, 0.140, 0.180];
CONSOLE_COLOR_CURSOR       :: float.[0.900, 0.920, 0.900];
CONSOLE_COLOR_TEXT         :: float.[0.900, 0.920, 0.900, 1];
CONSOLE_COLOR_CURSOR_TEXT  :: float.[0.050, 0.060, 0.080, 1];

CONSOLE_ALPHA :: 0.85;

CONSOLE_MARGIN          :: 24.0;
CONSOLE_HEIGHT_FRACTION :: 0.25;
CONSOLE_BORDER          :: 2.0;
CONSOLE_PADDING         :: 4.0;
CONSOLE_LINE_SPACING    :: 13.0;
CONSOLE_INPUT_HEIGHT    :: CONSOLE_LINE_SPACING + 2 * CONSOLE_PADDING;

CONSOLE_CURSOR_BLINK :: 0.5;

CONSOLE_MAX_LINES       :: 64;
CONSOLE_MAX_LINE_LENGTH :: 256;
CONSOLE_MAX_INPUT       :: 256;

CONSOLE_MAX_QUADS         :: 16;
CONSOLE_VERTEX_COUNT      :: CONSOLE_MAX_QUADS * 6;
CONSOLE_MAX_GLYPHS        :: (CONSOLE_MAX_LINES + 1) * CONSOLE_MAX_LINE_LENGTH;
CONSOLE_TEXT_VERTEX_COUNT :: CONSOLE_MAX_GLYPHS * 6;

console_init :: (r: *Renderer) -> bool {
  ok: bool;
  console_buffer, ok = renderer_create_dynamic_vertex_buffer(r, CONSOLE_VERTEX_COUNT, size_of(Vertex_NDC));
  if !ok return false;

  console_text_buffer, ok = renderer_create_dynamic_vertex_buffer(r, CONSOLE_TEXT_VERTEX_COUNT, size_of(Vertex_Text));
  if !ok return false;

  array_reserve(*console_vertices, CONSOLE_VERTEX_COUNT);
  array_reserve(*console_text_vertices, CONSOLE_TEXT_VERTEX_COUNT);
  return true;
}

console_shutdown :: (r: *Renderer) {
  array_reset(*console_vertices);
  array_reset(*console_text_vertices);
  renderer_destroy_dynamic_vertex_buffer(r, *console_text_buffer);
  renderer_destroy_dynamic_vertex_buffer(r, *console_buffer);
}

console_log :: (text: string) {
  index := (console_line_first + console_line_count) % CONSOLE_MAX_LINES;
  if console_line_count == CONSOLE_MAX_LINES {
    console_line_first = (console_line_first + 1) % CONSOLE_MAX_LINES;
  } else {
    console_line_count += 1;
  }

  line := *console_lines[index];
  line.count = min(text.count, CONSOLE_MAX_LINE_LENGTH);
  for 0..line.count - 1 {
    c := text[it];
    line.text[it] = ifx c < 32 then #char " " else c;
  }
}

console_has_keyboard :: () -> bool {
  return console_open && console_focused;
}

console_update_keyboard :: (dt: float, screen_width: float, screen_height: float) {
  console_blink_time += dt;

  for Input.events_this_frame {
    if it.type == .TEXT_INPUT {
      if it.utf32 == #char "`" {
        if console_open {
          console_open = false;
        } else {
          console_open = true;
          console_focus();
        }
        continue;
      }

      if console_has_keyboard() && it.utf32 >= 32 && it.utf32 <= 126 {
        layout := console_layout(screen_width, screen_height);
        if console_input_count < layout.max_input  console_input_insert(cast(u8) it.utf32);
        console_blink_time = 0;
      }
      continue;
    }

    if it.type != .KEYBOARD || !it.key_pressed || !console_has_keyboard() continue;

    if it.key_code == {
      case .ARROW_LEFT;   console_cursor = max(console_cursor - 1, 0);
      case .ARROW_RIGHT;  console_cursor = min(console_cursor + 1, console_input_count);
      case .HOME;         console_cursor = 0;
      case .END;          console_cursor = console_input_count;

      case .BACKSPACE;
        if console_cursor > 0 {
          console_cursor -= 1;
          console_input_remove(console_cursor);
        }

      case .DELETE;
        if console_cursor < console_input_count  console_input_remove(console_cursor);

      case .ENTER;
        if it.repeat || console_input_count == 0 continue;
        command := string.{console_input_count, console_input.data};
        console_log(tprint("> %", command));
        console_run(command);
        console_input_count = 0;
        console_cursor = 0;

      case; continue;
    }
    console_blink_time = 0;
  }
}

console_has_mouse :: () -> bool {
  if !console_open return false;
  return console_mouse_captured || (console_mouse_over && !console_press_outside);
}

console_update_mouse :: (mouse_x: float, mouse_y: float, screen_width: float, screen_height: float) {
  left := Input.input_button_states[Input.Key_Code.MOUSE_BUTTON_LEFT];
  pressed := (left & .START) != 0;
  held    := (left & .DOWN)  != 0;

  if !held {
    console_mouse_captured = false;
    console_press_outside  = false;
  }

  if !console_open {
    console_mouse_over = false;
    return;
  }

  layout := console_layout(screen_width, screen_height);
  console_mouse_over = console_point_in_rect(mouse_x, mouse_y, layout.panel);

  if pressed {
    if console_mouse_over {
      console_mouse_captured = true;
      if console_point_in_rect(mouse_x, mouse_y, layout.input)  console_focus();
      else                                                     console_focused = false;
    } else {
      console_press_outside = true;
      console_focused = false;
    }
  }
}

draw_console :: (r: *Renderer) {
  if !console_open || r.width == 0 || r.height == 0 return;

  screen := Vector2.{cast(float) r.width, cast(float) r.height};
  layout := console_layout(screen.x, screen.y);
  font := get_font(CONSOLE_FONT);
  B :: CONSOLE_BORDER;
  P :: CONSOLE_PADDING;

  console_vertices.count = 0;
  console_text_vertices.count = 0;

  p := layout.panel;
  console_add_rect(screen, p.x, p.y, p.width, p.height, CONSOLE_COLOR_BACKGROUND);
  console_add_rect(screen, p.x, p.y, p.width - B, B, CONSOLE_COLOR_BORDER_LIT);
  console_add_rect(screen, p.x, p.y + B, B, p.height - 2 * B, CONSOLE_COLOR_BORDER_LIT);
  console_add_rect(screen, p.x + p.width - B, p.y, B, p.height, CONSOLE_COLOR_BORDER_SHADE);
  console_add_rect(screen, p.x, p.y + p.height - B, p.width - B, B, CONSOLE_COLOR_BORDER_SHADE);

  bar := layout.input;
  console_add_rect(screen, bar.x, bar.y, bar.width, bar.height, CONSOLE_COLOR_INPUT_BAR);

  first := max(console_line_count - layout.visible_lines, 0);
  for first..console_line_count - 1 {
    line := console_line(it);
    line.count = min(line.count, layout.line_chars);
    y := layout.log.y + (it - first) * CONSOLE_LINE_SPACING;
    add_text_vertices(*console_text_vertices, font, line, layout.log.x, y, CONSOLE_COLOR_TEXT);
  }

  first_char := 0;
  if console_input_count > layout.max_input {
    first_char = clamp(console_cursor - layout.max_input, 0, console_input_count - layout.max_input);
  }
  input := string.{min(console_input_count - first_char, layout.max_input), console_input.data + first_char};
  cursor_column := console_cursor - first_char;

  text_x := bar.x + P;
  text_y := bar.y + P;
  cursor_x := text_x + cursor_column * layout.char_width;
  cursor_on := console_focused && fmod_cycling(console_blink_time, 2 * CONSOLE_CURSOR_BLINK) < CONSOLE_CURSOR_BLINK;

  if cursor_on {
    console_add_rect(screen, cursor_x, text_y, layout.char_width, CONSOLE_LINE_SPACING, CONSOLE_COLOR_CURSOR);
  }

  if cursor_on && cursor_column < input.count {
    before := string.{cursor_column, input.data};
    under  := string.{1, input.data + cursor_column};
    after  := string.{input.count - cursor_column - 1, input.data + cursor_column + 1};
    add_text_vertices(*console_text_vertices, font, before, text_x, text_y, CONSOLE_COLOR_TEXT);
    add_text_vertices(*console_text_vertices, font, under, cursor_x, text_y, CONSOLE_COLOR_CURSOR_TEXT);
    add_text_vertices(*console_text_vertices, font, after, cursor_x + layout.char_width, text_y, CONSOLE_COLOR_TEXT);
  } else {
    add_text_vertices(*console_text_vertices, font, input, text_x, text_y, CONSOLE_COLOR_TEXT);
  }

  vb := renderer_write_dynamic_vertices(r, *console_buffer, console_vertices.data, cast(u32) console_vertices.count);
  draw_ndc_mesh_alpha(r, vb, CONSOLE_ALPHA);

  if console_text_vertices.count {
    text_vb := renderer_write_dynamic_vertices(r, *console_text_buffer, console_text_vertices.data, cast(u32) console_text_vertices.count);
    draw_text_vertices(r, text_vb, *font.gpu);
  }
}

#scope_file

console_buffer: Dynamic_Vertex_Buffer;
console_vertices: [..] Vertex_NDC;
console_text_buffer: Dynamic_Vertex_Buffer;
console_text_vertices: [..] Vertex_Text;

console_open: bool;
console_focused: bool;
console_blink_time: float64;

console_input: [CONSOLE_MAX_INPUT] u8;
console_input_count: int;
console_cursor: int;

console_input_insert :: (c: u8) {
  for < console_cursor + 1..console_input_count console_input[it] = console_input[it - 1];
  console_input[console_cursor] = c;
  console_input_count += 1;
  console_cursor += 1;
}

console_input_remove :: (index: int) {
  for index..console_input_count - 2 console_input[it] = console_input[it + 1];
  console_input_count -= 1;
}

console_mouse_over:     bool;
console_mouse_captured: bool;
console_press_outside:  bool;

console_point_in_rect :: (x: float, y: float, r: Console_Rect) -> bool {
  return x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height;
}

Console_Line :: struct {
  text: [CONSOLE_MAX_LINE_LENGTH] u8;
  count: int;
}

console_lines: [CONSOLE_MAX_LINES] Console_Line;
console_line_first: int;
console_line_count: int;

console_focus :: () {
  console_focused = true;
  console_blink_time = 0;
}

Console_Command :: struct {
  name: string;
  help: string;
  run:  (args: string);
}

console_commands :: Console_Command.[
  .{"help", "lists the available commands", console_help},
  .{"anim", "anim <name> | stop | reload: play, stop or reload animations", console_anim},
  .{"time", "time <0 to 24> | stop | run: set, stop or run the time of day", console_time},
  .{"exit", "stops the engine and quits", console_exit}
];

console_help :: (args: string) {
  console_log("Available commands:");
  for console_commands  console_log(tprint("  % - %", it.name, it.help));
}

console_run :: (input: string) {
  command := input;
  while command.count && command[0] == #char " "  advance(*command);
  while command.count && command[command.count - 1] == #char " "  command.count -= 1;

  name, args := command, "";
  space := find_index_from_left(command, #char " ");
  if space >= 0 {
    name = slice(command, 0, space);
    args = slice(command, space + 1, command.count - space - 1);
  }

  for console_commands {
    if it.name == name {
      forward := Console_Log_Forward.{context.logger, context.logger_data};
      command_context := context;
      command_context.logger = console_logger;
      command_context.logger_data = *forward;
      push_context command_context {
        it.run(args);
      }
      return;
    }
  }
  console_log("COMMAND NOT FOUND");
}

Console_Log_Forward :: struct {
  logger: Logger;
  data: *void;
}

console_logger :: (message: string, data: *void, info: Log_Info) {
  forward := cast(*Console_Log_Forward) data;
  console_log(trim_right(message, "\n"));
  forward.logger(message, forward.data, info);
}

console_line :: (index: int) -> string {
  line := *console_lines[(console_line_first + index) % CONSOLE_MAX_LINES];
  return .{line.count, line.text.data};
}

Console_Rect :: struct {
  x, y, width, height: float;
}

Console_Layout :: struct {
  panel: Console_Rect;
  log:   Console_Rect;
  input: Console_Rect;

  visible_lines:  int;
  line_chars:     int;
  max_input:      int;
  char_width:     float;
}

console_layout :: (screen_width: float, screen_height: float) -> Console_Layout {
  l: Console_Layout;
  B :: CONSOLE_BORDER;
  P :: CONSOLE_PADDING;

  min_height := 2 * (B + P) + CONSOLE_INPUT_HEIGHT;
  l.panel.x = CONSOLE_MARGIN;
  l.panel.y = CONSOLE_MARGIN;
  l.panel.width  = max(screen_width - 2 * CONSOLE_MARGIN, 0);
  l.panel.height = max(screen_height * CONSOLE_HEIGHT_FRACTION, min_height);

  inner_x := l.panel.x + B + P;
  inner_y := l.panel.y + B + P;
  inner_width  := max(l.panel.width  - 2 * (B + P), 0);
  inner_height := l.panel.height - 2 * (B + P);

  l.input = .{inner_x, inner_y + inner_height - CONSOLE_INPUT_HEIGHT, inner_width, CONSOLE_INPUT_HEIGHT};
  l.log   = .{inner_x, inner_y, inner_width, max(l.input.y - P - inner_y, 0)};

  l.char_width = cast(float) get_glyph(get_font(CONSOLE_FONT), #char "M").advance;

  l.visible_lines = min(cast(int) (l.log.height / CONSOLE_LINE_SPACING), CONSOLE_MAX_LINES);
  l.line_chars    = cast(int) (l.log.width / l.char_width);
  l.max_input     = clamp(cast(int) ((l.input.width - 2 * P) / l.char_width) - 1, 0, CONSOLE_MAX_INPUT);
  return l;
}

console_add_rect :: (screen: Vector2, x: float, y: float, width: float, height: float, color: [3] float) {
  x0 := 2 * x / screen.x - 1;
  x1 := 2 * (x + width) / screen.x - 1;
  y0 := 1 - 2 * y / screen.y;
  y1 := 1 - 2 * (y + height) / screen.y;

  array_add(*console_vertices,
    .{.[x0, y0], color},
    .{.[x1, y0], color},
    .{.[x1, y1], color},
    .{.[x0, y0], color},
    .{.[x1, y1], color},
    .{.[x0, y1], color},
  );
}
