# Releases

- Purpose and entry — how a beta or a full version reaches players. Ask for the [prepare-release skill](../.agents/skills/prepare-release/SKILL.md) to be followed.
- Contract — config/version in project.godot is the only place the version is set. [CHANGELOG.md](../CHANGELOG.md) holds what players will notice. tools/dev/src/release.rs checks both.
- Status and open work — the workflows have not run yet. GitHub cannot package the game, because the computer images exist only on the PC that built them. The program is not signed.
- Checks — cargo dev release check VERSION, and the tests in release.rs.

## Versions

| Version | Meaning |
| --- | --- |
| 0.1.0-beta.1 | First test of what becomes 0.1.0. Fixes go in beta.2 and so on |
| 0.1.0 | The beta that proved good, packaged again under its final name |
| 0.1.1 | Only fixes |
| 0.2.0 | Something new to play |
| 1.0.0 | The first full version. Until then every release is marked as a pre-release |

Never change the files of a published version. Make the next one.

## Steps

1. **Prepare** — on the working branch set config/version, and rename Unreleased in the changelog to the version with a new empty Unreleased above it. Run cargo dev release check VERSION, cargo dev test and cargo dev vm.
2. **Merge** — commit, merge to master and push. Releases are only made from master.
3. **Check and draft** — gh workflow run release.yml -f version=VERSION. It refuses a used version, runs every check on clean machines and makes a draft that only the owner can see. If it fails, fix the cause on master and start it again.
4. **Package** — on the PC with the images, check out the commit of the draft with no local changes and run cargo dev package. Then run gh release upload vVERSION with the zip and SHA256SUMS.txt from .local/package. If master moved on, use git switch --detach COMMIT first.
5. **Play** — download the zip from the draft and play it on a PC without Godot or QEMU: start, use the computer, dial up, save, load and quit.
6. **Publish** — gh workflow run publish.yml -f version=VERSION. It refuses a package with a wrong checksum, or one built from another commit or with uncommitted changes.

If the draft turns out bad, delete it, fix the fault and go back to step 1 with the same version. Once published, use the next beta number.

## When GitHub is used

- **Actions** run only for a release, started by hand. Nothing runs on a push, a pull request or a timer. Between releases, run the checks on your own PC.
- **Issues** are only for big things that need a plan. Fix small bugs and changes directly, and record open work in the note of its subsystem. Agents do not open issues unless asked.
- Actions are pinned by commit. Look for newer ones when preparing a release.

Decided by the user on 2026-12-20. The draft first, then publish steps follow TillyOS.
