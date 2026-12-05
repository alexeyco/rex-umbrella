# Contributing

Contributions are welcome. Explain the problem and intended behavior, and keep documentation aligned with the implementation.

## Development

Install Docker and run `make check` and `make test` from the repository root. Include the commands and results in your pull request. Report security issues as described in [SECURITY.md](SECURITY.md).

Run `make integration` with Python 3, Lua, and Git installed locally to exercise deletion against disposable local Git repositories. The test does not contact a remote server.
