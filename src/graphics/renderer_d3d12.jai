// D3D12 renderer: lifetime (init/shutdown/resize) and frame rendering (begin/end frame).
// Loaded from the main file with #load.

#import "Basic";
#import "Windows";
#import "dxgi";
#import "d3d12"()(INCLUDE_DEBUG_BINDINGS = true);
#import "d3d_compiler";
#import "Windows_Utf8";

FRAME_COUNT                : u32 : 2;
MAX_SWAPCHAIN_BUFFER_COUNT :: 3;
BACKBUFFER_FORMAT          :: DXGI_FORMAT.R8G8B8A8_UNORM;
RTV_FORMAT                 :: DXGI_FORMAT.R8G8B8A8_UNORM_SRGB;
DSV_FORMAT                 :: DXGI_FORMAT.D32_FLOAT;
DEPTH_CLEAR_VALUE          :: 1.0;
MAX_SRV_DESCRIPTORS        : u32 : 64;
FRAME_CONSTANTS_SIZE       : u32 : 4096; // Multiple of 256!
SHADOW_MAP_SIZE            : u32 : 2048;
SHADOW_SLOPE_BIAS          :: 2.0;

Renderer_Config :: struct {
    vsync: bool = false;
}

// Handle to a compiled shader + fixed-function state. Created and owned by the caller
// (e.g. rendering.jai), but only the backend looks inside.
Pipeline :: struct {
    root_signature: *ID3D12RootSignature;
    pso:            *ID3D12PipelineState;
    root_constant_count: u32;
    uses_texture: bool;
    texture_root_index: u32;
    uses_frame_constants: bool;
    frame_constants_root_index: u32;
    shadow_map_root_index: u32;
    lines: bool;
}

Blend_Mode :: enum u8 {
  OPAQUE;
  ALPHA;
}

// API-neutral description of one vertex attribute, for renderer_create_pipeline.
Vertex_Format :: enum u8 {
    FLOAT2;
    FLOAT3;
    FLOAT4;
}

Vertex_Attribute :: struct {
    semantic: string;         // Must match the HLSL semantic, e.g. "POSITION".
    format:   Vertex_Format;
    offset:   u32;            // Byte offset inside the vertex struct.
}

// Handle to vertex data on the GPU. Created and owned by the caller, but only
// the backend looks inside.
Vertex_Buffer :: struct {
    resource:     *ID3D12Resource;
    view:         D3D12_VERTEX_BUFFER_VIEW;
    vertex_count: u32;
}

Dynamic_Vertex_Buffer :: struct {
  slots: [FRAME_COUNT] Vertex_Buffer;
  mapped: [FRAME_COUNT] *u8;
  capacity: u32;
  stride: u32;
  last_write_frame: u64;
  overflow_logged: bool;
}

Gpu_Texture :: struct {
  resource: *ID3D12Resource;
  srv_index: u32;
  gpu_handle: D3D12_GPU_DESCRIPTOR_HANDLE;
  width: u32;
  height: u32;
}

Renderer :: struct {
    config: Renderer_Config;
    hwnd:   HWND;
    width:  u32;
    height: u32;

    // Device
    factory:       *IDXGIFactory4;
    adapter:       *IDXGIAdapter1;
    device:        *ID3D12Device;
    queue:         *ID3D12CommandQueue;
    info_queue:    *ID3D12InfoQueue;
    idle_fence:    *ID3D12Fence;
    idle_event:    HANDLE;

    // Surface (rebuilt on resize)
    swapchain:           *IDXGISwapChain3;
    buffer_count:        u32;
    backbuffers:         [MAX_SWAPCHAIN_BUFFER_COUNT] *ID3D12Resource;
    rtv_heap:            *ID3D12DescriptorHeap;
    rtv_heap_inc_size:   u32;
    active_buffer_index: u32;
    present_fence:       *ID3D12Fence;
    present_event:       HANDLE;
    present_counter:     u64;
    dsv_heap:            *ID3D12DescriptorHeap;
    depth_buffer:        *ID3D12Resource;

    // Command encoding
    command_allocators: [FRAME_COUNT] *ID3D12CommandAllocator;
    command_lists:      [FRAME_COUNT] *ID3D12GraphicsCommandList;
    submit_fence:       *ID3D12Fence;
    submit_event:       HANDLE;
    submit_counter:     u64;
    active_frame_index: u32;

    // Outside of a frame uploading
    upload_allocator: *ID3D12CommandAllocator;
    upload_list: *ID3D12GraphicsCommandList;
    upload_open: bool;

    // Shader resources (textures): one shader-visible heap, slots handed out in order
    srv_heap: *ID3D12DescriptorHeap;
    srv_heap_inc_size: u32;
    srv_count: u32;

    // Shader constants shared by every draw of a frame (register b1), one copy per frame slot
    frame_constants: [FRAME_COUNT] *ID3D12Resource;
    frame_constants_mapped: [FRAME_COUNT] *u8;
    frame_constants_frame: u64;

    shadow_map: *ID3D12Resource;
    shadow_dsv_heap: *ID3D12DescriptorHeap;
    shadow_map_gpu_handle: D3D12_GPU_DESCRIPTOR_HANDLE;

    // Valid between renderer_begin_frame and renderer_end_frame
    cmd: *ID3D12GraphicsCommandList;
}

// ---------------------------------------------------------------------------
// Part 1: lifetime
// ---------------------------------------------------------------------------

renderer_init :: (r: *Renderer, hwnd: HWND, width: u32, height: u32, config := Renderer_Config.{}) -> bool {
    r.config = config;
    r.hwnd   = hwnd;
    r.width  = width;
    r.height = height;

    ok := init_backend(r)
       && init_device(r)
       && init_render_context(r)
       && init_command_encoder(r)
       && init_srv_heap(r)
       && init_frame_constants(r)
       && init_shadow_map(r);

    if !ok renderer_shutdown(r);
    return ok;
}

// Safe to call after a partial init: every release checks for null.
renderer_shutdown :: (r: *Renderer) {
    queue_wait_idle(r);
    deinit_shadow_map(r);
    deinit_frame_constants(r);
    deinit_srv_heap(r);
    deinit_command_encoder(r);
    deinit_render_context(r);
    deinit_device(r);
    deinit_backend(r);
}

renderer_resize :: (r: *Renderer, width: u32, height: u32) {
    if width == r.width && height == r.height return;
    r.width  = width;
    r.height = height;
    if width == 0 || height == 0 return;  // Minimized: keep the old buffers, skip frames.

    queue_wait_idle(r);
    release_backbuffers(r);
    release_depth_buffer(r);

    hr := IDXGISwapChain_ResizeBuffers(xx r.swapchain, 0, width, height, .UNKNOWN, 0);
    #if DEBUG assert(hr == S_OK, "swapchain.ResizeBuffers failed.");

    if !create_backbuffer_views(r) {
        #if ASSERT_ON_FAIL assert(false, "create_backbuffer_views failed after resize.");
    }

    if !create_depth_buffer(r) {
      #if ASSERT_ON_FAIL assert(false, "create_depth_buffer failed after resize.");
    }

    r.active_buffer_index = IDXGISwapChain3_GetCurrentBackBufferIndex(r.swapchain);
    log("Renderer resized to %x%", width, height);
}

// ---------------------------------------------------------------------------
// Part 2: frame rendering
// ---------------------------------------------------------------------------

