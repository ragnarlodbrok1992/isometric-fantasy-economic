#import "Basic";
#import "Windows";
#import "dxgi";
#import "d3d12"()(INCLUDE_DEBUG_BINDINGS = true);
#import "d3d_compiler";
#import "Windows_Utf8";

Window :: #import "Window_Creation";
Input  :: #import "Input";

WINDOW_TITLE :: "Isometric Fantasy Economic";

WINDOW_HANDLE : HWND;
WINDOW_WIDTH  : s32 = 1280;
WINDOW_HEIGHT : s32 = 720;

DEBUG          :: true;
ASSERT_ON_FAIL :: true;
BREAK_ON_ERROR :: false;
FRAME_COUNT    : u32 : 2;
VSYNC :: false;
MAX_SWAPCHAIN_BUFFER_COUNT :: 3;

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

    best_vram: SIZE_T = 0;
    adapter_index: u32 = 0;

    while true {
        adapter: *IDXGIAdapter1;
        if FAILED(IDXGIFactory1_EnumAdapters1(d3d12_factory, adapter_index, *adapter)) break;
        adapter_index += 1;

        desc: DXGI_ADAPTER_DESC1;
        IDXGIAdapter1_GetDesc1(adapter, *desc);

        software_adapter := (desc.Flags & cast(u32) DXGI_ADAPTER_FLAG.SOFTWARE) != 0;
        supports_d3d12   := D3D12CreateDevice(adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), null) == 0x1;

        if !software_adapter && supports_d3d12 && (!d3d12_adapter || desc.DedicatedVideoMemory > best_vram) {
            if d3d12_adapter IUnknown_Release(d3d12_adapter);
            d3d12_adapter = adapter;
            best_vram     = desc.DedicatedVideoMemory;
        } else {
            IUnknown_Release(adapter);
        }
    }

    if !d3d12_adapter {
        log("No hardware D3D12 adapter found, falling back to WARP.");
        result = IDXGIFactory4_EnumWarpAdapter(d3d12_factory, *uid(IDXGIAdapter1_UUID), xx *d3d12_adapter);
        if result != S_OK  d3d12_adapter = null;
    }

    adapter_desc: DXGI_ADAPTER_DESC1;
    IDXGIAdapter1_GetDesc1(d3d12_adapter, *adapter_desc);
    adapter_name := wide_to_utf8(cast(*u16) adapter_desc.Description.data,, temp);
    is_software  := (adapter_desc.Flags & cast(u32) DXGI_ADAPTER_FLAG.SOFTWARE) != 0;
    log("Adapter: % (vendor 0x%, VRAM % MB, software: %)", adapter_name, formatInt(adapter_desc.VendorId, base = 16), adapter_desc.DedicatedVideoMemory / (1024 * 1024), is_software);

    log("init_backend... done");
    return true;
}

init_device :: () -> bool {
    log("init_device...");
    result := D3D12CreateDevice(d3d12_adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), xx *d3d12_device);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "D3D12CreateDevice failed.");
        deinit_device();
        return false;
    }

    #if DEBUG {
        if SUCCEEDED(IUnknown_QueryInterface(d3d12_device, *uid(ID3D12InfoQueue_UUID), xx *d3d12_info_queue)) {
            #if BREAK_ON_ERROR {
                ID3D12InfoQueue_SetBreakOnSeverity(d3d12_info_queue, .CORRUPTION, .TRUE);
                ID3D12InfoQueue_SetBreakOnSeverity(d3d12_info_queue, .ERROR, .TRUE);
            }

            size := ID3D12InfoQueue_GetStorageFilterStackSize(d3d12_info_queue);
            while size > 1 {
                ID3D12InfoQueue_ClearStorageFilter(d3d12_info_queue);
                size = ID3D12InfoQueue_GetStorageFilterStackSize(d3d12_info_queue);
            }

            size = ID3D12InfoQueue_GetRetrievalFilterStackSize(d3d12_info_queue);
            while size > 1 {
                ID3D12InfoQueue_ClearRetrievalFilter(d3d12_info_queue);
                size = ID3D12InfoQueue_GetRetrievalFilterStackSize(d3d12_info_queue);
            }

            ID3D12InfoQueue_ClearStoredMessages(d3d12_info_queue);
            ID3D12InfoQueue_SetMuteDebugOutput(d3d12_info_queue, .FALSE);
        } else {
            log_error("d3d12_device.QueryInterface faild.");
        }
    }

    queue_desc: D3D12_COMMAND_QUEUE_DESC;
    queue_desc.Flags = .NONE;
    queue_desc.Type  = .DIRECT;
    result = ID3D12Device_CreateCommandQueue(d3d12_device, *queue_desc, *uid(ID3D12CommandQueue_UUID), xx *d3d12_queue);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateCommandQueue failed.");
        deinit_device();
        return false;
    }

    result = ID3D12Device_CreateFence(d3d12_device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *d3d12_queue_wi_fence);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateFence failed.");
        deinit_device();
        return false;
    }

    d3d12_queue_wi_event = CreateEventW(null, 0, 0, null);
    if d3d12_queue_wi_event == null {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        deinit_device();
        return false;
    }

    log("init_device... done");
    return true;
}

