// Poses of models with a skeleton (see game/assets/skeletons.jai).
//
// Each part has a rotation around its pivot, in its parent's axes: when a
// parent turns, its children turn with it. A root part (no parent) uses model
// axes and can also be moved by root_offset. In the rest pose every rotation is
// the identity, and the model looks exactly like its .obj.

Pose :: struct {
  rotations: [..] Quaternion;
  root_offset: Vector3;
}

// Makes `pose` the rest pose of `model`, with one rotation per part.
init_rest_pose :: (pose: *Pose, model: *Model) {
  array_resize(*pose.rotations, model.parts.count, initialize = false);
  for * pose.rotations it.* = .{};
  pose.root_offset = .{};
}

free_pose :: (pose: *Pose) {
  array_reset(*pose.rotations);
}

set_part_rotation :: (pose: *Pose, model: *Model, part_name: string, rotation: Quaternion) -> bool {
  index := find_model_part(model, part_name);
  if index < 0 {
    log_error("set_part_rotation: model % has no part \"%\".", model.id, part_name);
    return false;
  }

  pose.rotations[index] = rotation;
  return true;
}

// Rotation from angles in degrees around the X, Y and Z axes, applied in that
// order: X first, then Y, then Z (Blender's 'XYZ' rotation mode).
quaternion_from_euler_degrees :: (x: float, y: float, z: float) -> Quaternion {
  qx, qy, qz: Quaternion;
  set_from_axis_and_angle(*qx, .{1, 0, 0}, x * PI / 180);
  set_from_axis_and_angle(*qy, .{0, 1, 0}, y * PI / 180);
  set_from_axis_and_angle(*qz, .{0, 0, 1}, z * PI / 180);
  return qz * qy * qx;
}

// Fills `matrices` (one per part) with each part's model-space transform for
// `pose`: final = parent_final * T(pivot) * R * T(-pivot). Parents always come
// before their children in the part order, so one pass is enough.
compute_part_matrices :: (model: *Model, pose: Pose, matrices: [] Matrix4) {
  assert(model.has_skeleton, "compute_part_matrices: model % has no skeleton.", model.id);
  assert(pose.rotations.count == model.parts.count && matrices.count == model.parts.count,
         "compute_part_matrices: model % has % parts, got % rotations and % matrices.",
         model.id, model.parts.count, pose.rotations.count, matrices.count);

  for model.parts {
    pivot := it.pivot;
    if it.parent < 0 pivot += pose.root_offset;

    local := make_translation_matrix4(pivot) * rotation_matrix(Matrix4, pose.rotations[it_index]) * make_translation_matrix4(-it.pivot);
    matrices[it_index] = ifx it.parent >= 0 then matrices[it.parent] * local else local;
  }
}

sample_animation :: (anim: *Animation, time: float, pose: *Pose) {
  assert(pose.rotations.count == anim.part_tracks.count,
    "sample_animation: animation % has % part tracks, the pose has % rotations.", anim.id, anim.part_tracks.count, pose.rotations.count);

  for track, part_index: anim.part_tracks {
    if !track.count {
      pose.rotations[part_index] = .{};
      continue;
    }

    a, b, fraction := find_track_span(track, time, anim.duration, anim.loop);
    start := track[a].rotation;
    end := track[b].rotation;
    if dot_product(start, end) < 0 end = end * -1.0;
    pose.rotations[part_index] = slerp(start, end, fraction);
  }

  pose.root_offset = .{};
  if anim.root_offset_track.count {
    a, b, fraction := find_track_span(anim.root_offset_track, time, anim.duration, anim.loop);
    pose.root_offset = lerp(anim.root_offset_track[a].offset, anim.root_offset_track[b].offset, fraction);
  }
}

find_track_span :: (track: [] $Key, time: float, duration: float, loop: bool) -> a: int, b: int, fraction: float {
  first := 0;
  last := track.count - 1;

  if time < track[first].time || time >= track[last].time {
    if !loop || last == first {
      nearest := ifx time < track[first].time then first else last;
      return nearest, nearest, 0;
    }

    gap := track[first].time + duration - track[last].time;
    since_last := ifx time >= track[last].time then time - track[last].time else time + duration - track[last].time;
    return last, first, ifx gap > 0 then since_last / gap else 0.0;
  }

  for 0..last -1 {
    if time < track[it + 1].time {
      return it, it + 1, (time - track[it].time) / (track[it + 1].time - track[it].time);
    }
  }
  
  return last, last, 0;
}

play_animation :: (instance: *Model_Instance, id: Animation_Id, speed := 1.0) -> bool {
  anim := get_animation(id);
  if anim.model != instance.model {
    log_error("play_animation: animation % is for model %, not %.", id, anim.model, instance.model);
    return false;
  }

  instance.animation = id;
  instance.animation_time = ifx speed < 0 then anim.duration else 0.0;
  instance.animation_speed = speed;
  instance.animation_playing = true;
  sample_animation(anim, instance.animation_time, *instance.pose);
  return true;
}

stop_animation :: (instance: *Model_Instance) {
  instance.animation_playing = false;
  init_rest_pose(*instance.pose, get_model(instance.model));
}

update_animations :: (dt: float) {
  for * model_instances {
    if !it.animation_playing continue;

    anim := get_animation(it.animation);
    it.animation_time += dt * it.animation_speed;

    if anim.loop {
      it.animation_time = fmod_cycling(it.animation_time, anim.duration);
    } else if it.animation_time >= anim.duration || it.animation_time <= 0 {
      it.animation_time = clamp(it.animation_time, 0, anim.duration);
      it.animation_playing = false;
    }

    sample_animation(anim, it.animation_time, *it.pose);
  }
}

console_anim :: (args: string) {
  rest := args;
  word, has_word := parse_token(*rest);
  if !has_word || !at_line_end(rest) {
    console_log("usage: anim <name> | anim stop | anim reload");
    console_log(tprint("animations: %", join(..enum_names(Animation_Id), ", ",, temp)));
    return;
  }

  if word == "reload" {
    failed := reload_all_animations();
    if failed console_log(tprint("% animations(s) failed to reload and kept their old version.", failed));
    return;
  }

  if word == "stop" {
    stopped := 0;
    for * model_instances {
      if !it.animation_playing continue;
      stop_animation(it);
      stopped += 1;
    }
    console_log(tprint("Stopped % instance(s).", stopped));
    return;
  }

  id, found := find_animation_id(word);
  if !found {
    console_log(tprint("No animation \"%\". Animations: %", word, join(..enum_names(Animation_Id), ", ",, temp)));
    return;
  }

  started := 0;
  for * model_instances {
    if it.model != get_animation(id).model continue;
    play_animation(it, id);
    started += 1;
  }
  console_log(tprint("Playing % on % instance(s).", id, started));
}

find_animation_id :: (name: string) -> Animation_Id, bool {
  values := enum_values_as_s64(Animation_Id);
  for enum_names(Animation_Id) {
    if equal_nocase(it, name) return cast(Animation_Id) values[it_index], true;
  }
  return .WALK, false;
}
