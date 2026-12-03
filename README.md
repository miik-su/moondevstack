# MoonDevStack

[中文说明](README_zh.md)

MoonDevStack runs cooperating local development services in one foreground session. It validates the dependency graph before starting anything, waits for readiness, and supervises child processes with bounded restart budgets and log retention. The CLI and library are written in MoonBit.

From a repository checkout, run:

```sh
moon update
moon build --target native
moon run --target native cmd/moondev -- check --config examples/multi-service/moondev.json
moon run --target native cmd/moondev -- up --config examples/multi-service/moondev.json
```

The example starts two MoonBit HTTP services on loopback ports 19171 and 19172. Enter these commands in the foreground session:

| Command | Effect |
| --- | --- |
| `status` or `status --json` | Show readiness, start attempts, retries and failure details. |
| `logs` or `logs --service api` | Return up to 50 retained output lines with stream and elapsed time. |
| `restart web` | Replace the running child for the selected service. |
| `down` | Stop children in reverse dependency order and exit. |

On Linux, add `--instance .moondev` to `up` to enable authenticated controls from a second terminal. See [cross-terminal controls](docs/instance-control.md) for usage and directory requirements.

Outside a session, use `graph --format dot` to export a graph and `doctor` for a quick check of the current working directory and default config file. See [configuration](docs/configuration.md), [architecture](docs/architecture.md), [compatibility](docs/compatibility.md) and [testing](docs/testing.md).

For a bounded failure demo, run `up --config examples/failure-recovery/moondev.json`. It exits with status 1 after one initial attempt and two retries. Run all examples from the repository root.

Run only trusted configurations. Services run with your OS permissions. See [the security model](docs/security.md) for process ownership, environment and logging limits.

Licensed under [Apache-2.0](LICENSE).