// Returns false when nothing should be drawn (e.g. minimized window).
renderer_begin_frame :: (r: *Renderer, clear_color: [4] float) -> bool {
    if r.width == 0 || r.height == 0 return false;

    // Wait until the command list for this frame slot is no longer in use.
    wait_value: u64 = 0;
    if r.submit_counter >= FRAME_COUNT  wait_value = (r.submit_counter - FRAME_COUNT) + 1;
    wait_for_fence(r.submit_fence, r.submit_event, wait_value);

    r.cmd = r.command_lists[r.active_frame_index];

    allocator := r.command_allocators[r.active_frame_index];
    hr := ID3D12CommandAllocator_Reset(allocator);
    #if DEBUG assert(S_OK == hr);
    hr = ID3D12GraphicsCommandList_Reset(r.cmd, allocator, null);
    #if DEBUG assert(S_OK == hr);

    heap := r.srv_heap;
    ID3D12GraphicsCommandList_SetDescriptorHeaps(r.cmd, 1, *heap);

    transition_backbuffer(r, .PRESENT, .RENDER_TARGET);
    bind_main_target(r);

    rtv_handle := current_rtv_handle(r);
    dsv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.dsv_heap);

    color := clear_color;
    ID3D12GraphicsCommandList_ClearRenderTargetView(r.cmd, rtv_handle, *color, 0, null);
    ID3D12GraphicsCommandList_ClearDepthStencilView(r.cmd, dsv_handle, .DEPTH, DEPTH_CLEAR_VALUE, 0, 0, null);

    return true;
}

renderer_end_frame :: (r: *Renderer) {
    transition_backbuffer(r, .RENDER_TARGET, .PRESENT);

    hr := ID3D12GraphicsCommandList_Close(r.cmd);
    #if DEBUG assert(S_OK == hr);

    r.submit_counter += 1;
    ID3D12CommandQueue_ExecuteCommandLists(r.queue, 1, xx *r.cmd);
    ID3D12CommandQueue_Signal(r.queue, r.submit_fence, r.submit_counter);
    r.active_frame_index = (r.active_frame_index + 1) % FRAME_COUNT;
    r.cmd = null;

    present(r);
}

renderer_begin_shadow_pass :: (r: *Renderer) {
  assert(r.cmd != null, "renderer_begin_shadow_pass called outside begin/end frame.");
  transition_shadow_map(r, .PIXEL_SHADER_RESOURCE, .DEPTH_WRITE);
  set_viewport(r, SHADOW_MAP_SIZE, SHADOW_MAP_SIZE);

  dsv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.shadow_dsv_heap);
  ID3D12GraphicsCommandList_OMSetRenderTargets(r.cmd, 0, null, .FALSE, *dsv_handle);
  ID3D12GraphicsCommandList_ClearDepthStencilView(r.cmd, dsv_handle, .DEPTH, DEPTH_CLEAR_VALUE, 0, 0, null);
}

renderer_end_shadow_pass :: (r: *Renderer) {
  transition_shadow_map(r, .DEPTH_WRITE, .PIXEL_SHADER_RESOURCE);
  bind_main_target(r);
}

// ---------------------------------------------------------------------------
// Part 3: resources and draw calls (used by rendering.jai, API-neutral signatures)
// ---------------------------------------------------------------------------

renderer_create_pipeline :: (r: *Renderer,
                             shader_source: string, layout: [] Vertex_Attribute,
                             root_constant_count: u32 = 0, blend := Blend_Mode.OPAQUE,
                             uses_texture := false, depth_test := false, lines := false, uses_frame_constants := false, depth_only := false)
                             -> Pipeline, bool {
    p: Pipeline;
    if !create_pipeline(r, shader_source, layout, root_constant_count, uses_texture, blend, depth_test, lines, uses_frame_constants, depth_only, *p) {
        release_pipeline(*p);
        return .{}, false;
    }
    return p, true;
}

renderer_destroy_pipeline :: (r: *Renderer, p: *Pipeline) {
    queue_wait_idle(r);  // The GPU may still be using it.
    release_pipeline(p);
}

// Copies vertex_count * stride bytes from data into a new GPU buffer.
renderer_create_vertex_buffer :: (r: *Renderer, data: *void, vertex_count: u32, stride: u32) -> Vertex_Buffer, bool {
    vb: Vertex_Buffer;
    if !create_vertex_buffer(r, data, vertex_count, stride, *vb) {
        release_vertex_buffer(*vb);
        return .{}, false;
    }
    return vb, true;
}

renderer_destroy_vertex_buffer :: (r: *Renderer, vb: *Vertex_Buffer) {
    queue_wait_idle(r);  // The GPU may still be using it.
    release_vertex_buffer(vb);
}

renderer_create_dynamic_vertex_buffer :: (r: *Renderer, capacity: u32, stride: u32) -> Dynamic_Vertex_Buffer, bool {
  dvb: Dynamic_Vertex_Buffer;
  if !create_dynamic_vertex_buffer(r, capacity, stride, *dvb) {
    release_dynamic_vertex_buffer(*dvb);
    return .{}, false;
  }
  return dvb, true;
}

renderer_destroy_dynamic_vertex_buffer :: (r: *Renderer, dvb: *Dynamic_Vertex_Buffer) {
  queue_wait_idle(r);
  release_dynamic_vertex_buffer(dvb);
}

renderer_write_dynamic_vertices :: (r: *Renderer, dvb: *Dynamic_Vertex_Buffer, data: *void, vertex_count: u32) -> Vertex_Buffer {
  assert(r.cmd != null, "renderer_write_dynamic_vertices called outside begin/end frame.");
  assert(dvb.slots[0].resource != null, "renderer_write_dynamic_vertices: the buffer was never created, or was destroyed.");

  frame := r.submit_counter + 1;
  assert(dvb.last_write_frame != frame, "renderer_write_dynamic_vertices: called twice in one frame; the second call would overwrite vertices the first draw still needs.");
  dvb.last_write_frame = frame;

  count := vertex_count;
  if count > dvb.capacity {
    if !dvb.overflow_logged {
      log_error("renderer_write_dynamic_vertices: % vertices, capacity is %; the rest are dropped (logged once).", vertex_count, dvb.capacity);
      dvb.overflow_logged = true;
    }
    count = dvb.capacity;
  }

  slot := r.active_frame_index;
  memcpy(dvb.mapped[slot], data, count * dvb.stride);
  
  vb := dvb.slots[slot];
  vb.view.SizeInBytes = count * dvb.stride;
  vb.vertex_count = count;
  return vb;
}

renderer_set_frame_constants :: (r: *Renderer, data: *void, size: s64) {
  assert(r.cmd != null, "renderer_set_frame_constants called outside begin/end frame.");
  assert(size <= FRAME_CONSTANTS_SIZE, "renderer_set_frame_constants: % bytes, the buffer holds %.", size, FRAME_CONSTANTS_SIZE);

  frame := r.submit_counter + 1;
  assert(r.frame_constants_frame != frame, "renderer_set_frame_constants: called twice in one frame.");
  r.frame_constants_frame = frame;

  memcpy(r.frame_constants_mapped[r.active_frame_index], data, size);
}

// Requires tightly packed RGBA8 and cannot be called during a frame
renderer_create_texture :: (r: *Renderer, pixels: *u8, width: u32, height: u32) -> Gpu_Texture, bool {
  t: Gpu_Texture;
  if !create_texture(r, pixels, width, height, *t) {
    release_texture(*t);
    return .{}, false;
  }
  return t, true;
}

renderer_destroy_texture :: (r: *Renderer, t: *Gpu_Texture) {
  queue_wait_idle(r);
  release_texture(t);
}

