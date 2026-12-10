# Synchronize repositories

## Selection

Given a focused local terminal whose current directory contains a valid `.umbrella.yaml`, when the user invokes the action, then Rex shows all repositories in manifest order. Each item shows its path as `dir/repo`. Existing directories are selected and show their current branch, or `—` if the branch cannot be determined; missing directories are unselected and show no status. Cancelling the prompt makes no changes.

## Validation

When the manifest is missing, malformed, contains an unsupported construct, or specifies duplicate or unsafe paths, then the action reports an error before starting Git. A remote terminal is rejected.

## Synchronization

When a missing checkout is newly selected, the plugin clones its manifest URL into the derived path. When an existing checkout remains selected, the plugin updates it with a fast-forward-only pull of its current branch; a checkout with a dirty worktree, untracked files, or a detached HEAD is skipped and its reason is reported. When an existing checkout is deselected, the plugin requests its deletion. A selection of no repositories requests deletion of all existing checkouts in the manifest.

If any deletion was requested, a confirmation picker lists every planned clone and deletion by path. All operations are selected initially. The user can remove individual operations from the plan, confirm the rest, or cancel without changes.

Deletion requires the expected Git root and origin, a clean worktree including ignored and untracked files, no stash, nested repository, additional worktree or unreachable Git object, and no unpublished local work. Every configured remote must be reachable and local branches and tags must be verifiably published against current remote references. The verification fetches each configured remote and can update remote-tracking references even if a later check skips deletion. A checkout that fails a check is skipped and its reason is reported.

The checks do not lock the checkout. Another process can change it between the final check and deletion.

Git commands do not prompt for credentials. A failure does not prevent processing the remaining repositories. When processing finishes, the plugin requests a macOS system notification with the counts of cloned, deleted, skipped, and failed repositories. Rex shows each repository's outcome and the reason for a skip or failure even if the notification cannot be shown.
