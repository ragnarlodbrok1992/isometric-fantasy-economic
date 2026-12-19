import sys
import bpy
import math
import argparse

from collections.abc import Callable
from enum import Enum, auto
from mathutils import Vector
from pathlib import Path
from typing import TypeVar

# Blender doesn't put the script's folder on the import path.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from data.character import PARTS, TEXTURE_WIDTH, TEXTURE_HEIGHT, Part, atlas_rotated

OUTPUT_DIRECTORY = "models"
ASSETS_DIRECTORY = Path(__file__).resolve().parent.parent

CUBE_TEXTURE_WIDTH = 512
CUBE_TEXTURE_HEIGHT = 256
CUBE_CELL_SIZE = 128

Corners = tuple[tuple[int, int], tuple[int, int], tuple[int, int], tuple[int, int]]
UPRIGHT_CORNERS: Corners = ((0, 1), (1, 1), (1, 0), (0, 0))
BOTTOM_CORNERS: Corners  = ((0, 0), (0, 1), (1, 1), (1, 0))

def cube_face_uvs(column: int, row: int, corners: Corners) -> list[tuple[float, float]]:
    inset_u = 0.5 / CUBE_TEXTURE_WIDTH
    inset_v = 0.5 / CUBE_TEXTURE_HEIGHT
    us = (column * CUBE_CELL_SIZE / CUBE_TEXTURE_WIDTH + inset_u,
          (column + 1) * CUBE_CELL_SIZE / CUBE_TEXTURE_WIDTH - inset_u)
    vs = (row * CUBE_CELL_SIZE / CUBE_TEXTURE_HEIGHT + inset_v,
          (row + 1) * CUBE_CELL_SIZE / CUBE_TEXTURE_HEIGHT - inset_v)
    return [(us[cu], 1.0 - vs[cv]) for cu, cv in corners]

def ensure_output_directory() -> Path:
    output_path = ASSETS_DIRECTORY / OUTPUT_DIRECTORY
    if not output_path.is_dir():
        output_path.mkdir(parents=True)
        print(f"Created output directory: {output_path}")
    else:
        print(f"Output directory exists: {output_path}")
    return output_path

def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)

def link_to_scene(obj: bpy.types.Object) -> None:
    collection = bpy.context.collection
    if collection is None:
        raise RuntimeError(f"No active collection to link {obj.name} to.")
    collection.objects.link(obj)

def export_obj(file_path: Path) -> None:
    bpy.ops.wm.obj_export(
        filepath=str(file_path),
        export_materials=False,  # no .mtl file next to the .obj
        export_uv=True,
        export_normals=False,
        export_triangulated_mesh=True,
        forward_axis="Y",
        up_axis="Z",
    )
    print(f"Exported: {file_path}")

def build_hello_world_cube() -> bpy.types.Object:
    reset_scene()

    verts = [
        (-1, -1, 0), (1, -1, 0), (1, 1, 0), (-1, 1, 0),
        (-1, -1, 2), (1, -1, 2), (1, 1, 2), (-1, 1, 2),
    ]

    faces = [
        (0, 3, 2, 1), (4, 5, 6, 7),
        (0, 1, 5, 4), (1, 2, 6, 5),
        (2, 3, 7, 6), (3, 0, 4, 7),
    ]

    face_uvs = [
        cube_face_uvs(1, 1, BOTTOM_CORNERS),
        cube_face_uvs(0, 1, UPRIGHT_CORNERS),
        cube_face_uvs(0, 0, UPRIGHT_CORNERS),
        cube_face_uvs(1, 0, UPRIGHT_CORNERS),
        cube_face_uvs(2, 0, UPRIGHT_CORNERS),
        cube_face_uvs(3, 0, UPRIGHT_CORNERS),
    ]

    mesh = bpy.data.meshes.new("HelloWorldCube")
    mesh.from_pydata(verts, [], faces)

    uv_layer = mesh.uv_layers.new(name="UVMap")
    if uv_layer is None:
        raise RuntimeError("Can't create a UV layer for the cube.")
    face_corners_uvs = [uv for uvs in face_uvs for uv in uvs]
    for loop_index, uv in enumerate(face_corners_uvs):
        uv_layer.uv[loop_index].vector = uv

    mesh.update()

    obj = bpy.data.objects.new("HelloWorldCube", mesh)
    link_to_scene(obj)
    return obj

