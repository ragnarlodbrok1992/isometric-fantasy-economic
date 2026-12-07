// Current assets - static definitions
textures := Texture.[
  .{id = .MISSING, file = "textures/missing_texture.png"},
  .{id = .GRASS,   file = "textures/grass_noise.png"},
  .{id = .DIRT,    file = "textures/dirt_noise.png"},
  .{id = .SAND,    file = "textures/sand_noise.png"},
];

Texture_Id :: enum {
  MISSING;
  GRASS;
  DIRT;
  SAND;
}

#assert textures.count == enum_highest_value(Texture_Id) + 1 "texture needs one entry per Texture_Id.";

#run {
  for textures assert(cast(int) it.id == it_index, "textures[%] has id %; entries must be in enum order.", it_index, it.id);
}

// Structures and definitions
IMAGE_CHANNELS :: 4;

Image :: struct {
  width, height: int;
  pixels: [] u8;
}

Texture :: struct {
  id: Texture_Id;
  file: string;
  image: Image;
  gpu: Gpu_Texture;
}


// Functions
get_texture :: (id: Texture_Id) -> *Texture {
  return *textures[id];
}

random_texture_id :: (low: Texture_Id, high: Texture_Id) -> Texture_Id {
  assert(low <= high);
  span := cast(u64) (high - low) + 1;
  return cast(Texture_Id) (cast(s64) low + cast(s64) (random_get() % span));
}

random_enum :: ($T: Type) -> T {
  low, high := enum_range(T);
  span := cast(u64) (high - low + 1);
  return cast(T) (low + cast(s64) (random_get() % span));
}

load_all_textures :: () -> bool {
  missing := get_texture(.MISSING);
  if !load_texture_from_png(missing, assets_path(missing.file)) return false;

  fallbacks := 0;
  for * textures {
    if it.id == .MISSING continue;
    if !load_texture_from_png(it, assets_path(it.file)) {
      log_error("Texture % falls back to Missing.", it.id);
      fallbacks += 1;
      if !load_texture_from_png(it, assets_path(missing.file)) return false;
    }
  }

  if fallbacks print("Textures loaded, % fell back to Missing.\n", fallbacks);
  else print("All textures loaded correctly!\n");

  return true;
}

free_all_textures :: () {
  for * textures free_texture_image(it);
}

upload_all_textures :: (r: *Renderer) -> bool {
  for * textures {
    ok: bool;
    it.gpu, ok = renderer_create_texture(r, it.image.pixels.data, cast(u32) it.image.width, cast(u32) it.image.height);
    if !ok {
      log_error("upload_all_textures: can't upload texture %.", it.id);
      destroy_all_gpu_textures(r);
      return false;
    }
    log("Texture % uploaded: %x%, srv slot %.", it.id, it.gpu.width, it.gpu.height, it.gpu.srv_index);
  }
  return true;
}

destroy_all_gpu_textures :: (r: *Renderer) {
  for * textures renderer_destroy_texture(r, *it.gpu);
}

load_texture_from_png :: (texture: *Texture, file: string) -> bool {
  w, h, channels_in_file: s32;
  data := stbi_load(temp_c_string(file), *w, *h, *channels_in_file, IMAGE_CHANNELS);
  if !data {
    log_error("load_texture_from_png: can't load \"%\": %", file, to_string(stbi_failure_reason()));
    return false;
  }

  defer stbi_image_free(data);

  size := cast(int) w * h * IMAGE_CHANNELS;
  texture.image.width = w;
  texture.image.height = h;
  texture.image.pixels = NewArray(size, u8, initialize = false);
  memcpy(texture.image.pixels.data, data, size);
  return true;
}

assets_path :: (relative: string) -> string {
  exe_dir := path_strip_filename(get_path_of_running_executable());
  return tprint("%../assets/%", exe_dir, relative);
}

free_texture_image :: (texture: *Texture) {
  array_free(texture.image.pixels);
  texture.image = .{};
}

// Fonts
FIRST_GLYPH :: 32;
LAST_GLYPH :: 126;
GLYPH_COUNT :: LAST_GLYPH - FIRST_GLYPH + 1;
FONT_ATLAS_SIZE :: 512;
GLYPH_PADDING :: 1;

fonts := Font.[
  .{id = .UI, file = "fonts/ShareTechMono-Regular.ttf", pixel_height = 20},
];

Font_Id :: enum {
  UI;
}

#assert fonts.count == enum_highest_value(Font_Id) + 1 "fonts needs one entry per Font_Id.";

#run {
  for fonts assert(cast(int) it.id == it_index, "fonts[%] has id %; entries must be in enum order.", it_index, it.id);
}

Glyph :: struct {
  width, height: s32;
  left: s32;
  top: s32;
  advance: s32;
  uv_min: Vector2;
  uv_max: Vector2;
}

Font :: struct {
  id: Font_Id;
  file: string;
  pixel_height: s32;

  line_height: s32;
  ascender: s32;
  atlas: Image;
  glyphs: [GLYPH_COUNT] Glyph;

  gpu: Gpu_Texture;
}

get_font :: (id: Font_Id) -> *Font {
  return *fonts[id];
}

