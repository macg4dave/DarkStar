# Virtual computers

- Purpose and entry — tools/vm is the Rust darkvm service, one process per running computer. [Station](../tests/vm/station.gd) connects it to a monitor and [office](../tests/vm/office.gd) is the two-computer demonstration.
- Status — Windows proof of concept in test scenes. No production prefab. Linux hosts are unsupported.

## Ownership

| Layer | Owns |
| --- | --- |
| Godot station | Process start and stop, screen texture, focus and input routing |
| tools/vm/src/main.rs | Hardware validation, request loop, frame pacing, guest messages |
| tools/vm/src/machine.rs | QEMU arguments, QMP and VNC connection |
| tools/vm/src/storage.rs | Image checksums, locks, overlays and checkpoint branches |
| tools/vm/src/host.rs | Windows job containment and VNC peer check |
| [Checkpoint provider](../tests/vm/checkpoint.gd) | Pairs guest disks with a [world save](persistence.md) |

## Contract

Godot starts darkvm with a station ID, east or west, and the project root as working directory. Requests are one JSON object per line on stdin with op key, pointer, release, pause, resume, restart, shutdown, off, status or frame. Unknown fields are rejected. Replies are JSON lines on stdout. A frame reply gives w and h, then w × h × 3 raw RGB bytes.

The guest can affect the game only through the exact serial line ATRIUM_OPEN. It becomes a door request that the office checks against the interaction rules and records in the [simulation scope](simulation.md). Add guest actions the same way, with fixed messages validated by the owning system. Never pass guest text to paths, commands or method names.

Hardware comes from tools/vm/hardware.json, is compiled into the service and is limited by Hardware.validate. Rebuild after editing it.

## Storage

.local/vm holds the ignored kernel, initrd, base.qcow2 and images.sha256. The base is shared and each station writes to its own qcow2 overlay. darkvm seal and darkvm restore KEY branch both stations together and require both to be off. Saves cover disks only, so computers boot again after a load. Each save deepens the overlay chain. Nothing prunes old overlays yet.

## Isolation

Guests run with no network adapter, shared folder or passthrough. The internal site is served inside each guest on loopback, so the two computers cannot reach each other yet. VNC is a loopback reverse connection whose owning process is verified. The job object kills QEMU when the service exits. Virtualisation does not protect against hypervisor vulnerabilities.

## Build and check

Requires QEMU in C:\Program Files\qemu with WHPX, and WSL with apt, dpkg, e2fsprogs, cpio and kmod for images. From the repository root:

| Command | Purpose |
| --- | --- |
| cargo build --release --locked --manifest-path tools/vm/Cargo.toml | Build the service |
| bash tools/vm/build.sh (inside WSL) | Download Debian packages and rebuild the images. Replaces the base, so existing overlays and saves stop matching |
| python tools/dev.py vm | Run the Rust tests, build the service, then boot east headlessly, check desktop and isolation, open the door, save and load. Needs the images |

The check sets DARKVM_HOME to a disposable .local/vm_test with hard-linked images and uses the atrium_test campaign, so your own disks and saves stay unchanged. Logs are .local/vm_unit.log, .local/vm_build.log and .local/vm.log. On Windows, dev.py test also runs the Rust tests.

In the [console](console.md), load scene office, then use vm east status. Other operations are start, pause, resume, restart, release, shutdown, off, save and load. In the office scene F5 saves and F9 loads.

## Open work

- CI runs only the Rust tests, because it has no images. Run dev.py vm locally after changing the service, station, office or checkpoint code. The west computer is not booted by the check.
- tests/dev/controls.gd looks for vm_metrics on the office, which is not implemented.
- Station IDs, the QEMU path and the overlay naming are fixed in code.
- There is no shared guest network or file-change check across save and restore.
