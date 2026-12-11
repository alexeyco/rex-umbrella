# rex-umbrella

> **Deprecated.** This was an experimental repository and is no longer
> maintained. See my other Rex plugins:
>
> - [rex-git](https://github.com/alexeyco/rex-git) — opens lazygit for the
>   focused terminal's Git working tree.
> - [rex-open-in](https://github.com/alexeyco/rex-open-in) — opens the
>   focused terminal's directory in an editor from Rex's picker.
> - [revue](https://github.com/alexeyco/revue) — reviews Git changes from a
>   coding agent's terminal and sends annotations back to the agent.

A Rex plugin for managing umbrella repositories (less often called [home repositories](https://www.aihero.dev/the-home-repo-pattern)).

From an umbrella repository, open the picker to select repositories. Each item shows its path as `dir/repo`. Existing directories are selected by default and show the current Git branch, or `—` when the branch is unavailable; missing directories are unselected and show no status. Adding a selection clones the repository; removing one requests its deletion. Unchanged selections are left alone.

## Install

Install [Amber](https://github.com/rawnly/amber), make sure the `rex` CLI and Git are available on the Rex server's `PATH`, and add the plugin to your Rex configuration:

```lua
local amber = dofile(os.getenv("HOME") .. "/.local/share/rex/amber/amber.lua")

amber.setup({
  plugins = {
    {
      "alexeyco/rex-umbrella",
      main = "rex_umbrella",
      opts = { key = "cmd+shift+u" },
    },
  },
})
```

Run `rex config reload`, then `amber install`. The default shortcut is `cmd+shift+u`; change `opts.key` to use another binding. If `rex` is not on the server's `PATH`, set `opts.rex_command` to the absolute path of the Rex CLI. The Rex client must support multi-select prompts. The prototype works with local terminal sessions.

## Manifest

Place `.umbrella.yaml` in the current working directory of the focused terminal:

```yaml
- dir: tools
  repos:
    - git@github.com:example/project.git
```

Each group has a directory (`dir`) and a non-empty `repos` list of Git URLs. The checkout path is `<dir>/<repository-name>`, with the name derived from the URL. Group directories and repository names must each be a single safe path component. SSH and HTTPS Git URLs are supported.

The prototype accepts the block-list format above with two-space indentation, comments, unquoted strings, and single- or double-quoted strings. Single quotes inside single-quoted strings are doubled; double-quoted strings support escaped double quotes and backslashes. Other YAML syntax, including flow collections, anchors, multiline strings and additional fields, is rejected. Use quotes for ambiguous scalar values.

## Synchronization

Existing directories are selected initially. Adjust the selection and confirm. Newly selected missing repositories are cloned. Existing repositories whose selection was removed are candidates for deletion; repositories whose selection did not change are updated with a fast-forward-only pull, and dirty or detached checkouts are skipped and reported. When deletion is requested, a second picker shows every planned clone, pull, and deletion. Remove individual operations from that picker if needed, then confirm the remaining operations. Cancelling either picker makes no changes.

Deletion proceeds only after checks establish that the checkout is safe to remove. Local changes, untracked or ignored files, stashes, nested repositories, additional worktrees, unreachable Git objects, unpublished local work, or an unreachable remote cause deletion to be skipped. The plugin fetches each configured remote and compares local work with freshly advertised remote references. Fetching can update remote-tracking references even when a later check skips deletion.

These checks do not lock the checkout against other processes. A concurrent change between the last check and deletion can still be lost.

Git runs without interactive prompts. Configure SSH credentials and trusted host keys beforehand. Operations run in a separate Rex Lua script so network operations can outlive the action's time limit. On macOS, a system notification summarizes the outcome; its appearance depends on notification permissions. A results picker reports each outcome even if the notification cannot be shown. An individual failure does not stop the rest.

## Development

Install Docker and run `make check` and `make test`. See [CONTRIBUTING.md](CONTRIBUTING.md), [the specification](docs/spec/01-sync.md), and [design](docs/design.md).

## License

This project is distributed under the [MIT License](LICENSE).
