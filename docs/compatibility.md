# Compatibility

The service supervisor and CLI use the MoonBit Native target and the official async package. The pure configuration, graph, lifecycle and log packages also run with the wasm-gc backend.

Linux is the first deployment target and has a focused GitHub Actions workflow. A Windows Native build and the supervisor smoke cases also run with the MoonBit 20261126 toolchain. macOS process behavior has not been verified.

Keep the service's main process running for as long as the service is needed. The Linux CLI starts each attempt under a dedicated child subreaper and needs a mounted procfs with `/proc/thread-self/children`. It reclaims orphaned descendants even when they have changed session or process group. On other platforms, MoonDevStack owns the direct child handles returned by the runtime. Embedders can opt into Linux tree ownership by giving `Session::new` the absolute path to the `moondev` executable as `linux_launcher`. The CLI uses stdin on all supported environments. The optional cross-terminal listener uses POSIX file permissions and is covered by Linux CI. Windows uses stdin controls. Sessions still run in the foreground.
