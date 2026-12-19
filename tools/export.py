"""blender -b source.blend --python-exit-code 1 -P tools/export.py -- assets/name.glb"""
import sys
from pathlib import Path
import bpy

args = sys.argv[sys.argv.index("--")+1:]
out = Path(args[0]).resolve()
if "--fixture" in args:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.mesh.primitive_cube_add()
    bpy.context.object.name = "ProbeCube"
    bpy.ops.wm.save_as_mainfile(filepath=str(Path(".local/cube.blend").resolve()))
if out.suffix not in (".glb", ".gltf"):
    raise ValueError(out)
result = bpy.ops.export_scene.gltf(
    filepath=str(out), export_format="GLB" if out.suffix==".glb" else "GLTF_SEPARATE",
    export_materials="EXPORT", export_skins=True, export_animations=True,
    export_cameras=False, export_lights=False, use_visible=True)
if "FINISHED" not in result:
    raise RuntimeError(result)
