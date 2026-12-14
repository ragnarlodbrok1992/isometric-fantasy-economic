// Models
models := Model.[
  .{id = .HELLO_WORLD_CUBE, file = "models/hello_world_cube.obj", scale = 0.5, texture = .CUBE_DEBUG},
  .{id = .GRASS_DIRT_CUBE,  file = "models/hello_world_cube.obj", scale = 0.5, texture = .CUBE_GRASS_DIRT},
  .{id = .CHARACTER,        file = "models/character_model.obj",  scale = 1.0, texture = .CHARACTER},
];

Model_Id :: enum {
  HELLO_WORLD_CUBE;
  GRASS_DIRT_CUBE;
  CHARACTER;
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
  vertices: [..] Vertex_Model;
  gpu: Vertex_Buffer;
}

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
    log("Model % loaded: % triangles.", it.id, it.vertices.count / 3);
  }
  return true;
}

free_all_models :: () {
  for * models array_reset(*it.vertices);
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

Model_Instance :: struct {
  model: Model_Id;
  position: Vector3;
}

model_instances: [..] Model_Instance;

add_model_instance :: (model: Model_Id, position: Vector3) -> *Model_Instance {
  instance := array_add(*model_instances);
  instance.model = model;
  instance.position = position;
  return instance;
}

free_model_instances :: () {
  array_reset(*model_instances);
}

draw_model_instances :: (r: *Renderer, view_projection: Matrix4) {
  for model_instances {
    model := get_model(it.model);
    if !model.gpu.resource continue;

    model_view_projection := view_projection * make_translation_matrix4(it.position);
    draw_model_mesh(r, model.gpu, model_view_projection, *get_texture(model.texture).gpu);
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
  defer if !loaded array_reset(*model.vertices);

  rest := text;
  line_number := 0;
  while rest {
    found, line, after := split_from_left(rest, #char "\n");
    rest = ifx found then after else "";
    line_number += 1;

    keyword, has_keyword := parse_token(*line);
    if !has_keyword continue;

    if keyword == "v" {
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

      for i: int.[0, 2, 1] {
        c := corners[i];
        uv := ifx c.uv >= 0 then uvs[c.uv] else .[0, 0];
        array_add(*model.vertices, .{positions[c.position], uv});
      }
    }
  }

  if model.vertices.count == 0 {
    log_error("load_model_from_obj: \"%\" has no faces.", file);
    return false;
  }

  loaded = true;
  return true;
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
