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
VSYNC :: false;
MAX_SWAPCHAIN_BUFFER_COUNT :: 3;

// DirectX3D12 stuff
d3d12_factory: *IDXGIFactory4;
d3d12_adapter: *IDXGIAdapter1;
d3d12_device: *ID3D12Device;
d3d12_queue: *ID3D12CommandQueue;
d3d12_info_queue: *ID3D12InfoQueue;
d3d12_queue_wi_fence: *ID3D12Fence;
d3d12_queue_wi_event: *void;
d3d12_swapchain: *IDXGISwapChain3;
d3d12_rtvs: [MAX_SWAPCHAIN_BUFFER_COUNT] *ID3D12Resource;
d3d12_rtv_heap: *ID3D12DescriptorHeap;
d3d12_rtv_heap_inc_size: u32;
d3d12_present_fence: *ID3D12Fence;
d3d12_present_event: *void;
d3d12_root_signature: *ID3D12RootSignature;
d3d12_pipeline_state: *ID3D12PipelineState;
d3d12_command_allocator: *ID3D12CommandAllocator;
d3d12_command_lists: [FRAME_COUNT] *ID3D12GraphicsCommandList;
d3d12_submit_fence: *ID3D12Fence;
d3d12_submit_event: *void;

ctx_buffer_count: u32;
ctx_active_buffer_index: u32;
ctx_present_counter: u64;
active_frame_index: u32; 
submit_counter: u64;

// D3D12 initialization functions
init_backend :: () -> bool {
    log("init_backend...");
    result: HRESULT;
    dxgi_factory_flags: u32 = 0;

    #if DEBUG {
        debug_interface: *ID3D12Debug1;
        if SUCCEEDED(D3D12GetDebugInterface(*uid(ID3D12Debug1_UUID), xx *debug_interface)) {
            ID3D12Debug1_EnableDebugLayer(debug_interface);
            dxgi_factory_flags |= DXGI_CREATE_FACTORY_DEBUG;
        }
    }

    result = CreateDXGIFactory2(dxgi_factory_flags, *uid(IDXGIFactory4_UUID), xx *d3d12_factory);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "CreateDXGIFactory2 failed.");
        deinit_backend();
        return false;
    }

    warp_adapter_found := false;

    result = IDXGIFactory4_EnumWarpAdapter(d3d12_factory, *uid(IDXGIAdapter1_UUID), xx *d3d12_adapter);
    if S_OK == result {
        result = D3D12CreateDevice(d3d12_adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), null);
        if result == 0x1 {
            warp_adapter_found = true;
        }
    } else {
        if d3d12_adapter IUnknown_Release(d3d12_adapter);
        d3d12_adapter = null;
    }

    adapter_index :u32= 0;
    while true && !warp_adapter_found{
        if SUCCEEDED(IDXGIFactory1_EnumAdapters1(d3d12_factory, adapter_index, *d3d12_adapter)) {
            desc:DXGI_ADAPTER_DESC1;
            IDXGIAdapter1_GetDesc1(d3d12_adapter, *desc);
            if (desc.Flags & cast(u32) DXGI_ADAPTER_FLAG.SOFTWARE) continue;
            result = D3D12CreateDevice(d3d12_adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), null);
            if 0x1 == result then break;
        }
        IUnknown_Release(d3d12_adapter);
        d3d12_adapter = null;
        adapter_index += 1;
    }

    if !d3d12_adapter {
        #if ASSERT_ON_FAIL assert(false, "Obtaining IDXGIAdapter1 failed.");
        deinit_backend();
        return false;
    }

    log("init_backend... done");
    return true;
}

init_device :: () {}

init_render_context :: () {}

init_pipeline :: () {}

init_command_encoder :: () {}

// D3D12 deinitialization functions
deinit_backend :: () {
    log("deinit_backend");
    if d3d12_factory IUnknown_Release(d3d12_factory);
    if d3d12_adapter IUnknown_Release(d3d12_adapter);
}

deinit_device :: () {}

deinit_render_context :: () {}

deinit_pipeline :: () {}

deinit_command_encoder :: () {}

// D3D12 operational functions
queue_wait_idle :: () {}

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