init_render_context :: () -> bool {
    log("init_render_context...");
    if !VSYNC {
        ctx_buffer_count = 3;
    } else {
        ctx_buffer_count = 2;
    }

    swap_chain_desc: DXGI_SWAP_CHAIN_DESC1;
    swap_chain_desc.BufferCount      = ctx_buffer_count;
    swap_chain_desc.Width            = xx WINDOW_WIDTH;
    swap_chain_desc.Height           = xx WINDOW_HEIGHT;
    swap_chain_desc.Format           = .R8G8B8A8_UNORM;
    swap_chain_desc.BufferUsage      = .RENDER_TARGET_OUTPUT;
    swap_chain_desc.SwapEffect       = .FLIP_SEQUENTIAL;
    swap_chain_desc.SampleDesc.Count = 1;

    result := IDXGIFactory2_CreateSwapChainForHwnd(d3d12_factory,
        xx d3d12_queue,
        WINDOW_HANDLE,
        *swap_chain_desc,
        null,
        null,
        xx *d3d12_swapchain
        );

    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_factory.CreateSwapChainForHwnd failed.");
        deinit_render_context();
        return false;;
    }

    IDXGIFactory_MakeWindowAssociation(d3d12_factory, WINDOW_HANDLE, xx DXGI_MWA.NO_ALT_ENTER);

    {
        rtv_heap_desc: D3D12_DESCRIPTOR_HEAP_DESC;
        rtv_heap_desc.NumDescriptors = ctx_buffer_count;
        rtv_heap_desc.Type  = .RTV;
        rtv_heap_desc.Flags = .NONE;
        result = ID3D12Device_CreateDescriptorHeap(d3d12_device, *rtv_heap_desc, *uid(ID3D12DescriptorHeap_UUID), xx *d3d12_rtv_heap);
        if result != S_OK {
            #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateDescriptorHeap failed.");
            deinit_render_context();
            return false;;
        }
        d3d12_rtv_heap_inc_size = ID3D12Device_GetDescriptorHandleIncrementSize(d3d12_device, .RTV);
    }

    {
        rtv_handle: D3D12_CPU_DESCRIPTOR_HANDLE = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(d3d12_rtv_heap);
        for n:0..ctx_buffer_count-1 {
            result = IDXGISwapChain_GetBuffer(d3d12_swapchain, xx n, *uid(ID3D12Resource_UUID), xx *d3d12_rtvs[n]);
            if result != S_OK {
                #if ASSERT_ON_FAIL assert(false, "d3d12_swapchain.GetBuffer failed.");
                deinit_render_context();
                return false;;
            }

            rtv_desc: D3D12_RENDER_TARGET_VIEW_DESC;
            rtv_desc.ViewDimension = .TEXTURE2D;
            rtv_desc.Format = .R8G8B8A8_UNORM_SRGB;
            ID3D12Device_CreateRenderTargetView(d3d12_device, d3d12_rtvs[n], *rtv_desc, rtv_handle);
            rtv_handle.ptr += (1 * d3d12_rtv_heap_inc_size);
        }
    }

    ctx_active_buffer_index = IDXGISwapChain3_GetCurrentBackBufferIndex(d3d12_swapchain);

    result = ID3D12Device_CreateFence(d3d12_device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *d3d12_present_fence);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateFence failed.");
        deinit_render_context();
        return false;
    }

    d3d12_present_event = CreateEventW(null, 0, 0, null);
    if d3d12_present_event == null {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        deinit_render_context();
        return false;
    }

    log("init_render_context... done");
    return true;
}

