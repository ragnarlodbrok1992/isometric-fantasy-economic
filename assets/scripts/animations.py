import sys
import bpy
import math
import argparse

from dataclasses import dataclass, field
from mathutils import Vector
from pathlib import Path
from typing import Any, Literal, TypeVar

# Blender doesn't put the script's folder on the import path.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from data.character import PARTS
from models import PARTS_BY_NAME, build_character_model

# Blender frames per second of animation time: key 0.25 is frame 6.
FPS = 24
ROOT_PART = PARTS[0].name
ROOT_OFFSET = "root_offset"

# Scene custom properties that keep the .anim settings Blender has no place for.
# Both can be changed in Properties > Scene > Custom Properties.
FILE_PROPERTY = "anim_file"
LOOP_PROPERTY = "anim_loop"

class AnimFileError(Exception):
    pass

T = TypeVar("T")

# fake-bpy-module's stubs don't let mypy iterate some Blender collections.
def items(collection: Any, item_type: type[T]) -> list[T]:
    return list(collection)

Vec3 = tuple[float, float, float]

@dataclass
class Key:
    time: float
    rotations: dict[str, Vec3] = field(default_factory=dict)  # Degrees, by part name.
    root_offset: Vec3 | None = None                          # Meters.

@dataclass
class Animation:
    duration: float
    loop: bool
    keys: list[Key]

# --- Reading .anim files -----------------------------------------------------
# The same format and checks as load_animation in src/game/assets/animations.jai.

# Exactly `count` (1 or 3) numbers; with 1, the other two are 0.
def parse_numbers(tokens: list[str], count: int) -> Vec3 | None:
    if len(tokens) != count:
        return None
    try:
        numbers = [float(t) for t in tokens] + [0.0, 0.0]
    except ValueError:
        return None
    return (numbers[0], numbers[1], numbers[2])

def read_anim(file_path: Path) -> Animation:
    try:
        text = file_path.read_text(encoding="utf-8")
    except OSError as error:
        raise AnimFileError(f"can't read {file_path}: {error.strerror}")

    def fail(line_number: int, message: str) -> AnimFileError:
        return AnimFileError(f"{file_path} line {line_number}: {message}")

    duration: float | None = None
    loop = False
    keys: list[Key] = []
    listed: set[str] = set()  # Parts (and root_offset) the current key lists itself.
    key_lines = 0

    for line_number, line in enumerate(text.splitlines(), start=1):
        tokens = line.split()
        if not tokens or tokens[0].startswith("#"):
            continue
        keyword, values = tokens[0], tokens[1:]

        if keyword == "duration":
            number = parse_numbers(values, 1)
            if number is None or number[0] <= 0:
                raise fail(line_number, 'expected "duration <seconds>", more than 0.')
            if duration is not None or keys:
                raise fail(line_number, "duration must come once, before the first key.")
            duration = number[0]

        elif keyword == "loop":
            if len(values) != 1 or values[0].lower() not in ("true", "false"):
                raise fail(line_number, 'expected "loop true" or "loop false".')
            if keys:
                raise fail(line_number, "loop must come before the first key.")
            loop = values[0].lower() == "true"

        elif keyword == "key":
            number = parse_numbers(values, 1)
            if number is None:
                raise fail(line_number, 'expected "key <seconds>".')
            if duration is None:
                raise fail(line_number, "duration must come before the first key.")
            time = number[0]
            if time < 0 or time > duration:
                raise fail(line_number, f"key time {time:g} is outside 0..{duration:g} (the duration).")
            if keys and time <= keys[-1].time:
                raise fail(line_number, f"key time {time:g} must be later than the key before it ({keys[-1].time:g}).")
            keys.append(Key(time))
            listed.clear()
            key_lines = 0

        else:
            if not keys:
                raise fail(line_number, f'"{keyword}" must be inside a key.')
            key = keys[-1]

            if keyword == "copy":
                number = parse_numbers(values, 1)
                if number is None:
                    raise fail(line_number, 'expected "copy <seconds>".')
                if key_lines:
                    raise fail(line_number, "copy must be the first line of its key.")
                source = next((k for k in keys[:-1] if k.time == number[0]), None)
                if source is None:
                    raise fail(line_number, f"there's no earlier key at {number[0]:g}.")
                key.rotations = dict(source.rotations)
                key.root_offset = source.root_offset

            elif keyword == ROOT_OFFSET:
                offset = parse_numbers(values, 3)
                if offset is None:
                    raise fail(line_number, 'expected "root_offset <x> <y> <z>".')
                if ROOT_OFFSET in listed:
                    raise fail(line_number, "root_offset is listed twice in this key.")
                listed.add(ROOT_OFFSET)
                key.root_offset = offset

            else:
                if keyword not in PARTS_BY_NAME:
                    raise fail(line_number, f'the character has no part "{keyword}".')
                angles = parse_numbers(values, 3)
                if angles is None:
                    raise fail(line_number, f'expected "{keyword} <rx> <ry> <rz>", in degrees.')
                if keyword in listed:
                    raise fail(line_number, f'part "{keyword}" is listed twice in this key.')
                listed.add(keyword)
                key.rotations[keyword] = angles

            key_lines += 1

    if duration is None or not keys:
        raise AnimFileError(f"{file_path} needs a duration and at least one key.")
    return Animation(duration, loop, keys)

