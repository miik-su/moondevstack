# Changelog

## Unreleased

- Add a separate Linux soak for memory, descriptor and thread usage during sustained log traffic and authenticated CLI queries.

- Reap Linux CLI service descendants after shutdown or service exit, even when they detach from the original process group.

- Add opt-in cross-terminal status, logs, restart and shutdown through a private instance directory and authenticated loopback connection.

## 0.1.0

- Decode strict JSON service definitions with limits, field-aware errors and duplicate key detection.
- Resolve dependency waves and explain invalid references and cycles.
- Run a foreground native supervisor with bounded startup, process/HTTP/TCP checks, recovery and reverse-order shutdown.
- Add foreground status, logs, restart and down controls, plus check, graph and doctor commands.
- Provide MoonBit demo services, a recovery example, and focused Linux CI.

The first release candidate manages direct child processes in its foreground session. See [compatibility](docs/compatibility.md) for the process and control boundaries.
