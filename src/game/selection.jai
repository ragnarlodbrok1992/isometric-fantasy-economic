Selection_Kind :: enum u8 {
  NONE;
  TILE;
  MODEL;
}

Selection :: struct {
  kind: Selection_Kind;
  index: int = -1;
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
  if ok {
    point, t, hit := ray_hit_ground(origin, direction);
    if hit && t <= 1 {
      index := tile_index_at(world_to_tile(point));
      if index >= 0 {
        selection = .{kind = .TILE, index = index};
        tile := tiles[index];
        console_log(tprint("Selected tile % at (%, %), texture %.", tile.id, tile.grid_pos.x, tile.grid_pos.y, tile.texture));
        return;
      }
    }
  }

  if selection.kind != .NONE console_log("Selection cleared.");
  selection_clear();
}

#scope_file

selection_press_valid: bool;
selection_press_x: float;
selection_press_y: float;