get_glyph :: (font: *Font, c: u32) -> *Glyph {
  if c < FIRST_GLYPH || c > LAST_GLYPH c = #char "?";
  return *font.glyphs[c - FIRST_GLYPH];
}

load_all_fonts :: () -> bool {
  library: FT_Library;
  error := FT_Init_FreeType(*library);
  if error {
    log_error("load_all_fonts: FT_Init_FreeType failed (FreeType error %).", error);
    return false;
  }

  defer FT_Done_FreeType(library);

  for * fonts {
    if !bake_font(library, it) {
      free_all_fonts();
      return false;
    }
    log("Font % baked: % px, line height %, atlas %x%.", it.id, it.pixel_height, it.line_height, it.atlas.width, it.atlas.height);
  }
  return true;
}

free_all_fonts :: () {
  for * fonts {
    array_free(it.atlas.pixels);
    it.atlas = .{};
  }
}

upload_all_fonts :: (r: *Renderer) -> bool {
  for * fonts {
    ok: bool;
    it.gpu, ok = renderer_create_texture(r, it.atlas.pixels.data, cast(u32) it.atlas.width, cast(u32) it.atlas.height);
    if !ok {
      log_error("upload_all_fonts: can't upload the atlas of font %.", it.id);
      destroy_all_gpu_fonts(r);
      return false;
    }
    log("Font % atlas uploaded. %x%, srv slot: %.", it.id, it.gpu.width, it.gpu.height, it.gpu.srv_index);
  }
  return true;
}

destroy_all_gpu_fonts :: (r: *Renderer) {
  for * fonts renderer_destroy_texture(r, *it.gpu);
}

bake_font :: (library: FT_Library, font: *Font) -> bool {
  path := assets_path(font.file);
  face: FT_Face;
  error := FT_New_Face(library, temp_c_string(path), 0, *face);
  if error {
    log_error("bake_font: can't open \"%\" (FreeType error %).", path, error);
    return false;
  }
  defer FT_Done_Face(face);

  error = FT_Set_Pixel_Sizes(face, 0, cast(u32) font.pixel_height);
  if error {
    log_error("bake_font: % can't be sized to % px (FreeType error %).", font.id, font.pixel_height, error);
    return false;
  }

  // Size metrics are in 26.6 fixed point
  font.line_height = face.size.metrics.height >> 6;
  font.ascender = face.size.metrics.ascender >> 6;

  size :: FONT_ATLAS_SIZE;
  font.atlas.width = size;
  font.atlas.height = size;
  font.atlas.pixels = NewArray(size * size * IMAGE_CHANNELS, u8, initialize = false);
  for i: 0..size * size - 1 {
    pixel := font.atlas.pixels.data + i * IMAGE_CHANNELS;
    pixel[0] = 255;
    pixel[1] = 255;
    pixel[2] = 255;
    pixel[3] = 0;
  }

  pen_x := GLYPH_PADDING;
  pen_y := GLYPH_PADDING;
  row_height := 0;

  for c: FIRST_GLYPH..LAST_GLYPH {
    error = FT_Load_Char(face, cast(u32) c, FT_LOAD_RENDER);
    if error {
      log_error("bake_font: % has no glyph for '%' (FreeType error %).", font.id, string.{1, cast(*u8) *c}, error);
      continue;
    }

    slot := face.glyph;
    bitmap := *slot.bitmap;
    glyph := *font.glyphs[c - FIRST_GLYPH];
    glyph.width = cast(s32) bitmap.width;
    glyph.height = cast(s32) bitmap.rows;
    glyph.left = slot.bitmap_left;
    glyph.top = slot.bitmap_top;
    glyph.advance = slot.advance.x >> 6;

    if glyph.width == 0 || glyph.height == 0 continue;

    if bitmap.pixel_mode != cast(u8) FT_Pixel_Mode.GRAY || bitmap.pitch <= 0 {
      log_error("bake_font: % glyph '%' has pixel mode % and pitch %; expected GRAY and a positive pitch.", font.id, string.{1, cast(*u8) *c}, bitmap.pixel_mode, bitmap.pitch);
      return false;
    }

    if pen_x + glyph.width + GLYPH_PADDING > size {
      pen_x = GLYPH_PADDING;
      pen_y += row_height + GLYPH_PADDING;
      row_height = 0;
    }

    if pen_y + glyph.height + GLYPH_PADDING > size {
      log_error("bake_font: % at % px doesn't fit in a %x% atlas.", font.id, font.pixel_height, size, size);
      return false;
    }

    for y: 0..glyph.height - 1 {
      src := bitmap.buffer + y * bitmap.pitch;
      dst := font.atlas.pixels.data + ((pen_y + y) * size + pen_x) * IMAGE_CHANNELS;
      for x: 0..glyph.width - 1 dst[x * IMAGE_CHANNELS + 3] = src[x];
    }

    glyph.uv_min = .{cast(float) pen_x / size, cast(float) pen_y / size};
    glyph.uv_max = .{cast(float) (pen_x + glyph.width) / size, cast(float) (pen_y + glyph.height) / size};

    pen_x += glyph.width + GLYPH_PADDING;
    row_height = max(row_height, glyph.height);
  }

  return true;
}

#import "System";
#import "String";
#import "Random";

#import "stb_image";
#import "freetype";
