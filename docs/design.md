# Design

The project is a Rex plugin scaffold written in Lua 5.1. Its entry point is `lua/rex_umbrella.lua`, which exposes a `setup` function. The function currently performs no actions. Tests live in `tests/` and run with the Lua 5.1 toolchain configured in the Makefile.

Repository discovery, management operations, and their user interface have not yet been specified or implemented.
