import sys
import bpy
import argparse

from collections.abc import Callable
from enum import Enum, auto
from pathlib import Path
from typing import TypeVar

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

def build_hello_world_cube() -> bpy.types.Object:
    bpy.ops.wm.read_factory_settings(use_empty=True)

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
    
    collection = bpy.context.collection
    if collection is None:
        raise RuntimeError("No active collection to link the cube to.")
    collection.objects.link(obj)
    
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
    return file_path

def build_character_model() -> bpy.types.Object:
    pass

def create_character_model(output_path: Path) -> Path:
    print(f"Generating character model.")
    file_path = output_path / "character_model.obj"
    return file_path

# Assumption - running this from repository root directory obvious
# How to check with mypy:
# (remember about installing fake-bpy-module for your version of blender)
# mypy --strict assets\scripts\models.py
# How to run:
# blender --background --factory-startup --python assets\scripts\models.py -- <model_to_generate>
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
