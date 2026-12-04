// Current tiles - grid, storage and meshes

tiles: [..] Tile;

TILE_SIZE :: 1.0;

Tile :: struct {
  id: u32;
  grid_pos: Vec2i;
  texture: Texture_Id;

  mesh: Vertex_Buffer;
}

Vec2i :: struct {
  x, y: s32;
}

draw_tiles :: (r: *Renderer, view_projection: Matrix4) {
  for tiles draw_world_mesh(r, it.mesh, view_projection);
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
  return tile;
}

find_tile :: (grid_pos: Vec2i) -> *Tile {
  for * tiles if it.grid_pos == grid_pos return it;
  return null;
}

create_test_tiles :: () {
  add_tile(.{0, 0}, .GRASS);
  add_tile(.{1, 0}, .MISSING);
  add_tile(.{1, 1}, .GRASS);
  add_tile(.{0, 1}, .MISSING);
}

free_tiles :: () {
  array_reset(*tiles);
}

create_tile_meshes :: (r: *Renderer) -> bool {
  for * tiles {
    if !create_tile_mesh(r, it) {
      log_error("create_tile_mesh: mesh for tile % at % failed.", it.id, it.grid_pos);
      destroy_tile_meshes(r);
      return false;
    }
  }
  return true;
}

create_tile_mesh :: (r: *Renderer, tile: *Tile) -> bool {
  lo := tile_world_min(tile.grid_pos);
  hi := tile_world_max(tile.grid_pos);
  color := tile_debug_color(tile.texture);

  top_left     := Vertex_World.{.[lo.x, hi.y, 0], color};
  top_right    := Vertex_World.{.[hi.x, hi.y, 0], color};
  bottom_right := Vertex_World.{.[hi.x, lo.y, 0], color};
  bottom_left  := Vertex_World.{.[lo.x, lo.y, 0], color};

  vertices := Vertex_World.[
      top_left, top_right, bottom_right,
      top_left, bottom_right, bottom_left,
  ];

  ok: bool;
  tile.mesh, ok = create_world_mesh(r, vertices);
  return ok;
}

destroy_tile_meshes :: (r: *Renderer) {
  for * tiles destroy_tile_mesh(r, it);
}

destroy_tile_mesh :: (r: *Renderer, tile: *Tile) {
  renderer_destroy_vertex_buffer(r, *tile.mesh);
}

tile_debug_color :: (id: Texture_Id) -> [3] float {
  if id == {
    case .GRASS;   return .[0.2, 0.6, 0.2];
    case .MISSING; return .[1.0, 0.0, 1.0];
  }

  return .[1.0, 0.0, 1.0];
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