// Only valid between renderer_begin_frame and renderer_end_frame.
// texture: needed exactly when the pipeline was created with uses_texture.
renderer_draw :: (r: *Renderer, p: Pipeline, vb: Vertex_Buffer, root_constants: [] float = .[], texture: *Gpu_Texture = null) {
  renderer_draw_range(r, p, vb, 0, vb.vertex_count, root_constants, texture);
}

renderer_draw_range :: (r: *Renderer, p: Pipeline, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, root_constants: [] float = .[], texture: *Gpu_Texture = null) {
    assert(r.cmd != null, "renderer_draw called outside begin/end frame.");
    assert(cast(u64) first_vertex + vertex_count <= vb.vertex_count, "renderer_draw_range: verticex %..% are outside the buffer of % vertices.", first_vertex, cast(u64) first_vertex + vertex_count, vb.vertex_count);
    assert(root_constants.count == p.root_constant_count, "renderer_draw: got % root constants, the pipeline needs %.", root_constants.count, p.root_constant_count);
    assert((texture != null) == p.uses_texture, "renderer_draw: texture given %, the pipeline uses a texture: %.", texture != null, p.uses_texture);
    assert(texture == null || texture.resource != null, "renderer_draw: the texture was never created, or was destroyed.");

    view := vb.view;

    ID3D12GraphicsCommandList_SetPipelineState        (r.cmd, p.pso);
    ID3D12GraphicsCommandList_SetGraphicsRootSignature(r.cmd, p.root_signature);
    if root_constants.count {
      ID3D12GraphicsCommandList_SetGraphicsRoot32BitConstants(r.cmd, 0, xx root_constants.count, root_constants.data, 0);
    }

    if texture {
      ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(r.cmd, p.texture_root_index, texture.gpu_handle);
    }

    if p.uses_frame_constants {
      assert(r.frame_constants_frame == r.submit_counter + 1, "renderer_draw: call renderer_set_frame_constants first in every frame.");
      address := ID3D12Resource_GetGPUVirtualAddress(r.frame_constants[r.active_frame_index]);
      ID3D12GraphicsCommandList_SetGraphicsRootConstantBufferView(r.cmd, p.frame_constants_root_index, address);
      ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(r.cmd, p.shadow_map_root_index, r.shadow_map_gpu_handle);
    }
    
    ID3D12GraphicsCommandList_IASetPrimitiveTopology(r.cmd, ifx p.lines then .LINELIST else .TRIANGLELIST);
    ID3D12GraphicsCommandList_IASetVertexBuffers    (r.cmd, 0, 1, *view);
    ID3D12GraphicsCommandList_DrawInstanced         (r.cmd, vertex_count, 1, first_vertex, 0);
}

// ---------------------------------------------------------------------------
// Internals
// ---------------------------------------------------------------------------

#scope_file

wait_for_fence :: (fence: *ID3D12Fence, event: HANDLE, value: u64) {
    if ID3D12Fence_GetCompletedValue(fence) < value {
        ID3D12Fence_SetEventOnCompletion(fence, value, event);
        WaitForSingleObject(event, INFINITE);
    }
}

queue_wait_idle :: (r: *Renderer) {
    if !r.queue || !r.idle_fence || !r.idle_event return;
    signal_value := ID3D12Fence_GetCompletedValue(r.idle_fence) + 1;
    ID3D12CommandQueue_Signal(r.queue, r.idle_fence, signal_value);
    wait_for_fence(r.idle_fence, r.idle_event, signal_value);
}

present :: (r: *Renderer) {
    // Still waits for the whole GPU every frame, like before the split.
    // This is what makes the single command allocator safe.
    r.present_counter += 1;
    ID3D12CommandQueue_Signal(r.queue, r.present_fence, r.present_counter);
    wait_for_fence(r.present_fence, r.present_event, r.present_counter);

    sync_interval: u32 = ifx r.config.vsync then cast(u32) 1 else 0;
    hr := IDXGISwapChain_Present(xx r.swapchain, sync_interval, 0);
    #if DEBUG assert(hr == S_OK);

    r.active_buffer_index = IDXGISwapChain3_GetCurrentBackBufferIndex(r.swapchain);
}

current_rtv_handle :: (r: *Renderer) -> D3D12_CPU_DESCRIPTOR_HANDLE {
    handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.rtv_heap);
    handle.ptr += r.active_buffer_index * r.rtv_heap_inc_size;
    return handle;
}

transition_backbuffer :: (r: *Renderer, before: D3D12_RESOURCE_STATES, after: D3D12_RESOURCE_STATES) {
    barrier: D3D12_RESOURCE_BARRIER;
    barrier.Type                   = .TRANSITION;
    barrier.Flags                  = .NONE;
    barrier.Transition.pResource   = r.backbuffers[r.active_buffer_index];
    barrier.Transition.StateBefore = before;
    barrier.Transition.StateAfter  = after;
    barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    ID3D12GraphicsCommandList_ResourceBarrier(r.cmd, 1, *barrier);
}

transition_shadow_map :: (r: *Renderer, before: D3D12_RESOURCE_STATES, after: D3D12_RESOURCE_STATES) {
  barrier: D3D12_RESOURCE_BARRIER;
  barrier.Type = .TRANSITION;
  barrier.Flags = .NONE;
  barrier.Transition.pResource = r.shadow_map;
  barrier.Transition.StateBefore = before;
  barrier.Transition.StateAfter = after;
  barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
  ID3D12GraphicsCommandList_ResourceBarrier(r.cmd, 1, *barrier);
}

set_viewport :: (r: *Renderer, width: u32, height: u32) {
  viewport: D3D12_VIEWPORT;
  viewport.Width = xx width;
  viewport.Height = xx height;
  viewport.MaxDepth = 1.0;
  ID3D12GraphicsCommandList_RSSetViewports(r.cmd, 1, *viewport);

  scissor: D3D12_RECT;
  scissor.right = xx width;
  scissor.bottom = xx height;
  ID3D12GraphicsCommandList_RSSetScissorRects(r.cmd, 1, *scissor);
}

bind_main_target :: (r: *Renderer) {
  set_viewport(r, r.width, r.height);
  rtv_handle := current_rtv_handle(r);
  dsv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.dsv_heap);
  ID3D12GraphicsCommandList_OMSetRenderTargets(r.cmd, 1, *rtv_handle, .FALSE, *dsv_handle);
}

