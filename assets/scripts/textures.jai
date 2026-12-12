// How to run this script (and any other): jai -quiet -o <name_of_the_script>.jai - <args>

GRASS_GREEN_BASE : RGB : .{34,   85,  34};
DIRT_BROWN_BASE  : RGB : .{113,  70,  19};
SAND_SANDY_BASE  : RGB : .{218, 203, 164};
DIRT_DARK_BASE   : RGB : .{ 80,  50,  14};

CUBE_CELL           :: 128;
CUBE_TEXTURE_WIDTH  :: 4 * CUBE_CELL;
CUBE_TEXTURE_HEIGHT :: 2 * CUBE_CELL;

Cube_Face :: enum {
  FRONT;
  RIGHT;
  BACK;
  LEFT;
  TOP;
  BOTTOM;
}

print_help :: () {
  print("textures.jai --> args for this script are:\n");
  print("\tgenerate: generate the textures (all of them for now).\n");
  print("\tcube: generate only the cube textures.\n");
}

#run {
  set_build_options_dc(.{do_output = false});

  args := get_build_options().compile_time_command_line;

  out_dir := tprint("%../textures", #filepath);
  make_directory_if_it_does_not_exist(out_dir, recursive = true);

  if !args {
    print_help();
    return;
  }

  for args {
    print("arg[%]: %\n", it_index, it);

    if it == "generate" {
      // Test generation
      // 1. Checker pattern
      {
        img := make_image(128, 128);
        defer free_image(*img);
        generate_checker(*img, cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
        save_png(img, tprint("%/missing_texture.png", out_dir));
      }

      // 2. Noise
      // a. grass
      // b. dirt
      // c. sand
      {
        img := make_image(128, 128);
        defer free_image(*img);
        generate_noise(*img, seed = 1234, base = GRASS_GREEN_BASE, spread = 30);
        save_png(img, tprint("%/grass_noise.png", out_dir));
      }

      {
        img := make_image(128, 128);
        defer free_image(*img);
        generate_noise(*img, seed = 1234, base = DIRT_BROWN_BASE, spread = 30);
        save_png(img, tprint("%/dirt_noise.png", out_dir));
      }

      {
        img := make_image(128, 128);
        defer free_image(*img);
        generate_noise(*img, seed = 1234, base = SAND_SANDY_BASE, spread = 30);
        save_png(img, tprint("%/sand_noise.png", out_dir));
      }

      // 3. Cube textures
      generate_cube_textures(out_dir);
    } else if it == "cube" {
      generate_cube_textures(out_dir);
    }
  }
}

// Functions, structures and interfaces

RGB :: struct {r, g, b: u8; } 

Image :: struct {
  width, height: int;
  pixels: [] u8;
}

make_image :: (width: int, height: int) -> Image {
  img: Image;
  img.width = width;
  img.height = height;
  img.pixels = NewArray(width * height * 3, u8);
  return img;
}

free_image :: (img: *Image) {
  array_free(img.pixels);
  img.* = .{};
}

set_pixel :: (img: *Image, x: int, y: int, c: RGB) {
  i := (y * img.width + x) * 3;
  img.pixels[i + 0] = c.r;
  img.pixels[i + 1] = c.g;
  img.pixels[i + 2] = c.b;
}

save_png :: (img: Image, path: string) {
  ok := stbi_write_png(temp_c_string(path), xx img.width, xx img.height, 3, img.pixels.data, xx (img.width * 3));
  if ok print("wrote %\n", path);
  else print("FAILED to write %\n", path);
}

Rect :: struct {
  x, y, w, h: int;
}

whole_image :: (img: Image) -> Rect {
  return .{0, 0, img.width, img.height};
}

fill_rect :: (img: *Image, rect: Rect, c: RGB) {
  for y: rect.y..rect.y + rect.h - 1 for x: rect.x..rect.x + rect.w - 1 {
    set_pixel(img, x, y, c);
  }
}

draw_rect_outline :: (img: *Image, rect: Rect, c: RGB) {
  x1 := rect.x + rect.w - 1;
  y1 := rect.y + rect.h - 1;
  for x: rect.x..x1 {
    set_pixel(img, x, rect.y, c);
    set_pixel(img, x, y1, c);
  }
  for y: rect.y..y1 {
    set_pixel(img, rect.x, y, c);
    set_pixel(img, x1, y, c);
  }
}

// Generators

generate_checker :: (img: *Image, cell: int, a: RGB, b: RGB) {
  generate_checker(img, whole_image(img), cell, a, b);
}

generate_checker :: (img: *Image, rect: Rect, cell: int, a: RGB, b: RGB) {
  for y: 0..rect.h - 1 for x: 0..rect.w - 1 {
    set_pixel(img, rect.x + x, rect.y + y, ifx ((x / cell) + (y / cell)) % 2 == 0 then a else b);
  }
}

generate_noise :: (img: *Image, seed: u64, base: RGB, spread: int) {
  generate_noise(img, whole_image(img), seed, base, spread);
}

generate_noise :: (img: *Image, rect: Rect, seed: u64, base: RGB, spread: int) {
  random_seed(seed);

  for y: rect.y..rect.y + rect.h - 1 for x: rect.x..rect.x + rect.w - 1 {
    d := cast(int) random_get_within_range(xx -spread, xx spread);
    set_pixel(img, x, y, .{shade(base.r, d), shade(base.g, d), shade(base.b, d)});
  }
}

// Cube textures

cube_cell_rect :: (column: int, row: int) -> Rect {
  return .{column * CUBE_CELL, row * CUBE_CELL, CUBE_CELL, CUBE_CELL};
}

cube_face_rect :: (face: Cube_Face) -> Rect {
  if #complete face == {
    case .FRONT;  return cube_cell_rect(0, 0);
    case .RIGHT;  return cube_cell_rect(1, 0);
    case .BACK;   return cube_cell_rect(2, 0);
    case .LEFT;   return cube_cell_rect(3, 0);
    case .TOP;    return cube_cell_rect(0, 1);
    case .BOTTOM; return cube_cell_rect(1, 1);
  }
  return .{};
}

