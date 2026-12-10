// Compass

COMPASS_WORLD_NORTH :: Vector3.{1, 0, 0};
COMPASS_WORLD_EAST :: Vector3.{0, -1, 0}; // North turned clockwise, seen from above (+Z up).

COMPASS_RADIUS :: 60.0;
COMPASS_MARGIN :: 32.0;

COMPASS_MAIN_LENGTH :: 1.0;
COMPASS_MAIN_HALF_WIDTH :: 0.22;
COMPASS_DIAGONAL_LENGTH :: 0.6;
COMPASS_DIAGONAL_HALF_WIDTH :: 0.12;

COMPASS_ARROW_COUNT :: 8;
COMPASS_VERTEX_COUNT :: COMPASS_ARROW_COUNT * 2 * 3;

COMPASS_NORTH_LIT :: float.[0.90, 0.20, 0.15];
COMPASS_NORTH_SHADE :: float.[0.55, 0.10, 0.08];
COMPASS_MAIN_LIT :: float.[0.92, 0.90, 0.85];
COMPASS_MAIN_SHADE :: float.[0.45, 0.44, 0.42];
COMPASS_DIAGONAL_LIT :: float.[0.75, 0.72, 0.65];
COMPASS_DIAGONAL_SHADE :: float.[0.35, 0.33, 0.30];

COMPASS_LABELS :: string.["N", "E", "S", "W"];
COMPASS_LABEL_GAP :: 14.0; // Pixels from an arrow tip to its letter's center.
COMPASS_LABEL_COLOR :: float.[0.92, 0.90, 0.85, 1.0];
COMPASS_NORTH_LABEL_COLOR :: float.[0.90, 0.20, 0.15, 1.0];

compass_init :: (r: *Renderer) -> bool {
  ok: bool;
  compass_buffer, ok = renderer_create_dynamic_vertex_buffer(r, COMPASS_VERTEX_COUNT, size_of(Vertex_NDC));
  if !ok return false;

  array_reserve(*compass_vertices, COMPASS_VERTEX_COUNT);
  return true;
}

compass_shutdown :: (r: *Renderer) {
  array_reset(*compass_vertices);
  renderer_destroy_dynamic_vertex_buffer(r, *compass_buffer);
}

draw_compass :: (r: *Renderer, view: Matrix4) {
  if r.width == 0 || r.height == 0 return;

  screen := Vector2.{cast(float) r.width, cast(float) r.height};
  center := Vector2.{screen.x - COMPASS_MARGIN - COMPASS_RADIUS, screen.y - COMPASS_MARGIN - COMPASS_RADIUS};

  ground := compass_ground_axes(view);
  compass_build_rose(center, screen, ground);

  vb := renderer_write_dynamic_vertices(r, *compass_buffer, compass_vertices.data, cast(u32) compass_vertices.count);
  draw_ndc_mesh(r, vb);

  compass_draw_labels(center, ground);
}

#scope_file

compass_buffer: Dynamic_Vertex_Buffer;
compass_vertices: [..] Vertex_NDC;

// World North and East as seen on screen: view-space x and y (y up), one world unit
// long before foreshortening. The rose is drawn on the ground through these two axes,
// so it tilts and squashes exactly like the tiles.
Compass_Ground :: struct {
  north: Vector2;
  east: Vector2;
}

// The last valid axes, kept for frames where the ground can't be seen from above.
compass_ground: Compass_Ground = .{north = .{0.7071, 0.7071}, east = .{0.7071, -0.7071}};

// Smallest on-screen area of a 1 by 1 ground square (1 when looking straight down).
// Below it the camera looks almost along the ground, or from below, and the rose
// would flatten into a line or be drawn mirrored.
COMPASS_MIN_GROUND_AREA :: 0.05;

compass_ground_axes :: (view: Matrix4) -> Compass_Ground {
  north := view * Vector4.{COMPASS_WORLD_NORTH.x, COMPASS_WORLD_NORTH.y, COMPASS_WORLD_NORTH.z, 0};
  east  := view * Vector4.{COMPASS_WORLD_EAST.x, COMPASS_WORLD_EAST.y, COMPASS_WORLD_EAST.z, 0};
  ground := Compass_Ground.{north = .{north.x, north.y}, east = .{east.x, east.y}};

  area := ground.east.x * ground.north.y - ground.east.y * ground.north.x;
  if area < COMPASS_MIN_GROUND_AREA return compass_ground;

  compass_ground = ground;
  return ground;
}