init_backend :: (r: *Renderer) -> bool {
    log("init_backend...");
    dxgi_factory_flags: u32 = 0;

    #if DEBUG {
        debug_interface: *ID3D12Debug1;
        if SUCCEEDED(D3D12GetDebugInterface(*uid(ID3D12Debug1_UUID), xx *debug_interface)) {
            ID3D12Debug1_EnableDebugLayer(debug_interface);
            IUnknown_Release(debug_interface);
            dxgi_factory_flags |= DXGI_CREATE_FACTORY_DEBUG;
        }
    }

    if CreateDXGIFactory2(dxgi_factory_flags, *uid(IDXGIFactory4_UUID), xx *r.factory) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "CreateDXGIFactory2 failed.");
        return false;
    }

    best_vram: SIZE_T = 0;
    adapter_index: u32 = 0;
    while true {
        adapter: *IDXGIAdapter1;
        if FAILED(IDXGIFactory1_EnumAdapters1(r.factory, adapter_index, *adapter)) break;
        adapter_index += 1;

        desc: DXGI_ADAPTER_DESC1;
        IDXGIAdapter1_GetDesc1(adapter, *desc);

        software_adapter := (desc.Flags & cast(u32) DXGI_ADAPTER_FLAG.SOFTWARE) != 0;
        supports_d3d12   := D3D12CreateDevice(adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), null) == 0x1;

        if !software_adapter && supports_d3d12 && (!r.adapter || desc.DedicatedVideoMemory > best_vram) {
            if r.adapter IUnknown_Release(r.adapter);
            r.adapter = adapter;
            best_vram = desc.DedicatedVideoMemory;
        } else {
            IUnknown_Release(adapter);
        }
    }

    if !r.adapter {
        log("No hardware D3D12 adapter found, falling back to WARP.");
        if IDXGIFactory4_EnumWarpAdapter(r.factory, *uid(IDXGIAdapter1_UUID), xx *r.adapter) != S_OK  r.adapter = null;
    }
    if !r.adapter {
        #if ASSERT_ON_FAIL assert(false, "No D3D12 adapter.");
        return false;
    }

    adapter_desc: DXGI_ADAPTER_DESC1;
    IDXGIAdapter1_GetDesc1(r.adapter, *adapter_desc);
    adapter_name := wide_to_utf8(cast(*u16) adapter_desc.Description.data,, temp);
    is_software  := (adapter_desc.Flags & cast(u32) DXGI_ADAPTER_FLAG.SOFTWARE) != 0;
    log("Adapter: % (vendor 0x%, VRAM % MB, software: %)", adapter_name, formatInt(adapter_desc.VendorId, base = 16), adapter_desc.DedicatedVideoMemory / (1024 * 1024), is_software);

    log("init_backend... done");
    return true;
}

init_device :: (r: *Renderer) -> bool {
    log("init_device...");
    if D3D12CreateDevice(r.adapter, .D3D_FEATURE_LEVEL_12_0, *uid(ID3D12Device_UUID), xx *r.device) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "D3D12CreateDevice failed.");
        return false;
    }

    #if DEBUG {
        if SUCCEEDED(IUnknown_QueryInterface(r.device, *uid(ID3D12InfoQueue_UUID), xx *r.info_queue)) {
            #if BREAK_ON_ERROR {
                ID3D12InfoQueue_SetBreakOnSeverity(r.info_queue, .CORRUPTION, .TRUE);
                ID3D12InfoQueue_SetBreakOnSeverity(r.info_queue, .ERROR, .TRUE);
            }

            size := ID3D12InfoQueue_GetStorageFilterStackSize(r.info_queue);
            while size > 1 {
                ID3D12InfoQueue_ClearStorageFilter(r.info_queue);
                size = ID3D12InfoQueue_GetStorageFilterStackSize(r.info_queue);
            }

            size = ID3D12InfoQueue_GetRetrievalFilterStackSize(r.info_queue);
            while size > 1 {
                ID3D12InfoQueue_ClearRetrievalFilter(r.info_queue);
                size = ID3D12InfoQueue_GetRetrievalFilterStackSize(r.info_queue);
            }

            ID3D12InfoQueue_ClearStoredMessages(r.info_queue);
            ID3D12InfoQueue_SetMuteDebugOutput(r.info_queue, .FALSE);
        } else {
            log_error("device.QueryInterface(ID3D12InfoQueue) failed.");
        }
    }

    queue_desc: D3D12_COMMAND_QUEUE_DESC;
    queue_desc.Flags = .NONE;
    queue_desc.Type  = .DIRECT;
    if ID3D12Device_CreateCommandQueue(r.device, *queue_desc, *uid(ID3D12CommandQueue_UUID), xx *r.queue) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateCommandQueue failed.");
        return false;
    }

    if ID3D12Device_CreateFence(r.device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *r.idle_fence) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateFence failed.");
        return false;
    }

    r.idle_event = CreateEventW(null, 0, 0, null);
    if !r.idle_event {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        return false;
    }

    log("init_device... done");
    return true;
}

create_backbuffer_views :: (r: *Renderer) -> bool {
    rtv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.rtv_heap);
    for n: 0..r.buffer_count-1 {
        if IDXGISwapChain_GetBuffer(r.swapchain, xx n, *uid(ID3D12Resource_UUID), xx *r.backbuffers[n]) != S_OK  return false;

        rtv_desc: D3D12_RENDER_TARGET_VIEW_DESC;
        rtv_desc.ViewDimension = .TEXTURE2D;
        rtv_desc.Format        = RTV_FORMAT;
        ID3D12Device_CreateRenderTargetView(r.device, r.backbuffers[n], *rtv_desc, rtv_handle);
        rtv_handle.ptr += r.rtv_heap_inc_size;
    }
    return true;
}

release_backbuffers :: (r: *Renderer) {
    for * r.backbuffers {
        if it.* { IUnknown_Release(it.*); it.* = null; }
    }
}

create_depth_buffer :: (r: *Renderer) -> bool {
  heap_props: D3D12_HEAP_PROPERTIES;
  heap_props.Type = .DEFAULT;

  desc: D3D12_RESOURCE_DESC;
  desc.Dimension = .TEXTURE2D;
  desc.Width = r.width;
  desc.Height = r.height;
  desc.DepthOrArraySize = 1;
  desc.MipLevels = 1;
  desc.Format = DSV_FORMAT;
  desc.SampleDesc.Count = 1;
  desc.Layout = .UNKNOWN;
  desc.Flags = .ALLOW_DEPTH_STENCIL;

  clear_value: D3D12_CLEAR_VALUE;
  clear_value.Format = DSV_FORMAT;
  clear_value.DepthStencil.Depth = DEPTH_CLEAR_VALUE;

  if ID3D12Device_CreateCommittedResource(r.device, *heap_props, .NONE, *desc, .DEPTH_WRITE, *clear_value, *uid(ID3D12Resource_UUID), xx *r.depth_buffer) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateCommittedResource (depth buffer) failed.");
    return false;
  }

  dsv_desc: D3D12_DEPTH_STENCIL_VIEW_DESC;
  dsv_desc.Format = DSV_FORMAT;
  dsv_desc.ViewDimension = .TEXTURE2D;
  dsv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.dsv_heap);
  ID3D12Device_CreateDepthStencilView(r.device, r.depth_buffer, *dsv_desc, dsv_handle);
  return true;
}

release_depth_buffer :: (r: *Renderer) {
  if r.depth_buffer { IUnknown_Release(r.depth_buffer); r.depth_buffer = null; }
}

