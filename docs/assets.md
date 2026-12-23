# Assets

**Owner** — cargo dev assets manages [the catalogue](../source_assets/catalogue.json), source_assets/originals/ and runtime files under assets/. Run from the root. Start with [prefab search](environments.md). Demo art lives in assets/demo.

## Find before making

Applies to objects, textures, sounds, shaders, tools, game systems and code of any size. Search before designing or writing it.

1. **Ours** — cargo dev layout find TERM, local assets and rg. Reuse or extend what fits. For code, [work with what exists](#work-with-what-exists).
2. **Godot 4.8** — check whether the engine already does it.
3. **Online** — use the [repository shortlist](#repository-shortlist) and search at least two suitable sources with several terms, including synonyms and the period or style. Use cargo dev assets search, then web search where a site has no supported search.
4. **Compare** — inspect the best candidates themselves, not only their listings. For code read the source and check version support, last release, licence, tests and dependencies. For art check [the criteria below](#decide-before-building).
5. **Choose** — if something better than we would make exists, use it and improve it for us, as the user asked on 2026-12-20. Take the whole, or adapt the part we need. Make our own only when nothing fits, and say why after opening the candidates.
6. **Record** — put the sources searched, the choice and the reason in one or two lines in the owning note. Pin the version and keep the licence of anything adopted.

Treat downloads as untrusted. Read code before running it, and keep it out of the project until reviewed. Send only generic search terms, never project or personal details. An add-on with an accepted licence may be added once its source is reviewed. Ask the user before adding a paid item, anything that needs an account or a licence outside the accepted list. Skip a repeat search when the owning note already records a recent one.

## Work with what exists

Code changes by evolving existing modular systems and deleting obsolete code—never by inventing a second or third parallel implementation of the same responsibility. Twelve checks each had their own copy of one wait, so the same fault came back in one file after another. Follow this sequence on every code change:

1. **List** — run `cargo dev functions PATHS` on every file and folder you will change, which prints every function with its length and purpose. Then `rg` across the repository for anything that does a similar job, and check the shared owners table below. Read the existing owner and its callers before designing a solution.
2. **Choose in strict order** — (1) use an existing owner/function as-is, (2) widen or parameterise an existing one cleanly, (3) merge two overlapping implementations into one shared owner, (4) move a cohesive responsibility to its own shared module or child scene, and (5) write a new one only as a last resort. When you write a new function or module, state in your reply which existing ones you inspected and why they could not be reused or widened.
3. **One canonical path per job** — never create a parallel helper, alternate pipeline, wrapper layer or per-caller workaround beside an existing system. A fault in copied or scattered code is a reason to merge the copies into the single owner, not to patch one copy. Search for the same fault everywhere before finishing.
4. **Delete before or alongside adding** — when replacing how something works, port every caller, scene and test to the canonical owner and delete the old code, unused parameters, dead branches and compatibility shims in the same change. Never leave an old way beside a new one.
5. **Keep modules small and cohesive** — a function does one job and a file owns one concept. When part of a file accumulates its own state and several functions, extract it into a dedicated script or module, as `HeldItem` left `Interactor`. A long check becomes one small function per stage.
6. **Audit your own diff** — inspect `git diff` before finishing. For every added function, file or branch, verify that no existing owner could have done the job and no dead or parallel path remains. A fix that only adds lines needs a clear reason.

Merge only what does the same job for the same reason. Two things that merely look alike stay apart.

cargo dev docs fails on copies, on functions over 100 lines and on GDScript functions that nobody calls. It cannot see two functions that do one job in different ways, so the steps above still matter. Shared owners:

| Job | Owner |
| --- | --- |
| Solid shapes, sizes and free space | ItemShape |
| Actions and items made by code | InteractionAction.make, Interactable.make, OfficeControl |
| Parts to aim at | TouchPart.add, OfficeControl.target |
| The free pointer, and the item in the hand | InteractionPointer, HeldItem |
| Windows that pause play, their backgrounds and margins | PauseScreen |
| Generated sound, pooled 3D voices and foley banks | Synth, SoundLibrary |
| Models, plain blocks and materials | OfficeProp.of, Finish |
| A model or loose thing in place of a layout block | LayoutBlock.fit and loosen |
| Checks that play the office | tests/ui/office_check.gd |
| Starting QEMU and opening local ports | emulator and listen in tools/vm/src/machine.rs |
| Sums of released and built files | sum in tools/dev/src/package.rs |

## Decide before building

1. Search locally by category and synonyms. Inspect nearby scenes and generator sources. Reuse modular pieces through shared scenes and resources.
2. If absent, search relevant open collections. Compare style, proportions, texel density, materials, pivots, grid, scale, licence and performance against the target. No art direction has been selected. Reject poor matches.
3. Adapt the closest suitable source. Create original work only after viable alternatives are exhausted. Keep editable originals and reproducible commands.
4. For major software features (including shaders, controllers, navigation, dialogue, animation, generation and testing), compare Godot 4.8 native support with established projects via Godot and GitHub search. Check version, release activity, licence and transitive notices, code quality, tests and measured cost. Pin accepted revisions. Keep consequential decisions and reasons in the relevant subsystem note. Never install search results automatically.

### Inspect interactive models

Before choosing a model, list what players can move, operate, connect or expose. Inspect the mesh and source hierarchy. A preview cannot establish that a drawer opens or a plug detaches.

- Check backs, undersides and interiors at player scale. Match the room's close-up quality even on small props.
- Verify parts can separate with correct pivots, travel limits, clearance and attachment points. Include the cost of rebuilding missing parts when comparing models.
- Fit simple collision shapes to each moving part. Preserve openings and cavities. Test mass, balance, resting stability and contact with nearby objects in motion.
- Trace leads between endpoints. Check connector fit, cable slack and access to controls throughout the movement.

## Discover

```sh
cargo dev assets search chair
cargo dev assets search chair --source polyhaven
cargo dev assets search wood --source ambientcg
cargo dev assets search "furniture cc0" --source github
cargo dev assets search dialogue --source godot
cargo dev assets search chair --source links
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
| [Godot Asset Store](https://store.godotengine.org/) | Add-ons, shaders and models. No CLI search. Open https://store.godotengine.org/?query=TERM and read the item page. Licences vary, and some forbid redistribution, which rules them out because originals are stored here. |
| [Godot](https://godotengine.org/asset-library/asset) and [GitHub](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository) | API search. Inspect upstream files at a pinned revision. Repository licences may exclude bundled art. |

## Repository shortlist

Start with the closest match below. Use the broader catalogues above for alternatives. These are research leads. [Review each selected file](#review-and-register) before adoption and test code against DarkStar's Godot 4.8 build.

| Need | First place to look | What to check |
|---|---|---|
| Realistic props and lighting | [Poly Haven models](https://polyhaven.com/models) and [HDRIs](https://polyhaven.com/hdris) | CC0. Compare scale, triangle count and texture memory against nearby props. |
| Modular interiors | [Quaternius Ultimate House Interior](https://quaternius.com/packs/ultimatehomeinterior.html) | CC0 furniture, doors and windows. Prefer for low-poly sets or blockouts. Check pivots and dimensions. |
| Humanoid motion | [Quaternius Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) | Check the free edition for the clip. Test retargeting, foot contact and root motion. |
| Surface materials | [ambientCG](https://ambientcg.com/) and [Physically Based](https://physicallybased.info/) | Get maps from ambientCG. Use the second site as a reference for plausible material values. |
| Model import errors | [Khronos glTF Validator](https://github.com/KhronosGroup/glTF-Validator) | Run locally to distinguish malformed GLB data from Godot import settings. |
| Godot APIs and GDScript | [Official demo projects](https://github.com/godotengine/godot-demo-projects) | Start with the matching engine branch and the smallest relevant 3D, GUI or audio demo. |
| Rendering effects | [Godot Shaders](https://godotshaders.com/) | Search spatial for 3D surfaces or canvas_item for UI. Check renderer, Godot version and licence per snippet. |
| Interaction and navigation debugging | [Debug Draw 3D](https://github.com/DmitriySalnikov/godot_debug_draw_3d) | Inspect ray, shape and path overlays. Check native extension builds for each target before considering a dependency. |
| Branching dialogue | [Dialogue Manager](https://github.com/nathanhoad/godot_dialogue_manager) | Study stateless dialogue and conditions. Keep persistent facts in DarkStar's existing state owners. |
| Interface icons | [Tabler Icons](https://github.com/tabler/tabler-icons) | MIT SVGs. Keep the notice and check strokes at the intended display size. |
| Interface sounds | [UI SFX](https://github.com/romainsimon/uisfx) | Look for CC0 audio files. Check the selected pack separately from the web runtime. |
| Room ambience | [Freesound office recording](https://freesound.org/people/qubodup/sounds/211945/) | CC BY 3.0 example. Check attribution, speech, loop seams and background noise. |

## Review and register

Check explicit permission for modification, commercial use and redistribution of both the source and derivative, including embedded textures, sounds and third-party content. Prefer CC0. The importer accepts CC0-1.0, CC-BY-3.0, CC-BY-4.0, MIT and BSD-2-Clause or BSD-3-Clause. Reject unclear, NC, ND or incompatible terms. Never infer permission from price, search labels or a repository badge.

Save the item's licence statement, creator, scope and required notices as UTF-8 text in .local/license.txt. Keep full licence and copyright text when required. Set verified to true only after checking the actual terms. The agent is responsible for this judgment. The CLI checks the record and hashes.

Use `cargo dev assets fetch HTTPS_URL EXPECTED_SHA256` for direct downloads with a known digest. The result is cached in .local/downloads/ by hash. Otherwise stage an authorised file outside import paths and compute Get-FileHash -Algorithm SHA256. Use lowercase hex. Inspect archive contents before extracting selected files. Preserve the upstream archive as original if adapting a pack.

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
  "path": "assets/props/NAME.glb",
  "tags": []
}
```

Use none for attribution only when no credit is required. Record the actual credit line otherwise. Use lowercase snake_case. Supply --prepared for a derived file, omit for unchanged payloads. Supported runtime types are embedded GLB, PNG, JPG, WebP, EXR, HDR, OGG, WAV and MP3.

```sh
cargo dev assets extract PACK.zip "Models/item.glb" .local/item.glb
cargo dev assets add .local/item.json ORIGINAL .local/license.txt --prepared .local/ready.glb
cargo dev sync
cargo dev test
cargo dev assets credits
```

Registration preserves original bytes and evidence, rejects overwrites and stores derived hashes. Keep .import sidecars. Review credits and bundle required notices with releases. Before reusing a changed file, review provenance and update the corresponding record and hashes together. Never refresh hashes just to silence a failure.

## Prepare models

For static GLB, glTF, OBJ or FBX props, run the following with measured corrections. Defaults preserve scale and heading. --convex requests one Godot hull per mesh. Use only on appropriate solid shapes. --ratio below 1 requests destructive simplification of the derived copy. Check silhouettes, normals, UVs and measured costs afterward.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tools/prepare.py -- .local/source.glb .local/ready.glb --scale 1 --yaw 0 --convex
```

The adapter bakes world transforms into static geometry. Use the native pipeline for rigs, animation, authored hierarchies or custom collision. Verify bounds, facing, material slots, textures, collision and LODs in Godot. Inspect images only when visual fit cannot be established programmatically.

- Preserve originals and generator scripts in source_assets (excluded from import). Use Blender 5.3.1 in background mode. From the root run `blender -b source_assets/NAME.blend --python-exit-code 1 -P tools/export.py -- assets/NAME.glb`. Use .gltf for separate buffers and textures. Run generators with -P before export. Keep relative texture paths and pack source dependencies.
- Use Principled BSDF, sRGB base color, non-color roughness, metallic and tangent normals. Check meter scale, transforms, armature weights, rest pose and action names. Use Godot -colonly or -convcolonly suffixes on separate collision proxies. Keep simplification modifiers on derived copies. Review Godot import LODs, compression, triangle counts and animation playback before accepting. Track large binary formats via Git LFS and check git lfs status.
- New models store their pictures as BPTC through tools/pack_textures.gd, set under importer_defaults in project.godot. The compact Basis Universal format of Godot is converted at every start. Both use the same graphics memory, but BPTC takes about 5 MB more disk for each set of three 2048 x 2048 maps.

## Verification

cargo dev test checks catalogue coverage and file integrity before Godot import, runs the tool tests offline and validates scene loading. The isolated cube confirmed scaling and convex collision. Open work: no art direction is set, and complex materials, animations and production packs still need per-asset validation.