// Screen offset in pixels (y up) of the ground point `distance` pixels from the
// center, at `bearing` radians clockwise from North.
compass_on_ground :: (ground: Compass_Ground, bearing: float, distance: float) -> Vector2 {
  return (ground.north * cos(bearing) + ground.east * sin(bearing)) * distance;
}

compass_build_rose :: (center: Vector2, screen: Vector2, ground: Compass_Ground) {
  compass_vertices.count = 0;
  diagonal_length := COMPASS_RADIUS * COMPASS_DIAGONAL_LENGTH;
  diagonal_half_width := COMPASS_RADIUS * COMPASS_DIAGONAL_HALF_WIDTH;
  main_length := COMPASS_RADIUS * COMPASS_MAIN_LENGTH;
  main_half_width := COMPASS_RADIUS * COMPASS_MAIN_HALF_WIDTH;

  for i: 0..3 {
    bearing := (45.0 + 90.0 * cast(float) i) * DEGREES;
    compass_add_arrow(center, screen, ground, bearing, diagonal_length, diagonal_half_width, COMPASS_DIAGONAL_LIT, COMPASS_DIAGONAL_SHADE);
  }

  for i: 0..3 {
    bearing := 90.0 * cast(float) i * DEGREES;

    if i == 0 {
      compass_add_arrow(center, screen, ground, bearing, main_length, main_half_width, COMPASS_NORTH_LIT, COMPASS_NORTH_SHADE);
    } else {
      compass_add_arrow(center, screen, ground, bearing, main_length, main_half_width, COMPASS_MAIN_LIT, COMPASS_MAIN_SHADE);
    }
  }
}

compass_add_arrow :: (center: Vector2, screen: Vector2, ground: Compass_Ground, bearing: float, length: float, half_width: float, lit: [3]float, shade: [3]float) {
  origin := Vector2.{0, 0};
  tip := compass_on_ground(ground, bearing, length);
  left := compass_on_ground(ground, bearing - 90 * DEGREES, half_width);
  right := compass_on_ground(ground, bearing + 90 * DEGREES, half_width);

  array_add(*compass_vertices,
  compass_vertex(center, screen, origin, lit),
  compass_vertex(center, screen, left, lit),
  compass_vertex(center, screen, tip, lit),
  compass_vertex(center, screen, origin, shade),
  compass_vertex(center, screen, tip, shade),
  compass_vertex(center, screen, right, shade));
}

compass_vertex :: (center: Vector2, screen: Vector2, offset: Vector2, color: [3] float) -> Vertex_NDC {
  pixel_x := center.x + offset.x;
  pixel_y := center.y - offset.y;
  return .{.[2 * pixel_x / screen.x -1, 1 - 2 * pixel_y / screen.y], color};
}

compass_draw_labels :: (center: Vector2, ground: Compass_Ground) {
  font := get_font(.UI);
  main_length := COMPASS_RADIUS * COMPASS_MAIN_LENGTH;

  for i: 0..3 {
    bearing := 90.0 * cast(float) i * DEGREES;

    // Past the arrow tip by a fixed number of pixels, so foreshortened arrows
    // don't run into their letters.
    tip := compass_on_ground(ground, bearing, main_length);
    offset := tip + unit_vector(tip) * COMPASS_LABEL_GAP;

    x := center.x + offset.x;
    y := center.y - offset.y;

    if i == 0 {
      compass_draw_letter(font, COMPASS_LABELS[i], x, y, COMPASS_NORTH_LABEL_COLOR);
    } else {
      compass_draw_letter(font, COMPASS_LABELS[i], x, y, COMPASS_LABEL_COLOR);
    }
  }
}

compass_draw_letter :: (font: *Font, letter: string, x: float, y: float, color: [4]float) {
  glyph := get_glyph(font, letter[0]);
  text_x := x - (cast(float) glyph.left + cast(float) glyph.width * 0.5);
  text_y := y - (cast(float) (font.ascender - glyph.top) + cast(float) glyph.height * 0.5);
  draw_text(font, letter, text_x, text_y, color);
}