init_pipeline :: () -> bool {
    log("init_pipeline...");
    root_signature_desc: D3D12_ROOT_SIGNATURE_DESC;
    root_signature_desc.NumParameters = 0;
    root_signature_desc.pParameters = null;
    root_signature_desc.NumStaticSamplers = 0;
    root_signature_desc.pStaticSamplers = null;
    signature: *ID3DBlob;
    error: *ID3DBlob;
    result := D3D12SerializeRootSignature(*root_signature_desc, .D3D_ROOT_SIGNATURE_VERSION_1,  *signature, *error);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "D3D12SerializeRootSignature failed.");
        deinit_pipeline();
        return false;
    }
    result = ID3D12Device_CreateRootSignature(d3d12_device, 0,
     ID3D10Blob_GetBufferPointer(signature),
     ID3D10Blob_GetBufferSize(signature),
     *uid(ID3D12RootSignature_UUID), xx *d3d12_root_signature);

    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateRootSignature failed.");
        deinit_pipeline();
        return false;
    }

    de: D3D12_GRAPHICS_PIPELINE_STATE_DESC;
    de.pRootSignature = d3d12_root_signature;

    vs_bytecode, vs_success := compile_shader(SHADER_TEXT, "VSMain", "vs_5_0");
    #if DEBUG assert(vs_success, "compile_shader faild VS.");
    defer free(vs_bytecode);
    de.VS.pShaderBytecode = vs_bytecode.data;
    de.VS.BytecodeLength  = xx vs_bytecode.count;
    ps_bytecode, ps_success := compile_shader(SHADER_TEXT, "PSMain", "ps_5_0");
    #if DEBUG assert(ps_success, "compile_shader failed FS.");
    defer free(ps_bytecode);
    de.PS.pShaderBytecode = ps_bytecode.data;
    de.PS.BytecodeLength  = xx ps_bytecode.count;

    de.InputLayout.pInputElementDescs = null;
    de.InputLayout.NumElements        = 0;

    de.PrimitiveTopologyType = .TRIANGLE;
    de.IBStripCutValue       = .DISABLED;

    de.BlendState.AlphaToCoverageEnable  = .FALSE;
    de.BlendState.IndependentBlendEnable = .FALSE;
    for i: 0..7 {
        de.BlendState.RenderTarget[i].LogicOpEnable  = .FALSE;
        de.BlendState.RenderTarget[i].LogicOp        = .CLEAR;
        de.BlendState.RenderTarget[i].BlendEnable    = .FALSE;
        de.BlendState.RenderTarget[i].SrcBlend       = .ONE;
        de.BlendState.RenderTarget[i].DestBlend      = .ZERO;
        de.BlendState.RenderTarget[i].BlendOp        = .ADD;
        de.BlendState.RenderTarget[i].SrcBlendAlpha  = .ONE;
        de.BlendState.RenderTarget[i].DestBlendAlpha = .ZERO;
        de.BlendState.RenderTarget[i].BlendOpAlpha   = .ADD;
        de.BlendState.RenderTarget[i].RenderTargetWriteMask = cast(u8) D3D12_COLOR_WRITE_ENABLE.ALL;
    }

    de.RasterizerState.FillMode              = .SOLID;
    de.RasterizerState.CullMode              = .BACK;
    de.RasterizerState.FrontCounterClockwise = .FALSE;
    de.RasterizerState.DepthClipEnable       = .FALSE;
    de.RasterizerState.DepthBias             = D3D12_DEFAULT_DEPTH_BIAS;
    de.RasterizerState.DepthBiasClamp        = D3D12_DEFAULT_DEPTH_BIAS_CLAMP;
    de.RasterizerState.SlopeScaledDepthBias  = D3D12_DEFAULT_SLOPE_SCALED_DEPTH_BIAS;
    de.RasterizerState.AntialiasedLineEnable = .FALSE;
    de.RasterizerState.MultisampleEnable     = .FALSE;

    de.SampleDesc.Count   = 1;
    de.SampleDesc.Quality = 0;
    de.SampleMask = 0xffff_ffff;

    de.DepthStencilState.DepthEnable    = .FALSE;
    de.DepthStencilState.StencilEnable  = .FALSE;

    de.NumRenderTargets = 1;
    de.RTVFormats[0]    = .R8G8B8A8_UNORM_SRGB;

    result = ID3D12Device_CreateGraphicsPipelineState(d3d12_device, *de, *uid(ID3D12PipelineState_UUID), xx *d3d12_pipeline_state);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateGraphicsPipelineState failed.");
        deinit_pipeline();
        return false;
    }

    log("init_pipeline... done");
    return true;
}

