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

A separate Linux resource check (`moon test tests/resources --target native`) records the PIDs of 25 consecutive child attempts and compares the supervisor's open descriptor count before and after. This exercises repeated restart cleanup. On Linux, `moon test tests/descendants --target native` exercises detached descendants on explicit shutdown, forced restart, root failure and abrupt supervisor exit. It also checks that unrelated children survive and the executable's search path does not leak into the service environment.

The separate Linux soak checks steady-state resources under sustained stdout and stderr traffic and repeated authenticated CLI queries. Run it from the repository root after a native build:

```sh
moon build --target native
MOONDEVSTACK_SOAK_SECONDS=180 moon test tests/soak --target native
```

The soak warms up for 10 seconds, samples live RSS, file descriptors and thread counts every five seconds, and verifies all three processes exit on shutdown. The checked processes are the supervisor, the per-attempt reaper and the log producer. RSS may grow at most 24 MiB for the supervisor and 8 MiB for each child after warmup. Descriptor and thread peaks may rise at most by two for each process. The test checks ongoing log eviction and the 50-line CLI read limit. RSS is a regression budget for this workload, with no claim about other workloads or arbitrary durations.

Run the [Linux resource soak workflow](https://github.com/miik-su/moondevstack/actions/workflows/soak.yml) manually for longer durations between 60 and 7,200 seconds.