# --- Import: .anim to keyframes ----------------------------------------------

def get_part_object(name: str) -> bpy.types.Object:
    for obj in items(bpy.data.objects, bpy.types.Object):
        if obj.name == name:
            return obj
    raise AnimFileError(f'the scene has no object "{name}"; it needs the character from models.py.')

def import_anim(file_path: Path) -> None:
    anim = read_anim(file_path)

    # A fresh character, with every part's origin on its joint and no rotations.
    build_character_model()
    scene = bpy.context.scene
    if scene is None:
        raise RuntimeError("No active scene.")

    frames = anim.duration * FPS
    if abs(frames - round(frames)) > 1e-4:
        print(f"Warning: duration {anim.duration:g} s isn't a whole number of frames at {FPS} fps; "
              f"--export will write {round(frames) / FPS:g} s.")
    scene.render.fps = FPS
    scene.render.fps_base = 1.0
    scene.frame_start = 0
    scene.frame_end = round(frames)
    scene[FILE_PROPERTY] = str(file_path.resolve())
    scene[LOOP_PROPERTY] = anim.loop

    root = get_part_object(ROOT_PART)
    root_pivot = Vector(PARTS_BY_NAME[ROOT_PART].pivot)
    for key in anim.keys:
        frame = key.time * FPS
        for name, angles in key.rotations.items():
            obj = get_part_object(name)
            obj.rotation_mode = "XYZ"  # X first, then Y, then Z, as in the engine.
            obj.rotation_euler = [math.radians(a) for a in angles]
            obj.keyframe_insert("rotation_euler", frame=frame)
        if key.root_offset is not None:
            root.location = root_pivot + Vector(key.root_offset)
            root.keyframe_insert("location", frame=frame)

    # The engine goes in a straight line from key to key.
    for obj in items(bpy.data.objects, bpy.types.Object):
        for curve in object_fcurves(obj):
            for point in items(curve.keyframe_points, bpy.types.Keyframe):
                point.interpolation = "LINEAR"

    scene.frame_set(0)
    print(f"Imported: {file_path} ({len(anim.keys)} keys, {anim.duration:g} s, "
          f"{'loop' if anim.loop else 'once'}, frames 0-{scene.frame_end} at {FPS} fps)")

# --- Export: keyframes to .anim ----------------------------------------------