def create_hello_world_cube(output_path: Path) -> Path:
    build_hello_world_cube()

    file_path = output_path / "hello_world_cube.glb"
    bpy.ops.export_scene.gltf(filepath=str(file_path), export_format="GLB")
    print(f"Exported: {file_path}")
    return file_path

def create_hello_world_cube_obj_file(output_path: Path) -> Path:
    build_hello_world_cube()

    file_path = output_path / "hello_world_cube.obj"
    export_obj(file_path)
    return file_path

UV = tuple[float, float]

PARTS_BY_NAME: dict[str, Part] = {part.name: part for part in PARTS}

def cross(a: Vector, b: Vector) -> Vector:
    # Vector.cross is typed float | Vector (2D or 3D); this one is always 3D.
    return Vector((a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x))

def atlas_uv(part: Part, u: float, v: float) -> UV:
    # u is 0..1 around the part, v is 0..1 from its start to its end. Parts that
    # point up use their rectangle rotated 180 degrees (see data/character.py).
    if atlas_rotated(part):
        u, v = 1.0 - u, 1.0 - v
    rect = part.atlas
    inset_u = 0.5 / TEXTURE_WIDTH
    inset_v = 0.5 / TEXTURE_HEIGHT
    left   = rect.x / TEXTURE_WIDTH + inset_u
    right  = (rect.x + rect.width) / TEXTURE_WIDTH - inset_u
    top    = rect.y / TEXTURE_HEIGHT + inset_v
    bottom = (rect.y + rect.height) / TEXTURE_HEIGHT - inset_v
    return (left + (right - left) * u, 1.0 - (top + (bottom - top) * v))

def superellipse(value: float, squareness: float) -> float:
    # cos/sin of the ring angle bent toward a square: 2.0 keeps the ellipse.
    return math.copysign(abs(value) ** (2.0 / squareness), value)

def build_part_mesh(part: Part) -> bpy.types.Mesh:
    start = Vector(part.start)
    axis = Vector(part.end) - start
    length = axis.length
    axis.normalize()
    side = cross(axis, Vector(part.front)).normalized()
    front = cross(side, axis).normalized()
    pivot = Vector(part.pivot)

    n = part.segments
    rings = part.rings
    if len(rings) < 2 or rings[0].t != 0.0 or rings[-1].t != 1.0:
        raise ValueError(f"{part.name}: rings must go from t = 0.0 to t = 1.0.")

    # Vertices are relative to the pivot: the object's origin sits on the joint.
    verts: list[Vector] = []
    for ring in rings:
        center = start + axis * (length * ring.t) + front * ring.shift
        for j in range(n):
            # j = 0 is at the back of the part, so the UV seam is hidden there.
            angle = -0.5 * math.pi + 2.0 * math.pi * j / n
            across = superellipse(math.cos(angle), part.squareness)
            along  = superellipse(math.sin(angle), part.squareness)
            offset = side * (across * ring.half_width) + front * (along * ring.half_depth)
            verts.append(center + offset)
    first_center = len(verts)
    verts.append(start + front * rings[0].shift)
    last_center = len(verts)
    verts.append(start + axis * length + front * rings[-1].shift)

    for v in verts:
        if part.floor is not None:
            v.z = max(v.z, part.floor)
        v -= pivot

    def ring_vertex(i: int, j: int) -> int:
        return i * n + j % n

    faces: list[tuple[int, ...]] = []
    face_uvs: list[list[UV]] = []
    for i in range(len(rings) - 1):
        v0, v1 = rings[i].t, rings[i + 1].t
        for j in range(n):
            faces.append((ring_vertex(i, j), ring_vertex(i + 1, j),
                          ring_vertex(i + 1, j + 1), ring_vertex(i, j + 1)))
            u0, u1 = j / n, (j + 1) / n
            face_uvs.append([atlas_uv(part, u0, v0), atlas_uv(part, u0, v1),
                             atlas_uv(part, u1, v1), atlas_uv(part, u1, v0)])

    # Caps: fans around the end centers, textured with the rectangle's edge rows.
    last = len(rings) - 1
    for j in range(n):
        u0, u1, uc = j / n, (j + 1) / n, (j + 0.5) / n
        faces.append((first_center, ring_vertex(0, j), ring_vertex(0, j + 1)))
        face_uvs.append([atlas_uv(part, uc, 0.0), atlas_uv(part, u0, 0.0), atlas_uv(part, u1, 0.0)])
        faces.append((last_center, ring_vertex(last, j + 1), ring_vertex(last, j)))
        face_uvs.append([atlas_uv(part, uc, 1.0), atlas_uv(part, u1, 1.0), atlas_uv(part, u0, 1.0)])

    mesh = bpy.data.meshes.new(part.name)
    mesh.from_pydata([v.to_tuple() for v in verts], [], faces)

    uv_layer = mesh.uv_layers.new(name="UVMap")
    if uv_layer is None:
        raise RuntimeError(f"Can't create a UV layer for {part.name}.")
    face_corners_uvs = [uv for uvs in face_uvs for uv in uvs]
    for loop_index, uv in enumerate(face_corners_uvs):
        uv_layer.uv[loop_index].vector = uv

    mesh.update()
    return mesh

