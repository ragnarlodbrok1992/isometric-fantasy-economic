// Current tiles - grid, storage and meshes

tiles: [..] Tile;

TILE_SIZE :: 1.0;

Tile :: struct {
  id: u32;
  grid_pos: Vec2i;
  texture: Texture_Id;
}

Vec2i :: struct {
  x, y: s32;
}

VERTICES_PER_TILE :: 6;
TEXTURE_ID_COUNT :: #run enum_highest_value(Texture_Id) + 1;

Tile_Batch :: struct {
  first_vertex: u32;
  vertex_count: u32;
}

tile_mesh: Vertex_Buffer;
tile_batches: [TEXTURE_ID_COUNT] Tile_Batch;

draw_tiles :: (r: *Renderer, view_projection: Matrix4) {
  for batch, texture_index: tile_batches {
    if batch.vertex_count == 0 continue;
    texture := get_texture(cast(Texture_Id) texture_index);
    draw_world_textured_mesh_range(r, tile_mesh, batch.first_vertex, batch.vertex_count, view_projection, *texture.gpu);
  }
}

add_tile :: (grid_pos: Vec2i, texture: Texture_Id) -> *Tile {
  if find_tile(grid_pos) {
    log_error("add_tile: cell % already has a tile.", grid_pos);
    return null;
  }

  tile := array_add(*tiles);
  tile.id = cast(u32) (tiles.count - 1);
  tile.grid_pos = grid_pos;
  tile.texture = texture;
  tile_grid_dirty = true;
  return tile;
}

find_tile :: (grid_pos: Vec2i) -> *Tile {
  for * tiles if it.grid_pos == grid_pos return it;
  return null;
}

TEST_TILES_SIZE :: 64;

create_test_tiles :: () {
  for x: 0..cast(s32)TEST_TILES_SIZE {
    for y: 0..cast(s32)TEST_TILES_SIZE {
      add_tile(Vec2i.{x, y}, random_texture_id(.GRASS, .SAND));
    }
  }
}

free_tiles :: () {
  array_reset(*tiles);
  array_reset(*tile_grid);
  tile_grid_min = .{};
  tile_grid_size = .{};
  tile_grid_dirty = false;
}

// Index into `tiles` of the tile in `grid_pos`, or -1 if that cell is empty.
// Looks it up in `tile_grid`, which is rebuilt here after tiles were added.
tile_index_at :: (grid_pos: Vec2i) -> int {
  if tile_grid_dirty rebuild_tile_grid();

  local := grid_pos - tile_grid_min;
  if local.x < 0 || local.y < 0 || local.x >= tile_grid_size.x || local.y >= tile_grid_size.y return -1;

  return tile_grid[local.y * tile_grid_size.x + local.x];
}

// A 2D array of tile indices (-1 = empty) covering the box around all tiles.
tile_grid: [..] s32;
tile_grid_min: Vec2i;
tile_grid_size: Vec2i;
tile_grid_dirty: bool;

rebuild_tile_grid :: () {
  tile_grid_dirty = false;
  array_reset(*tile_grid);
  tile_grid_min = .{};
  tile_grid_size = .{};
  if !tiles.count return;

  lo := tiles[0].grid_pos;
  hi := lo;
  for tiles {
    lo.x = min(lo.x, it.grid_pos.x);
    lo.y = min(lo.y, it.grid_pos.y);
    hi.x = max(hi.x, it.grid_pos.x);
    hi.y = max(hi.y, it.grid_pos.y);
  }

  tile_grid_min = lo;
  tile_grid_size = hi - lo + .{1, 1};
  array_resize(*tile_grid, tile_grid_size.x * tile_grid_size.y, initialize = false);
  for * tile_grid it.* = -1;

  for tiles {
    local := it.grid_pos - lo;
    tile_grid[local.y * tile_grid_size.x + local.x] = cast(s32) it_index;
  }
}

create_tile_meshes :: (r: *Renderer) -> bool {
  vertices: [..] Vertex_World;
  defer array_reset(*vertices);
  array_reserve(*vertices, tiles.count * VERTICES_PER_TILE);

  for * batch, texture_index: tile_batches {
    batch.first_vertex = cast(u32) vertices.count;
    for tiles {
      if cast(int) it.texture == texture_index add_tile_vertices(*vertices, it.grid_pos);
    }
    batch.vertex_count = cast(u32) vertices.count - batch.first_vertex;
  }

  if vertices.count == 0 return true;

  ok: bool;
  tile_mesh, ok = create_world_mesh(r, vertices);
  if !ok {
    log_error("create_tile_meshes: vertex buffer for % tiles failed.", tiles.count);
    for * tile_batches it.* = .{};
  }
  return ok;
}

add_tile_vertices :: (vertices: *[..] Vertex_World, grid_pos: Vec2i) {
  lo := tile_world_min(grid_pos);
  hi := tile_world_max(grid_pos);
  color := float.[1.0, 1.0, 1.0];

  top_left := Vertex_World.{.[lo.x, hi.y, 0], color};
  top_right := Vertex_World.{.[hi.x, hi.y, 0], color};
  bottom_right := Vertex_World.{.[hi.x, lo.y, 0], color};
  bottom_left := Vertex_World.{.[lo.x, lo.y, 0], color};

  array_add(vertices,
    top_left, top_right, bottom_right,
    top_left, bottom_right, bottom_left,
  );
}

destroy_tile_meshes :: (r: *Renderer) {
  if tile_mesh.resource renderer_destroy_vertex_buffer(r, *tile_mesh);
  for * tile_batches it.* = .{};
}

tile_world_min :: (grid_pos: Vec2i) -> Vector3 {
  return .{grid_pos.x * TILE_SIZE, grid_pos.y * TILE_SIZE, 0};
}

tile_world_max :: (grid_pos: Vec2i) -> Vector3 {
  return tile_world_min(grid_pos + .{1, 1});
}

tile_world_center :: (grid_pos: Vec2i) -> Vector3 {
  return tile_world_min(grid_pos) + Vector3.{TILE_SIZE / 2, TILE_SIZE / 2, 0};
}

world_to_tile :: (p: Vector3) -> Vec2i {
  return .{cast(s32) floor(p.x / TILE_SIZE), cast(s32) floor(p.y / TILE_SIZE)};
}

operator == :: (a: Vec2i, b: Vec2i) -> bool  { return a.x == b.x && a.y == b.y; }
operator +  :: (a: Vec2i, b: Vec2i) -> Vec2i { return .{a.x + b.x, a.y + b.y}; }
operator -  :: (a: Vec2i, b: Vec2i) -> Vec2i { return .{a.x - b.x, a.y - b.y}; }
operator *  :: (a: Vec2i, s: s32)   -> Vec2i #symmetric { return .{a.x * s, a.y * s}; }
