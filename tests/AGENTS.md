# Tests

- Add synchronous suites here as test_name.gd extending RefCounted. Implement func run(check: Callable) -> void and call check.call(condition, message). The runner discovers test_ scripts recursively.
- Check observable outcomes and negative or boundary cases. Show that a regression check fails for the target defect. Avoid checks that pass when setup fails.
- Every bug gets a test. Run it without the fix to see it fail, then with the fix to see it pass. Put it in a suite that cargo dev test runs. If a bug cannot be tested automatically, say why in your reply.
- Checks that play the office extend tests/ui/office_check.gd. Widen it instead of adding helpers.
- Use dedicated scenes for asynchronous input or physics. Verify initial state, action and resulting state.

For office clipping, follow [collision checks](../rooms/office/progress.md#collision-checks). Preserve failing inputs. Check physical outcomes and container contents. Never delay release for screenshots.
