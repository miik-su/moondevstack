# Focused verification

```sh
moon check --target native
moon test config --target wasm-gc
moon test graph --target wasm-gc
moon test lifecycle --target wasm-gc
moon test logging --target wasm-gc
moon test supervisor --target native
```

The native tests use real children and ephemeral loopback listeners. They check that HTTP readiness gates launch, TCP readiness is observed, sustained HTTP failure is detected, timeouts cancel children, retry budgets hold, explicit restart completes and stdout/stderr are filtered. The pure tests verify strict input, concrete cycle diagnostics, lifecycle transitions and bounded log history.

To manually exercise the CLI, use the [two-service demo](../README.md). Check `status --json`, restart `web`, verify that its start count increments, and enter `down`. The failure demo should return code 1 with `starts: 3`, `retries: 2` and child `exit_code: 7`.

After building the Native artifacts, run the same foreground path automatically with `moon test tests/cli --target native`. The check exercises stdin controls and confirms that both demo ports are closed once `down` returns.

Linux runs an additional cross-terminal case that checks 0700/0600 permissions, directory collisions, incorrect authentication, successful restart and shutdown, and removal of the instance descriptor.

A separate Linux resource check (`moon test tests/resources --target native`) records the PIDs of 25 consecutive child attempts and compares the supervisor's open descriptor count before and after. This exercises repeated restart cleanup. On Linux, `moon test tests/descendants --target native` exercises detached descendants on explicit shutdown, root failure and abrupt supervisor exit. It also checks that unrelated children survive and the executable's search path does not leak into the service environment. Long-duration memory profiling is separate.
