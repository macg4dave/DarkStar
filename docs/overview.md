# Project overview

DarkStar is a first-person 3D espionage RPG in Godot 4.8. The player investigates people and organisations in a persistent world by moving through physical spaces and operating real computers. Outcomes come from independent systems reacting to each other, not from rigid mission scripts.

## Pillars

- **Real computers** — in-world machines are genuine Linux guests in QEMU, managed by a Rust service. This is the defining feature. Never substitute a scripted imitation.
- **Connected simulation** — an action on a computer can unlock a door, leave a security record, prompt a message from a person and satisfy an objective through shared interfaces.
- **Scripted people** — NPCs appear only as scripted text pop-ups. They have no bodies, routines or simulation.
- **Coherent information** — emails, calendars and files derive from authoritative world facts. Errors and lies in them are deliberate.
- **Persistence** — physical state and guest disks save and restore together.

## Boundaries

- Story, production characters, organisations, missions, RPG progression and combat are undecided. Do not invent them. Use generic demo content kept apart from production content.
- Ordinary play must not need external AI, paid services or internet access. Content is fictional and contains no real personal data.
- Guests are untrusted. They get no host files, devices, credentials or external network.

## Briefs

The [brief folder](../Promts%20to%20be%20made) holds the full requirements. Read only the brief for the current task, starting with its headings. Briefs state intent. Code and subsystem notes state what exists. Status last reviewed 2026-12-19 from code and notes, not by auditing every requirement.

| Brief | Scope | Status | Current facts |
| --- | --- | --- | --- |
| [Data-driven Godot game architecture](../Promts%20to%20be%20made/Data-driven%20Godot%20game%20architecture) | Developer console, despite the filename | Foundation built | [Console](console.md) |
| [auto-gameplay](../Promts%20to%20be%20made/auto-gameplay) | Automated gameplay testing | Foundation built | [Testing](testing.md) |
| [auto-proform](../Promts%20to%20be%20made/auto-proform) | Profiling, budgets and regression | Partial. Baseline, comparison and soak exist. No versioned resource budgets | [Testing](testing.md#measurements-and-ci) |
| [uni-first](../Promts%20to%20be%20made/uni-first) | First-person interaction | Foundation built | [Interaction](interaction.md) |
| [persistent-world](../Promts%20to%20be%20made/persistent-world) | World state and saves | Foundation built | [Persistence](persistence.md) |
| [mod-events](../Promts%20to%20be%20made/mod-events) | Event-driven simulation | Foundation built | [Simulation](simulation.md) |
| [vm-setups](../Promts%20to%20be%20made/vm-setups) | Virtual computers | Proof of concept | [Computers](computers.md) |
| [npcs](../Promts%20to%20be%20made/npcs) | NPC simulation | Superseded on 2026-12-19. The simulation was removed. NPCs are scripted text pop-ups, working in a test room and on the office phone | [Dialogue](dialogue.md) |
| [world-stuff](../Promts%20to%20be%20made/world-stuff) | Emails, documents and other digital content | Not started. Depends on computers. Its NPC simulation parts are superseded | None |
| [office](../rooms/office/brief.md) | Main demo: one detailed office with a working computer | Stage 3, computer, in progress | [Progress](../rooms/office/progress.md) |

Update a row when its status changes. Keep implementation detail in the subsystem note.
