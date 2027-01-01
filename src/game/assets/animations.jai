// Animations (.anim): keyframed poses of a model with a skeleton, as text.
//
//   duration <seconds>          Required, before the first key.
//   loop <true or false>        Optional; false if missing.
//   key <seconds>               Starts a key. Times go up, from 0 to duration.
//     <part> <rx> <ry> <rz>     Rotation of a part in degrees: X first, then Y,
//                               then Z, in the parent's rest-pose axes.
//     root_offset <x> <y> <z>   Offset of the root part (pelvis) in meters.
//     copy <seconds>            Copies an earlier key. Must be the key's first
//                               line; lines after it replace copied values.
//
// Lines starting with # are comments; indentation doesn't matter. Each part (and
// root_offset) gets its own track with a key for every `key` that lists it, so
// a part can have fewer keys than the animation. A part no key lists stays at rest.

animations := Animation.[
  .{id = .WALK, file = "animations/character/walk.anim", model = .CHARACTER},
  .{id = .WALK_PLANTED, file = "animations/character/new_lowpoly_guy_walk_planted.anim", model = .LOW_POLY_GUY},
];

Animation_Id :: enum {
  WALK;
  WALK_PLANTED;
}

#assert animations.count == enum_highest_value(Animation_Id) + 1 "animations needs one entry per Animation_Id.";

#run {
  for animations assert(cast(int) it.id == it_index, "animations[%] has id %; entries must be in enum order.", it_index, it.id);
}

Animation :: struct {
  id: Animation_Id;
  file: string;
  model: Model_Id;  // The model whose skeleton the part names refer to.

  duration: float;
  loop: bool;
  key_count: int;
  part_tracks: [..] [..] Rotation_Key;  // One per model part, in part order; empty: the part stays at rest.
  root_offset_track: [..] Offset_Key;   // Empty: no offset.
}

Rotation_Key :: struct {
  time: float;
  rotation: Quaternion;
}

Offset_Key :: struct {
  time: float;
  offset: Vector3;
}

get_animation :: (id: Animation_Id) -> *Animation {
  return *animations[id];
}

load_all_animations :: () -> bool {
  for * animations {
    if !load_animation(it, assets_path(it.file)) {
      free_all_animations();
      return false;
    }
    log_animation_loaded(it);
  }
  return true;
}

reload_all_animations :: () -> failed: int {
  failed := 0;
  for * animations {
    fresh: Animation;
    fresh.id = it.id;
    fresh.file = it.file;
    fresh.model = it.model;
    if !load_animation(*fresh, assets_path(it.file)) {
      failed += 1;
      continue;
    }

    free_animation(it);
    it.* = fresh;
    log_animation_loaded(it);
  }

  for * model_instances {
    if !it.animation_playing continue;
    anim := get_animation(it.animation);
    it.animation_time = min(it.animation_time, anim.duration);
    sample_animation(anim, it.animation_time, *it.pose);
  }
  return failed;
}

log_animation_loaded :: (anim: *Animation) {
  animated_parts := 0;
  for anim.part_tracks if it.count animated_parts += 1;
  log("Animation % loaded: % s, %, % keys, %animated parts%.", anim.id, anim.duration, ifx anim.loop then "loop" else "once", anim.key_count, animated_parts, ifx anim.root_offset_track.count then", root offset" else "");
}

free_all_animations :: () {
  for * animations free_animation(it);
}

free_animation :: (anim: *Animation) {
  for * anim.part_tracks array_reset(it);
  array_reset(*anim.part_tracks);
  array_reset(*anim.root_offset_track);
  anim.duration = 0;
  anim.loop = false;
  anim.key_count = 0;
}

