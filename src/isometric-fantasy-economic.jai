#import "Basic";
#import "Windows";

Window :: #import "Window_Creation";
Input  :: #import "Input";

#load "renderer_d3d12.jai";
#load "shaders.jai";
#load "rendering.jai";

WINDOW_TITLE :: "Isometric Fantasy Economic";

WINDOW_HANDLE : HWND;
WINDOW_WIDTH  : s32 = 1280;
WINDOW_HEIGHT : s32 = 720;

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;

// Entry function
main :: () {
    print("Hello from Isometric Fantasy Economic!\n");
    defer print("All went well, goodbye...\n");

    WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

    renderer: Renderer;
    if !renderer_init(*renderer, WINDOW_HANDLE, xx WINDOW_WIDTH, xx WINDOW_HEIGHT) return;
    defer renderer_shutdown(*renderer);

    if !rendering_init(*renderer) return;
    defer rendering_shutdown(*renderer);

    quit_engine := false;
    while !quit_engine {
        Input.update_window_events();

        for Input.get_window_resizes() {
            if it.window == WINDOW_HANDLE {
                WINDOW_WIDTH  = it.width;
                WINDOW_HEIGHT = it.height;
                renderer_resize(*renderer, xx it.width, xx it.height);
            }
        }

        for Input.events_this_frame {
            if it.type == .QUIT then quit_engine = true;
            if it.type == .KEYBOARD && it.key_code == .ESCAPE && it.key_pressed  quit_engine = true;
        }

        if renderer_begin_frame(*renderer, .[0.1, 0.2, 0.4, 1.0]) {
            draw_triangle(*renderer);
            renderer_end_frame(*renderer);
        }
    }
}