generate_cube_textures :: (out_dir: string) {
  // 1. Debug cube texture
  {
    img := make_image(CUBE_TEXTURE_WIDTH, CUBE_TEXTURE_HEIGHT);
    defer free_image(*img);
    generate_cube_debug(*img);
    save_png(img, tprint("%/cube_debug.png", out_dir));
  }

  // 2. Grass on dirt
  {
    img := make_image(CUBE_TEXTURE_WIDTH, CUBE_TEXTURE_HEIGHT);
    defer free_image(*img);
    generate_cube_grass_dirt(*img);
    save_png(img, tprint("%/cube_grass_dirt.png", out_dir));
  }
}

generate_cube_grass_dirt :: (img: *Image) {
  sides := Rect.{0, 0, 4 * CUBE_CELL, CUBE_CELL};

  generate_noise(img, sides, seed = 1234, base = DIRT_BROWN_BASE, spread = 30);
  add_pebbles(img, sides, seed = 2024, count = 70, min_y = 40);
  add_grass_fringe(img, sides, seed = 4321);

  generate_noise(img, cube_face_rect(.TOP), seed = 1234, base = GRASS_GREEN_BASE, spread = 30);
  generate_noise(img, cube_face_rect(.BOTTOM), seed = 5678, base = DIRT_DARK_BASE, spread = 20);

  generate_checker(img, cube_cell_rect(2, 1), cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
  generate_checker(img, cube_cell_rect(3, 1), cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
}

add_grass_fringe :: (img: *Image, rect: Rect, seed: u64) {
  DEPTH  :: 16;
  SHADOW :: 3;

  random_seed(seed);
  for x: 0..rect.w - 1 {
    t := cast(float) x / rect.w;
    wave := 5.0 * sin(TAU * 3 * t) + 3.0 * sin(TAU * 7 * t + 1.3);
    depth := DEPTH + cast(int) wave + random_int(-2, 2);
    if random_get_zero_to_one() < 0.08  depth += random_int(3, 7);

    for y: 0..depth - 1 {
      set_pixel(img, rect.x + x, rect.y + y, shade(GRASS_GREEN_BASE, random_int(-30, 30)));
    }
    for y: depth..depth + SHADOW - 1 {
      darken_pixel(img, rect.x + x, rect.y + y, 35);
    }
  }
}

add_pebbles :: (img: *Image, rect: Rect, seed: u64, count: int, min_y: int) {
  PEBBLE_LIGHT :: RGB.{150, 130, 105};
  PEBBLE_DARK  :: RGB.{ 70,  55,  40};

  random_seed(seed);
  for 1..count {
    radius := random_int(1, 3);
    cx := random_int(0, rect.w - 1);
    cy := random_int(min_y + radius, rect.h - 1 - radius);
    base := ifx random_get_zero_to_one() < 0.5 then PEBBLE_LIGHT else PEBBLE_DARK;

    for dy: -radius..radius for dx: -radius..radius {
      if dx * dx + dy * dy > radius * radius + radius continue;
      x := (cx + dx + rect.w) % rect.w;
      set_pixel(img, rect.x + x, rect.y + cy + dy, shade(base, random_int(-12, 12)));
    }
  }
}

generate_cube_debug :: (img: *Image) {
  FACE_COLORS :: RGB.[
    .{200,  50,  50},
    .{ 50, 170,  50},
    .{ 50,  80, 200},
    .{210, 190,  40},
    .{230, 230, 230},
    .{ 90,  90,  90},
  ];
  #assert FACE_COLORS.count == enum_highest_value(Cube_Face) + 1;

  MARK :: RGB.{0, 0, 0};

  generate_checker(img, cube_cell_rect(2, 1), cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
  generate_checker(img, cube_cell_rect(3, 1), cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});

  for face: enum_values_as_enum(Cube_Face) {
    rect := cube_face_rect(face);
    fill_rect(img, rect, FACE_COLORS[face]);
    draw_rect_outline(img, rect, MARK);
    fill_rect(img, .{rect.x + 8, rect.y + 8, 16, 16}, MARK);

    direction := Arrow_Direction.UP;
    if face == .TOP     direction = .RIGHT;
    if face == .BOTTOM  direction = .LEFT;
    draw_arrow(img, rect, direction, MARK);
  }
}

Arrow_Direction :: enum {
  UP;
  DOWN;
  LEFT;
  RIGHT;
}

// An arrow in the middle of a square rect, pointing to one of its edges.
draw_arrow :: (img: *Image, rect: Rect, direction: Arrow_Direction, c: RGB) {
  size := rect.w;
  tip := size * 3 / 16;  // Distances from the edge the arrow points at.
  head_end := size * 7 / 16;
  shaft_end := size * 13 / 16;
  shaft_half := size / 20;

  for along: tip..shaft_end - 1 {
    half := ifx along < head_end then along - tip else shaft_half;
    for across: size / 2 - half..size / 2 + half - 1 {
      x, y: int;
      if #complete direction == {
        case .UP;    x = across;            y = along;
        case .DOWN;  x = across;            y = size - 1 - along;
        case .LEFT;  x = along;             y = across;
        case .RIGHT; x = size - 1 - along;  y = across;
      }
      set_pixel(img, rect.x + x, rect.y + y, c);
    }
  }
}

shade :: (v: u8, d: int) -> u8 {
  return cast(u8) clamp(cast(int) v + d, 0, 255);
}

shade :: (c: RGB, d: int) -> RGB {
  return .{shade(c.r, d), shade(c.g, d), shade(c.b, d)};
}

darken_pixel :: (img: *Image, x: int, y: int, amount: int) {
  i := (y * img.width + x) * 3;
  for 0..2  img.pixels[i + it] = shade(img.pixels[i + it], -amount);
}

random_int :: (low: int, high: int) -> int {
  return low + cast(int) (random_get() % cast(u64) (high - low + 1));
}

#import "Basic";
#import "Compiler";
#import "File";
#import "Random";
#import "Math";
#import "stb_image_write";
