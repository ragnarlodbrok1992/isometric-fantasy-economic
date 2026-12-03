#import "Basic";
#import "Windows";

Window :: #import "Window_Creation";
Input  :: #import "Input";

#load "graphics/renderer_d3d12.jai";
#load "graphics/shaders.jai";
#load "graphics/rendering.jai";
#load "graphics/graphics_entities.jai";

#load "game/camera.jai";

WINDOW_TITLE :: "Isometric Fantasy Economic";

WINDOW_HANDLE : HWND;
WINDOW_WIDTH  : s32 = 1280;
WINDOW_HEIGHT : s32 = 720;

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;

// Entities - game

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
    /*
    hello_triangle: Triangle;
    mesh_ok: bool;
    hello_triangle.mesh, mesh_ok = create_ndc_mesh(*renderer, hello_triangle.vertices);
    if !mesh_ok return;
    defer renderer_destroy_vertex_buffer(*renderer, *hello_triangle.mesh);

    hello_quad: Quad;
    hello_quad.mesh, mesh_ok = create_ndc_mesh(*renderer, hello_quad.vertices);
    if !mesh_ok return;
    defer renderer_destroy_vertex_buffer(*renderer, *hello_quad.mesh);
    */

    ground_vertices := Vertex_World.[
    .{.[-4,  4, 0], .[0.2, 0.6, 0.2]},
    .{.[ 4,  4, 0], .[0.3, 0.7, 0.3]},
    .{.[ 4, -4, 0], .[0.2, 0.5, 0.2]},

    .{.[-4,  4, 0], .[0.2, 0.6, 0.2]},
    .{.[ 4, -4, 0], .[0.2, 0.5, 0.2]},
    .{.[-4, -4, 0], .[0.1, 0.4, 0.1]},
    ];

    ground_mesh, ground_ok := create_world_mesh(*renderer, ground_vertices);
    if !ground_ok return;
    defer renderer_destroy_vertex_buffer(*renderer, *ground_mesh);

    // Running the engine
    last_time := seconds_since_init();
    quit_engine := false;
    while !quit_engine {
        Input.update_window_events();

        now := seconds_since_init();
        dt := cast(float) (now - last_time);
        last_time = now;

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
        mouse_x, mouse_y, mouse_ok := Window.get_mouse_pointer_position(WINDOW_HANDLE, false);
        if !mouse_ok {
          mouse_x = WINDOW_WIDTH / 2;
          mouse_y = WINDOW_HEIGHT / 2;
        }
        camera_update(*main_camera, dt, xx mouse_x, xx mouse_y, xx WINDOW_WIDTH, xx WINDOW_HEIGHT);

        if renderer_begin_frame(*renderer, CLEAR_COLOR) {
            defer renderer_end_frame(*renderer);

            aspect := cast(float) WINDOW_WIDTH / max(WINDOW_HEIGHT, 1);
            view_projection := camera_view_projection(main_camera, aspect);

            draw_world_mesh(*renderer, ground_mesh, view_projection);

            // Leaving it for now
            // draw_ndc_mesh(*renderer, hello_triangle.mesh);
            // draw_ndc_mesh(*renderer, hello_quad.mesh);  // Drawn last, so it's on top.
        }
    }
}
