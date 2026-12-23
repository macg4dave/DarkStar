# Tests

Keep tests modular, shared and non-duplicative. Never copy-paste wait loops, setup boilerplate or parallel test harnesses across test files.

## Modular workflow and delete-before-add

- Before adding a test helper or check, run `cargo dev functions tests` and `rg` for existing helpers.
- Checks that play the office must extend tests/ui/office_check.gd. Widen it instead of adding per-test helpers or duplicate setup/wait code. Use `run_stages`, `check_eq` and `check_near` so `--only STAGE` works and failures show actual vs. expected without debug-print reruns.
- If a defect appears in duplicated test code, merge the copies into one shared helper and delete the duplicates in the same change. Delete obsolete assertions or dead test helpers when replacing behaviour.

## Writing checks (GDScript & Rust)

- **Test-based coding is mandatory:** write failing tests for every new feature, physics behaviour, and bug fix—covering positive, negative, and boundary cases—and wire every new suite into `tools/dev/src/main.rs` (`OFFICE`, `lint()`, or `docs_stage()`) in the same change.
- Follow [GDScript standards](../docs/gdscript.md): static typing everywhere and small single-responsibility stage functions.
- For Rust crates (including GDExtensions like `tools/xpbd_sim`), keep pure simulation math in runtime-independent structs tested with fast `#[cfg(test)]` unit tests run by `cargo dev docs`.
- Add synchronous suites here as `test_name.gd` extending `RefCounted`. Implement `func run(check: Callable) -> void` and call `check.call(condition, message)`. The runner discovers `test_` scripts recursively.
- Check observable outcomes and negative or boundary cases. Show that a regression check fails for the target defect. Avoid checks that pass when setup fails.
- Every bug and feature gets a test. Run it without the fix to see it fail, then with the fix to see it pass. Put it in a suite that `cargo dev test` runs. If something cannot be tested automatically, say why in your reply.
- Use dedicated scenes for asynchronous input or physics. Verify initial state, action and resulting state.
- For office clipping, follow [collision checks](../rooms/office/progress.md#collision-checks). Preserve failing inputs. Check physical outcomes and container contents. Never delay release for screenshots.
