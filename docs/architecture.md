# Architecture

`config` owns the typed service model and strict JSON parser. `graph` resolves a stable set of startup waves and reports missing dependencies and complete cycle paths. `lifecycle` defines phase transitions and retry delays. Those packages are usable without the native runtime.

The native `supervisor` owns one foreground session. It starts services up to the concurrency limit when all of their direct dependencies are healthy. Unstarted dependents become blocked when an upstream service reaches a terminal state. Already running dependents keep running if their upstream is restarted or fails. Session state stays in the owning process.

The native adapter wraps the official async process, HTTP and socket APIs. Each attempt owns a process and two output collectors in a task group. On Linux the CLI runs the actual service under a dedicated child subreaper. An owned pipe closes on cancellation or when the supervisor exits. The helper gives the service root a short grace period and then reaps adopted descendants until the kernel reports that it has no children. The in-memory log ring merges lines from both streams. It tracks discarded records and drains available output for a bounded time after normal child exit.

The `down` control stops admitting new work, cancels services in reverse dependency waves, and waits for cancellation to settle. A terminal signal uses the async runtime cancellation path. The default session only uses stdin. An optional authenticated loopback listener exposes the same session commands. Both modes use the same process handles and never schedule shutdown from a PID file.

Application packages expose MoonBit interfaces. The CLI is a thin client for configuration, graph output, diagnostics, and interactive session control.
