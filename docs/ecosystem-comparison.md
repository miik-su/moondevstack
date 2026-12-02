# Ecosystem comparison

| Project | Existing capability | MoonDevStack relationship |
| --- | --- | --- |
| [moonbitlang/async](https://mooncakes.io/docs/moonbitlang/async@0.22.5) | Async process handles and cancellation, pipes, file I/O, HTTP and sockets | Runtime dependency. MoonDevStack supplies the service model, dependency gating and session policy. |
| [moonbitlang/workflow](https://github.com/moonbitlang/workflow) | General workflow orchestration with journaled replay and resume | Related orchestration ideas. MoonDevStack holds a live service session with readiness and process ownership. |
| [moonbitstack/moontask](https://mooncakes.io/docs/moonbitstack/moontask) | Task queues, periodic schedules, retries and a workflow canvas | Retry policy is a shared concern. MoonDevStack supervises local services without a broker or queue. |
| [Process Compose](https://github.com/F1bonacc1/process-compose) | Mature non-container process orchestration with probes, recovery, TUI and API | Closest comparison. Its readiness and recovery model informed this project. MoonDevStack contributes a MoonBit library and foreground CLI. |
| [Docker Compose](https://docs.docker.com/compose/how-tos/startup-order/) | Container startup ordering and readiness conditions | Reference for ready-before-dependent startup and reverse shutdown. MoonDevStack runs local executable children. |

The verified MoonBit packages cover several primitives and adjacent workload types. This comparison does not claim that MoonDevStack is the only MoonBit service orchestrator.
