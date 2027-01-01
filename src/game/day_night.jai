DAY_LENGTH_SECONDS :: 120.0;  // Real seconds per game day.

day_time := 10.0;  // In hours, 0 to 24.
day_time_running := true;

SUN_NOON      :: Vector3.{0.90, 0.84, 0.72};
SUN_LOW       :: Vector3.{1.00, 0.45, 0.18};
MOON          :: Vector3.{0.10, 0.14, 0.26};
SKY_DAY       :: Vector3.{0.32, 0.38, 0.48};
SKY_NIGHT     :: Vector3.{0.035, 0.05, 0.11};
GROUND_DAY    :: Vector3.{0.16, 0.13, 0.10};
GROUND_NIGHT  :: Vector3.{0.015, 0.015, 0.03};
BACKGROUND_DAY   :: Vector3.{0.10, 0.20, 0.40};
BACKGROUND_NIGHT :: Vector3.{0.005, 0.01, 0.03};

background_color := float.[0, 0, 0, 1];
night_strength := 0.0;

update_day_night :: (dt: float) {
  if day_time_running day_time = fmod_cycling(day_time + dt * 24 / DAY_LENGTH_SECONDS, 24);

  // The sun rises in the east at 6, is highest at 12 and sets in the west at 18.
  angle := (day_time - 6) / 12 * PI;
  height := sin(angle);  // 1 at noon, 0 at sunrise and sunset, -1 at midnight.

  // The moon is opposite the sun. Both fade out at the horizon, which hides the switch.
  is_day := height >= 0;
  side := ifx is_day then 1.0 else -1.0;
  lighting.to_sun = COMPASS_WORLD_EAST * (cos(angle) * side) - COMPASS_WORLD_NORTH * 0.5 + WORLD_UP * (height * side);

  strength := smooth_step(0, 0.25, height * side);
  if is_day {
    lighting.sun_color = lerp(SUN_LOW, SUN_NOON, smooth_step(0.1, 0.6, height)) * strength;
  } else {
    lighting.sun_color = MOON * strength;
  }

  daylight := smooth_step(-0.2, 0.3, height);
  night_strength = 1 - daylight;
  lighting.sky_color = lerp(SKY_NIGHT, SKY_DAY, daylight);
  lighting.ground_color = lerp(GROUND_NIGHT, GROUND_DAY, daylight);

  background := lerp(BACKGROUND_NIGHT, BACKGROUND_DAY, daylight);
  background_color = .[background.x, background.y, background.z, 1];
}

// 0 below `low`, 1 above `high`, and a smooth curve in between.
smooth_step :: (low: float, high: float, value: float) -> float {
  t := clamp((value - low) / (high - low), 0, 1);
  return t * t * (3 - 2 * t);
}

console_time :: (args: string) {
  rest := args;
  word, has_word := parse_token(*rest);
  if has_word && at_line_end(rest) {
    if word == "stop" { day_time_running = false; return; }
    if word == "run"  { day_time_running = true;  return; }

    hour, ok := parse_float(*word);
    if ok && at_line_end(word) && hour >= 0 && hour <= 24 {
      day_time = hour;
      return;
    }
  }

  console_log("usage: time <0 to 24> | time stop | time run");
  console_log(tprint("The time is %.", FormatFloat.{value = day_time, trailing_width = 1}));
}
