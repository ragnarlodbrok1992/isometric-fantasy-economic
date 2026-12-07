// How to run this script (and any other): jai -quiet -o <name_of_the_script>.jai - <args>

GRASS_GREEN_BASE : RGB : .{34,   85,  34};
DIRT_BROWN_BASE  : RGB : .{113,  70,  19};
SAND_SANDY_BASE  : RGB : .{218, 203, 164};

print_help :: () {
  print("textures.jai --> args for this script are:\n");
  print("\tgenerate: generate the textures (all of them for now).\n");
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

// Generators

generate_checker :: (img: *Image, cell: int, a: RGB, b: RGB) {
  for y: 0..img.height - 1 for x: 0..img.width - 1 {
    set_pixel(img, x, y, ifx ((x / cell) + (y / cell)) % 2 == 0 then a else b);
  }
}

generate_noise :: (img: *Image, seed: u64, base: RGB, spread: int) {
  random_seed(seed);

  for y: 0..img.height - 1 for x: 0..img.width - 1 {
    d := cast(int) random_get_within_range(xx -spread, xx spread);
    set_pixel(img, x, y, .{shade(base.r, d), shade(base.g, d), shade(base.b, d)});
  }
}

shade :: (v: u8, d: int) -> u8 {
  return cast(u8) clamp(cast(int) v + d, 0, 255);
}

#import "Basic";
#import "Compiler";
#import "File";
#import "Random";
#import "stb_image_write";
