// Models
models := Model.[
  .{id = .HELLO_WORLD_CUBE, file = "models/hello_world_cube.obj", scale = 0.5, texture = .CUBE_DEBUG},
  .{id = .GRASS_DIRT_CUBE,  file = "models/hello_world_cube.obj", scale = 0.5, texture = .CUBE_GRASS_DIRT},
  .{id = .CHARACTER,        file = "models/character_model.obj",  scale = 1.0, texture = .CHARACTER, skeleton_file = "models/character_model.skel"},
  .{id = .LOW_POLY_GUY,     file = "models/new_lowpoly_guy.obj",  scale = 1.0, texture = .CHARACTER, skeleton_file = "models/new_lowpoly_guy_walk_planted.skel"},
];

Model_Id :: enum {
  HELLO_WORLD_CUBE;
  GRASS_DIRT_CUBE;
  CHARACTER;
  LOW_POLY_GUY;
}

#assert models.count == enum_highest_value(Model_Id) + 1 "models needs one entry per Model_Id.";

#run {
  for models assert(cast(int) it.id == it_index, "models[%] has id %; entries must be in enum order.", it_index, it.id);
}

// Structures and definitions
Model :: struct {
  id: Model_Id;
  file: string;
  scale: float = 1.0;
  texture: Texture_Id = .MISSING;
  skeleton_file: string;
  vertices: [..] Vertex_Model;
  parts: [..] Model_Part;
  has_skeleton: bool;
  gpu: Vertex_Buffer;
  bounds: Aabb;
}

Model_Part :: struct {
  name: string;
  first_vertex: u32;
  vertex_count: u32;
  parent: int = -1;
  pivot: Vector3;
  bounds: Aabb;
}

Aabb :: struct {
  min: Vector3;
  max: Vector3;
}

UNNAMED_MODEL_PART :: "unnamed";

// Functions
get_model :: (id: Model_Id) -> *Model {
  return *models[id];
}

load_all_models :: () -> bool {
  for * models {
    if !load_model_from_obj(it, assets_path(it.file)) {
      free_all_models();
      return false;
    }

    if it.skeleton_file && !load_skeleton(it, assets_path(it.skeleton_file)) {
      free_all_models();
      return false;
    }

    compute_model_bounds(it);

    skeleton := ifx it.has_skeleton then tprint("skeleton \"%\"", it.skeleton_file) else "no skeleton";
    log("Model % loaded: % triangles, % parts, %.",
        it.id, it.vertices.count / 3, it.parts.count, skeleton);
  }
  return true;
}

free_all_models :: () {
  for * models {
    array_reset(*it.vertices);
    free_model_parts(it);
  }
}

free_model_parts :: (model: *Model) {
  for model.parts free(it.name);
  array_reset(*model.parts);
  model.has_skeleton = false;
}

compute_model_bounds :: (model: *Model) {
  model.bounds = aabb_from_vertices(model.vertices);
  for * model.parts {
    it.bounds = aabb_from_vertices(array_view(model.vertices, it.first_vertex, it.vertex_count));
  }
}

aabb_from_vertices :: (vertices: [] Vertex_Model) -> Aabb {
  if !vertices.count return .{};

  first := vertices[0].position;
  box := Aabb.{.{first[0], first[1], first[2]}, .{first[0], first[1], first[2]}};
  for vertices {
    p := Vector3.{it.position[0], it.position[1], it.position[2]};
    box.min = min(box.min, p);
    box.max = max(box.max, p);
  }
  return box;
}

upload_all_models :: (r: *Renderer) -> bool {
  for * models {
    ok: bool;
    it.gpu, ok = create_model_mesh(r, it.vertices);
    if !ok {
      log_error("upload_all_models: can't upload model %.", it.id);
      destroy_all_gpu_models(r);
      return false;
    }
    log("Model % uploaded: % vertices.", it.id, it.gpu.vertex_count);
  }
  return true;
}

destroy_all_gpu_models :: (r: *Renderer) {
  for * models {
    if it.gpu.resource renderer_destroy_vertex_buffer(r, *it.gpu);
  }
}

Instance_Light :: struct {
  offset: Vector3;   // From the position of the instance.
  radius: float;
  color: Vector3;    // Linear, and can be brighter than 1.
  night_only: bool;  // Fades in at dusk and out at dawn.
}


Model_Instance :: struct {
  model: Model_Id;
  position: Vector3;
  pose: Pose;

  animation: Animation_Id;
  animation_time: float;
  animation_speed := 1.0;
  animation_playing: bool;

  part_matrices: [..] Matrix4;

  light: Instance_Light;
}

model_instances: [..] Model_Instance;

add_model_instance :: (model: Model_Id, position: Vector3) -> *Model_Instance {
  instance := array_add(*model_instances);
  instance.model = model;
  instance.position = position;
  if get_model(model).has_skeleton init_rest_pose(*instance.pose, get_model(model));
  update_part_matrices(instance);
  return instance;
}

free_model_instances :: () {
  for * model_instances {
    free_pose(*it.pose);
    array_reset(*it.part_matrices);
  }
  array_reset(*model_instances);
}

update_part_matrices :: (instance: *Model_Instance) {
  model := get_model(instance.model);
  if !model.has_skeleton return;

  array_resize(*instance.part_matrices, model.parts.count, initialize = false);
  compute_part_matrices(model, instance.pose, instance.part_matrices);
}

update_all_part_matrices :: () {
  for * model_instances update_part_matrices(it);
}

