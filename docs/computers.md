| cargo dev image NAME | Build a system, and the core if there is none. Then start it twice, use it and save .local/desktop.png |
| cargo dev image core | Rebuild the shared core. Existing systems change only when they are built again |
| cargo dev office --system NAME | Open the office with that system on the desk in place of continuity |
# Virtual computers

- Purpose and entry — tools/vm is the Rust darkvm service, one process per running computer. gameplay/computer/desk_computer.tscn is the reusable computer, used in the [office room](../rooms/office/progress.md). Set its monitor, tower and glow. [Station](../tests/vm/station.gd) and [office](../tests/vm/office.gd) are the older two-computer demonstration.
- Status — Works on Windows in the office room and the test scenes. Linux hosts are unsupported.

## Ownership

DeskComputer.supply(tower_live, monitor_live) accepts independent feeds from the office outlets. Loss of tower power calls VirtualMachine.cut_power and prevents restarting until supply returns. The monitor retains its own button setting while disconnected. The console reports tower_supply and monitor_supply separately.

| Layer | Owns |
| --- | --- |
| gameplay/computer/virtual_machine.gd | Process start and stop, pictures, keys and pointer |
| gameplay/computer/desk_computer.gd | Power buttons, lights, live glass, leaning in and the fault screen |
| gameplay/computer/disk_sound.gd | Hard disk sounds, driven by the count of reads and writes |
| tools/vm/src/main.rs | Hardware validation, request loop, frame pacing, guest messages |
| tools/vm/src/machine.rs | QEMU arguments, QMP and VNC connection |
| tools/vm/src/storage.rs | Image checksums, locks, overlays and checkpoint branches |
| tools/vm/src/host.rs | Windows job containment and VNC peer check |
| [Checkpoint provider](../tests/vm/checkpoint.gd) | Pairs guest disks with a [world save](persistence.md) |

## Contract

Godot starts darkvm --images FOLDER STATION. Without --images it uses DARKVM_HOME, then .local/vm. machine.json in the folder names the stations and sets the clock, keyboard, boot text and whether changes are kept. Without that file the stations are east and west. A guest that switches itself off ends with a stopped reply. Requests are one JSON object per line on stdin with op key, pointer, release, pause, resume, restart, shutdown, off, status or frame. Unknown fields are rejected. Replies are JSON lines on stdout. A frame reply gives w and h, then w × h × 3 raw RGB bytes.

The guest can affect the game only through the exact serial line ATRIUM_OPEN. It becomes a door request that the office checks against the interaction rules and records in the [simulation scope](simulation.md). Add guest actions the same way, with fixed messages validated by the owning system. Never pass guest text to paths, commands or method names.

Hardware comes from tools/vm/hardware.json, is compiled into the service and is limited by Hardware.validate. Rebuild after editing it.

## Storage

Each image folder holds an ignored kernel, initrd, base.qcow2 and images.sha256. We build these images and they are frozen: checksums are verified at every start and QEMU never writes to base.qcow2.

keep_changes in machine.json decides where guest writes go:

- false, or absent — the home office computer, the continuity system in .local/images/continuity with one station called home. QEMU writes to a temporary file that is dropped at power-off, so every start is the frozen image. A restart from inside the guest keeps the changes. Sealing is refused.
- true — the east and west demonstration, in .local/vm, which has no machine.json. Each station writes to its own qcow2 overlay.

Decided: when the office gets its save game, a save will attach a snapshot of what the player changed, as an overlay on the frozen image. Rebuilding an image therefore invalidates its snapshots. Reuse the overlays and seal below for this.

darkvm seal and darkvm restore KEY branch both stations together and require both to be off. Saves cover disks only, so computers boot again after a load. Each save deepens the overlay chain. Nothing prunes old overlays yet.

## Building images

Every new computer is a system: a thin layer of its own files over one shared, frozen core. The core is Alpine Linux with the desktop, editor, file manager, browser and terminal.

| Path | Holds |
| --- | --- |
| tools/vm/core | packages to install, files shared by every system, and the install step build.sh |
| tools/vm/systems/NAME/system.json | clock, keyboard, boot_text, the date of its files and dates for single files by path |
| tools/vm/systems/NAME/files | Files copied onto the disk at the same path. They replace core files |
| .local/images/NAME | The built image. Its core is a link, so a system adds about 1 MB and keeps working when the core is rebuilt |

To make a system, copy the [continuity example](../tools/vm/systems/continuity/system.json), change its files and run cargo dev image NAME. Useful files:

| File | Effect |
| --- | --- |
| etc/wallpaper.svg | Background, 1024 x 768 |
| etc/issue | Banner while starting |
| etc/notice | Message to accept on the desktop. None without the file |
| etc/hostname | Name of the computer |
| www | Start page and site at http://start.local/ |
| home/operator/Documents, home/operator/Desktop | Documents and desktop icons |
| home/operator/.config, home/operator/.jwmrc | Colours, icons and menus |

Files under home/operator belong to the user, all others to root. Files starting with #! are executable. The content of continuity is a placeholder for looks, not story.

The Alpine release and checksum are fixed in build.sh and packages are signed, but Alpine replaces packages within a release, so a rebuilt core can differ. The core folder lists the versions used. Rebuild it only on purpose.

The office boots continuity unless told otherwise. Only the atrium computers still use the older Debian build in tools/vm/build.sh.

## Isolation

Guests run with no network adapter, shared folder or passthrough. The internal site is served inside each guest on loopback, so the two computers cannot reach each other yet. VNC is a loopback reverse connection whose owning process is verified. The job object kills QEMU when the service exits. Virtualisation does not protect against hypervisor vulnerabilities.

## Build and check

Requires QEMU in C:\Program Files\qemu with WHPX, and WSL with curl, cpio and e2fsprogs for images. The Debian build also needs apt, dpkg and kmod. From the repository root:

| Command | Purpose |
| --- | --- |
| cargo build --release --locked --manifest-path tools/vm/Cargo.toml | Build the service |
| bash tools/vm/build.sh [home] (inside WSL) | Download Debian packages and rebuild the home or atrium image| Download Debian packages and rebuild the images. Replaces the base, so existing overlays and saves stop matching |
| cargo dev vm | Run the Rust tests, build the service, boot east headlessly, then boot the home computer twice and use it in the office room. Needs .local/vm and .local/images/continuity |

The check sets DARKVM_HOME to a disposable .local/vm_test with hard-linked images and uses the atrium_test campaign, so your own disks and saves stay unchanged. Logs are .local/vm_unit.log, .local/vm_build.log and .local/vm.log. On Windows, cargo dev test also runs the Rust tests.

In the [console](console.md), load scene office, then use vm east status. Other operations are start, pause, resume, restart, release, shutdown, off, save and load. In the office scene F5 saves and F9 loads.

## Open work

- Move the atrium computers to the shared core, then delete the Debian build. Nothing uses its home image in .local/vm_home any more.
- Attach home computer snapshots to the save game. Until then its changes are lost at power-off.
- CI runs only the Rust tests, because it has no images. Run cargo dev vm locally after changing the service, station, office or checkpoint code. The west computer is not booted by the check.
- tests/dev/controls.gd looks for vm_metrics on the office, which is not implemented.
- The QEMU path and the overlay naming are fixed in code.
- Quitting the game cuts the power to a running computer. Shut it down first.
- There is no shared guest network or file-change check across save and restore.
