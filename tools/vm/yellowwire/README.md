# YellowWire

A made-up file-sharing program for the computer in the game, a play on LimeWire as it was around 2002. It is all a parody and a joke. It will be part of the gameplay later. This folder is for the program and everything it shows.

**Status and open work** — started on 2026-12-20. The player opens it from its icon on the desktop, and it dials the Internet if the computer is offline. Then the player searches, downloads and cancels. Downloads pull real bytes over the telephone line, so the lamps of the modem flicker. [files.txt](files.txt) holds the joke files, each a size in KB, a tab and a name. Add a line for each new one. A third part, arrives, marks a file that really comes. None has it yet. An arrived file is kept on the desktop, as zero bytes of its size until the story gives it more. cargo dev package names FLTK and the Rust libraries in licences/yellowwire.txt.

**Decided by the user**

- The name is YellowWire.
- All the information in it is nonsense that we make up.
- The shared files are only jokes that sound like file names of the time: misspelt stars and actors, parodies of films from 2002 to 2004, double endings and sizes that give them away, such as Brittany.Spears.MP3.exe at about 180 KB.
- A fake song that ends in .exe is a trap, as it was then. Running one gives the computer in the game a make-believe virus. It is only a show inside the guest, never real harmful code.
- Only the file that the story wants ever arrives. Every other download starts well, at about 5 KB a second, then sinks to 0.1 and never finishes. The player should feel the pain of the time.
- On 2026-12-22: it dials the Internet itself when it opens offline. The lamps of the modem must work with it. Song names carry spelling and capital letter mistakes, such as bRITNEY sPEARS from caps lock. Arrived files go to the desktop.

**Rules that already apply**

- It runs inside the guest and only ever reaches the hidden server, as the [Internet](../../../docs/computers.md#internet) does. It never shares, finds or downloads a real file, and has no way to a real network.
- It needs the modem, so lifting the telephone cuts it off too.
- Use our own name, logo and look. Do not copy the LimeWire logo. Star names appear only as misspelt jokes in file names, never with real songs, pictures or recordings, and never in anything crude about a real person.

**Open questions**

- What the player does with it in the story
- Which of the .exe traps arrive. The user confirmed on 2026-12-20 that the player will really download the virus later
- What the make-believe virus does, and how the player gets rid of it
- Which file the story wants, and how the player can tell

**Ideas for the pain, not decided**

- The time left climbs from 12 minutes to 3 days, and now and then to a hopeful 2 minutes.
- It sticks at 99%.
- Queued, number 47 in line. Then number 48.
- The only person who has the file goes offline.
- Lifting the telephone loses the download, and it starts again from nothing.

**How it is made**

- [search.rs](src/search.rs) finds files and forgives spelling. [download.rs](src/download.rs) decides how fast each one comes. [main.rs](src/main.rs) is the window and [paint.rs](src/paint.rs) draws it.
- It is online while the guest has /run/online, as the Internet icon makes it. [line.rs](src/line.rs) dials with dial --no-browser on opening and on a search while offline. Each second it asks search.local/cgi-bin/peer for as many bytes as its downloads moved, in a thread of its own. The server sends zeros, at most 16 KB at once.
- See it on your own PC: cargo run --manifest-path tools/vm/yellowwire/Cargo.toml -- --show "britney spears" 90. Add a PNG path to save a picture instead. The program in the game does not have this.
- cargo dev image yellowwire tests and builds it for the guest with [build.sh](build.sh). cargo dev image continuity does that when the source is newer, then puts it on the disk.
- Checks: cargo dev test runs its tests. cargo dev vm runs tests/vm/yellowwire.gd, which opens the icon, waits for the call it makes, searches and downloads, and needs packets received meanwhile.

Choice, 2026-12-20: [FLTK](https://www.fltk.org) through [fltk-rs](https://github.com/fltk-rs/fltk-rs) (MIT, FLTK itself LGPL with an exception for static linking). It is a toolkit of the late nineties, so its plain look is right without any work, and the guest already has every library it needs. LimeWire was written in Java, which would add a large runtime. GTK 3 is in the guest but looks newer. WireShare and other real file-sharing programs were found, from listings only, and not used, because they share real files. png (MIT or Apache-2.0) saves the picture.
