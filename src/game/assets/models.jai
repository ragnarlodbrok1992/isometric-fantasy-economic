// Models
models := Model.[
  .{id = .HELLO_WORLD_CUBE, file = "models/hello_world_cube.obj", scale = 0.5},
];

Model_Id :: enum {
  HELLO_WORLD_CUBE;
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
  vertices: [..] Vertex_World;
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
    it.gpu, ok = create_world_mesh(r, it.vertices);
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
    draw_world_mesh(r, model.gpu, model_view_projection);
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
  colors: [..] [3] float;
  defer array_reset(*positions);
  defer array_reset(*colors);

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
      array_add(*colors, .[random_get_zero_to_one(), random_get_zero_to_one(), random_get_zero_to_one()]);

    } else if keyword == "f" {
      corners: [3] int;
      for 0..2 {
        index, ok := parse_int(*line);
        if !ok || index < 1 || index > positions.count {
          log_error("load_model_from_obj: \"%\" line %: bad face index.", file, line_number);
          return false;
        }
        corners[it] = index - 1;
      }

      _, has_more := parse_token(*line);
      if has_more {
        log_error("load_model_from_obj: \"%\" line %: face isn't a triangle; export with export_triangulated_mesh=True.", file, line_number);
        return false;
      }

      for i: int.[0, 2, 1] {
        c := corners[i];
        array_add(*model.vertices, .{positions[c], colors[c]});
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

#import "File";
#import "String";
#import "Random";
