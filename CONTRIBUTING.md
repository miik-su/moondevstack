# Contributing

Build with `moon update` and `moon check --target native`. Run focused tests in the affected package. Real process changes should also run the [native supervision smoke checks](docs/testing.md). Before committing, run `moon fmt` and `moon info` and review generated interface changes.

Keep config diagnostics field-specific. Test failure modes with local fixtures and ephemeral ports where possible. When changing supervision behavior, record the effects on startup gating, retries and shutdown in the same change.
