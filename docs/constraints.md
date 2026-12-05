# Constraints

- Rex runs plugin configuration in Lua 5.1 and requires a client with multi-select prompts.
- The focused terminal must be on the same server as the plugin action.
- `rex` and `git` must be available on the server's `PATH`.
- The manifest parser implements only the documented subset of YAML.
- Git authentication and host verification must work without interactive input.
- Existing checkouts are deleted only when they pass the documented safety checks.
