// API-neutral drawing of primitives. Only uses the renderer_* procedures and the
// Pipeline handle type, never D3D12 calls directly.

#import "Math";
#import "Unicode";

CLEAR_COLOR :: float.[0.1, 0.2, 0.4, 1.0];

Vertex_NDC :: struct {
  position: [2] float;
  color: [3] float;
}

Vertex_World :: struct {
  position: [3] float;
  color: [3] float;
}

Vertex_Model :: struct {
  position: [3] float;
  uv: [2] float;
  normal: [3] float;
}

Vertex_Text :: struct {
  position: [2] float;
  uv: [2] float;
  color: [4] float;
}

#assert size_of(Vertex_World) == 24;
#assert size_of(Vertex_Model) == 32;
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

VERTEX_MODEL_LAYOUT :: Vertex_Attribute.[
  .{"POSITION", .FLOAT3, 0},
  .{"TEXCOORD", .FLOAT2, 12},
  .{"NORMAL",   .FLOAT3, 20},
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
    ndc_alpha_pipeline, ok = renderer_create_pipeline(r, NDC_ALPHA_SHADER_HLSL, VERTEX_NDC_LAYOUT, root_constant_count = 1, blend = .ALPHA);
    if !ok return false;
    world_pipeline, ok = renderer_create_pipeline(r, WORLD_SHADER_HLSL, VERTEX_WORLD_LAYOUT, root_constant_count = 16, depth_test = true);
    if !ok return false;
    world_texture_pipeline, ok = renderer_create_pipeline(r, tprint("%1%2", LIGHTING_HLSL, WORLD_TEXTURE_SHADER_HLSL), VERTEX_WORLD_LAYOUT, root_constant_count = 16, uses_texture = true, depth_test = true, uses_frame_constants = true);
    if !ok return false;
    world_lines_pipeline, ok = renderer_create_pipeline(r, WORLD_SHADER_HLSL, VERTEX_WORLD_LAYOUT, root_constant_count = 16, lines = true);
    if !ok return false;
    model_uv_pipeline, ok = renderer_create_pipeline(r, MODEL_UV_SHADER_HLSL, VERTEX_MODEL_LAYOUT, root_constant_count = 16, depth_test = true);
    if !ok return false;
    model_texture_pipeline, ok = renderer_create_pipeline(r, tprint("%1%2", LIGHTING_HLSL, MODEL_TEXTURE_SHADER_HLSL), VERTEX_MODEL_LAYOUT, root_constant_count = 32, uses_texture = true, depth_test = true, uses_frame_constants = true);
    if !ok return false;
    shadow_pipeline, ok = renderer_create_pipeline(r, SHADOW_SHADER_HLSL, VERTEX_MODEL_LAYOUT, root_constant_count = 16, depth_test = true, depth_only = true);
    if !ok return false;
    text_pipeline, ok = renderer_create_pipeline(r, TEXT_SHADER_HLSL, VERTEX_TEXT_LAYOUT, root_constant_count = 2, uses_texture = true, blend = .ALPHA);
    if !ok return false;

    text_buffer, ok = renderer_create_dynamic_vertex_buffer(r, MAX_TEXT_GLYPHS * 6, size_of(Vertex_Text));
    if !ok return false;

    array_reserve(*text_vertices, MAX_TEXT_GLYPHS * 6);
    return true;
}

rendering_shutdown :: (r: *Renderer) {
  array_reset(*text_vertices);
  renderer_destroy_dynamic_vertex_buffer(r, *text_buffer);
  renderer_destroy_pipeline(r, *text_pipeline);
  renderer_destroy_pipeline(r, *shadow_pipeline);
  renderer_destroy_pipeline(r, *model_texture_pipeline);
  renderer_destroy_pipeline(r, *model_uv_pipeline);

  renderer_destroy_pipeline(r, *world_texture_pipeline);
  renderer_destroy_pipeline(r, *world_pipeline);
  renderer_destroy_pipeline(r, *world_lines_pipeline);

  renderer_destroy_pipeline(r, *ndc_alpha_pipeline);
  renderer_destroy_pipeline(r, *ndc_pipeline);
}

create_ndc_mesh :: (r: *Renderer, vertices: [] Vertex_NDC) -> Vertex_Buffer, bool {
  vb, ok := renderer_create_vertex_buffer(r, vertices.data, xx vertices.count, size_of(Vertex_NDC));
  return vb, ok;
}

draw_ndc_mesh :: (r: *Renderer, vb: Vertex_Buffer) {
  renderer_draw(r, ndc_pipeline, vb);
}

draw_ndc_mesh_alpha :: (r: *Renderer, vb: Vertex_Buffer, alpha: float) {
  renderer_draw(r, ndc_alpha_pipeline, vb, .[alpha]);
}

