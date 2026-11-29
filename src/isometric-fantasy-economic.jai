#import "Basic";
#import "Windows";

Window :: #import "Window_Creation";
Input  :: #import "Input";

#load "renderer_d3d12.jai";

WINDOW_TITLE :: "Isometric Fantasy Economic";

WINDOW_HANDLE : HWND;
WINDOW_WIDTH  : s32 = 1280;
WINDOW_HEIGHT : s32 = 720;

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;

// Shaders - for now here
SHADER_TEXT :: #string DONE
struct PSInput
{
    float4 position : SV_POSITION;
    float4 color    : COLOR;
};

static float2 positions[3] = {
    float2(0.0, 0.5),
    float2(0.5, -0.5),
    float2(-0.5, -0.5)
};

static float3 colors[3] = {
    float3(1.0, 0.0, 0.0),
    float3(0.0, 1.0, 0.0),
    float3(0.0, 0.0, 1.0)
};


PSInput VSMain(uint vertex_id: SV_VERTEXID)
{
    PSInput result;
    result.position = float4(positions[vertex_id], 0.0, 1.0);
    result.color    = float4(colors[vertex_id], 1.0);

    return result;
}

float4 PSMain(PSInput input) : SV_TARGET
{
    return input.color;
}
DONE;

// Game-side drawing: records into the frame's command list.
draw_triangle :: (r: *Renderer) {
    ID3D12GraphicsCommandList_SetPipelineState        (r.cmd, r.pipeline_state);
    ID3D12GraphicsCommandList_SetGraphicsRootSignature(r.cmd, r.root_signature);
    ID3D12GraphicsCommandList_IASetPrimitiveTopology  (r.cmd, .TRIANGLELIST);
    ID3D12GraphicsCommandList_DrawInstanced           (r.cmd, 3, 1, 0, 0);
}

// Entry function
main :: () {
    print("Hello from Isometric Fantasy Economic!\n");
    defer print("All went well, goodbye...\n");

    WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

    renderer: Renderer;
    if !renderer_init(*renderer, WINDOW_HANDLE, xx WINDOW_WIDTH, xx WINDOW_HEIGHT, SHADER_TEXT) return;
    defer renderer_shutdown(*renderer);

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