load_animation :: (anim: *Animation, file: string) -> bool {
  model := get_model(anim.model);
  if !model.has_skeleton {
    log_error("load_animation: \"%\": model % has no skeleton.", file, anim.model);
    return false;
  }

  text, read_ok := read_entire_file(file);
  if !read_ok {
    log_error("load_animation: can't read \"%\".", file);
    return false;
  }

  defer free(text);

  loaded := false;
  defer if !loaded free_animation(anim);

  array_resize(*anim.part_tracks, model.parts.count);

  key_times: [..] float;
  key_times.allocator = temp;
  key_time: float;
  key_lines := 0;                                       // Lines in the current key so far.
  listed := NewArray(model.parts.count, bool,, temp);  // Parts the current key lists itself.
  root_listed := false;
  has_duration := false;

  rest := text;
  line_number := 0;
  while rest {
    found, line, after := split_from_left(rest, #char "\n");
    rest = ifx found then after else "";
    line_number += 1;

    keyword, has_keyword := parse_token(*line);
    if !has_keyword || keyword[0] == #char "#" continue;

    if keyword == "duration" {
      value, ok := parse_float(*line);
      if !ok || !at_line_end(line) || value <= 0 return animation_error(file, line_number, "expected \"duration <seconds>\", more than 0.");
      if has_duration || key_times.count return animation_error(file, line_number, "duration must come once, before the first key.");
      anim.duration = value;
      has_duration = true;

    } else if keyword == "loop" {
      value, ok := parse_bool(*line);
      if !ok || !at_line_end(line) return animation_error(file, line_number, "expected \"loop true\" or \"loop false\".");
      if key_times.count return animation_error(file, line_number, "loop must come before the first key.");
      anim.loop = value;

    } else if keyword == "key" {
      value, ok := parse_float(*line);
      if !ok || !at_line_end(line) return animation_error(file, line_number, "expected \"key <seconds>\".");
      if !has_duration return animation_error(file, line_number, "duration must come before the first key.");
      if value < 0 || value > anim.duration return animation_error(file, line_number, "key time % is outside 0..% (the duration).", value, anim.duration);
      if key_times.count && value <= key_time return animation_error(file, line_number, "key time % must be later than the key before it (%).", value, key_time);

      key_time = value;
      array_add(*key_times, value);
      anim.key_count += 1;
      key_lines = 0;
      for * listed it.* = false;
      root_listed = false;

    } else {
      if !key_times.count return animation_error(file, line_number, "\"%\" must be inside a key.", keyword);

      if keyword == "copy" {
        source, ok := parse_float(*line);
        if !ok || !at_line_end(line) return animation_error(file, line_number, "expected \"copy <seconds>\".");
        if key_lines return animation_error(file, line_number, "copy must be the first line of its key.");
        if source == key_time || !array_find(key_times, source) return animation_error(file, line_number, "there's no earlier key at %.", source);

        for * track: anim.part_tracks {
          for track.* if it.time == source { array_add(track, .{key_time, it.rotation}); break; }
        }

        for anim.root_offset_track if it.time == source { array_add(*anim.root_offset_track, .{key_time, it.offset}); break; }

      } else if keyword == "root_offset" {
        offset, ok := parse_vector3(*line);
        if !ok return animation_error(file, line_number, "expected \"root_offset <x> <y> <z>\".");
        if root_listed return animation_error(file, line_number, "root_offset is listed twice in this key.");
        root_listed = true;
        set_track_key(*anim.root_offset_track, .{key_time, offset * model.scale});

      } else {
        index := find_model_part(model, keyword);
        if index < 0 return animation_error(file, line_number, "model % has no part \"%\".", anim.model, keyword);

        angles, ok := parse_vector3(*line);
        if !ok return animation_error(file, line_number, "expected \"% <rx> <ry> <rz>\", in degrees.", keyword);
        if listed[index] return animation_error(file, line_number, "part \"%\" is listed twice in this key.", keyword);
        listed[index] = true;
        set_track_key(*anim.part_tracks[index], .{key_time, quaternion_from_euler_degrees(angles.x, angles.y, angles.z)});
      }

      key_lines += 1;
    }
  }

  if !has_duration || !key_times.count {
    log_error("load_animation: \"%\" needs a duration and at least one key.", file);
    return false;
  }

  loaded = true;
  return true;
}

// Logs a load_animation error with the file and line; returns false to pass on.
animation_error :: (file: string, line_number: int, format: string, args: .. Any) -> bool {
  log_error("load_animation: \"%\" line %: %", file, line_number, tprint(format, ..args));
  return false;
}

// Adds a key at the end of a track. A key at the same time can only be one made
// by `copy`, so it's replaced.
set_track_key :: (track: *[..] $Key, key: Key) {
  if track.count && track.*[track.count - 1].time == key.time {
    track.*[track.count - 1] = key;
  } else {
    array_add(track, key);
  }
}

parse_vector3 :: (line: *string) -> Vector3, bool {
  v: Vector3;
  for 0..2 {
    value, ok := parse_float(line);
    if !ok return .{}, false;
    v.component[it] = value;
  }
  return v, at_line_end(line.*);
}

at_line_end :: (line: string) -> bool {
  _, has_more := parse_token(*line);
  return !has_more;
}
