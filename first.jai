OUTPUT_EXECUTABLE_NAME :: "isometric-fantasy-economic";
OUTPUT_BUILD_PATH :: "compiled";

build :: () {
  output_path := tprint("%bin", #filepath);
  make_directory_if_it_does_not_exist(OUTPUT_BUILD_PATH);

  set_build_options_dc(.{
    output_executable_name = OUTPUT_EXECUTABLE_NAME,
    output_path = OUTPUT_BUILD_PATH,
  });

  add_build_file(tprint("%src/isometric-fantasy-economic.jai", #filepath), get_current_workspace());
}

#run build();

#import "Basic";
#import "Compiler";
#import "File";

