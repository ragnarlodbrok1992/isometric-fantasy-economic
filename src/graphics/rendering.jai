// API-neutral drawing of primitives. Only uses the renderer_* procedures and the
// Pipeline handle type, never D3D12 calls directly.

#import "Math";

CLEAR_COLOR :: float.[0.1, 0.2, 0.4, 1.0];

Vertex_NDC :: struct {
  position: [2] float;
  color: [3] float;
}

Vertex_World :: struct {
  position: [3] float;
  color: [3] float;
}

Vertex_Text :: struct {
  position: [2] float;
  uv: [2] float;
  color: [4] float;
}

#assert size_of(Vertex_World) == 24;
#assert size_of(Vertex_NDC) == 20;
#assert size_of(Vertex_Text) == 32;

VERTEX_NDC_LAYOUT :: Vertex_Attribute.[
  .{"POSITION", .FLOAT2, 0},
  .{"COLOR",    .FLOAT3, 8},
];

VERTEX_WORLD_LAYOUT :: Vertex_Attribute.[
  .{"POSITION", .FLOAT3, 0},
  .{"COLOR",    .FLOAT3, 12},
];

VERTEX_TEXT_LAYOUT :: Vertex_Attribute.[
  .{"POSITION", .FLOAT2, 0},
  .{"TEXCOORD", .FLOAT2, 8},
  .{"COLOR",    .FLOAT4, 16},
];

rendering_init :: (r: *Renderer) -> bool {
    ok: bool;
    ndc_pipeline, ok = renderer_create_pipeline(r, NDC_SHADER_HLSL, VERTEX_NDC_LAYOUT);
    if !ok return false;
    world_pipeline, ok = renderer_create_pipeline(r, WORLD_SHADER_HLSL, VERTEX_WORLD_LAYOUT, root_constant_count = 16);
    if !ok return false;
    world_texture_pipeline, ok = renderer_create_pipeline(r, WORLD_TEXTURE_SHADER_HLSL, VERTEX_WORLD_LAYOUT, root_constant_count = 16, uses_texture = true);
    if !ok return false;
    text_pipeline, ok = renderer_create_pipeline(r, TEXT_SHADER_HLSL, VERTEX_TEXT_LAYOUT, root_constant_count = 2, uses_texture = true, blend = .ALPHA);
    return ok;
}

rendering_shutdown :: (r: *Renderer) {
  renderer_destroy_pipeline(r, *text_pipeline);
  renderer_destroy_pipeline(r, *world_texture_pipeline);
  renderer_destroy_pipeline(r, *world_pipeline);
  renderer_destroy_pipeline(r, *ndc_pipeline);
}

create_ndc_mesh :: (r: *Renderer, vertices: [] Vertex_NDC) -> Vertex_Buffer, bool {
  vb, ok := renderer_create_vertex_buffer(r, vertices.data, xx vertices.count, size_of(Vertex_NDC));
  return vb, ok;
}

draw_ndc_mesh :: (r: *Renderer, vb: Vertex_Buffer) {
  renderer_draw(r, ndc_pipeline, vb);
}

create_world_mesh :: (r: *Renderer, vertices: [] Vertex_World) -> Vertex_Buffer, bool {
  vb, ok := renderer_create_vertex_buffer(r, vertices.data, xx vertices.count, size_of(Vertex_World));
  return vb, ok;
}

draw_world_mesh :: (r: *Renderer, vb: Vertex_Buffer, view_projection: Matrix4) {
  renderer_draw(r, world_pipeline, vb, view_projection.floats);
}

draw_world_textured_mesh :: (r: *Renderer, vb: Vertex_Buffer, view_projection: Matrix4, texture: *Gpu_Texture) {
  renderer_draw(r, world_texture_pipeline, vb, view_projection.floats, texture);
}

draw_text_vertices :: (r: *Renderer, vb: Vertex_Buffer, atlas: *Gpu_Texture) {
  screen_size := float.[cast(float) r.width, cast(float) r.height];
  renderer_draw(r, text_pipeline, vb, screen_size, atlas);
}

#scope_file

ndc_pipeline: Pipeline;
world_pipeline: Pipeline;
world_texture_pipeline: Pipeline;
text_pipeline: Pipeline;
