"""Blender background adapter for reviewed static props."""
import argparse
import math
from pathlib import Path
import sys

import bpy
from mathutils import Matrix

parser = argparse.ArgumentParser()
parser.add_argument("source", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("--scale", type=float, default=1.0)
parser.add_argument("--yaw", type=float, default=0.0, help="degrees about world up")
parser.add_argument("--convex", action="store_true")
parser.add_argument("--ratio", type=float, default=1.0, help="triangle fraction")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
if not (0 < args.ratio <= 1 and 0 < args.scale < math.inf and math.isfinite(args.yaw)):
    parser.error("invalid transform or reduction")
if args.output.exists() or args.output.suffix != ".glb":
    parser.error("choose a new GLB output")
bpy.ops.wm.read_factory_settings(use_empty=True)
importer = {".glb": bpy.ops.import_scene.gltf, ".gltf": bpy.ops.import_scene.gltf,
            ".obj": bpy.ops.wm.obj_import, ".fbx": bpy.ops.import_scene.fbx}.get(args.source.suffix.lower())
if importer is None or "FINISHED" not in importer(filepath=str(args.source.resolve())):
    raise RuntimeError("Expected GLB, glTF, OBJ or FBX")
meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
if not meshes or bpy.data.armatures or bpy.data.actions or bpy.data.shape_keys:
    raise ValueError("Expected static geometry. Preserve animated assets through the native pipeline.")
for image in bpy.data.images:
    # Reading the size loads the file. has_data stays false until something does.
    if image.type == "IMAGE" and not image.size[0]:
        raise ValueError(f"Missing texture {image.name}")

transform = Matrix.Rotation(math.radians(args.yaw), 4, "Z") @ Matrix.Scale(args.scale, 4)
for obj in meshes:
    if not obj.data.polygons:
        raise ValueError(f"Empty mesh {obj.name}")
    obj.data = obj.data.copy()
    world = transform @ obj.matrix_world
    obj.parent = None
    obj.matrix_world = Matrix.Identity(4)
    obj.data.transform(world)
    if world.to_3x3().determinant() < 0:
        obj.data.flip_normals()
    if args.ratio < 1:
        obj.modifiers.new("Reduce", "DECIMATE").ratio = args.ratio
    if args.convex:
        obj.name = obj.name[:44] + "-convcol"
    print(obj.name, "materials", len(obj.data.materials), "faces", len(obj.data.polygons))
bpy.ops.object.select_all(action="DESELECT")
for obj in meshes:
    obj.select_set(True)
bpy.context.view_layer.update()
result = bpy.ops.export_scene.gltf(filepath=str(args.output.resolve()), export_format="GLB",
    use_selection=True, export_apply=True, export_materials="EXPORT", export_animations=False,
    export_cameras=False, export_lights=False)
if "FINISHED" not in result:
    raise RuntimeError("export failed")