init_render_context :: (r: *Renderer) -> bool {
    log("init_render_context...");
    r.buffer_count = ifx r.config.vsync then cast(u32) 2 else 3;

    swap_chain_desc: DXGI_SWAP_CHAIN_DESC1;
    swap_chain_desc.BufferCount      = r.buffer_count;
    swap_chain_desc.Width            = r.width;
    swap_chain_desc.Height           = r.height;
    swap_chain_desc.Format           = BACKBUFFER_FORMAT;
    swap_chain_desc.BufferUsage      = .RENDER_TARGET_OUTPUT;
    swap_chain_desc.SwapEffect       = .FLIP_SEQUENTIAL;
    swap_chain_desc.SampleDesc.Count = 1;

    if IDXGIFactory2_CreateSwapChainForHwnd(r.factory, xx r.queue, r.hwnd, *swap_chain_desc, null, null, xx *r.swapchain) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "factory.CreateSwapChainForHwnd failed.");
        return false;
    }

    IDXGIFactory_MakeWindowAssociation(r.factory, r.hwnd, xx DXGI_MWA.NO_ALT_ENTER);

    rtv_heap_desc: D3D12_DESCRIPTOR_HEAP_DESC;
    rtv_heap_desc.NumDescriptors = r.buffer_count;
    rtv_heap_desc.Type           = .RTV;
    rtv_heap_desc.Flags          = .NONE;
    if ID3D12Device_CreateDescriptorHeap(r.device, *rtv_heap_desc, *uid(ID3D12DescriptorHeap_UUID), xx *r.rtv_heap) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateDescriptorHeap failed.");
        return false;
    }
    r.rtv_heap_inc_size = ID3D12Device_GetDescriptorHandleIncrementSize(r.device, .RTV);

    dsv_heap_desc: D3D12_DESCRIPTOR_HEAP_DESC;
    dsv_heap_desc.NumDescriptors = 1;
    dsv_heap_desc.Type = .DSV;
    dsv_heap_desc.Flags = .NONE;
    
    if ID3D12Device_CreateDescriptorHeap(r.device, *dsv_heap_desc, *uid(ID3D12DescriptorHeap_UUID), xx *r.dsv_heap) != S_OK {
      #if ASSERT_ON_FAIL assert(false, "device.CreateDescriptorHeap (DSV) failed.");
      return false;
    }

    if !create_backbuffer_views(r) {
        #if ASSERT_ON_FAIL assert(false, "swapchain.GetBuffer failed.");
        return false;
    }
    if !create_depth_buffer(r) return false;

    r.active_buffer_index = IDXGISwapChain3_GetCurrentBackBufferIndex(r.swapchain);

    if ID3D12Device_CreateFence(r.device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *r.present_fence) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateFence failed.");
        return false;
    }

    r.present_event = CreateEventW(null, 0, 0, null);
    if !r.present_event {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        return false;
    }

    log("init_render_context... done");
    return true;
}

create_pipeline :: (r: *Renderer,
                    shader_source: string, layout: [] Vertex_Attribute,
                    root_constant_count: u32, uses_texture: bool, blend: Blend_Mode, depth_test: bool, lines: bool, uses_frame_constants: bool, depth_only: bool,
                    p: *Pipeline) -> bool {
    log("create_pipeline...");
    // A root signature holds at most 64 32-bit values in total.
    #if ASSERT_ON_FAIL assert(root_constant_count <= 64, "create_pipeline: too many root constants (%).", root_constant_count);

    root_parameters: [4] D3D12_ROOT_PARAMETER;
    num_parameters: u32 = 0;

    if root_constant_count > 0 {
      param := *root_parameters[num_parameters];
      param.ParameterType = ._32BIT_CONSTANTS;
      param.Constants.ShaderRegister = 0;
      param.Constants.RegisterSpace = 0;
      param.Constants.Num32BitValues = root_constant_count;
      param.ShaderVisibility = .VERTEX;
      num_parameters += 1;
    }

    texture_range: D3D12_DESCRIPTOR_RANGE;
    texture_range.RangeType = .SRV;
    texture_range.NumDescriptors = 1;
    texture_range.BaseShaderRegister = 0;
    texture_range.RegisterSpace = 0;
    texture_range.OffsetInDescriptorsFromTableStart = 0;

    if uses_texture {
      p.texture_root_index = num_parameters;
      param := *root_parameters[num_parameters];
      param.ParameterType = .DESCRIPTOR_TABLE;
      param.DescriptorTable.NumDescriptorRanges = 1;
      param.DescriptorTable.pDescriptorRanges = *texture_range;
      param.ShaderVisibility = .PIXEL;
      num_parameters += 1;
    }

    shadow_map_range := texture_range;
    shadow_map_range.BaseShaderRegister = 1;

    if uses_frame_constants {
      p.frame_constants_root_index = num_parameters;
      param := *root_parameters[num_parameters];
      param.ParameterType = .CBV;
      param.Descriptor.ShaderRegister = 1;
      param.Descriptor.RegisterSpace = 0;
      param.ShaderVisibility = .ALL;
      num_parameters += 1;

      p.shadow_map_root_index = num_parameters;
      param = *root_parameters[num_parameters];
      param.ParameterType = .DESCRIPTOR_TABLE;
      param.DescriptorTable.NumDescriptorRanges = 1;
      param.DescriptorTable.pDescriptorRanges = *shadow_map_range;
      param.ShaderVisibility = .PIXEL;
      num_parameters += 1;
    }

    sampler: D3D12_STATIC_SAMPLER_DESC;
    sampler.Filter = TEXTURE_FILTER;
    sampler.AddressU = .WRAP;
    sampler.AddressV = .WRAP;
    sampler.AddressW = .WRAP;
    sampler.MipLODBias = 0;
    sampler.MaxAnisotropy = 1;
    sampler.ComparisonFunc = .NEVER;
    sampler.BorderColor = .OPAQUE_BLACK;
    sampler.MinLOD = 0;
    sampler.MaxLOD = cast(float32) D3D12_FLOAT32_MAX;
    sampler.ShaderRegister = 0;
    sampler.RegisterSpace = 0;
    sampler.ShaderVisibility = .PIXEL;

    shadow_sampler := sampler;
    shadow_sampler.Filter = .COMPARISON_MIN_MAG_LINEAR_MIP_POINT;
    shadow_sampler.AddressU = .BORDER;
    shadow_sampler.AddressV = .BORDER;
    shadow_sampler.AddressW = .BORDER;
    shadow_sampler.ComparisonFunc = .LESS_EQUAL;
    shadow_sampler.BorderColor = .OPAQUE_WHITE;
    shadow_sampler.ShaderRegister = 1;

    root_signature_desc: D3D12_ROOT_SIGNATURE_DESC;
    root_signature_desc.Flags = .ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT;
    if num_parameters > 0 {
      root_signature_desc.NumParameters = num_parameters;
      root_signature_desc.pParameters = root_parameters.data;
    }

    samplers := D3D12_STATIC_SAMPLER_DESC.[sampler, shadow_sampler];
    if uses_texture || uses_frame_constants {
      root_signature_desc.NumStaticSamplers = samplers.count;
      root_signature_desc.pStaticSamplers = samplers.data;
    }

    p.root_constant_count = root_constant_count;
    p.uses_texture = uses_texture;
    p.uses_frame_constants = uses_frame_constants;
    p.lines = lines;

    signature: *ID3DBlob;
    error:     *ID3DBlob;
    if D3D12SerializeRootSignature(*root_signature_desc, .D3D_ROOT_SIGNATURE_VERSION_1, *signature, *error) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "D3D12SerializeRootSignature failed.");
        return false;
    }
    defer IUnknown_Release(signature);

    if ID3D12Device_CreateRootSignature(r.device, 0, ID3D10Blob_GetBufferPointer(signature), ID3D10Blob_GetBufferSize(signature), *uid(ID3D12RootSignature_UUID), xx *p.root_signature) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateRootSignature failed.");
        return false;
    }

    vs_bytecode, vs_success := compile_shader(shader_source, "VSMain", "vs_5_0");
    defer free(vs_bytecode);
    ps_bytecode: string;
    ps_success := true;
    if !depth_only ps_bytecode, ps_success = compile_shader(shader_source, "PSMain", "ps_5_0");
    defer free(ps_bytecode);
    if !vs_success || !ps_success {
        #if ASSERT_ON_FAIL assert(false, "compile_shader failed.");
        return false;
    }

    de: D3D12_GRAPHICS_PIPELINE_STATE_DESC;
    de.pRootSignature     = p.root_signature;
    de.VS.pShaderBytecode = vs_bytecode.data;
    de.VS.BytecodeLength  = xx vs_bytecode.count;
    de.PS.pShaderBytecode = ps_bytecode.data;
    de.PS.BytecodeLength  = xx ps_bytecode.count;

    input_elements := NewArray(layout.count, D3D12_INPUT_ELEMENT_DESC,, temp);
    for layout {
        e := *input_elements[it_index];
        e.SemanticName      = temp_c_string(it.semantic);
        e.AlignedByteOffset = it.offset;
        e.InputSlotClass    = .PER_VERTEX_DATA;
        if #complete it.format == {
            case .FLOAT2; e.Format = .R32G32_FLOAT;
            case .FLOAT3; e.Format = .R32G32B32_FLOAT;
            case .FLOAT4; e.Format = .R32G32B32A32_FLOAT;
        }
    }
    de.InputLayout.pInputElementDescs = input_elements.data;
    de.InputLayout.NumElements        = xx input_elements.count;

    de.PrimitiveTopologyType = ifx lines then .LINE else .TRIANGLE;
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

    if blend == .ALPHA {
      // color = src * src.a + dest * (1 - src.a)
      // alpha = src.a       + dest.a * (1 - src.a)
      target := *de.BlendState.RenderTarget[0];
      target.BlendEnable = .TRUE;
      target.SrcBlend = .SRC_ALPHA;
      target.DestBlend = .INV_SRC_ALPHA;
      target.SrcBlendAlpha = .ONE;
      target.DestBlendAlpha = .INV_SRC_ALPHA;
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

    de.SampleDesc.Count = 1;
    de.SampleMask       = 0xffff_ffff;

    de.DepthStencilState.StencilEnable = .FALSE;
    if depth_test {
      de.DepthStencilState.DepthEnable = .TRUE;
      de.DepthStencilState.DepthWriteMask = .ALL;
      de.DepthStencilState.DepthFunc = .LESS;
    } else {
      de.DepthStencilState.DepthEnable = .FALSE;
    }

    if depth_only {
      de.NumRenderTargets = 0;
      de.RasterizerState.SlopeScaledDepthBias = SHADOW_SLOPE_BIAS;
    } else {
      de.NumRenderTargets = 1;
      de.RTVFormats[0] = RTV_FORMAT;
    }
    de.DSVFormat = DSV_FORMAT;

    if ID3D12Device_CreateGraphicsPipelineState(r.device, *de, *uid(ID3D12PipelineState_UUID), xx *p.pso) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateGraphicsPipelineState failed.");
        return false;
    }

    log("create_pipeline... done");
    return true;
}

