# Design

The Lua 5.1 plugin reads a manifest from the focused local terminal's current directory. The manifest parser validates all entries before the repository selection prompt. It rejects unsupported YAML rather than guessing at its meaning.

After selection, the action starts a detached `rex do` Lua script. The script creates a synchronizer object and applies the requested changes sequentially. The Rex action handles selection and confirmation; the synchronizer handles cloning and deletion, and the worker handles notifications and results. This keeps the operation lifecycle independent from the UI lifecycle and avoids the 30-second action limit for network operations. Git receives arguments as arrays and runs without interactive prompts.

The workspace and group directories are resolved before use. A newly selected missing checkout is cloned. An existing checkout whose selection was removed is deleted only after the user confirms the change and safety checks succeed. A deletion object captures the checkout and publication facts in a snapshot, then verifies that snapshot immediately before removal. An unchanged selected checkout is updated with a fast-forward-only pull, and dirty or detached checkouts are skipped. Each failure is reported independently.