draw_ndc_mesh_alpha_range :: (r: *Renderer, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, alpha: float) {
  renderer_draw_range(r, ndc_alpha_pipeline, vb, first_vertex, vertex_count, .[alpha]);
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

draw_world_textured_mesh_range :: (r: *Renderer, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, view_projection: Matrix4, texture: *Gpu_Texture) {
  renderer_draw_range(r, world_texture_pipeline, vb, first_vertex, vertex_count, view_projection.floats, texture);
}

create_model_mesh :: (r: *Renderer, vertices: [] Vertex_Model) -> Vertex_Buffer, bool {
  vb, ok := renderer_create_vertex_buffer(r, vertices.data, xx vertices.count, size_of(Vertex_Model));
  return vb, ok;
}

draw_model_mesh_uv :: (r: *Renderer, vb: Vertex_Buffer, view_projection: Matrix4) {
  renderer_draw(r, model_uv_pipeline, vb, view_projection.floats);
}

draw_model_mesh :: (r: *Renderer, vb: Vertex_Buffer, view_projection: Matrix4, model_to_world: Matrix4, texture: *Gpu_Texture) {
  draw_model_mesh_range(r, vb, 0, vb.vertex_count, view_projection, model_to_world, texture);
}

draw_model_mesh_range :: (r: *Renderer, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, view_projection: Matrix4, model_to_world: Matrix4, texture: *Gpu_Texture) {
  matrices := Matrix4.[view_projection * model_to_world, model_to_world];
  constants: [] float = .{data = xx matrices.data, count = 32};
  renderer_draw_range(r, model_texture_pipeline, vb, first_vertex, vertex_count, constants, texture);
}

draw_model_shadow_range :: (r: *Renderer, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, model_to_sun: Matrix4) {
  renderer_draw_range(r, shadow_pipeline, vb, first_vertex, vertex_count, model_to_sun.floats);
}

draw_world_lines :: (r: *Renderer, vb: Vertex_Buffer, view_projection: Matrix4) {
  renderer_draw(r, world_lines_pipeline, vb, view_projection.floats);
}

draw_text_vertices :: (r: *Renderer, vb: Vertex_Buffer, atlas: *Gpu_Texture) {
  screen_size := float.[cast(float) r.width, cast(float) r.height];
  renderer_draw(r, text_pipeline, vb, screen_size, atlas);
}

draw_text_vertices_range :: (r: *Renderer, vb: Vertex_Buffer, first_vertex: u32, vertex_count: u32, atlas: *Gpu_Texture) {
  screen_size := float.[cast(float) r.width, cast(float) r.height];
  renderer_draw_range(r, text_pipeline, vb, first_vertex, vertex_count, screen_size, atlas);
}

MAX_TEXT_GLYPHS :: 4096;
WHITE :: float.[1, 1, 1, 1];

draw_text :: (font: *Font, text: string, x: float, y: float, color := WHITE) {
  if !text_font text_font = font;
  assert(text_font == font, "draw_text: font % after font % in one frame; only one font per text_flush for now.", font.id, text_font.id);

  add_text_vertices(*text_vertices, font, text, x, y, color);
}

add_text_vertices :: (vertices: *[..] Vertex_Text, font: *Font, text: string, x: float, y: float, color := WHITE) {
  start_x := floor(x + 0.5);
  pen_x := start_x;
  baseline := floor(y + 0.5) + font.ascender;

  rest := text;
  while rest.count {
    c := utf8_next_character(*rest);

    if c == #char "\n" {
      pen_x = start_x;
      baseline += font.line_height;
      continue;
    }

    glyph := get_glyph(font, c);
    if glyph.width > 0 && glyph.height > 0 {
      x0 := pen_x + glyph.left;
      y0 := baseline - glyph.top;
      x1 := x0 + glyph.width;
      y1 := y0 + glyph.height;
      u0, v0 := glyph.uv_min.x, glyph.uv_min.y;
      u1, v1 := glyph.uv_max.x, glyph.uv_max.y;

      array_add(vertices,
      .{.[x0, y0], .[u0, v0], color},
      .{.[x1, y0], .[u1, v0], color},
      .{.[x1, y1], .[u1, v1], color},
      .{.[x0, y0], .[u0, v0], color},
      .{.[x1, y1], .[u1, v1], color},
      .{.[x0, y1], .[u0, v1], color});
    }
    pen_x += cast(float) glyph.advance;
  }
}

text_width :: (font: *Font, text: string) -> float {
  width: float;
  rest := text;
  while rest.count {
    c := utf8_next_character(*rest);
    width += cast(float) get_glyph(font, c).advance;
  }
  return width;
}

text_flush :: (r: *Renderer) {
  defer {
    text_vertices.count = 0;
    text_font = null;
  }

  if !text_vertices.count return;

  vb := renderer_write_dynamic_vertices(r, *text_buffer, text_vertices.data, cast(u32) text_vertices.count);
  draw_text_vertices(r, vb, *text_font.gpu);
}

#scope_file

ndc_pipeline: Pipeline;
ndc_alpha_pipeline: Pipeline;

world_pipeline: Pipeline;
world_texture_pipeline: Pipeline;
world_lines_pipeline: Pipeline;

model_uv_pipeline: Pipeline;
model_texture_pipeline: Pipeline;
shadow_pipeline: Pipeline;

text_pipeline: Pipeline;

text_buffer: Dynamic_Vertex_Buffer;
text_vertices: [..] Vertex_Text;
text_font: *Font;
