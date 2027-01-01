#import "Basic";
#import "Windows";

Window :: #import "Window_Creation";
Input  :: #import "Input";

#load "graphics/renderer_d3d12.jai";
#load "graphics/shaders.jai";
#load "graphics/rendering.jai";
#load "graphics/lighting.jai";
#load "graphics/graphics_entities.jai";

#load "game/camera.jai";
#load "game/tiles.jai";
#load "game/selection.jai";
#load "game/gui/hud.jai";
#load "game/gui/ui.jai";
#load "game/gui/console.jai";

#load "game/assets/textures.jai";
#load "game/assets/fonts.jai";
#load "game/assets/models.jai";
#load "game/assets/skeletons.jai";
#load "game/assets/animations.jai";
#load "game/animation.jai";
#load "game/day_night.jai";

WINDOW_TITLE :: "Isometric Fantasy Economic";

WINDOW_HANDLE : HWND;
WINDOW_WIDTH  : s32 = 1920;
WINDOW_HEIGHT : s32 = 1080;

QUIT_ENGINE := false;

console_exit :: (args: string) {
  QUIT_ENGINE = true;
}

window_centered_position :: (client_width: s32, client_height: s32) -> x: int, y: int {
  work: RECT;
  if !SystemParametersInfoW(SPI_GETWORKAREA, 0, *work, 0) return -1, -1;

  outer := RECT.{0, 0, client_width, client_height};
  AdjustWindowRect(*outer, WS_OVERLAPPEDWINDOW, .FALSE);
  outer_width := outer.right - outer.left;
  outer_height := outer.bottom - outer.top;

  x := work.left + (work.right - work.left - outer_width) / 2;
  y := work.top + (work.bottom - work.top - outer_height) / 2;

  return max(x, work.left), max(y, work.top);
}

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;
FPS_UPDATE_SECONDS :: 0.5;

Fps_Counter :: struct {
  frames: int;
  elapsed: float64;
  fps: float64;
  ms: float64;
}

fps_counter_update :: (c: *Fps_Counter, dt: float64) {
  c.frames += 1;
  c.elapsed += dt;
  if c.elapsed >= FPS_UPDATE_SECONDS {
    c.fps = c.frames / c.elapsed;
    c.ms = 1000.0 * c.elapsed / c.frames;
    c.frames = 0;
    c.elapsed = 0;
  }
}

