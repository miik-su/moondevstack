# Security model

`up` executes the selected configuration with the permissions of the calling user. The configuration can select an executable, a working directory and an environment. Review it like other executable project files. The tool provides no filesystem or network sandbox. `check` and `graph` only read configuration and do not start services.

The process adapter passes literal argv entries and disables parent environment inheritance. On Windows the adapter supplies the host `SystemRoot` when it was not explicitly provided. Configured values that occur in output lines cause the line to be omitted. Transformations, arbitrary program output, and secrets supplied by other means can still appear in logs. Avoid passing credentials on command lines or through untrusted services.

The optional cross-terminal listener binds to IPv4 loopback. A newly created 0700 directory holds a 0600 descriptor with an ephemeral 256-bit capability. Both sides verify possession using HMAC-SHA256 and fresh nonces. Use a trusted parent directory. See [instance controls](instance-control.md).

The supervisor works with its own live process handles and never accepts a user-supplied PID. Health checks connect to the hosts in trusted config. A successful health check proves only that the endpoint responded. A different program on the same port can satisfy that check.

Log history is capped at 1,024 lines, and an oversized line is omitted at 4 KiB. Output is serialized as JSON by the CLI, including control characters.
