# Cross-terminal instance control

Start a foreground session with a new instance directory under a trusted parent directory:

```sh
moon run --target native cmd/moondev -- up --config examples/multi-service/moondev.json --instance .moondev
```

From another terminal in the same checkout:

```sh
moon run --target native cmd/moondev -- status --instance .moondev --json
moon run --target native cmd/moondev -- logs --instance .moondev --service api
moon run --target native cmd/moondev -- restart web --instance .moondev
moon run --target native cmd/moondev -- down --instance .moondev
```

`down` acknowledges the request. The foreground process then waits for its services to stop and removes the instance directory. After an unclean exit, use a different directory or remove the old one after confirming the old supervisor exited. An existing directory is never reused by `up`.

The supervisor listens on an ephemeral IPv4 loopback port. It creates the instance directory with mode 0700 and the endpoint file with mode 0600. Fresh nonces and HMAC-SHA256 authenticate both sides before the supervisor accepts a command. Keep the directory under a parent that other users cannot modify, and exclude it from version control. The same operating-system account can read its capability.

The protocol is local and does not encrypt replies. It allows at most eight concurrent control connections and bounds request size and connection time. Linux CI tests this mode. Windows continues to use in-terminal controls.
