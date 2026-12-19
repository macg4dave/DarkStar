# Asset pipeline

- Purpose and entry — tools/export.py converts visible Blender objects to assets/ runtime files.
- Contract and dependencies — Blender 5.3.1 exports materials, skins and animations, omitting lights and cameras. Godot imports the result.
- Status and open work — cube round trip verified. Validate real rigs, textures and collisions when supplied.
- Checks — python tools/dev.py fixture generates isolated inputs and checks the imported mesh name and bounds in tests/probe.gd.
- Decisions — keep editable sources separate from generated files.
- Preserve originals and generator scripts in source_assets (excluded from import). Use Blender 5.3.1 in background mode. From the root run `blender -b source_assets/model.blend --python-exit-code 1 -P tools/export.py -- assets/model.glb`. Use .gltf for separate buffers and textures. Run generators with -P before export. Keep relative texture paths and pack source dependencies.
- Use Principled BSDF, sRGB base color, non-color roughness, metallic and tangent normals. Check meter scale, transforms, armature weights, rest pose and action names. Use Godot -colonly or -convcolonly suffixes on separate collision proxies. Keep simplification modifiers on derived copies. Review Godot import LODs, compression, triangle counts and animation playback before accepting. Track large binary formats via Git LFS and check git lfs status.
