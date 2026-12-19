# Simulation

The session composition root owns one [scope](../core/sim_scope.gd), its [clock](../core/sim_clock.gd) and the services it connects. No autoload or production tick driver. Existing Interactable.changed and Interactor.lifecycle remain local. Use direct typed calls between collaborators and native signals for independent observers. A [GDQuest-style singleton](https://www.gdquest.com/tutorial/godot/design-patterns/event-bus-singleton/) simplifies distant hookups but shares subscriptions across worlds. [LimboAI](https://github.com/limbonaut/limboai) offers MIT state machines and behaviour trees with native build/version maintenance. Neither supplies our save fence or durable deadlines. Native signals expose connections and avoid routing each local action through a central dispatcher. Scene timers suit presentation but lack durable IDs and explicit offline advancement. Keep the sorted bounded queue until profiling warrants a heap.

**Status and open work** — scope, clock, tracing and saved deadlines work. Open: only test fixtures register owners. No production session, clock driver, NPC or mission owner exists.

## Interface index

| Owner | Commands | Pure queries | Outcomes or consumers |
| --- | --- | --- | --- |
| Scope | register, unregister, enter, leave, record, dispatch, bind, capture, load_state | idle, inspect, recent, metrics | Session diagnostics only |
| Clock | register, schedule, cancel, reschedule, advance | pending, snapshot, inspect, valid | Registered kind calls (target, cause) returning Error |
| [Test terminal](../tests/dev/simulation.gd) | request | endpoint | Exact unlock packet to Device.operate |
| Test power and device | on, off, operate | available | Validate target and power before Door.unlock |
| Test door | unlock | is_locked | unlocked(entity: String, cause: int) to Security.note and Objective.evaluate |
| Test security and objective | note, evaluate | records, satisfied | Persistent count and derived condition |

Add rows for new interfaces. Register a short ID, zero-argument detached query, command names and actual signals for discovery. Metadata never grants invocation rights. Connect named methods at composition, disconnect on deactivation, unregister departing owners and avoid closures retaining receivers. Godot removes freed receivers. Keep durable job handlers alive for the session.

## Consistency

Validate in the owner. Return Error on rejection and suppress success signals on failure or no change. Start a root cause with scope.record and pass its returned integer through calls and scheduled jobs. Record failures including ERR_METHOD_NOT_FOUND for unknown commands. Use enter(owner) before mutation, fail on refusal, commit all fields, dispatch a past-tense signal and leave on every acquired path. The scoped helper supports entity ID and cause. For richer contracts use explicitly typed native signals with scalar snapshots and record their metadata separately. Never transport scene nodes or mutable state.

Delivery is synchronous on the main thread. No subscriber order guarantee, rollback or deferred event queue. The guard rejects active-owner recursion, depth above 16 and more than 64 entries per reaction chain. Use an explicit coordinator for coupled writes, preflight all participants and publish only after all writes. Keep transient deferred work cosmetic. Persist outstanding required operations with stable IDs and reconcile retries at their owner.

A technical notification may invalidate a cache. Requery on activation, restore and relevant changes. Missions evaluate current conditions on acceptance too. Perception or communication owners decide what evidence reaches a character before changing knowledge. Guests get a narrow packet adapter with trusted source binding, verb and shape checks, then owner authorization. Never resolve guest paths, object references or arbitrary method names. The fixture models one endpoint only.

## Time and saves

One world tick represents one simulated millisecond. Only the session driver advances integer ticks. Accumulate fractional scaled physics delta, preserve the remainder and apply acceleration once. Pause stops advancement. Real monotonic microseconds measure cost only. Use physics steps for bodies, render frames for visuals, scheduled callbacks for sparse or periodic work and no polling for dormant records. Workers return data to validate on the main thread. Route unloaded targets by permanent ID to their record owner. Capture before unloading and rebind before reactivation.

Schedule positive relative delays. Zero ID means rejection. Rescheduling preserves ID. Order is deadline then ID. Both pending jobs and calls per advance are capped at 4096. A failed handler consumes its job and stops at its tick. Missing handlers or budget exhaustion leave work queued. Check the result and current tick before continuing toward the original deadline. Same-tick work can resume with advance(0). Schedule retries explicitly.

Register kinds and call scope.bind(store.world) before inspection. Under the [checkpoint fence](persistence.md), stop commands and time, capture committed owners, relationships and scope.capture(world) in the store callback. Busy scopes refuse capture. Version 1 globals sim_clock and sim_sequence retain time, job IDs, deadlines, targets, causes and sequence. Absent globals start empty. Validate required parts and target relationships during staging. After successful restore call scope.load_state(store.world), rebind owners, recompute derived state and resume. Keep provider references in the external manifest. Trace rows, subscribers, pause controls and counters are transient. Trace clears on load. IDs are branch-local. Save subsystem RNG state when needed. Seeded console plans reproduce command inputs, without guaranteeing physics, worker or guest ordering.

## Inspection and verification

Use [console](console.md) help sim, sim reset, sim trace, sim request, simulation, then chain unlocked gate door. Use the returned cause in chain * * * 1 for a fresh run. Filters are kind, entity, owner, cause, since and until inclusive. Zero cause matches all. Last 32 matches from 256 rows. sim quiet stops recording. sim schedule 10, sim save, sim advance 10 and sim load exercise the pending branch under user://dev_saves/simulation_demo. sim pause and sim resume control this isolated clock independently of scene pause.

Run python tools/dev.py unit simulation and python tools/play.py run simulation. Add negative cases, restore and correlated outcome checks for new contracts. SIM_PROFILE measures 10000 traced deliveries. Console metrics includes cumulative inclusive dispatch microseconds, events per real second since reset, blocked entries and pending jobs alongside process memory. simulation exposes subscribers, per-publisher costs, handler costs by kind and the first 16 jobs. Nested costs overlap. Engine memory is process-wide and does not isolate event allocations.