init_command_encoder :: () -> bool {
    log("init_command_encoder...");
    result := ID3D12Device_CreateCommandAllocator(d3d12_device, .DIRECT, *uid(ID3D12CommandAllocator_UUID), xx *d3d12_command_allocator);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateCommandAllocator failed.");
        deinit_command_encoder();
        return false;
    }

    for i: 0..FRAME_COUNT-1 {
        result = ID3D12Device_CreateCommandList(d3d12_device, 0, .DIRECT, d3d12_command_allocator, null, *uid(ID3D12GraphicsCommandList_UUID), xx *d3d12_command_lists[i]);
        if result != S_OK {
            #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateCommandList failed.");
            deinit_command_encoder();
            return false;
        }
        ID3D12GraphicsCommandList_Close(d3d12_command_lists[i]);
    }

    result = ID3D12Device_CreateFence(d3d12_device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *d3d12_submit_fence);
    if result != S_OK {
        #if ASSERT_ON_FAIL assert(false, "d3d12_device.CreateFence failed.");
        deinit_command_encoder();
        return false;
    }

    d3d12_submit_event = CreateEventW(null, 0, 0, null);
    if d3d12_submit_event == null {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        deinit_command_encoder();
        return false;
    }

    log("init_command_encoder...done");
    return true;
}

// D3D12 deinitialization functions
deinit_backend :: () {
    log("deinit_backend");
    if d3d12_factory IUnknown_Release(d3d12_factory);
    if d3d12_adapter IUnknown_Release(d3d12_adapter);
}

deinit_device :: () {
    log("deinit_device");
    if d3d12_queue IUnknown_Release(d3d12_queue);
    if d3d12_queue_wi_fence IUnknown_Release(d3d12_queue_wi_fence);
    if d3d12_queue_wi_event CloseHandle(d3d12_queue_wi_event);
    #if DEBUG {
        if d3d12_device {
            debug_device: *ID3D12DebugDevice;
            ok := IUnknown_QueryInterface(d3d12_device, *uid(ID3D12DebugDevice_UUID), xx *debug_device);
            IUnknown_Release(d3d12_device);
            if ok == S_OK {
                ID3D12DebugDevice_ReportLiveDeviceObjects(debug_device, D3D12_RLDO_FLAGS.DETAIL | .IGNORE_INTERNAL);
                IUnknown_Release(debug_device);
                print_debug_msgs(d3d12_info_queue);
            }
        }
    } else {
        if d3d12_device  IUnknown_Release(xx d3d12_device);
    }
    if d3d12_info_queue  IUnknown_Release(d3d12_info_queue);
}

deinit_render_context :: () {
    log("deinit_render_context");
    if d3d12_swapchain IUnknown_Release(d3d12_swapchain);
    if d3d12_rtv_heap  IUnknown_Release(d3d12_rtv_heap);
    for 0..ctx_buffer_count-1 {
        if d3d12_rtvs[it] IUnknown_Release(d3d12_rtvs[it]);
    }
    if d3d12_present_fence IUnknown_Release(d3d12_present_fence);
    if d3d12_present_event CloseHandle(d3d12_present_event);
}

deinit_pipeline :: () {
    log("deinit_pipeline");
    if d3d12_pipeline_state IUnknown_Release(d3d12_pipeline_state);
    if d3d12_root_signature IUnknown_Release(d3d12_root_signature);
}

deinit_command_encoder :: () {
    log("deinit_command_encoder");
    if d3d12_command_allocator ID3D12CommandAllocator_Reset(d3d12_command_allocator);
    for i: 0..FRAME_COUNT-1 {
        if d3d12_command_lists[i] IUnknown_Release(d3d12_command_lists[i]);
    }
    if d3d12_command_allocator IUnknown_Release(d3d12_command_allocator);
    if d3d12_submit_fence IUnknown_Release(d3d12_submit_fence);
    if d3d12_submit_event CloseHandle(d3d12_submit_event);
}

