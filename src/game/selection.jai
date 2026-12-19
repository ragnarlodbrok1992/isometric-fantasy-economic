Selection_Kind :: enum u8 {
  NONE;
  TILE;
  MODEL;
}

Selection :: struct {
  kind: Selection_Kind;
  index: int = -1;
  part: int = -1;
}

selection: Selection;

SELECTION_CLICK_MAX_MOVE :: 4.0; // How many pixel can be moved before selection is just a drag (or other action)

selection_update :: (mouse_x: float, mouse_y: float, screen_w: float, screen_h: float, mouse_blocked: bool) {
  left := Input.input_button_states[Input.Key_Code.MOUSE_BUTTON_LEFT];

  if left & .START {
    selection_press_valid = !mouse_blocked;
    selection_press_x = mouse_x;
    selection_press_y = mouse_y;
  }

  if (left & .END) && selection_press_valid {
    selection_press_valid = false;

    dx := mouse_x - selection_press_x;
    dy := mouse_y - selection_press_y;
    if dx * dx + dy * dy <= SELECTION_CLICK_MAX_MOVE * SELECTION_CLICK_MAX_MOVE {
      selection_pick(mouse_x, mouse_y, screen_w, screen_h);
    }
  }
}

selection_clear :: () {
  selection = .{};
}

selection_pick :: (mouse_x: float, mouse_y: float, screen_w: float, screen_h: float) {
  origin, direction, ok := active_screen_to_ray(mouse_x, mouse_y, screen_w, screen_h);
  if !ok {
    if selection.kind != .NONE console_log("Selection cleared.");
    selection_clear();
    return;
  }

  max_t := 1.0;
  tile_index := -1;
  point, ground_t, ground_hit := ray_hit_ground(origin, direction);
  if ground_hit && ground_t <= 1 {
    tile_index = tile_index_at(world_to_tile(point));
    if tile_index >= 0 max_t = ground_t;
  }

  model_index := -1;
  model_part := -1;
  for * model_instances {
    t, part, hit := ray_hit_model_instance(it, origin, direction, max_t);
    if hit {
      max_t = t;
      model_index = it_index;
      model_part = part;
    }
  }

  if model_index >= 0 {
    selection = .{kind = .MODEL, index = model_index, part = model_part};
    instance := model_instances[model_index];
    part_text := ifx model_part >= 0 then tprint(", part %", get_model(instance.model).parts[model_part].name) else "";
    console_log(tprint("Selected model % #% at %%.", instance.model, model_index, instance.position, part_text));
    return;
  }

  if tile_index >= 0 {
    selection = .{kind = .TILE, index = tile_index};
    tile := tiles[tile_index];
    console_log(tprint("Selected tile % at (%, %), texture %.", tile.id, tile.grid_pos.x, tile.grid_pos.y, tile.texture));
    return;
  }

  if selection.kind != .NONE console_log("Selection cleared.");
  selection_clear();
}

ray_hit_model_instance :: (instance: *Model_Instance, origin: Vector3, direction: Vector3, max_t: float) -> t: float, part: int, hit: bool {
  model := get_model(instance.model);

  if !model.has_skeleton {
    box := Aabb.{model.bounds.min + instance.position, model.bounds.max + instance.position};
    t, hit := ray_hit_aabb(origin, direction, box, max_t);
    return t, -1, hit;
  }

  _, posed_hit := ray_hit_aabb(origin, direction, posed_model_bounds(model, instance), max_t);
  if !posed_hit return 0, -1, false;

  world := make_translation_matrix4(instance.position);
  best_t := max_t;
  best_part := -1;

  for part, part_index: model.parts {
    ok, to_part := inverse(world * part_matrix(model, instance, part_index));
    if !ok continue;

    local_origin := transform_point(to_part, origin);
    local_direction := transform_vector(to_part, direction);

    _, box_hit := ray_hit_aabb(local_origin, local_direction, part.bounds, best_t);
    if !box_hit continue;
    vertices := array_view(model.vertices, part.first_vertex, part.vertex_count);
    t, triangle_hit := ray_hit_triangles(local_origin, local_direction, vertices, best_t);
    if triangle_hit {
      best_t = t;
      best_part = part_index;
    }
  }

  return best_t, best_part, best_part >= 0;
}