init_command_encoder :: (r: *Renderer) -> bool {
    log("init_command_encoder...");
    for i: 0..FRAME_COUNT-1 {
      if ID3D12Device_CreateCommandAllocator(r.device, .DIRECT, *uid(ID3D12CommandAllocator_UUID), xx *r.command_allocators[i]) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateCommandAllocator failed.");
        return false;
      }

      if ID3D12Device_CreateCommandList(r.device, 0, .DIRECT, r.command_allocators[i], null, *uid(ID3D12GraphicsCommandList_UUID), xx *r.command_lists[i]) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateCommandList failed.");
        return false;
      }
      ID3D12GraphicsCommandList_Close(r.command_lists[i]);
    }

    if ID3D12Device_CreateFence(r.device, 0, .NONE, *uid(ID3D12Fence_UUID), xx *r.submit_fence) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "device.CreateFence failed.");
        return false;
    }

    r.submit_event = CreateEventW(null, 0, 0, null);
    if !r.submit_event {
        #if ASSERT_ON_FAIL assert(false, "CreateEventW failed.");
        return false;
    }

    if ID3D12Device_CreateCommandAllocator(r.device, .DIRECT, *uid(ID3D12CommandAllocator_UUID), xx *r.upload_allocator) != S_OK {
      #if ASSERT_ON_FAIL assert(false, "device.CreateCommandAllocator (upload) failed.");
      return false;
    }

    if ID3D12Device_CreateCommandList(r.device, 0, .DIRECT, r.upload_allocator, null, *uid(ID3D12GraphicsCommandList_UUID), xx *r.upload_list) != S_OK {
      #if ASSERT_ON_FAIL assert(false, "device.CreateCommandList (upload) failed.");
      return false;
    }
    ID3D12GraphicsCommandList_Close(r.upload_list);

    log("init_command_encoder... done");
    return true;
}

deinit_backend :: (r: *Renderer) {
    log("deinit_backend");
    if r.adapter { IUnknown_Release(r.adapter); r.adapter = null; }
    if r.factory { IUnknown_Release(r.factory); r.factory = null; }
}

deinit_device :: (r: *Renderer) {
    log("deinit_device");
    if r.queue      { IUnknown_Release(r.queue);      r.queue      = null; }
    if r.idle_fence { IUnknown_Release(r.idle_fence); r.idle_fence = null; }
    if r.idle_event { CloseHandle(r.idle_event);      r.idle_event = null; }

    if r.device {
        #if DEBUG {
            debug_device: *ID3D12DebugDevice;
            ok := IUnknown_QueryInterface(r.device, *uid(ID3D12DebugDevice_UUID), xx *debug_device);
            IUnknown_Release(r.device);
            if ok == S_OK {
                ID3D12DebugDevice_ReportLiveDeviceObjects(debug_device, D3D12_RLDO_FLAGS.DETAIL | .IGNORE_INTERNAL);
                IUnknown_Release(debug_device);
                print_debug_msgs(r.info_queue, hide_live_device = true);
            }
        } else {
            IUnknown_Release(r.device);
        }
        r.device = null;
    }
    if r.info_queue { IUnknown_Release(r.info_queue); r.info_queue = null; }
}

deinit_render_context :: (r: *Renderer) {
    log("deinit_render_context");
    release_backbuffers(r);
    release_depth_buffer(r);
    if r.dsv_heap      { IUnknown_Release(r.dsv_heap);      r.dsv_heap      = null; }
    if r.rtv_heap      { IUnknown_Release(r.rtv_heap);      r.rtv_heap      = null; }
    if r.swapchain     { IUnknown_Release(r.swapchain);     r.swapchain     = null; }
    if r.present_fence { IUnknown_Release(r.present_fence); r.present_fence = null; }
    if r.present_event { CloseHandle(r.present_event);      r.present_event = null; }
}

init_srv_heap :: (r: *Renderer) -> bool {
  log("init_srv_heap...");
  desc: D3D12_DESCRIPTOR_HEAP_DESC;
  desc.NumDescriptors = MAX_SRV_DESCRIPTORS;
  desc.Type = .CBV_SRV_UAV;
  desc.Flags = .SHADER_VISIBLE;

  if ID3D12Device_CreateDescriptorHeap(r.device, *desc, *uid(ID3D12DescriptorHeap_UUID), xx *r.srv_heap) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateDescriptorHeap (SRV) failed.");
    return false;
  }

  r.srv_heap_inc_size = ID3D12Device_GetDescriptorHandleIncrementSize(r.device, .CBV_SRV_UAV);
  r.srv_count = 0;
  log("init_srv_heap... done");
  return true;
}

deinit_srv_heap :: (r: *Renderer) {
  log("deinit_srv_heap");
  if r.srv_heap { IUnknown_Release(r.srv_heap); r.srv_heap = null; }
  r.srv_count = 0;
}

allocate_srv_slot :: (r: *Renderer) -> index: u32, cpu: D3D12_CPU_DESCRIPTOR_HANDLE, gpu: D3D12_GPU_DESCRIPTOR_HANDLE, ok: bool {
  if r.srv_count >= MAX_SRV_DESCRIPTORS {
    log_error("allocate_srv_slot: srv_heap is full (% slots).", MAX_SRV_DESCRIPTORS);
    return 0, .{}, .{}, false;
  }

  slot := r.srv_count;
  r.srv_count += 1;

  offset := slot * r.srv_heap_inc_size;
  cpu_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.srv_heap);
  gpu_handle := ID3D12DescriptorHeap_GetGPUDescriptorHandleForHeapStart(r.srv_heap);
  cpu_handle.ptr += offset;
  gpu_handle.ptr += offset;
  return slot, cpu_handle, gpu_handle, true;
}

