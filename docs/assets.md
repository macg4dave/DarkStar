# Assets

**Owner** — tools/assets.py manages [the catalogue](../source_assets/catalogue.json), source_assets/originals/ and runtime files under assets/. Run from the root with Python 3.11+. Start with [prefab search](environments.md). Demo art lives in assets/demo.

## Decide before building

1. Search locally by category and synonyms. Inspect nearby scenes and generator sources. Reuse modular pieces through shared scenes and resources.
2. If absent, search relevant open collections. Compare style, proportions, texel density, materials, pivots, grid, scale, licence and performance against the target. No art direction has been selected. Reject poor matches.
3. Adapt the closest suitable source. Create original work only after viable alternatives are exhausted. Keep editable originals and reproducible commands.
4. For major software features (including shaders, controllers, navigation, dialogue, animation, generation and testing), compare Godot 4.8 native support with established projects via Godot and GitHub search. Check version, release activity, licence and transitive notices, code quality, tests and measured cost. Pin accepted revisions. Keep consequential decisions and reasons in the relevant subsystem note. Never install search results automatically.

## Discover

```sh
python tools/assets.py search chair
python tools/assets.py search chair --source polyhaven
python tools/assets.py search wood --source ambientcg
python tools/assets.py search "furniture cc0" --source github
python tools/assets.py search dialogue --source godot
python tools/assets.py search chair --source links
```

Local search matches all terms in IDs, paths and tags. Remote requests are explicit, limited to ten displayed candidates and cached seven days under .local/discovery/. Results are leads only. Refine the query if needed.

| Source | Route and checks |
| --- | --- |
| [Poly Haven](https://polyhaven.com/our-api) | CC0 models, textures and HDRIs. API /assets index and /files/{id} variants. Credit Poly Haven for live API results. |
| [ambientCG](https://docs.ambientcg.com/api/v3/) | v3 material search. Check resolution, map conventions and item rights. |
| [Kenney](https://kenney.nl/assets) and [Quaternius](https://quaternius.com/) | Search modular packs via links. Confirm edition, contents and included licence. |
| [OpenGameArt](https://opengameart.org/) | Check the selected file, author credits and licence alternatives individually. |
| [Blend Swap](https://blendswap.com/about) and [Poly Pizza](https://poly.pizza/) | Use links for individual models. Check the actual edition and any embedded textures. |
| [Sketchfab](https://sketchfab.com/developers/download-api) | Filter downloadable models, check creator rights and licence. Use authorised downloads. |
| [Freesound](https://freesound.org/docs/api/terms_of_use.html) | Search by link. Sound rights and commercial API access are separate. |
| [Godot](https://godotengine.org/asset-library/asset) and [GitHub](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository) | API search. Inspect upstream files at a pinned revision. Repository licences may exclude bundled art. |

## Review and register

Check explicit permission for modification, commercial use and redistribution of both the source and derivative, including embedded textures, sounds and third-party content. Prefer CC0. The importer accepts CC0-1.0, CC-BY-3.0, CC-BY-4.0, MIT and BSD-2-Clause or BSD-3-Clause. Reject unclear, NC, ND or incompatible terms. Never infer permission from price, search labels or a repository badge.

Save the item's licence statement, creator, scope and required notices as UTF-8 text in .local/license.txt. Keep full licence and copyright text when required. Set verified to true only after checking the actual terms. The agent is responsible for this judgment. The CLI checks the record and hashes.

Use `python tools/assets.py fetch HTTPS_URL EXPECTED_SHA256` for direct downloads with a known digest. The result is cached in .local/downloads/ by hash. Otherwise stage an authorised file outside import paths and compute Get-FileHash -Algorithm SHA256. Use lowercase hex. Inspect archive contents before extracting selected files. Preserve the upstream archive as original if adapting a pack.

Create .local/item.json from this template. Record the exact version, file within a pack and reproducible changes where applicable.

```json
{
  "id": "stable_name",
  "name": "Readable title", "description": "Distinctive features",
  "category": "furniture", "scale": 1.0,
  "variants": [], "dependencies": [], "capabilities": ["surface"],
  "source": "https://example.org/item",
  "author": "",
  "license": "",
  "license_url": "https://example.org/item/licence",
  "verified": false,
  "attribution": "",
  "original_sha256": "",
  "changes": "",
  "fit": "",
  "path": "assets/props/stable_name.glb",
  "tags": []
}
```

Use none for attribution only when no credit is required. Record the actual credit line otherwise. Use lowercase snake_case. Supply --prepared for a derived file, omit for unchanged payloads. Supported runtime types are embedded GLB, PNG, JPG, WebP, EXR, HDR, OGG, WAV and MP3.

```sh
python tools/assets.py extract PACK.zip "Models/item.glb" .local/item.glb
python tools/assets.py add .local/item.json ORIGINAL .local/license.txt --prepared .local/ready.glb
python tools/dev.py sync
python tools/dev.py test
python tools/assets.py credits
```

Registration preserves original bytes and evidence, rejects overwrites and stores derived hashes. Keep .import sidecars. Review credits and bundle required notices with releases. Before reusing a changed file, review provenance and update the corresponding record and hashes together. Never refresh hashes just to silence a failure.

## Prepare models

For static GLB, glTF, OBJ or FBX props, run the following with measured corrections. Defaults preserve scale and heading. --convex requests one Godot hull per mesh. Use only on appropriate solid shapes. --ratio below 1 requests destructive simplification of the derived copy. Check silhouettes, normals, UVs and measured costs afterward.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tools/prepare.py -- .local/source.glb .local/ready.glb --scale 1 --yaw 0 --convex
```

The adapter bakes world transforms into static geometry. Use the native pipeline for rigs, animation, authored hierarchies or custom collision. Verify bounds, facing, material slots, textures, collision and LODs in Godot. Inspect images only when visual fit cannot be established programmatically.

- Preserve originals and generator scripts in source_assets (excluded from import). Use Blender 5.3.1 in background mode. From the root run `blender -b source_assets/NAME.blend --python-exit-code 1 -P tools/export.py -- assets/model.glb`. Use .gltf for separate buffers and textures. Run generators with -P before export. Keep relative texture paths and pack source dependencies.
- Use Principled BSDF, sRGB base color, non-color roughness, metallic and tangent normals. Check meter scale, transforms, armature weights, rest pose and action names. Use Godot -colonly or -convcolonly suffixes on separate collision proxies. Keep simplification modifiers on derived copies. Review Godot import LODs, compression, triangle counts and animation playback before accepting. Track large binary formats via Git LFS and check git lfs status.

## Verification

tools/dev.py test checks catalogue coverage and file integrity before Godot import, runs tools/test_assets.py offline and validates scene loading. The isolated cube confirmed scaling and convex collision. Open work: no art direction is set, and complex materials, animations and production packs still need per-asset validation.
