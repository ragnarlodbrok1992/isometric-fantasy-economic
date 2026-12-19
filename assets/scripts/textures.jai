// How to run this script (and any other): jai -quiet <name_of_the_script>.jai - <args>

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
  print("textures.jai --> args for this script are (one or more, written to assets/textures):\n");
  print("\tgenerate: generate all the textures below.\n");
  print("\tterrain: missing_texture, grass_noise, dirt_noise and sand_noise.\n");
  print("\tcube: cube_debug and cube_grass_dirt.\n");
  print("\tcharacter: character and character_debug (reads assets/models/character_model.obj).\n");
  print("Example: jai -quiet assets\\scripts\\textures.jai - terrain cube\n");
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
      // 1. Terrain
      generate_terrain_textures(out_dir);

      // 3. Cube textures
      generate_cube_textures(out_dir);

      // 4. Character textures generate
      generate_character_textures(out_dir);
    } else if it == "terrain" {
      generate_terrain_textures(out_dir);
    } else if it == "cube" {
      generate_cube_textures(out_dir);
    } else if it == "character" {
      generate_character_textures(out_dir);
    }
  }
}

// Terrain generation

generate_terrain_textures :: (out_dir: string) {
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

// Characters functions

// data/character.py: TEXTURE_WIDTH, TEXTURE_HEIGHT.
CHARACTER_TEXTURE_SIZE :: 512;
CHARACTER_MODEL_FILE   :: "../models/character_model.obj";  // Relative to this script's folder.

SKIN_BASE     : RGB : .{224, 172, 135};
LIPS_BASE     : RGB : .{176,  98,  86};
HAIR_BASE     : RGB : .{ 74,  48,  28};
EYE_WHITE     : RGB : .{236, 232, 224};
EYE_IRIS      : RGB : .{ 60,  80, 110};
TUNIC_BASE    : RGB : .{ 86, 108,  58};
TROUSERS_BASE : RGB : .{ 98,  78,  56};
BELT_BASE     : RGB : .{ 64,  40,  22};
BUCKLE_BASE   : RGB : .{196, 164,  70};
BOOT_BASE     : RGB : .{ 72,  46,  28};
LACE_BASE     : RGB : .{170, 150, 110};
SOLE_BASE     : RGB : .{ 38,  28,  20};

Character_Part :: struct {
  name: string;  // The part's `o` name in the .obj, e.g. "upper_arm_l".
  kind: string;  // The name without its _l / _r side, e.g. "upper_arm".
  rect: Rect;    // The part's rectangle in the texture, in pixels.
}

generate_character_textures :: (out_dir: string) {
  model_file := tprint("%1%2", #filepath, CHARACTER_MODEL_FILE);
  parts, ok := load_character_parts(model_file);
  if !ok return;
  print("character: % parts read from %\n", parts.count, model_file);

  // 1. Debug texture: shows where each part's rectangle lands on the model.
  {
    img := make_image(CHARACTER_TEXTURE_SIZE, CHARACTER_TEXTURE_SIZE);
    defer free_image(*img);
    generate_checker(*img, cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
    for parts {
      paint_character_debug(*img, it, it_index);
      if character_part_rotated(it) rotate_rect_180(*img, it.rect);
    }
    save_png(img, tprint("%/character_debug.png", out_dir));
  }

  // 2. Basic villager: skin, tunic, trousers, boots and a face.
  {
    img := make_image(CHARACTER_TEXTURE_SIZE, CHARACTER_TEXTURE_SIZE);
    defer free_image(*img);
    generate_checker(*img, cell = 8, a = .{0, 0, 0}, b = .{255, 0, 255});
    for parts {
      paint_character_part(*img, it, seed = cast(u64) (100 + it_index));
      if character_part_rotated(it) rotate_rect_180(*img, it.rect);
    }
    save_png(img, tprint("%/character.png", out_dir));
  }
}

// Parts that point up (`end` above `start`). Their rectangle holds the part rotated
// 180 degrees, so the image shows it upright (atlas_rotated in data/character.py
// must list the same parts). They are painted like the others, from `start` at the
// top, and then turned.
CHARACTER_ROTATED_KINDS :: string.["pelvis", "torso", "neck", "head"];

character_part_rotated :: (part: Character_Part) -> bool {
  for CHARACTER_ROTATED_KINDS if part.kind == it return true;
  return false;
}

// Turns the pixels inside `r` by 180 degrees.
rotate_rect_180 :: (img: *Image, r: Rect) {
  count := r.w * r.h;
  for 0..count / 2 - 1 {
    other := count - 1 - it;
    a := ((r.y + it / r.w) * img.width + r.x + it % r.w) * 3;
    b := ((r.y + other / r.w) * img.width + r.x + other % r.w) * 3;
    for channel: 0..2 {
      img.pixels[a + channel], img.pixels[b + channel] = img.pixels[b + channel], img.pixels[a + channel];
    }
  }
}

// Reads every part's rectangle back from the UVs of the exported model, so the
// texture always matches the model. A part's UVs span its AtlasRect from
// data/character.py, inset by half a pixel on every side.
load_character_parts :: (file: string) -> [..] Character_Part, bool {
  Bounds :: struct {
    min_x, min_y: float = FLOAT32_MAX;
    max_x, max_y: float = -FLOAT32_MAX;
  }

  parts: [..] Character_Part;
  parts.allocator = temp;
  bounds: [..] Bounds;
  bounds.allocator = temp;

  text, read_ok := read_entire_file(file);
  if !read_ok {
    print("Can't read \"%\". Generate it first: models.py --model character.\n", file);
    return parts, false;
  }
  defer free(text);

  rest := text;
  line_number := 0;
  while rest {
    found, line, after := split_from_left(rest, #char "\n");
    rest = ifx found then after else "";
    line_number += 1;

    keyword, has_keyword := parse_token(*line);
    if !has_keyword continue;

    if keyword == "o" {
      name, has_name := parse_token(*line);
      if !has_name {
        print("\"%\" line %: object without a name.\n", file, line_number);
        return parts, false;
      }

      part := array_add(*parts);
      part.name = copy_string(name,, temp);
      part.kind = part.name;
      if ends_with(part.kind, "_l") || ends_with(part.kind, "_r")  part.kind.count -= 2;
      array_add(*bounds, .{});
    } else if keyword == "vt" {
      if !parts {
        print("\"%\" line %: texture coordinate before the first object.\n", file, line_number);
        return parts, false;
      }

      u, u_ok := parse_float(*line);
      v, v_ok := parse_float(*line);
      if !u_ok || !v_ok {
        print("\"%\" line %: bad texture coordinate.\n", file, line_number);
        return parts, false;
      }

      // Pixels, origin at the top-left corner of the image.
      x := u * CHARACTER_TEXTURE_SIZE;
      y := (1.0 - v) * CHARACTER_TEXTURE_SIZE;
      b := *bounds[bounds.count - 1];
      b.min_x = min(b.min_x, x);
      b.max_x = max(b.max_x, x);
      b.min_y = min(b.min_y, y);
      b.max_y = max(b.max_y, y);
    }
  }

  if !parts {
    print("\"%\" has no objects.\n", file);
    return parts, false;
  }

  for * parts {
    b := bounds[it_index];
    if b.min_x > b.max_x {
      print("\"%\": part % has no texture coordinates.\n", file, it.name);
      return parts, false;
    }

    // min = edge + 0.5 and max = edge + size - 0.5.
    it.rect.x = cast(int) floor(b.min_x);
    it.rect.y = cast(int) floor(b.min_y);
    it.rect.w = cast(int) (b.max_x - b.min_x + 1.5);
    it.rect.h = cast(int) (b.max_y - b.min_y + 1.5);

    r := it.rect;
    if r.x < 0 || r.y < 0 || r.x + r.w > CHARACTER_TEXTURE_SIZE || r.y + r.h > CHARACTER_TEXTURE_SIZE {
      print("\"%\": part % has rectangle % outside the texture.\n", file, it.name, r);
      return parts, false;
    }
  }

  return parts, true;
}

// Painting inside a part's rectangle (see data/character.py):
//   - the top edge is the part's `start`, the bottom edge its `end`: t = 0..1,
//   - u = 0..1 goes around: back, side, front (u = 0.5), other side, back,
//   - the caps take their colors from the top and bottom rows.
// The start of the pelvis, torso, neck and head is their lower end, so they are
// painted upside down and then turned (CHARACTER_ROTATED_KINDS). The other side at u = 0.25 is
// axis x front, which differs between the left and right parts: keep colors
// symmetric around u = 0.5.
paint_character_debug :: (img: *Image, part: Character_Part, index: int) {
  DEBUG_COLORS :: RGB.[
    .{200,  60,  60}, .{ 60, 170,  70}, .{ 60,  90, 200}, .{210, 180,  40},
    .{170,  70, 190}, .{ 40, 170, 170}, .{220, 120,  40}, .{120, 120, 120},
  ];
  FRONT :: RGB.{255, 255, 255};  // u = 0.5
  SIDE  :: RGB.{ 20,  20,  20};  // u = 0.25, the part's side axis (axis x front)
  START :: RGB.{  0,   0,   0};  // top rows, the part's `start` and its cap

  r := part.rect;
  base := DEBUG_COLORS[index % DEBUG_COLORS.count];
  bar := max(2, r.h / 16);
  line := max(1, r.w / 32);

  for y: 0..r.h - 1 for x: 0..r.w - 1 {
    c := base;
    if ((x / 8) + (y / 8)) % 2  c = shade(c, -40);  // shows stretching
    if abs(x - r.w / 2) < line          c = FRONT;
    if abs(x - r.w / 4) < line          c = SIDE;
    if y < bar                          c = START;
    set_pixel(img, r.x + x, r.y + y, c);
  }
}

paint_character_part :: (img: *Image, part: Character_Part, seed: u64) {
  random_seed(seed);
  r := part.rect;
  for y: 0..r.h - 1 for x: 0..r.w - 1 {
    c, spread := character_color(part, x, y);
    set_pixel(img, r.x + x, r.y + y, shade(c, random_int(-spread, spread)));
  }
}

// Color of pixel (x, y) inside the part's rectangle, and how much noise it gets.
character_color :: (part: Character_Part, x: int, y: int) -> RGB, int {
  w := part.rect.w;
  h := part.rect.h;
  u := (x + 0.5) / w;
  t := (y + 0.5) / h;
  d := abs(u - 0.5);  // 0 at the front, 0.5 at the back.

  kind := part.kind;
  if kind == {
    case "head";
      c, spread := head_color(u, t, w, h);
      return c, spread;

    case "neck"; #through;
    case "hand"; #through;
    case "index"; #through;
    case "middle"; #through;
    case "ring"; #through;
    case "little"; #through;
    case "thumb";
      return SKIN_BASE, 3;

    case "torso";
      // V neckline at the top, on the front of the shoulders cap too.
      if d < (t - 0.86) * 0.6  return SKIN_BASE, 3;
      return TUNIC_BASE, 6;

    case "pelvis";
      // Lower end at t = 0, waist at t = 1. Tunic over the hips, belt, trousers.
      if t >= 0.62 && t < 0.72 {
        fx := abs(u - 0.5) * w;
        if fx < 4 && !(fx < 1.5 && t > 0.65 && t < 0.69)  return BUCKLE_BASE, 4;
        return BELT_BASE, 4;
      }
      if t >= 0.36  return TUNIC_BASE, 6;
      if t >= 0.30  return shade(TUNIC_BASE, -25), 4;  // hem
      return TROUSERS_BASE, 6;

    case "upper_arm";
      return TUNIC_BASE, 6;

    case "forearm";
      // Sleeve with a darker cuff, then the bare wrist.
      if t < 0.38  return TUNIC_BASE, 6;
      if t < 0.45  return shade(TUNIC_BASE, -25), 4;
      return SKIN_BASE, 3;

    case "thigh";
      return TROUSERS_BASE, 6;

    case "shin";
      // Trousers tucked into boots; the boot top is folded over.
      if t < 0.55  return TROUSERS_BASE, 6;
      if t < 0.62  return shade(BOOT_BASE, 22), 5;
      return BOOT_BASE, 5;

    case "foot";
      // Heel at t = 0, toes at t = 1, top of the foot at u = 0.5.
      fx := abs(u - 0.5) * w;
      if t > 0.30 && t < 0.56 && fx < 4 && y % 5 < 2  return LACE_BASE, 3;
      if t > 0.86  return shade(BOOT_BASE, -12), 5;  // toe cap
      return BOOT_BASE, 5;

    case "sole";
      return SOLE_BASE, 3;
  }

  print("character: no colors for part %; painted magenta.\n", part.name);
  return .{255, 0, 255}, 0;
}

// The head is painted from the chin (t = 0) to the crown (t = 1), with the face in
// the middle (u = 0.5); the rectangle is then turned so the face is upright.
head_color :: (u: float, t: float, w: int, h: int) -> RGB, int {
  fx := (u - 0.5) * w;  // Pixels from the middle of the face; + is the side at u > 0.5.
  fy := t * h;          // Pixels up from the chin.
  ax := abs(fx);
  d  := abs(u - 0.5);

  inside :: (x: float, y: float, cx: float, cy: float, rx: float, ry: float) -> bool {
    dx := (x - cx) / rx;
    dy := (y - cy) / ry;
    return dx * dx + dy * dy <= 1.0;
  }

  // Hair: low at the back, above the ears at the sides, high on the forehead.
  hairline := 0.77 - max(0.0, d - 0.12) * 1.35;
  if t > hairline  return HAIR_BASE, 10;

  EYE_X :: 8.5;
  EYE_Y :: 0.53;
  if inside(ax, fy, EYE_X, EYE_Y * h, 1.6, 2.0)            return EYE_IRIS, 0;
  if inside(ax, fy, EYE_X, EYE_Y * h, 3.2, 2.4)            return EYE_WHITE, 0;
  if ax > 5.5 && ax < 12.5 && fy > 0.585 * h && fy < 0.61 * h  return HAIR_BASE, 4;  // brows

  if ax < 5.5 && fy > 0.24 * h && fy < 0.26 * h            return LIPS_BASE, 2;  // mouth
  if ax > 1 && ax < 3 && fy > 0.355 * h && fy < 0.37 * h   return shade(SKIN_BASE, -60), 2;  // nostrils
  if ax < 1.5 && fy > 0.37 * h && fy < 0.47 * h            return shade(SKIN_BASE, -12), 2;  // nose ridge

  // Ears on the sides, a quarter of the way around.
  if inside(abs(d - 0.25) * w, fy, 0, 0.5 * h, 2.5, 8)     return shade(SKIN_BASE, -22), 3;

  return SKIN_BASE, 3;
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
#import "String";
#import "Math";
#import "stb_image_write";
