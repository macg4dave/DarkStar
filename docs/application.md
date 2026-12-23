# Application

- Purpose and entry — project.godot opens rooms/office/office.tscn. Play and cargo dev office use the same scene.
- Contract and dependencies — HomeOffice is a Node3D using Godot 4.8 standard and Forward+. The empty core/main.tscn remains for test cleanup and the export guard.
- Status and open work — Windows x86_64 is the only release target. See [releases](releases.md) for versions, betas and publishing.
- Checks — tests/run.gd checks the configured scene root. The smoke run exercises 30 headless frames. cargo dev package tries out what it builds.
- Decisions — prefer .tscn and .tres. Track .uid and production .import files. Consult the installed class reference or [4.8 docs](https://docs.godotengine.org/en/4.8/).

## Packaging

cargo dev package builds .local/package/DarkStar, a zip of it and SHA256SUMS.txt for any 64-bit PC with Windows 10 or 11. The code is tools/dev/src/package.rs. It needs:

- the Godot 4.8 release template windows_release_x86_64.exe in the DarkStarTools folder, or its path in GODOT_RELEASE_TEMPLATE. Take it from templates in the official export templates archive and check that archive against SHA512-SUMS.txt
- QEMU in C:\Program Files\qemu (or QEMU_DIR)
- the built [continuity image](computers.md#build-and-check) (built locally via WSL or on Linux CI via `cargo dev image continuity`)

Only the paths listed in SHIPPED reach players (including `addons/xpbd_sim` and `assets/sound`). They are copied to .local/package/project and exported from there, so tests, tools, notes and override.cfg stay out. `darkstar_xpbd.dll` is compiled with static CRT and staged inside `addons/xpbd_sim`. Add a new top-level game folder to that list. Image files that Git ignores are left out too.

VERSION.txt names the version and the commit, and says so when there were uncommitted changes. The folder carries its own service, QEMU, images and licences. Before zipping, the tool starts the game, then boots the packaged computer and goes online from a second export, with only Windows on PATH. Each stage has a log in .local/package_STAGE.log. The run succeeded only if it ends with PACKAGED.

