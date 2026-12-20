# Tests

- Add synchronous suites here as test_name.gd extending RefCounted. Implement func run(check: Callable) -> void and call check.call(condition, message). The runner discovers test_ scripts recursively. Keep helpers under other names.
- Check observable outcomes and negative or boundary cases. Show that a regression check fails for the target defect. Avoid tautologies and checks that pass when setup fails.
- Use dedicated scenes for asynchronous input or physics. Verify initial state, action and resulting state. See [verification](../docs/verification.md) for the isolated example.

For office clipping, follow [collision checks](../rooms/office/progress.md#collision-checks). Preserve failing inputs. Check physical outcomes and container contents. Never delay release for screenshots.
