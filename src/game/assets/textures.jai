// Current assets - static definitions
textures := Texture.[
  .{id = .MISSING, file = "textures/missing_texture.png"},
  .{id = .GRASS,   file = "textures/grass_noise.png"},
  .{id = .DIRT,    file = "textures/dirt_noise.png"},
  .{id = .SAND,    file = "textures/sand_noise.png"},
  .{id = .CUBE_DEBUG, file = "textures/cube_debug.png"},
  .{id = .CUBE_GRASS_DIRT, file = "textures/cube_grass_dirt.png"},
  .{id = .CHARACTER, file = "textures/character.png"},
  .{id = .CHARACTER_DEBUG, file = "textures/character_debug.png"},
];

Texture_Id :: enum {
  MISSING;
  GRASS;
  DIRT;
  SAND;
  CUBE_DEBUG;
  CUBE_GRASS_DIRT;
  CHARACTER;
  CHARACTER_DEBUG;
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

#import "System";
#import "String";
#import "Random";

#import "stb_image";
