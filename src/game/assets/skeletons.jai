// Skeleton files (.skel): the parent and pivot of every part of a model, written
// next to the model's .obj by assets/scripts/models.py. One line per part:
//
//   part <name> <parent, or - for none> <pivot x> <pivot y> <pivot z>
//
// Names match the .obj's `o` objects. Pivots are model-space joint positions,
// scaled like the model. Lines starting with # are comments.

load_skeleton :: (model: *Model, file: string) -> bool {
  text, read_ok := read_entire_file(file);
  if !read_ok {
    log_error("load_skeleton: can't read \"%\".", file);
    return false;
  }

  defer free(text);

  for model.parts {
    for other: array_view(model.parts, 0, it_index) {
      if other.name == it.name {
        log_error("load_skeleton: model % has two parts named \"%\"; part names must be unique.", model.id, it.name);
        return false;
      }
    }
  }

  listed := NewArray(model.parts.count, bool,, temp);

  rest := text;
  line_number := 0;
  while rest {
    found, line, after := split_from_left(rest, #char "\n");
    rest = ifx found then after else "";
    line_number += 1;

    keyword, has_keyword := parse_token(*line);
    if !has_keyword || keyword[0] == #char "#" continue;

    if keyword != "part" {
      log_error("load_skeleton: \"%\" line %: unknown keyword \"%\".", file, line_number, keyword);
      return false;
    }

    name, has_name := parse_token(*line);
    parent_name, has_parent := parse_token(*line);
    pivot: Vector3;
    pivot_ok := true;
    for 0..2 {
      value, ok := parse_float(*line);
      pivot_ok &&= ok;
      pivot.component[it] = value * model.scale;
    }

    _, has_more := parse_token(*line);
    if !has_name || !has_parent || !pivot_ok || has_more {
      log_error("load_skeleton: \"%\" line %: expected \"part <name> <parent or -> <x> <y> <z>\".", file, line_number);
      return false;
    }

    index := find_model_part(model, name);
    if index < 0 {
      log_error("load_skeleton: \"%\" line %: model % has no part \"%\".", file, line_number, model.id, name);
      return false;
    }

    if listed[index] {
      log_error("load_skeleton: \"%\" line %: part \"%\" is listed twice.", file, line_number, name);
      return false;
    }

    parent := -1;
    if parent_name != "-" {
      parent = find_model_part(model, parent_name);
      if parent < 0 {
        log_error("load_skeleton: \"%\" line %: parent \"%\" isn't a part of model %.", file, line_number, parent_name, model.id);
        return false;
      }

      // Parents are posed before their children, in the model's part order.
      if parent >= index {
        log_error("load_skeleton: \"%\" line %: parent \"%\" must come before \"%\" in the model's .obj.", file, line_number, parent_name, name);
        return false;
      }
    }

    listed[index] = true;
    model.parts[index].parent = parent;
    model.parts[index].pivot = pivot;
  }

  for listed {
    if !it {
      log_error("load_skeleton: \"%\" has no line for part \"%\".", file, model.parts[it_index].name);
      return false;
    }
  }

  model.has_skeleton = true;
  return true;
}

find_model_part :: (model: *Model, name: string) -> int {
  for model.parts if it.name == name return it_index;
  return -1;
}