init_frame_constants :: (r: *Renderer) -> bool {
  for i: 0..FRAME_COUNT - 1 {
    if !create_upload_buffer(r, FRAME_CONSTANTS_SIZE, *r.frame_constants[i]) return false;

    read_range: D3D12_RANGE;
    if ID3D12Resource_Map(r.frame_constants[i], 0, *read_range, xx *r.frame_constants_mapped[i]) != S_OK {
      #if ASSERT_ON_FAIL assert(false, "resource.Map (frame constants) failed.");
      return false;
    }
  }
  return true;
}

deinit_frame_constants :: (r: *Renderer) {
  for * r.frame_constants {
    if it.* { IUnknown_Release(it.*); it.* = null; }
  }
}

init_shadow_map :: (r: *Renderer) -> bool {
  heap_desc: D3D12_DESCRIPTOR_HEAP_DESC;
  heap_desc.NumDescriptors = 1;
  heap_desc.Type = .DSV;
  heap_desc.Flags = .NONE;
  if ID3D12Device_CreateDescriptorHeap(r.device, *heap_desc, *uid(ID3D12DescriptorHeap_UUID), xx *r.shadow_dsv_heap) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateDescriptorHeap (shadow map) failed.");
    return false;
  }

  heap_props: D3D12_HEAP_PROPERTIES;
  heap_props.Type = .DEFAULT;

  desc: D3D12_RESOURCE_DESC;
  desc.Dimension = .TEXTURE2D;
  desc.Width = SHADOW_MAP_SIZE;
  desc.Height = SHADOW_MAP_SIZE;
  desc.DepthOrArraySize = 1;
  desc.MipLevels = 1;
  desc.Format = .R32_TYPELESS;
  desc.SampleDesc.Count = 1;
  desc.Layout = .UNKNOWN;
  desc.Flags = .ALLOW_DEPTH_STENCIL;

  clear_value: D3D12_CLEAR_VALUE;
  clear_value.Format = DSV_FORMAT;
  clear_value.DepthStencil.Depth = DEPTH_CLEAR_VALUE;

  if ID3D12Device_CreateCommittedResource(r.device, *heap_props, .NONE, *desc, .PIXEL_SHADER_RESOURCE, *clear_value, *uid(ID3D12Resource_UUID), xx *r.shadow_map) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateCommittedResource (shadow map) failed.");
    return false;
  }

  dsv_desc: D3D12_DEPTH_STENCIL_VIEW_DESC;
  dsv_desc.Format = DSV_FORMAT;
  dsv_desc.ViewDimension = .TEXTURE2D;
  dsv_handle := ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(r.shadow_dsv_heap);
  ID3D12Device_CreateDepthStencilView(r.device, r.shadow_map, *dsv_desc, dsv_handle);

  slot, srv_cpu_handle, srv_gpu_handle, slot_ok := allocate_srv_slot(r);
  if !slot_ok return false;
  r.shadow_map_gpu_handle = srv_gpu_handle;

  srv: D3D12_SHADER_RESOURCE_VIEW_DESC;
  srv.Format = .R32_FLOAT;
  srv.ViewDimension = .TEXTURE2D;
  srv.Shader4ComponentMapping = xx D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING();
  srv.Texture2D.MipLevels = 1;
  ID3D12Device_CreateShaderResourceView(r.device, r.shadow_map, *srv, srv_cpu_handle);
  return true;
}

deinit_shadow_map :: (r: *Renderer) {
  if r.shadow_map      { IUnknown_Release(r.shadow_map);      r.shadow_map = null; }
  if r.shadow_dsv_heap { IUnknown_Release(r.shadow_dsv_heap); r.shadow_dsv_heap = null; }
}

release_pipeline :: (p: *Pipeline) {
    if p.pso            { IUnknown_Release(p.pso);            p.pso            = null; }
    if p.root_signature { IUnknown_Release(p.root_signature); p.root_signature = null; }
}

create_vertex_buffer :: (r: *Renderer, data: *void, vertex_count: u32, stride: u32, vb: *Vertex_Buffer) -> bool {
    size := vertex_count * stride;

    if !create_upload_buffer(r, size, *vb.resource) return false;

    mapped: *void;
    read_range: D3D12_RANGE;  // Empty: the CPU never reads this buffer.
    if ID3D12Resource_Map(vb.resource, 0, *read_range, *mapped) != S_OK {
        #if ASSERT_ON_FAIL assert(false, "resource.Map failed.");
        return false;
    }
    memcpy(mapped, data, size);
    ID3D12Resource_Unmap(vb.resource, 0, null);

    vb.view.BufferLocation = ID3D12Resource_GetGPUVirtualAddress(vb.resource);
    vb.view.SizeInBytes    = size;
    vb.view.StrideInBytes  = stride;
    vb.vertex_count        = vertex_count;
    return true;
}

release_vertex_buffer :: (vb: *Vertex_Buffer) {
    if vb.resource { IUnknown_Release(vb.resource); vb.resource = null; }
    vb.* = .{};
}

create_dynamic_vertex_buffer :: (r: *Renderer, capacity: u32, stride: u32, dvb: *Dynamic_Vertex_Buffer) -> bool {
  dvb.capacity = capacity;
  dvb.stride = stride;
  size := capacity * stride;

  for i: 0..FRAME_COUNT - 1 {
    vb := *dvb.slots[i];
    if !create_upload_buffer(r, size, *vb.resource) return false;

    read_range: D3D12_RANGE;
    if ID3D12Resource_Map(vb.resource, 0, *read_range, xx *dvb.mapped[i]) != S_OK {
      #if ASSERT_ON_FAIL assert(false, "resource.Map (dynamic) failed.");
      return false;
    }

    vb.view.BufferLocation = ID3D12Resource_GetGPUVirtualAddress(vb.resource);
    vb.view.StrideInBytes = stride;
  }

  return true;
}

release_dynamic_vertex_buffer :: (dvb: *Dynamic_Vertex_Buffer) {
  for i: 0..FRAME_COUNT - 1 {
    if dvb.mapped[i] ID3D12Resource_Unmap(dvb.slots[i].resource, 0, null);
    release_vertex_buffer(*dvb.slots[i]);
  }
  dvb.* = .{};
}

create_upload_buffer :: (r: *Renderer, size: u32, resource: **ID3D12Resource) -> bool {
  heap_props: D3D12_HEAP_PROPERTIES;
  heap_props.Type = .UPLOAD;

  desc: D3D12_RESOURCE_DESC;
  desc.Dimension = .BUFFER;
  desc.Width = size;
  desc.Height = 1;
  desc.DepthOrArraySize = 1;
  desc.MipLevels = 1;
  desc.Format = .UNKNOWN;
  desc.SampleDesc.Count = 1;
  desc.Layout = .ROW_MAJOR;

  if ID3D12Device_CreateCommittedResource(r.device, *heap_props, .NONE, *desc, .GENERIC_READ, null, *uid(ID3D12Resource_UUID), xx resource) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateCommittedResource failed.");
    return false;
  }
  return true;
}

