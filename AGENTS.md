# Agent instructions

This repository contains a Lua 5.1 Rex plugin for managing umbrella repositories. When changing synchronization behavior, read `docs/spec/01-sync.md` and keep the behavior descriptions in `docs/design.md` and the sync section of `README.md` aligned with the implementation.

Keep plugin code in `lua/` and tests in `tests/`. Verify Rex APIs against their documentation before adding integration code. Run `make check` and `make test` after Lua changes. Keep repository documentation in English.