// D3D12 operational functions
queue_wait_idle :: () {
    value: u64 = ID3D12Fence_GetCompletedValue(d3d12_queue_wi_fence);
    signal_value := value + 10;
    ID3D12CommandQueue_Signal(d3d12_queue, d3d12_queue_wi_fence, signal_value);
    if ID3D12Fence_GetCompletedValue(d3d12_queue_wi_fence) < signal_value {
        ID3D12Fence_SetEventOnCompletion(d3d12_queue_wi_fence, signal_value, d3d12_queue_wi_event);
        WaitForSingleObject(d3d12_queue_wi_event, 0xffff_ffff);
    }
}

compile_shader :: (source: string, entry_point: string, shader_model: string) -> string, bool {
    flags := D3DCOMPILE.ENABLE_STRICTNESS;
    #if DEBUG {
        flags |= .DEBUG;
        flags |= .SKIP_OPTIMIZATION;
    }
    defines: [] string;
    bytecode, errors, hr := D3DCompile(source, "source", defines, null, entry_point, shader_model, xx flags, 0);
    defer free(errors);

    if FAILED(hr) {
        free(bytecode);
        if errors log_error("compile_shader: Error msg: %", errors);
        return "", false;
    }
    return bytecode, true;
}

print_debug_msgs :: (d3d12_info_queue:*ID3D12InfoQueue) {
    if !d3d12_info_queue return;
    msgs_count := ID3D12InfoQueue_GetNumStoredMessages(d3d12_info_queue);
    if msgs_count == 0 return;

    for 0..msgs_count-1 {
        size: u64;
        result := ID3D12InfoQueue_GetMessageA(d3d12_info_queue, it, null, *size);

        msg: *D3D12_MESSAGE = xx alloc(xx size);
        defer free(msg);
        result = ID3D12InfoQueue_GetMessageA(d3d12_info_queue, it, msg, *size);

        str: string;
        str.data  = msg.pDescription;
        str.count = xx msg.DescriptionByteLength;

        prefix: string;
        if  msg.Severity == {
            case .CORRUPTION; prefix = "CORRUPTION";
            case .ERROR;      prefix = "ERROR";
            case .WARNING;    prefix = "WARNING";
            case .INFO;       prefix = "INFO";
            case .MESSAGE;    prefix = "MESSAGE";
        }

        category: string;
        if  msg.Category == {
            case .APPLICATION_DEFINED;   category = "APPLICATION_DEFINED";
            case .MISCELLANEOUS;         category = "MISCELLANEOUS";
            case .INITIALIZATION;        category = "INITIALIZATION";
            case .CLEANUP;               category = "CLEANUP";
            case .COMPILATION;           category = "COMPILATION";
            case .STATE_CREATION;        category = "STATE_CREATION";
            case .STATE_SETTING;         category = "STATE_SETTING";
            case .STATE_GETTING;         category = "STATE_GETTING";
            case .RESOURCE_MANIPULATION; category = "RESOURCE_MANIPULATION";
            case .EXECUTION;             category = "EXECUTION";
            case .SHADER;                category = "SHADER";
        }

        print("[D3D12][%]:% - %, \n", prefix, category, msg.ID);
        print("%\n", str);
    }

    ID3D12InfoQueue_ClearStoredMessages(d3d12_info_queue);
}

render_context_present :: () {
    ctx_present_counter += 1;
    ID3D12CommandQueue_Signal(d3d12_queue, d3d12_present_fence, ctx_present_counter);
    if ID3D12Fence_GetCompletedValue(d3d12_present_fence) < ctx_present_counter {
        ID3D12Fence_SetEventOnCompletion(d3d12_present_fence, ctx_present_counter, d3d12_present_event);
        WaitForSingleObject(d3d12_present_event, 0xffff_ffff);
    }
    hr: HRESULT;
    if VSYNC {
        hr = IDXGISwapChain_Present(xx d3d12_swapchain, 1, 0);
    } else {
        hr = IDXGISwapChain_Present(xx d3d12_swapchain, 0, 0);
    }
    #if DEBUG assert(hr == S_OK);

    ctx_active_buffer_index = IDXGISwapChain3_GetCurrentBackBufferIndex(d3d12_swapchain);
}