TEXTURE_FORMAT :: DXGI_FORMAT.R8G8B8A8_UNORM_SRGB;
TEXTURE_BYTES_PER_PIXEL :: 4;
TEXTURE_FILTER :: D3D12_FILTER.MIN_MAG_MIP_POINT;

create_texture :: (r: *Renderer, pixels: *u8, width: u32, height: u32, t: *Gpu_Texture) -> bool {
  #if ASSERT_ON_FAIL assert(pixels != null && width > 0 && height > 0, "create_texture: no pixels or zero size (%x%).", width, height);

  srv_cpu_handle: D3D12_CPU_DESCRIPTOR_HANDLE;
  slot_ok: bool;
  t.srv_index, srv_cpu_handle, t.gpu_handle, slot_ok = allocate_srv_slot(r);
  if !slot_ok return false;

  texture_heap: D3D12_HEAP_PROPERTIES;
  texture_heap.Type = .DEFAULT;

  desc: D3D12_RESOURCE_DESC;
  desc.Dimension = .TEXTURE2D;
  desc.Width = width;
  desc.Height = height;
  desc.DepthOrArraySize = 1;
  desc.MipLevels = 1;
  desc.Format = TEXTURE_FORMAT;
  desc.SampleDesc.Count = 1;
  desc.Layout = .UNKNOWN;

  if ID3D12Device_CreateCommittedResource(r.device, *texture_heap, .NONE, *desc, .COPY_DEST, null, *uid(ID3D12Resource_UUID), xx *t.resource) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateCommittedResource (texture) failed.");
    return false;
  }

  t.width = width;
  t.height = height;

  footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT;
  num_rows: u32;
  row_size: u64;
  total_size: u64;
  ID3D12Device_GetCopyableFootprints(r.device, *desc, 0, 1, 0, *footprint, *num_rows, *row_size, *total_size);

  upload_heap: D3D12_HEAP_PROPERTIES;
  upload_heap.Type = .UPLOAD;

  upload_desc: D3D12_RESOURCE_DESC;
  upload_desc.Dimension = .BUFFER;
  upload_desc.Width = total_size;
  upload_desc.Height = 1;
  upload_desc.DepthOrArraySize = 1;
  upload_desc.MipLevels = 1;
  upload_desc.Format = .UNKNOWN;
  upload_desc.SampleDesc.Count = 1;
  upload_desc.Layout = .ROW_MAJOR;

  upload: *ID3D12Resource;
  if ID3D12Device_CreateCommittedResource(r.device, *upload_heap, .NONE, *upload_desc, .GENERIC_READ, null, *uid(ID3D12Resource_UUID), xx *upload) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "device.CreateCommittedResource (texture upload) failed.");
    return false;
  }
  defer IUnknown_Release(upload);

  mapped: *u8;
  read_range: D3D12_RANGE;
  if ID3D12Resource_Map(upload, 0, *read_range, xx *mapped) != S_OK {
    #if ASSERT_ON_FAIL assert(false, "resource.Map (texture upload) failed.");
    return false;
  }

  src_pitch := width * TEXTURE_BYTES_PER_PIXEL;
  dst_pitch := footprint.Footprint.RowPitch;
  for row: 0..num_rows-1 {
    memcpy(mapped + footprint.Offset + row * dst_pitch, pixels + row * src_pitch, src_pitch);
  }
  ID3D12Resource_Unmap(upload, 0, null);

  cmd := begin_upload(r);

  dst: D3D12_TEXTURE_COPY_LOCATION;
  dst.pResource = t.resource;
  dst.Type = .SUBRESOURCE_INDEX;
  dst.SubresourceIndex = 0;

  src: D3D12_TEXTURE_COPY_LOCATION;
  src.pResource = upload;
  src.Type = .PLACED_FOOTPRINT;
  src.PlacedFootprint = footprint;

  ID3D12GraphicsCommandList_CopyTextureRegion(cmd, *dst, 0, 0, 0, *src, null);

  barrier: D3D12_RESOURCE_BARRIER;
  barrier.Type = .TRANSITION;
  barrier.Flags = .NONE;
  barrier.Transition.pResource = t.resource;
  barrier.Transition.StateBefore = .COPY_DEST;
  barrier.Transition.StateAfter = .PIXEL_SHADER_RESOURCE;
  barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
  ID3D12GraphicsCommandList_ResourceBarrier(cmd, 1, *barrier);

  if !end_upload(r) return false;

  srv: D3D12_SHADER_RESOURCE_VIEW_DESC;
  srv.Format = TEXTURE_FORMAT;
  srv.ViewDimension = .TEXTURE2D;
  srv.Shader4ComponentMapping = xx D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING();
  srv.Texture2D.MipLevels = 1;
  ID3D12Device_CreateShaderResourceView(r.device, t.resource, *srv, srv_cpu_handle);

  return true;
}

release_texture :: (t: *Gpu_Texture) {
  if t.resource { IUnknown_Release(t.resource); t.resource = null; }
  t.* = .{};
}

deinit_command_encoder :: (r: *Renderer) {
    log("deinit_command_encoder");
    for * r.command_lists {
        if it.* { IUnknown_Release(it.*); it.* = null; }
    }

    if r.upload_list       { IUnknown_Release(r.upload_list);       r.upload_list       = null; }
    if r.upload_allocator  { IUnknown_Release(r.upload_allocator);  r.upload_allocator  = null; }
    for * r.command_allocators {
      if it.* { IUnknown_Release(it.*); it.* = null; }
    }

    r.upload_open = false;

    if r.submit_fence      { IUnknown_Release(r.submit_fence);      r.submit_fence      = null; }
    if r.submit_event      { CloseHandle(r.submit_event);           r.submit_event      = null; }
}

begin_upload :: (r: *Renderer) -> *ID3D12GraphicsCommandList {
  assert(r.cmd == null, "begin_upload: called inside a frame.");
  assert(!r.upload_open, "begin_upload: called twice without end_upload.");

  hr := ID3D12CommandAllocator_Reset(r.upload_allocator);
  #if DEBUG assert(hr == S_OK);
  hr = ID3D12GraphicsCommandList_Reset(r.upload_list, r.upload_allocator, null);
  #if DEBUG assert(hr == S_OK);

  r.upload_open = true;
  return r.upload_list;
}

end_upload :: (r: *Renderer) -> bool {
  assert(r.upload_open, "end_upload: called without begin_upload.");
  r.upload_open = false;

  if ID3D12GraphicsCommandList_Close(r.upload_list) != S_OK {
    log_error("end_upload: commandList.Close failed (a recorded command was invalid).");
    return false;
  }

  ID3D12CommandQueue_ExecuteCommandLists(r.queue, 1, xx *r.upload_list);
  queue_wait_idle(r);
  return true;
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

print_debug_msgs :: (info_queue: *ID3D12InfoQueue, hide_live_device := false) {
    if !info_queue return;
    msgs_count := ID3D12InfoQueue_GetNumStoredMessages(info_queue);
    if msgs_count == 0 return;

    for 0..msgs_count-1 {
        size: u64;
        ID3D12InfoQueue_GetMessageA(info_queue, it, null, *size);

        msg: *D3D12_MESSAGE = xx alloc(xx size);
        defer free(msg);
        ID3D12InfoQueue_GetMessageA(info_queue, it, msg, *size);
        if hide_live_device && msg.ID == .LIVE_DEVICE continue;

        str: string;
        str.data  = msg.pDescription;
        str.count = xx msg.DescriptionByteLength;

        print("[D3D12][%]:% - %\n", msg.Severity, msg.Category, msg.ID);
        print("%\n", str);
    }

    ID3D12InfoQueue_ClearStoredMessages(info_queue);
}