# The F-Curves of the object's own action (Blender 5: the channelbag of its slot).
def object_fcurves(obj: bpy.types.Object) -> list[bpy.types.FCurve]:
    data = obj.animation_data
    if data is None or data.action is None or data.action_slot is None:
        return []
    for layer in items(data.action.layers, bpy.types.ActionLayer):
        for strip in items(layer.strips, bpy.types.ActionStrip):
            if isinstance(strip, bpy.types.ActionKeyframeStrip):
                bag = strip.channelbag(data.action_slot)
                if bag is not None:
                    return items(bag.fcurves, bpy.types.FCurve)
    return []

def format_number(value: float, decimals: int) -> str:
    text = f"{value:.{decimals}f}".rstrip("0").rstrip(".")
    return "0" if text in ("", "-0") else text

def format_line(name: str, values: Vec3, decimals: int) -> str:
    return f"  {name:<12}" + " ".join(format_number(v, decimals) for v in values)

def export_anim(file_path: Path, bake_step: int) -> None:
    scene = bpy.context.scene
    if scene is None:
        raise RuntimeError("No active scene.")
    fps = scene.render.fps / scene.render.fps_base
    start, end = scene.frame_start, scene.frame_end
    if end <= start:
        raise AnimFileError(f"the scene's frame range {start}-{end} must be longer than one frame.")
    loop = bool(scene.get(LOOP_PROPERTY, False))

    # The parts with rotation keys, in skeleton order, and the frames of their keys.
    rotation_frames: dict[str, set[float]] = {}
    root_frames: set[float] = set()
    curved = False
    for part in PARTS:
        obj = get_part_object(part.name)
        for curve in object_fcurves(obj):
            if curve.data_path == "rotation_euler":
                frames = rotation_frames.setdefault(part.name, set())
            elif curve.data_path == "location" and part.name == ROOT_PART:
                frames = root_frames
            else:
                print(f"Warning: {part.name}.{curve.data_path} is animated, but .anim files can't hold it.")
                continue
            for point in items(curve.keyframe_points, bpy.types.Keyframe):
                frames.add(round(point.co.x, 4))
                curved = curved or point.interpolation != "LINEAR"
        if part.name in rotation_frames and obj.rotation_mode != "XYZ":
            raise AnimFileError(f"{part.name} has rotation mode {obj.rotation_mode}; .anim needs XYZ Euler.")

    if not rotation_frames and not root_frames:
        raise AnimFileError("no part has rotation keys and the root has no location keys.")

    all_frames = set(root_frames).union(*rotation_frames.values())
    outside = [f for f in all_frames if f < start or f > end]
    if outside and not bake_step:
        raise AnimFileError(f"keys at frames {sorted(outside)} are outside the frame range {start}-{end}.")
    if curved and not bake_step:
        print("Warning: some keys don't use linear interpolation, but the engine does. "
              "Use --bake to write what Blender shows.")

    if bake_step:
        key_frames = sorted({float(f) for f in range(start, end, bake_step)} | {float(end)})
    else:
        key_frames = sorted(all_frames)

    root_pivot = Vector(PARTS_BY_NAME[ROOT_PART].pivot)
    lines = [
        "# Written by animations.py from Blender"
        + (f", baked every {bake_step} frame(s)." if bake_step else "."),
        f"duration {format_number((end - start) / fps, 4)}",
        f"loop {'true' if loop else 'false'}",
    ]
    for frame in key_frames:
        scene.frame_set(int(frame), subframe=frame - int(frame))
        lines.append("")
        lines.append(f"key {format_number((frame - start) / fps, 4)}")
        if root_frames and (bake_step or frame in root_frames):
            offset = get_part_object(ROOT_PART).location - root_pivot
            lines.append(format_line(ROOT_OFFSET, (offset.x, offset.y, offset.z), 4))
        for name, frames in rotation_frames.items():
            if bake_step or frame in frames:
                rotation = get_part_object(name).rotation_euler
                angles = (math.degrees(rotation.x), math.degrees(rotation.y), math.degrees(rotation.z))
                lines.append(format_line(name, angles, 3))

    file_path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"Exported: {file_path} ({len(key_frames)} keys, {len(rotation_frames)} animated parts)")