draw_one_frame :: () {
    {
        wait_value: u64;
        if submit_counter < FRAME_COUNT {
            wait_value = 0;
        } else {
            wait_value = (submit_counter - FRAME_COUNT) + 1;
        }
        if ID3D12Fence_GetCompletedValue(d3d12_submit_fence) < wait_value {
            ID3D12Fence_SetEventOnCompletion(d3d12_submit_fence, wait_value, d3d12_submit_event);
            WaitForSingleObject(d3d12_submit_event, 0xffff_ffff);
        }
    }

    result: HRESULT;
    cmd_list := d3d12_command_lists[active_frame_index];

    result = ID3D12CommandAllocator_Reset(d3d12_command_allocator);
    #if DEBUG assert(S_OK == result);
    result = ID3D12GraphicsCommandList_Reset(cmd_list, d3d12_command_allocator, d3d12_pipeline_state);
    #if DEBUG assert(S_OK == result);
    {
        ID3D12GraphicsCommandList_SetGraphicsRootSignature(cmd_list, d3d12_root_signature);
        ID3D12GraphicsCommandList_IASetPrimitiveTopology  (cmd_list, .TRIANGLELIST);

        viewport: D3D12_VIEWPORT;
        viewport.TopLeftX = 0.0;
        viewport.TopLeftY = 0.0;
        viewport.Width    = xx WINDOW_WIDTH;
        viewport.Height   = xx WINDOW_HEIGHT;
        viewport.MinDepth = 0.0;
        viewport.MaxDepth = 1.0;
        ID3D12GraphicsCommandList_RSSetViewports(cmd_list, 1, *viewport);

        surface_size: D3D12_RECT;
        surface_size.left   = 0;
        surface_size.top    = 0;
        surface_size.right  = xx WINDOW_WIDTH;
        surface_size.bottom = xx WINDOW_HEIGHT;
        ID3D12GraphicsCommandList_RSSetScissorRects(cmd_list, 1, *surface_size);

        rt_barrier: D3D12_RESOURCE_BARRIER;
        rt_barrier.Type                   = .TRANSITION;
        rt_barrier.Flags                  = .NONE;
        rt_barrier.Transition.pResource   = d3d12_rtvs[ctx_active_buffer_index];
        rt_barrier.Transition.StateBefore = .PRESENT;
        rt_barrier.Transition.StateAfter  = .RENDER_TARGET;
        rt_barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        ID3D12GraphicsCommandList_ResourceBarrier(cmd_list, 1, *rt_barrier);

        rtv_handle: D3D12_CPU_DESCRIPTOR_HANDLE = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(d3d12_rtv_heap);
        rtv_handle.ptr = rtv_handle.ptr + (ctx_active_buffer_index * d3d12_rtv_heap_inc_size);
        ID3D12GraphicsCommandList_OMSetRenderTargets(cmd_list, 1, *rtv_handle, .FALSE, null);

        clear_color := float.[0.1, 0.2, 0.4, 1.0];
        ID3D12GraphicsCommandList_ClearRenderTargetView(cmd_list, rtv_handle, *clear_color, 0, null);

        ID3D12GraphicsCommandList_DrawInstanced(cmd_list, 3, 1, 0, 0);

        present_barrier: D3D12_RESOURCE_BARRIER;
        present_barrier.Type                   = .TRANSITION;
        present_barrier.Flags                  = .NONE;
        present_barrier.Transition.pResource   = d3d12_rtvs[ctx_active_buffer_index];
        present_barrier.Transition.StateBefore = .RENDER_TARGET;
        present_barrier.Transition.StateAfter  = .PRESENT;
        present_barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        ID3D12GraphicsCommandList_ResourceBarrier(cmd_list, 1, *present_barrier);
    }
    result = ID3D12GraphicsCommandList_Close(cmd_list);
    #if DEBUG assert(S_OK == result);

    {
        submit_counter += 1;
        ID3D12CommandQueue_ExecuteCommandLists(d3d12_queue, 1, xx *d3d12_command_lists[active_frame_index]);
        ID3D12CommandQueue_Signal(d3d12_queue, d3d12_submit_fence, submit_counter);
        active_frame_index = (active_frame_index+1) % FRAME_COUNT;
    }

    render_context_present();
}

// Entry function
main :: () {
  print("Hello from Isometric Fantasy Economic!\n");
  defer print("All went well, goodbye...\n");

  WINDOW_HANDLE = Window.create_window(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE);

  // Initialization/deinitialization functions for D3D12
  if !init_backend() return; defer deinit_backend();
  if !init_device() return; defer deinit_device();
  if !init_render_context() return; defer deinit_render_context();
  if !init_pipeline() return; defer deinit_pipeline();
  if !init_command_encoder() return; defer deinit_command_encoder();

  defer queue_wait_idle();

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
}
