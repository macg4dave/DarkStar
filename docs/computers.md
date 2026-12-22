# Virtual computers

MediaDrives records a reported mount only when the guest names the currently attached medium. The office inspection view displays this report. It grants no permissions.

The office computer is part of the movable equipment set. The tower and monitor can be repositioned while their buttons and screen actions remain usable. Leads constrain powered equipment to their available slack; unplug a device before moving it beyond its current connection.

- Purpose and entry — tools/vm is the Rust darkvm service, one process per running computer. gameplay/computer/desk_computer.tscn is the reusable computer, used in the [office room](../rooms/office/progress.md). Set its monitor, tower and glow. [Station](../tests/vm/station.gd) and [office](../tests/vm/office.gd) are the older two-computer demonstration.
- Status — Works on Windows in the office room and the test scenes. Linux hosts are unsupported.

## Ownership

DeskComputer.supply(tower_live, monitor_live) accepts independent feeds from the office outlets. Loss of tower power calls VirtualMachine.cut_power and prevents restarting until supply returns. The monitor retains its own button setting while disconnected. The console reports tower_supply and monitor_supply separately.

VirtualMachine.reset restarts the service instead of asking QEMU for a warm reset, because GRUB hangs after one under WHPX (seen 2026-12-20). The machine counts as on throughout, disks stay in their drives, and a call ends. Like switching off, it drops guest changes unless keep_changes is set.

