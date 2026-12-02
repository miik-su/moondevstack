# Configuration

The default file is `moondev.json`. Pass `--config FILE` to select another file. The file is UTF-8 JSON. Unknown and duplicate keys are rejected. The CLI reads at most 256 KiB, and the parser bounds JSON nesting to 16 levels. A stack contains 1–128 services, named with 1–64 ASCII letters, digits, underscores or hyphens.

| Field | Meaning | Default |
| --- | --- | --- |
| `parallelism` | Maximum concurrent startups, 1–32 | 4 |
| `services.NAME.command` | Executable followed by literal argv entries | Required |
| `cwd` | Child working directory, relative to the launching terminal or absolute | Current directory |
| `env` | Explicit environment bindings forwarded to the child | Empty except Windows runtime baseline |
| `depends_on` | List of services that must be ready before this child starts | Empty |
| `health` | Readiness and liveness probe | `{"type":"process"}` |
| `startup_ms` | Readiness deadline in milliseconds, 100–300000 | 10000 |
| `restart` | Restart policy | `{"policy":"never"}` |

TCP probes use `{"type":"tcp","host":"127.0.0.1","port":8080}` and default to loopback when `host` is omitted. HTTP probes use `{"type":"http","url":"http://127.0.0.1:8080/health"}` and accept HTTP 2xx responses. HTTP and TCP are probed periodically after readiness. Three consecutive failures stop the child and count as a failed attempt. A process probe checks only child liveness.

Use `{"policy":"on-failure","max_attempts":3}` to allow three retries in addition to the initial attempt. Backoff starts at 250 ms and caps at 5 s. Startup failures, unhealthy services and nonzero post-readiness exits spend the budget. Explicit restart resets the selected child's budget. A clean post-readiness exit consumes no retries.

Prefer absolute executable paths or paths relative to the specified working directory. Commands are passed to the process API as argv; the CLI does not interpret shell syntax. See the [two-service example](../examples/multi-service/moondev.json).
