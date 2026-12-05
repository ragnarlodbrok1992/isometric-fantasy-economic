OUTPUT_EXECUTABLE_NAME :: "isometric-fantasy-economic";
OUTPUT_BUILD_FOLDER :: "compiled";

build :: () {
  output_path := tprint("%1%2", #filepath, OUTPUT_BUILD_FOLDER);
  make_directory_if_it_does_not_exist(output_path);

  set_build_options_dc(.{
    output_executable_name = OUTPUT_EXECUTABLE_NAME,
    output_path = output_path,
  });

  add_build_file(tprint("%src/isometric-fantasy-economic.jai", #filepath), get_current_workspace());
}

#run build();

#import "Basic";
#import "Compiler";
#import "File";