| Layer | Owns |
| --- | --- |
| gameplay/computer/virtual_machine.gd | Process start and stop, pictures, keys and pointer |
| gameplay/computer/desk_computer.gd | Power and reset buttons, lights, live glass, leaning in and the fault screen |
| gameplay/computer/media_drives.gd | Physical CD tray, floppy slot and [inventory](interaction.md#inventory). The closed tray and inserted floppy supply the guest drives |
| gameplay/computer/disk_sound.gd | Hard disk sounds, driven by the count of reads and writes |
| gameplay/computer/media_sound.gd | CD and floppy drive sounds, driven by the moving tray and disks, the CD request count and the floppy motor |
| tools/vm/src/main.rs | Hardware validation, requests and guest messages |
| tools/vm/src/screen.rs | Picture from VNC and frame pacing |
| tools/vm/src/machine.rs | QEMU devices, QMP and verified loopback connections |
| tools/vm/src/media.rs | Image selection, QMP loading and serial notifications |
| tools/vm/src/printer.rs | Checks printed pages and holds them until the printer is ready |
| gameplay/computer/printed_page.gd | One printed page: picture, words and saving |
| gameplay/computer/modem.gd | Dialling sounds and calling the server |
| tools/vm/src/server.rs | Starts the hidden server for a call |
| tools/dev/src/image/media.rs | CD and floppy image builder |
| tools/vm/src/storage.rs | Image checksums, locks, overlays and checkpoint branches |
| tools/vm/src/host.rs | Windows job containment and QEMU peer checks |
| [Checkpoint provider](../tests/vm/checkpoint.gd) | Pairs guest disks with a [world save](persistence.md) |

## Contract

Godot starts darkvm --images FOLDER STATION. Without --images it uses DARKVM_HOME, then .local/vm. machine.json in the folder names the stations and sets the clock, keyboard, boot text and whether changes are kept. Without that file the stations are east and west. A guest that switches itself off ends with a stopped reply. Requests are one JSON object per line on stdin with op key, pointer, release, pause, resume, restart, shutdown, off, status, media, call, paper or frame. Unknown fields are rejected. Replies are JSON lines on stdout. A reply with disk, cd, floppy, sent and received is sent when one changes. Disk and cd count requests so far. QEMU counts none for a floppy, so floppy tells whether its motor runs, read from the controller. Sent and received count packets that crossed the telephone line. A frame reply gives w and h, then w × h × 3 raw RGB bytes.

The guest can affect the game only through the exact serial line ATRIUM_OPEN and its [printed pages](#printing). It becomes a door request that the office checks against the interaction rules and records in the [simulation scope](simulation.md). Add guest actions the same way, with fixed messages validated by the owning system. Never pass guest text to paths, commands or method names.

Hardware comes from tools/vm/hardware.json, is compiled into the service and is limited by Hardware.validate. Rebuild after editing it.

## Storage

Each image folder holds an ignored base.qcow2 and images.sha256. A system also has core.qcow2, and the older atrium images a separate kernel and initrd. We build these images and they are frozen: checksums are verified at every start and QEMU never writes to base.qcow2.

A system starts from its own hard disk, set by disk_boot in machine.json. The BIOS runs GRUB from the boot sector, which loads /boot/kernel from the one partition. Only the hard disk is bootable, so a CD or floppy left in a drive does not stop the start. The builder writes /boot/grub/grub.cfg from boot_text and bios_seconds, the length of the start-up screen that counts the memory and lists the drives. The atrium computers still get their kernel from QEMU.

speed holds the most kilobytes and seeks each second for disk, cd and floppy, so the computer is as slow as one from 2002 and its lights and sounds follow. QEMU enforces the limits. The service sets them again for every inserted disk. Without speed the drives are as fast as the host.

keep_changes in machine.json decides where guest writes go:

- false, or absent — the home office computer, the continuity system in .local/images/continuity with one station called home. QEMU writes to a temporary file that is dropped at power-off, so every start is the frozen image. A restart from inside the guest keeps the changes. Sealing is refused.
- true — the east and west demonstration, in .local/vm, which has no machine.json. Each station writes to its own qcow2 overlay.

Decided: when the office gets its save game, a save will attach a snapshot of what the player changed, as an overlay on the frozen image. Rebuilding an image therefore invalidates its snapshots. Reuse the overlays and seal below for this.

darkvm seal and darkvm restore KEY branch both stations together and require both to be off. Saves cover disks only, so computers boot again after a load. Each save deepens the overlay chain. Nothing prunes old overlays yet.

## Removable disks

The guest mounts the real ISO or FAT12 image at /media/CD-ROM or /media/Floppy. While mounted, the drive is an icon on the guest desktop and in the side pane of the file manager, through its own show_mounts setting. The files in it are the files on the image, not links. Both are read-only with no execution, device or set-user-ID permissions. Opening the CD tray disconnects its image. Closing it reconnects a disc left on the tray. The floppy attaches after insertion and disconnects on eject. Power cycles retain the physical selection.

To keep it easy for anyone to use:

- A disk opens its own window, as autorun did, when it goes in or once the desktop is ready if it was in the drive at power-on. The user reported the missing window on 2026-12-20.
- The file manager and text editor open side by side, from the tiled group in .jwmrc and the window sizes in pcmanfm.conf and 90_desk.gschema.override. The two widths must fit 1024 pixels together.
- pcmanfm draws the desktop and the folder windows in one process, and sometimes crashes when a disk with an open window goes out. .session starts it again within a second, so the icons come back. A disk waits for it before opening its window. The fault is in the packaged program. vm_room found it on 2026-12-20.
- The guest disk is mounted with noatime. Its files are newer than the clock of 2002, so otherwise every read also writes, and the light and sound of the hard disk never stop.
- The eject arrow runs our umount in usr/local/bin. For a CD it reports eject cd on COM1, and MediaDrives opens the tray only if it holds a disc. PC floppy drives eject by hand, so the floppy arrow says to press the button on the drive.
- The disk ID is in .id, which the file manager hides.

The home profile has a SCSI CD drive and a 1.44 MB floppy controller. The service accepts a media request with drive cd or floppy and a number from 1 to 255. Zero ejects. It checks the fixed filename against images.sha256 before attaching the raw image through QMP. A missing or changed image is never attached: the drive stays empty, the computer runs on and an unreadable reply becomes a warning in the log. The guest receives fixed drive changes over COM2 and reports the ID read from disk on COM1. The host checks both the display and serial loopback peers against the QEMU process. The guest has no host filesystem access.

### Authoring

1. With an older core, first run `cargo dev image core` once for the drivers and drive icons.
2. Edit the [source folders](../tools/vm/media) or add cd3, floppy3 and so on. The folder name selects the format. The builder writes the ID to a hidden .id file. An ID.TXT in the folder is optional, becomes that file, and its first line must match the folder name. The remaining files can include subfolders. The office maps each entry in the Drives discs and floppies arrays to its one-based image number.
3. Switch off the guest and run `cargo dev image continuity`. The builder stamps files with the guest clock and publishes the system and its disks together in .local/images/continuity. Each cdN.iso is an ISO 9660 image with Rock Ridge and Joliet. Each floppyN.img is a 1,474,560-byte FAT12 image. The boot check swaps all four example disks and checks on the next boot that both second disks are mounted file systems with plain files. Keep cd1, cd2, floppy1 and floppy2 available for the office checks.

The builder reuses the system file walker, staging and checksums. WSL genisoimage and mtools handle the filesystems. QEMU provides the drives and the existing Godot interaction system owns their physical state.

## Building images

Every new computer is a system: a thin layer of its own files over one shared, frozen core. The core is Alpine Linux with the desktop, editor, file manager, browser and terminal.

| Path | Holds |
| --- | --- |
| tools/vm/core | packages to install, files shared by every system, and the install step build.sh |
| tools/vm/systems/NAME/system.json | clock, keyboard, boot_text, bios_seconds, speed, the date of its files and dates for single files by path |
| tools/vm/systems/NAME/files | Files copied onto the disk at the same path. They replace core files |
| tools/vm/yellowwire | [YellowWire](../tools/vm/yellowwire/README.md), a program of our own that every system gets |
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

Files under home/operator belong to the user, all others to root. Scripts that start with #! and Linux programs are executable. The content of continuity is a placeholder for looks, not story.

The Alpine release and checksum are fixed in build.sh and packages are signed, but Alpine replaces packages within a release, so a rebuilt core can differ. The core folder lists the versions used. Rebuild it only on purpose.

The office boots continuity unless told otherwise. Only the atrium computers still use the older Debian build in tools/vm/build.sh.

## Internet

The computer has a made-up Internet of our own HTML files. A hidden server, a second virtual machine with 128 MB and no screen or disk of its own, holds the sites. A telephone line joins the two at 5 KB a second.

- **Sites** — each folder in tools/vm/media/web1 is one site, named after its address, with an index.html. cargo dev image NAME packs them as web1.iso. Folders web2 and up hold other sets. Use relative links inside a site and full addresses between sites. Old browsers show plain HTML best.
- **Going online** — the Internet icon writes dial to /run/power. dial --no-browser only connects, for programs such as YellowWire. Modem (gameplay/computer/modem.gd) plays the call and sends the service a call request with the number of the set. The service starts the server, joins the line when it answers and tells the guest. The browser opens http://search.local/, which lists the sites and searches their pages. Hanging up or switching off ends the server.
- **Server** — tools/vm/server has its init and the search page. It starts from memory on the kernel of the core, gives the PC a list of its addresses and forgets everything after a call. Pages on the sites cannot run programs. Rebuild the core after a change.
- **Line** — tools/vm/src/line.rs passes whole packets between the two machines during a call only, and drops what does not fit, as a modem does. Set modem_kb in speed.
- **Lamps** — the modem on the desk lights PWR with power, CD while connected, OH while it has the line, and RX and TX for 120 ms when packets cross. AA stays dark. Modem.lamps() gives them and rooms/office/accessories.gd shows them.
- **Shared with the telephone** — lifting a receiver that is plugged in ends the call, and the modem cannot dial until it is down again. So does unplugging the phone line or switching off the modem's power, as the user decided on 2026-12-22. Modem.plugged and Modem.powered hold them, and the dial script then reports no answer. The telephone never rings while the modem has the line. The caller tries again after call_after seconds.
- **Other sites later in the story** — set web on the Modem node to another number. It applies from the next call.
- **Test pages** — a site folder with a .gitignore containing * stays on your own PC. Saved copies of real sites belong to their owners, so never commit or release them.

## Printing

Every program prints on one printer, the colour inkjet in the room, through its own print window. In a terminal use lpr FILE.

- **In the guest** — tools/vm/core/files/usr/local/bin/lpr draws each A4 page at 150 dots an inch with Ghostscript and reads its words. GTK hands it PostScript, and plain text is set in a typewriter face. A job stops after ten pages.
- **The browser** — NetSurf never finished its own printing. [netsurf-print.patch](../tools/vm/core/netsurf-print.patch) lays the open page out for the paper, prints it and restores it. build.sh compiles that release and takes only the program. The browser asks for the paper size before the printer.
- **The line** — a virtio serial port that only leaves the guest. [printer.rs](../tools/vm/src/printer.rs) takes pages of exactly one size, unpacks them within fixed limits and drops everything else. It gives the game one page for each paper request, so the rest waits in the computer, and is lost when that is switched off.
- **In the room** — [printer.gd](../rooms/office/printer.gd) asks for a page when it has power, a closed lid and an empty tray. Paper never runs out. It prints strip by strip, and CROSS is the time for each. The sheet goes to the hand and can be inspected, carried, stored and saved.
- **For the story** — [PrintedPage](../gameplay/computer/printed_page.gd).says(passage) tells whether a passage is on a page, whatever the layout. Text that the player changed no longer matches. The words come from the guest: compare them, and never use them as a path, name or command.
- Check: tests/vm/print.gd prints from the terminal, editor and browser. tests/office_lived.gd prints in the room.

Choice, 2026-12-20: the lpr print module that GTK 3 already had in the image, and Ghostscript (AGPL, inside the guest only) from Alpine. CUPS would add a service and a driver for one fixed printer. The game gets pictures instead of PDF files, because reading PDF from an untrusted guest would be a risk.

## Isolation

Guests run with no shared folder or passthrough. The home computer has one network adapter, whose only cable ends in the service and leads to the hidden server. Neither has a route to the host or a real network. The atrium guests have no adapter. The internal site is served inside each guest on loopback, so the two computers cannot reach each other yet. VNC and drive notifications use verified reverse loopback connections. The job object kills QEMU when the service exits. Virtualisation does not protect against hypervisor vulnerabilities.

## Build and check

Requires QEMU in C:\Program Files\qemu with WHPX, and WSL with curl, cpio, e2fsprogs, genisoimage and mtools for images. The builder also accepts Debian packages extracted under .local/media-tools with their libraries. The Debian build also needs apt, dpkg and kmod. From the repository root:

| Command | Purpose |
| --- | --- |
| cargo build --release --locked --manifest-path tools/vm/Cargo.toml | Build the service |
| bash tools/vm/build.sh [home] (inside WSL) | Download Debian packages and rebuild the home or atrium image. Replaces the base, so existing overlays and saves stop matching |
| cargo dev image NAME | Build a system, and the core if there is none. Then start it twice, use it and save .local/desktop.png |
| cargo dev image core | Rebuild the shared core. Existing systems change only when they are built again |
| cargo dev office --system NAME | Open the office with that system on the desk in place of continuity |
| cargo dev vm | Run the Rust tests, build the service, boot east headlessly, then boot the home computer twice, open every file on the four example disks, go online and time a page, print from three programs, use YellowWire, and use it in the office room. Needs .local/vm and .local/images/continuity |

The check sets DARKVM_HOME to a disposable .local/vm_test with hard-linked images and uses the atrium_test campaign, so your own disks and saves stay unchanged. Logs are .local/vm_unit.log, .local/vm_build.log and .local/vm.log. On Windows, cargo dev test also runs the Rust tests.

In the [console](console.md), load scene vm for the office with two test stations, then use vm east status. Other operations are start, pause, resume, restart, release, shutdown, off, save and load. In this test F5 saves and F9 loads.

## Open work

- Move the atrium computers to the shared core, then delete the Debian build. Nothing uses its home image in .local/vm_home any more.
- Attach home computer snapshots to the save game. Until then its changes are lost at power-off.
- The release checks on GitHub run only the Rust tests, because they have no images. Run cargo dev vm locally after changing the service, station, office or checkpoint code. The west computer is not booted by the check.
- The overlay naming and the path of an installed QEMU are fixed in code. A [packaged game](application.md#packaging) brings its own QEMU.
- Quitting the game cuts the power to a running computer. Shut it down first.
- There is no shared guest network or file-change check across save and restore.
