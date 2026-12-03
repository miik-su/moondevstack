# Compatibility

The service supervisor and CLI use the MoonBit Native target and the official async package. The pure configuration, graph, lifecycle and log packages also run with the wasm-gc backend.

Linux is the first deployment target and has a focused GitHub Actions workflow. A Windows Native build and the supervisor smoke cases also run with the MoonBit 20261126 toolchain. macOS process behavior has not been verified.

Use programs that stay in the foreground. MoonDevStack owns the direct child handles returned by the runtime. Process groups, Windows Job Objects, and detached descendant collection are outside the current contract. The CLI uses stdin on all supported environments. The optional cross-terminal listener uses POSIX file permissions and is covered by Linux CI. Windows uses stdin controls. Sessions still run in the foreground.