OperatorResult = set[Literal["RUNNING_MODAL", "CANCELLED", "FINISHED", "PASS_THROUGH", "INTERFACE"]]

# File > Export > Character animation (.anim), while Blender runs after --import.
class EXPORT_SCENE_OT_anim(bpy.types.Operator):
    """Write the character's keyframes to an .anim file"""
    bl_idname = "export_scene.anim"
    bl_label = "Export .anim"

    filepath: bpy.props.StringProperty(subtype="FILE_PATH")  # type: ignore[valid-type]
    filter_glob: bpy.props.StringProperty(default="*.anim", options={"HIDDEN"})  # type: ignore[valid-type]
    bake_step: bpy.props.IntProperty(  # type: ignore[valid-type]
        name="Bake step",
        description="0: write the keyframes only. More: write a key every this many frames",
        default=0, min=0)

    # Opens the file browser, at the file the animation was imported from.
    def invoke(self, context: bpy.types.Context, event: bpy.types.Event) -> OperatorResult:
        if context.window_manager is None:
            return {"CANCELLED"}
        if not self.filepath:
            self.filepath = "animation.anim"
        context.window_manager.fileselect_add(self)
        return {"RUNNING_MODAL"}

    def execute(self, context: bpy.types.Context) -> OperatorResult:
        try:
            export_anim(Path(self.filepath), self.bake_step)
        except AnimFileError as error:
            self.report({"ERROR"}, str(error))
            return {"CANCELLED"}
        self.report({"INFO"}, f"Exported {self.filepath}")
        return {"FINISHED"}

def export_menu_entry(self: bpy.types.Menu, context: bpy.types.Context) -> None:
    if self.layout is None:
        return
    properties = self.layout.operator(EXPORT_SCENE_OT_anim.bl_idname, text="Character animation (.anim)")
    # Suggests the file the animation was imported from.
    scene = context.scene
    imported = scene.get(FILE_PROPERTY) if scene is not None else None
    if imported is not None:
        properties.filepath = str(imported)

def register_export_menu() -> None:
    bpy.utils.register_class(EXPORT_SCENE_OT_anim)
    bpy.types.TOPBAR_MT_file_export.append(export_menu_entry)

# Assumption - running this from repository root directory
# How to check with mypy:
# mypy --strict assets\scripts\animations.py
# Edit an animation in Blender (save with File > Export > Character animation):
# blender --factory-startup --python assets\scripts\animations.py -- --import assets\animations\character\walk.anim
# Export from a saved .blend file, optionally baked every 2 frames:
# blender --background walk.blend --python assets\scripts\animations.py -- --export assets\animations\character\walk.anim --bake 2
# Import and export at once (rewrites the file in the exporter's layout):
# blender --background --factory-startup --python assets\scripts\animations.py -- --import a.anim --export b.anim
if __name__ == "__main__":
    print("Animations script.")

    # Blender ignores all script options after '--', those are ours arguments
    script_argv: list[str] = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    parser = argparse.ArgumentParser(prog="animations.py",
                                     description="Moves .anim files into and out of Blender.")
    parser.add_argument("--import", dest="import_file", type=Path, metavar="FILE",
                        help="build the character and key it from this .anim file")
    parser.add_argument("--export", dest="export_file", type=Path, metavar="FILE",
                        help="write the character's keyframes to this .anim file")
    parser.add_argument("--bake", type=int, default=0, metavar="STEP",
                        help="with --export: write a key every STEP frames instead of the keyframes")
    args = parser.parse_args(script_argv)
    if args.import_file is None and args.export_file is None:
        parser.error("give --import, --export or both.")
    if args.bake < 0:
        parser.error("--bake must be 0 or more.")

    try:
        if args.import_file is not None:
            import_anim(args.import_file)
        if args.export_file is not None:
            export_anim(args.export_file, args.bake)
    except AnimFileError as error:
        print(f"Error: {error}")
        if bpy.app.background:
            sys.exit(1)

    if not bpy.app.background:
        register_export_menu()
        print("Export with File > Export > Character animation (.anim).")
