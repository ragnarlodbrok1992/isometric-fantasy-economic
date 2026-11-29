// API-neutral drawing of primitives. Only uses the renderer_* procedures and the
// Pipeline handle type, never D3D12 calls directly.

rendering_init :: (r: *Renderer) -> bool {
    ok: bool;
    triangle_pipeline, ok = renderer_create_pipeline(r, TRIANGLE_SHADER_HLSL);
    return ok;
}

rendering_shutdown :: (r: *Renderer) {
    renderer_destroy_pipeline(r, *triangle_pipeline);
}

draw_triangle :: (r: *Renderer) {
    renderer_draw(r, triangle_pipeline, 3);
}

#scope_file

triangle_pipeline: Pipeline;
