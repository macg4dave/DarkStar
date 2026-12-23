# Environments and assets

Build environments by reusing modular prefabs, materials and shared generator helpers—never by duplicating meshes, scripts or parallel asset pipelines.

## Reuse order and delete-before-add

1. Run `cargo dev layout find TERM` and search [prefabs](../docs/environments.md), then local assets.
2. Assemble, parameterise or adapt existing modular components and materials.
3. [Discover and register](../docs/assets.md) compatible open assets with verified rights.
4. Create originals only as a last resort, and state why existing options did not fit.

- When replacing a placeholder, model or generator path, update every layout/catalogue reference and delete the obsolete asset or generator branch in the same change. Never keep parallel versions.

## Blender Python and verification

- Python here is strictly limited to Blender generators (`source_assets/office/models.py`, `source_assets/office/foliage.py`) and [export/prepare](../tools/AGENTS.md). Reuse and widen shared geometry/material helpers inside those files; never add new Python scripts.
- Inspect transforms, bounds, routes and metrics before images. Read [Assets](../docs/assets.md) before editing generators or originals. Never hand-edit generated scenes.