part_matrix :: (model: *Model, instance: *Model_Instance, part_index: int) -> Matrix4 {
  if instance.part_matrices.count != model.parts.count return Matrix4_Identity;
  return instance.part_matrices[part_index];
}

posed_model_bounds :: (model: *Model, instance: *Model_Instance) -> Aabb {
  world := make_translation_matrix4(instance.position);
  box: Aabb;

  for part, part_index: model.parts {
    m := world * part_matrix(model, instance, part_index);
    for corner: 0..7 {
      local := Vector3.{
        ifx corner & 1 then part.bounds.max.x else part.bounds.min.x,
        ifx corner & 2 then part.bounds.max.y else part.bounds.min.y,
        ifx corner & 4 then part.bounds.max.z else part.bounds.min.z,
      };
      p := transform_point(m, local);

      if part_index == 0 && corner == 0 {
        box = .{p, p};
      } else {
        box.min = min(box.min, p);
        box.max = max(box.max, p);
      }
    }
  }

  return box;
}

ray_hit_aabb :: (origin: Vector3, direction: Vector3, box: Aabb, max_t: float) -> t: float, hit: bool {
  t_enter := 0.0;
  t_exit := max_t;

  for axis: 0..2 {
    o := origin.component[axis];
    d := direction.component[axis];
    lo := box.min.component[axis];
    hi := box.max.component[axis];

    if abs(d) < 0.000001 {
      if o < lo || o > hi return 0, false;
      continue;
    }

    t0 := (lo - o) / d;
    t1 := (hi - o) / d;
    if t0 > t1 swap(*t0, *t1);

    t_enter = max(t_enter, t0);
    t_exit = min(t_exit, t1);
    if t_enter > t_exit return 0, false;
  }

  return t_enter, true;
}

ray_hit_triangles :: (origin: Vector3, direction: Vector3, vertices: [] Vertex_Model, max_t: float) -> t: float, hit: bool {
  best_t := max_t;
  hit := false;

  for 0..vertices.count / 3 - 1 {
    a := vertex_position(vertices[3 * it]);
    b := vertex_position(vertices[3 * it + 1]);
    c := vertex_position(vertices[3 * it + 2]);

    edge1 := b - a;
    edge2 := c - a;
    p := cross(direction, edge2);
    det := dot(edge1, p);
    if abs(det) < 0.0000000001 continue;

    inv_det := 1 / det;
    s := origin - a;
    u := dot(s, p) * inv_det;
    if u < 0 || u > 1 continue;

    q := cross(s, edge1);
    v := dot(direction, q) * inv_det;
    if v < 0 || u + v > 1 continue;
    t := dot(edge2, q) * inv_det;
    if t >= 0 && t < best_t {
      best_t = t;
      hit = true;
    }
  }

  return best_t, hit;
}

vertex_position :: (v: Vertex_Model) -> Vector3 {
  return .{v.position[0], v.position[1], v.position[2]};
}

// Lines of text about the selection for the main UI window (line 0..3).
selection_label :: (line: int) -> string {
  if selection.kind == {
    case .TILE;
      if selection.index < 0 || selection.index >= tiles.count return "";
      tile := tiles[selection.index];
      if line == {
        case 0; return tprint("Selected: tile %", tile.id);
        case 1; return tprint("Cell: %, %", tile.grid_pos.x, tile.grid_pos.y);
        case 2; return tprint("Texture: %", tile.texture);
      }

    case .MODEL;
      if selection.index < 0 || selection.index >= model_instances.count return "";
      instance := *model_instances[selection.index];
      model := get_model(instance.model);
      if line == {
        case 0; return tprint("Selected: % #%", instance.model, selection.index);
        case 1; return tprint("Position: %, %, %", selection_float(instance.position.x), selection_float(instance.position.y), selection_float(instance.position.z));
        case 2;
          if selection.part < 0 || selection.part >= model.parts.count return "";
          return tprint("Part: %", model.parts[selection.part].name);
        case 3;
          if !model.has_skeleton return "";
          if !instance.animation_playing return "Animation: none";
          return tprint("Animation: % at % s", instance.animation, selection_float(instance.animation_time));
      }

    case;
      if line == 0 return "Selected: nothing";
  }
  return "";
}

