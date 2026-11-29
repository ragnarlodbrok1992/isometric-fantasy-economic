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

// Entities - game

// Entities - graphics
triangle :: struct {
    // Defaults to the "hello world" triangle: NDC positions, clockwise (front-facing).
    vertices: [3] Vertex_NDC = .[
        .{.[ 0.0,  0.5], .[1, 0, 0]},
        .{.[ 0.5, -0.5], .[0, 1, 0]},
        .{.[-0.5, -0.5], .[0, 0, 1]},
    ];
    mesh: Vertex_Buffer;  // GPU copy of vertices, made by create_ndc_mesh.
}

// Entry function
main :: () {
    print("Hello from Isometric Fantasy Economic!\n");
    defer print("All went well, goodbye...\n");

    // Game engine - initialization
    WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

    renderer: Renderer;
    if !renderer_init(*renderer, WINDOW_HANDLE, xx WINDOW_WIDTH, xx WINDOW_HEIGHT) return;
    defer renderer_shutdown(*renderer);

    if !rendering_init(*renderer) return;
    defer rendering_shutdown(*renderer);

    // Game entities - initialization
    hello_triangle: triangle;
    mesh_ok: bool;
    hello_triangle.mesh, mesh_ok = create_ndc_mesh(*renderer, hello_triangle.vertices);
    if !mesh_ok return;
    defer renderer_destroy_vertex_buffer(*renderer, *hello_triangle.mesh);

    // Running the engine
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

        // This rendering call could be some kind of fancy function?
        if renderer_begin_frame(*renderer, CLEAR_COLOR) {
            defer renderer_end_frame(*renderer);
            draw_ndc_mesh(*renderer, hello_triangle.mesh);
        }
    }
}
