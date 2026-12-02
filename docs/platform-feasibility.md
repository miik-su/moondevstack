# Platform feasibility

The native feasibility checks live with the real adapter so the same assumptions are exercised after each change. They use a spawned long-lived child, a controlled nonzero exit, captured stdout/stderr, and loopback TCP and HTTP servers.

| Capability | Evidence |
| --- | --- |
| Native compilation and example executable | `moon build --target native` |
| Literal argv and safe field parsing | `moon test config --target wasm-gc` |
| Wait, cancellation, retry and recovery | `moon test supervisor --target native` |
| HTTP/TCP, readiness deadlines and health loss | `supervisor/readiness_test.mbt` |
| Output capture, pipe EOF and redaction | `supervisor/log_capture_test.mbt` |
| Actual CLI control and listener closure | `moon test tests/cli --target native` after building |

See [compatibility](compatibility.md) for boundaries that these tests do not establish.
