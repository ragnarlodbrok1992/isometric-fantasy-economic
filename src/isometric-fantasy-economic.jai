#import "Basic";
#import "Windows";
#import "dxgi";
#import "d3d12"()(INCLUDE_DEBUG_BINDINGS = true);
#import "d3d_compiler";

Window :: #import "Window_Creation";
Input  :: #import "Input";

WINDOW_TITLE :: "Isometric Fantasy Economic";

window : HWND;
WINDOW_WIDTH  : s32 = 1280;
WINDOW_HEIGHT : s32 = 720;

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;
FRAME_COUNT    : u32 : 2;

main :: () {
  print("Hello from Isometric Fantasy Economic!\n");

  window = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

  quit_engine := false;
  while !quit_engine {
    Input.update_window_events();

    for Input.events_this_frame {
      if it.type == .QUIT then quit_engine = true;

      if it.type == .KEYBOARD {
        if it.key_code == {
        case .ESCAPE;
          if it.key_pressed quit_engine = true;
        }
      }
    }

    draw_one_frame();
  }

  defer print("All went well, goodbye...\n");
}

draw_one_frame :: () {} // Empty for now

#import "Basic";