// Entry function
main :: () {
    print("Hello from Isometric Fantasy Economic!\n");
    init_ok := false;

    defer {
      if init_ok print("All went well, goodbye...\n");
      else print("Startup failed, goodbye...\n");
    }

    // Game engine - initialization
    window_x, window_y := window_centered_position(WINDOW_WIDTH, WINDOW_HEIGHT);
    WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE, window_x, window_y);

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

    create_test_tiles();
    defer free_tiles();

    if !create_tile_meshes(*renderer) return;
    defer destroy_tile_meshes(*renderer);

    if !load_all_models() return;
    defer free_all_models();

    if !load_all_animations() return;
    defer free_all_animations();

    if !upload_all_models(*renderer) return;
    defer destroy_all_gpu_models(*renderer);

    add_model_instance(.HELLO_WORLD_CUBE, tile_world_center(.{0, 0}));
    lamp := add_model_instance(.GRASS_DIRT_CUBE, tile_world_center(.{2, 2}));
    lamp.light = .{offset = .{0, 0, 1.6}, radius = 4.0, color = .{2.2, 1.1, 0.35}, night_only = true};

    character := add_model_instance(.CHARACTER, tile_world_center(.{3, 3}));
    low_poly_guy := add_model_instance(.LOW_POLY_GUY, tile_world_center(.{4, 4}));
    play_animation(character, .WALK);
    play_animation(low_poly_guy, .WALK_PLANTED);

    defer free_model_instances();

    if !compass_init(*renderer) return;
    defer compass_shutdown(*renderer);

    if !ui_init(*renderer) return;
    defer ui_shutdown(*renderer);

    if !selection_init(*renderer) return;
    defer selection_shutdown(*renderer);

    if !console_init(*renderer) return;
    defer console_shutdown(*renderer);
    console_log("Console ready. Type 'help' for the list of commands.");

    // Running the engine
    init_ok = true;
    last_time := seconds_since_init();
    fps: Fps_Counter;

    while !QUIT_ENGINE {
        reset_temporary_storage();
        Input.update_window_events();

        now := seconds_since_init();
        dt := cast(float) (now - last_time);
        fps_counter_update(*fps, now - last_time);
        last_time = now;

        for Input.get_window_resizes() {
            if it.window == WINDOW_HANDLE {
                WINDOW_WIDTH  = it.width;
                WINDOW_HEIGHT = it.height;
                renderer_resize(*renderer, xx it.width, xx it.height);
            }
        }

        console_update_keyboard(dt, xx WINDOW_WIDTH, xx WINDOW_HEIGHT);
        for Input.events_this_frame {
            if it.type == .QUIT then QUIT_ENGINE = true;
            if it.type != .KEYBOARD || console_has_keyboard() continue;
            if it.key_code == .ESCAPE && it.key_pressed  QUIT_ENGINE = true;
            if it.key_code == .F1 && it.key_pressed && !it.repeat ui_open_main_window(xx WINDOW_WIDTH, xx WINDOW_HEIGHT);
        }

        mouse_x, mouse_y, mouse_ok := Window.get_mouse_pointer_position(WINDOW_HANDLE, false);
        if !mouse_ok {
          mouse_x = WINDOW_WIDTH / 2;
          mouse_y = WINDOW_HEIGHT / 2;
        }

        console_update_mouse(xx mouse_x, xx mouse_y, xx WINDOW_WIDTH, xx WINDOW_HEIGHT);
        ui_update(xx mouse_x, xx mouse_y, xx WINDOW_WIDTH, xx WINDOW_HEIGHT, console_has_mouse());
        camera_uses_mouse := !ui_has_mouse && !console_has_mouse();
        selection_update(xx mouse_x, xx mouse_y, xx WINDOW_WIDTH, xx WINDOW_HEIGHT, !camera_uses_mouse);

        camera_handle_mode_switch();

        if camera_mode == .FREE {
          free_camera_update(*free_camera, dt, camera_uses_mouse);
        } else {
          isometric_camera_update(*main_camera, dt, xx mouse_x, xx mouse_y, xx WINDOW_WIDTH, xx WINDOW_HEIGHT, camera_uses_mouse);
        }

        update_animations(dt);
        update_all_part_matrices();
        update_day_night(dt);

        if renderer_begin_frame(*renderer, background_color) {
            defer renderer_end_frame(*renderer);
            defer draw_console(*renderer);
            defer text_flush(*renderer);

            aspect := cast(float) WINDOW_WIDTH / max(WINDOW_HEIGHT, 1);
            view_projection := active_view_projection(aspect);

            shadow_center, shadow_radius := active_shadow_area(aspect);
            collect_point_lights(shadow_center);
            upload_lighting(*renderer, shadow_center, shadow_radius);

            renderer_begin_shadow_pass(*renderer);
            draw_model_shadows(*renderer, lighting.sun_view_projection);
            renderer_end_shadow_pass(*renderer);

            draw_tiles(*renderer, view_projection);
            draw_model_instances(*renderer, view_projection);
            draw_selection(*renderer, view_projection);
            draw_compass(*renderer, active_view());
            draw_ui(*renderer);

            fps_text := tprint("FPS: % (% ms)", FormatFloat.{value = fps.fps, trailing_width = 0}, FormatFloat.{value = fps.ms, trailing_width = 2, zero_removal = .NO});
            draw_text(get_font(.UI), fps_text, 10, 10);

            ui_font := get_font(.UI);
            mode_text := ifx camera_mode == .FREE then "Camera: Free" else "Camera: Isometric";
            draw_text(ui_font, mode_text, 10, 10 + cast(float) ui_font.line_height);
            
            if !ui_windows.count {
              ui_main_window_text := "Press F1 to bring out main UI window (DEBUG MODE).";
              draw_text(ui_font, ui_main_window_text, 10, 10 + 2 * cast(float) ui_font.line_height);
            }
        }
    }
}