# One object per body part, named after the part, with its origin on the part's
# pivot and parented like the hierarchy in data/character.py.
def build_character_model() -> bpy.types.Object:
    reset_scene()

    objects: dict[str, bpy.types.Object] = {}
    for part in PARTS:
        obj = bpy.data.objects.new(part.name, build_part_mesh(part))
        if part.parent is None:
            obj.location = part.pivot
        else:
            parent = objects.get(part.parent)
            if parent is None:
                raise ValueError(f"{part.name}: parent {part.parent} must come earlier in PARTS.")
            obj.parent = parent
            # No rotations in the rest pose: the location relative to the parent
            # is just the difference of the pivots.
            obj.location = Vector(part.pivot) - Vector(PARTS_BY_NAME[part.parent].pivot)
        link_to_scene(obj)
        objects[part.name] = obj

    return objects[PARTS[0].name]

def write_skeleton(file_path: Path, model_name: str) -> None:
    lines = [
        f"# Skeleton of {model_name}, written by models.py from data/character.py.",
        "# part <name> <parent, or - for none> <pivot x> <pivot y> <pivot z>",
        "# Pivots are model-space joint positions in meters. Parents come before their children.",
    ]
    for part in PARTS:
        parent = "-" if part.parent is None else part.parent
        x, y, z = part.pivot
        lines.append(f"part {part.name} {parent} {x:.6f} {y:.6f} {z:.6f}")

    file_path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"Exported: {file_path}")

def create_character_model(output_path: Path) -> Path:
    print("Generating character model.")
    build_character_model()

    file_path = output_path / "character_model.obj"
    export_obj(file_path)
    write_skeleton(output_path / "character_model.skel", file_path.name)
    return file_path

# Assumption - running this from repository root directory obvious
# How to check with mypy:
# (remember about installing fake-bpy-module for your version of blender)
# mypy --strict assets\scripts\models.py
# How to run:
# blender --background --factory-startup --python assets\scripts\models.py -- <model_to_generate>
# How to open .obj file in blender quickly (example for character_model.obj):
# blender --python-expr "import bpy; [bpy.data.objects.remove(o) for o in list(bpy.data.objects) if o.type == 'MESH']; bpy.ops.wm.obj_import(filepath=r'assets\models\character_model.obj', forward_axis='Y', up_axis='Z')"
class ModelSelection(Enum):
    CUBE = auto()
    CHARACTER = auto()

E = TypeVar("E", bound=Enum)

def enum_by_name(enum_cls: type[E]) -> Callable[[str], E]:
    def parse(s: str) -> E:
        try:
            return enum_cls[s.upper()]
        except KeyError:
            names = ", ".join(m.name.lower() for m in enum_cls)
            raise argparse.ArgumentTypeError(
                    f"invalid choice: {s!r} (choose from {names})")
    parse.__name__ = enum_cls.__name__
    return parse

if __name__ == "__main__":
    print("Models generation script.")

    # Blender ignores all script options after '--', those are ours arguments
    script_argv: list[str] = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    parser: argparse.ArgumentParser = argparse.ArgumentParser(prog="models.py",
                                                              description="Models generator.")
    parser.add_argument("--model",
                        type=enum_by_name(ModelSelection),
                        default=ModelSelection.CUBE,
                        metavar="{" + ",".join(m.name.lower() for m in ModelSelection) + "}")
    args: argparse.Namespace = parser.parse_args(script_argv)

    output_path = ensure_output_directory()

    match args.model:
        case ModelSelection.CUBE:
            # 1. Hello world cube - blender importable format (gltf)
            create_hello_world_cube(output_path)
            # 2. Hello world cube - Wavefront Technologies obj
            create_hello_world_cube_obj_file(output_path)
        case ModelSelection.CHARACTER:
            # 1. Character model - some basic model of a character (humanoid like)
            create_character_model(output_path)