draw_model_instances :: (r: *Renderer, view_projection: Matrix4) {
  for model_instances {
    model := get_model(it.model);
    if !model.gpu.resource continue;

    model_to_world := make_translation_matrix4(it.position);
    texture := *get_texture(model.texture).gpu;

    if !model.has_skeleton || it.part_matrices.count != model.parts.count {
      draw_model_mesh(r, model.gpu, view_projection, model_to_world, texture);
      continue;
    }

    for part, part_index: model.parts {
      draw_model_mesh_range(r, model.gpu, part.first_vertex, part.vertex_count, view_projection, model_to_world * it.part_matrices[part_index], texture);
    }
  }
}


draw_model_shadows :: (r: *Renderer, sun_view_projection: Matrix4) {
  for model_instances {
    model := get_model(it.model);
    if !model.gpu.resource continue;

    model_to_sun := sun_view_projection * make_translation_matrix4(it.position);

    if !model.has_skeleton || it.part_matrices.count != model.parts.count {
      draw_model_shadow_range(r, model.gpu, 0, model.gpu.vertex_count, model_to_sun);
      continue;
    }

    for part, part_index: model.parts {
      draw_model_shadow_range(r, model.gpu, part.first_vertex, part.vertex_count, model_to_sun * it.part_matrices[part_index]);
    }
  }
}

load_model_from_obj :: (model: *Model, file: string) -> bool {
  text, read_ok := read_entire_file(file);
  if !read_ok {
    log_error("load_model_from_obj: can't read \"%\".", file);
    return false;
  }

  defer free(text);

  positions: [..] [3] float;
  uvs: [..] [2] float;
  defer array_reset(*positions);
  defer array_reset(*uvs);

  loaded := false;
  defer if !loaded {
    array_reset(*model.vertices);
    free_model_parts(model);
  }

  rest := text;
  line_number := 0;
  while rest {
    found, line, after := split_from_left(rest, #char "\n");
    rest = ifx found then after else "";
    line_number += 1;

    keyword, has_keyword := parse_token(*line);
    if !has_keyword continue;

    if keyword == "o" {
      name := trim(line);
      if !name {
        log_error("load_model_from_obj: \"%\" line %: part without a name.", file, line_number);
        return false;
      }

      array_add(*model.parts, .{name = copy_string(name), first_vertex = xx model.vertices.count});

    } else if keyword == "v" {
      p: [3] float;
      for 0..2 {
        value, ok := parse_float(*line);
        if !ok {
          log_error("load_model_from_obj: \"%\" line %: bad vertex position.", file, line_number);
          return false;
        }
        p[it] = value * model.scale;
      }

      array_add(*positions, p);
    } else if keyword == "vt" {
      uv: [2] float;
      for 0..1 {
        value, ok := parse_float(*line);
        if !ok {
          log_error("load_model_from_obj: \"%\" line %: bad texture coordinate.", file, line_number);
          return false;
        }
        uv[it] = value;
      }

      uv[1] = 1.0 - uv[1];
      array_add(*uvs, uv);

    } else if keyword == "f" {
      corners: [3] Obj_Corner;
      for 0..2 {
        corner, ok := parse_obj_corner(*line, positions.count, uvs.count);
        if !ok {
          log_error("load_model_from_obj: \"%\" line %: bad face corner.", file, line_number);
          return false;
        }
        corners[it] = corner;
      }

      _, has_more := parse_token(*line);
      if has_more {
        log_error("load_model_from_obj: \"%\" line %: face isn't a triangle; export with export_triangulated_mesh=True.", file, line_number);
        return false;
      }

      if !model.parts.count {
        array_add(*model.parts, .{name = copy_string(UNNAMED_MODEL_PART), first_vertex = xx model.vertices.count});
      }

      normal := face_normal(positions[corners[0].position],
                            positions[corners[1].position],
                            positions[corners[2].position]);
      for i: int.[0, 2, 1] {
        c := corners[i];
        uv := ifx c.uv >= 0 then uvs[c.uv] else .[0, 0];
        array_add(*model.vertices, .{positions[c.position], uv, normal});
      }

      model.parts[model.parts.count - 1].vertex_count += 3;
    }
  }

  if model.vertices.count == 0 {
    log_error("load_model_from_obj: \"%\" has no faces.", file);
    return false;
  }

  loaded = true;
  return true;
}

face_normal :: (a: [3] float, b: [3] float, c: [3] float) -> [3] float {
  edge1 := Vector3.{b[0] - a[0], b[1] - a[1], b[2] - a[2]};
  edge2 := Vector3.{c[0] - a[0], c[1] - a[1], c[2] - a[2]};
  n := normalize(cross(edge1, edge2));
  return .[n.x, n.y, n.z];
}

Obj_Corner :: struct {
  position: int;
  uv: int = -1;
}

parse_obj_corner :: (line: *string, position_count: int, uv_count: int) -> Obj_Corner, bool {
  token, has_token := parse_token(line);
  if !has_token return .{}, false;

  parts := split(token, #char "/",, temp);
  if parts.count > 3 return .{}, false;

  corner: Obj_Corner;
  ok: bool;
  corner.position, ok = parse_obj_index(parts[0], position_count);
  if !ok return .{}, false;

  if parts.count >= 2 && parts[1] {
    corner.uv, ok = parse_obj_index(parts[1], uv_count);
    if !ok return .{}, false;
  }
  return corner, true;
}

parse_obj_index :: (text: string, count: int) -> int, bool {
  index, ok, rest := string_to_int(text);
  if !ok || rest || index < 1 || index > count return -1, false;
  return index - 1, true;
}

#import "File";
#import "String";
#import "Random";
