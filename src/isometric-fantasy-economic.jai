#import "Basic";
#import "Windows";

Window :: #import "Window_Creation";
Input  :: #import "Input";

#load "graphics/renderer_d3d12.jai";
#load "graphics/shaders.jai";
#load "graphics/rendering.jai";
#load "graphics/graphics_entities.jai";

#load "game/camera.jai";
#load "game/assets.jai";
#load "game/tiles.jai";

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
    init_ok := false;

    defer {
      if init_ok print("All wne well, goodbye...\n");
      else print("Startup failed, goodbye...\n");
    }

    // Game engine - initialization
    WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

    renderer: Renderer;
    if !renderer_init(*renderer, WINDOW_HANDLE, xx WINDOW_WIDTH, xx WINDOW_HEIGHT) return;
    defer renderer_shutdown(*renderer);

    if !rendering_init(*renderer) return;
    defer rendering_shutdown(*renderer);

    if !load_all_textures() return;
    defer free_all_textures();

    if !upload_all_textures(*renderer) return;
    defer destroy_all_gpu_textures(*renderer);

    if !load_all_fonts() return;
    defer free_all_fonts();

    if !upload_all_fonts(*renderer) return;
    defer destroy_all_gpu_fonts(*renderer);

    // TEMPORARY
    atlas_font := get_font(.UI);
    ax, ay := 20.0, 20.0;
    aw := cast(float) atlas_font.atlas.width;
    ah := cast(float) atlas_font.atlas.height;
    WHITE :: float.[1, 1, 1, 1];
    atlas_quad := Vertex_Text.[
      .{.[ax, ay], .[0, 0], WHITE},
      .{.[ax + aw, ay], .[1, 0], WHITE},
      .{.[ax + aw, ay + ah], .[1, 1], WHITE},
      .{.[ax, ay], .[0, 0], WHITE},
      .{.[ax + aw, ay + ah], .[1, 1], WHITE},
      .{.[ax, ay + ah], .[0, 1], WHITE},
    ];
    atlas_vb, atlas_vb_ok := renderer_create_vertex_buffer(*renderer, atlas_quad.data, xx atlas_quad.count, size_of(Vertex_Text));
    if !atlas_vb_ok return;
    defer renderer_destroy_vertex_buffer(*renderer, *atlas_vb);

    create_test_tiles();
    defer free_tiles();

    if !create_tile_meshes(*renderer) return;
    defer destroy_tile_meshes(*renderer);

    // Running the engine
    init_ok = true;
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

            draw_tiles(*renderer, view_projection);
            // Temporary text draw
            draw_text_vertices(*renderer, atlas_vb, *atlas_font.gpu);
        }
    }
}
