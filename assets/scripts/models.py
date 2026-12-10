import bpy

from pathlib import Path

OUTPUT_DIRECTORY = "models"
ASSETS_DIRECTORY = Path(__file__).resolve().parent.parent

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

    mesh = bpy.data.meshes.new("HelloWorldCube")
    mesh.from_pydata(verts, [], faces)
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
        export_uv=False,         # the cube has no UV map
        export_normals=False,
        export_triangulated_mesh=True,
        forward_axis="Y",
        up_axis="Z",
    )
    print(f"Exported: {file_path}")
    return file_path

# Assumption - running this from repository root directory obvious
# How to check with mypy:
# (remember about installing fake-bpy-module for your version of blender)
# mypy --strict assets\scripts\models.py
# How to run:
# blender --background --factory-startup --python assets\scripts\models.py
if __name__ == "__main__":
    print("Models generation script.")
    output_path = ensure_output_directory()

    # 1. Hello world cube - blender importable format (gltf)
    create_hello_world_cube(output_path)

    # 2. Hello world cube - Wavefront Technologies obj
    create_hello_world_cube_obj_file(output_path)
