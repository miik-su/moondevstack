# Release preparation

Run the targeted checks in [testing](testing.md), then run `moon package`. The current module name is `miik-su/moondevstack`. The archive is written beneath `_build/publish`. For a verified release, use the registry account that owns the `miik-su` namespace and publish only after reviewing the archive contents and package metadata.

The GitHub source and CI are available before a Mooncakes version is published.
