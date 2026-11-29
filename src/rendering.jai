// API-neutral drawing of primitives. Only uses the renderer_* procedures and the
// Pipeline handle type, never D3D12 calls directly.

CLEAR_COLOR :: float.[0.1, 0.2, 0.4, 1.0];

Vertex_NDC :: struct {
  position: [2] float;
  color: [3] float;
}

#assert size_of(Vertex_NDC) == 20;

VERTEX_NDC_LAYOUT :: Vertex_Attribute.[
  .{"POSITION", .FLOAT2, 0},
  .{"COLOR",    .FLOAT3, 8},
];

rendering_init :: (r: *Renderer) -> bool {
    ok: bool;
    ndc_pipeline, ok = renderer_create_pipeline(r, NDC_SHADER_HLSL, VERTEX_NDC_LAYOUT);
    return ok;
}

rendering_shutdown :: (r: *Renderer) {
    renderer_destroy_pipeline(r, *ndc_pipeline);
}

create_ndc_mesh :: (r: *Renderer, vertices: [] Vertex_NDC) -> Vertex_Buffer, bool {
  vb, ok := renderer_create_vertex_buffer(r, vertices.data, xx vertices.count, size_of(Vertex_NDC));
  return vb, ok;
}

draw_ndc_mesh :: (r: *Renderer, vb: Vertex_Buffer) {
  renderer_draw(r, ndc_pipeline, vb);
}

#scope_file

ndc_pipeline: Pipeline;
