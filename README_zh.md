# MoonDevStack

MoonDevStack 是用 MoonBit 编写的本地多服务开发环境编排工具。它在启动前校验依赖图，在上游就绪后启动下游，并为子进程提供健康检查、有界重试和日志汇总。

在仓库根目录执行：

```sh
moon update
moon build --target native
moon run --target native cmd/moondev -- check --config examples/multi-service/moondev.json
moon run --target native cmd/moondev -- up --config examples/multi-service/moondev.json
```

示例包含两个 MoonBit HTTP 服务，监听本地的 19171 和 19172 端口。在前台会话中输入 `status --json` 查看状态，`logs --service api` 查看最近输出，`restart web` 重启 Web 服务，`down` 按逆依赖顺序关闭。另有 `graph --format dot` 和 `doctor` 命令。

用 `up --config examples/failure-recovery/moondev.json` 可以观察一次启动和两次重试。服务最终失败后，CLI 以退出码 1 结束。

在 Linux 上，给 `up` 加上 `--instance .moondev`，即可在另一个终端运行 `status --instance .moondev --json` 或 `down --instance .moondev`。详见[跨终端控制](docs/instance-control.md)。

只运行受信任的配置。服务继承当前用户的 OS 权限，Linux CLI 在关闭、重启或服务退出时回收服务的后代进程，包括脱离原进程组的后代。Windows 仍管理直接子进程。详见[配置](docs/configuration.md)、[架构](docs/architecture.md)、[兼容性](docs/compatibility.md)、[安全](docs/security.md)和[测试](docs/testing.md)。