// Highlight: outlines of what is selected, drawn on top of the world.
SELECTION_COLOR      :: float.[1, 0.85, 0.1];
SELECTION_PART_COLOR :: float.[1, 1, 1];  // The part the click hit.
SELECTION_MAX_LINE_VERTICES :: 2048;      // 12 lines * 2 vertices per box.

selection_init :: (r: *Renderer) -> bool {
  ok: bool;
  selection_line_buffer, ok = renderer_create_dynamic_vertex_buffer(r, SELECTION_MAX_LINE_VERTICES, size_of(Vertex_World));
  if !ok return false;

  array_reserve(*selection_line_vertices, SELECTION_MAX_LINE_VERTICES);
  return true;
}

selection_shutdown :: (r: *Renderer) {
  array_reset(*selection_line_vertices);
  renderer_destroy_dynamic_vertex_buffer(r, *selection_line_buffer);
}

draw_selection :: (r: *Renderer, view_projection: Matrix4) {
  selection_line_vertices.count = 0;

  if selection.kind == {
    case .TILE;
      if selection.index < 0 || selection.index >= tiles.count return;
      grid_pos := tiles[selection.index].grid_pos;
      lo := tile_world_min(grid_pos);
      hi := tile_world_max(grid_pos);
      corners := Vector3.[.{lo.x, lo.y, 0}, .{hi.x, lo.y, 0}, .{hi.x, hi.y, 0}, .{lo.x, hi.y, 0}];
      for 0..3 add_selection_line(corners[it], corners[(it + 1) % 4], SELECTION_COLOR);

    case .MODEL;
      if selection.index < 0 || selection.index >= model_instances.count return;
      instance := *model_instances[selection.index];
      model := get_model(instance.model);
      world := make_translation_matrix4(instance.position);

      if !model.has_skeleton {
        add_selection_box(model.bounds, world, SELECTION_COLOR);
      } else {
        for part, part_index: model.parts {
          color := ifx part_index == selection.part then SELECTION_PART_COLOR else SELECTION_COLOR;
          add_selection_box(part.bounds, world * part_matrix(model, instance, part_index), color);
        }
      }
  }

  if !selection_line_vertices.count return;

  vb := renderer_write_dynamic_vertices(r, *selection_line_buffer, selection_line_vertices.data, cast(u32) selection_line_vertices.count);
  draw_world_lines(r, vb, view_projection);
}


#scope_file

selection_float :: (value: float) -> string {
  return tprint("%", FormatFloat.{value = value, trailing_width = 2, zero_removal = .NO});
}

selection_line_buffer: Dynamic_Vertex_Buffer;
selection_line_vertices: [..] Vertex_World;

add_selection_line :: (a: Vector3, b: Vector3, color: [3] float) {
  array_add(*selection_line_vertices, .{.[a.x, a.y, a.z], color}, .{.[b.x, b.y, b.z], color});
}

// The 12 edges of `box`, moved by `m`.
add_selection_box :: (box: Aabb, m: Matrix4, color: [3] float) {
  corners: [8] Vector3;
  for * corners {
    local := Vector3.{
      ifx it_index & 1 then box.max.x else box.min.x,
      ifx it_index & 2 then box.max.y else box.min.y,
      ifx it_index & 4 then box.max.z else box.min.z,
    };
    it.* = transform_point(m, local);
  }

  // Corner pairs that differ in exactly one axis bit.
  EDGES :: int.[0,1, 2,3, 4,5, 6,7,  0,2, 1,3, 4,6, 5,7,  0,4, 1,5, 2,6, 3,7];
  for 0..EDGES.count / 2 - 1  add_selection_line(corners[EDGES[2 * it]], corners[EDGES[2 * it + 1]], color);
}

selection_press_valid: bool;
selection_press_x: float;
selection_press_y: float;
