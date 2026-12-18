# AGENTS.md

Monarchy — repeatable system setup for Arch Linux (CachyOS with ZFS) running
Omarchy. See `README.md` for installation and `docs/monarchy.md` for how the
Omarchy overlay is put together.

## No names

Do not add a person's username or name to this repo. Not in `lib/`, not in
`monarchy/`, not in `docs/`, not in comments, not in examples.

Account identity is a fact about a machine, not about this repo. Roles live in
`/etc/monarchy/users.conf` on each box; the repo holds only what each role gets.
See `CONTEXT.md` for the roles.

This keeps usernames free to change without breaking anything, lets someone fork
the repo without inheriting a stranger's household, and keeps personal
information out of a public repository. Names already in git history are a
separate matter and are not in scope.

Use `king`, `queen`, `kid`, `serf` in examples and placeholders.

## Coding standards

`CODING_STANDARDS.md` at the repo root. It governs what is worth a test — the
bar is "could this leave someone stranded, or is it irreversible?" — and
forbids tests that grep a source file or assert that a string is absent.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues, via the `gh` CLI.
See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical roles, each label string equal to its name.
See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` and `docs/adr/` at the repo root.
See `docs/agents/domain.md`.

### Moving to a new Omarchy release

Monarchy tracks an official Omarchy package from the `[omarchy]` repository —
not a fork, not a clone, not a git commit. Which package (`omarchy` or
`omarchy-dev`) and channel (`stable`, `rc`, `edge`) is a fact about each box,
read from what is installed and from `pacman.conf`; the repo serves every
channel at once (ADR 0009), but only `omarchy` on `stable` must always work;
the others are best effort (ADR 0013). There is no pin to bump. `monarchy-update` rebuilds the two local packages in
`pkgbuilds/`, installs the current package from the box's channel, and holds
back any new binary, migration or base-package row on a brick path that is not
yet classified into `monarchy/bin.deny`, `monarchy/bin.wrap`,
`monarchy/migrations.deny` or the package lists. The update finishes, warns,
and raises a notification that opens an agent for a recommendation (ADR 0017).
Classifying it is a human call.

A row in `migrations.deny` is then enforced, not just recorded: the `user` unit
marks it complete under `~/.local/state/omarchy/migrations/` so `omarchy-migrate`
stops offering it. Only names the package still ships are marked, so a row that
has gone stale stays visible to the classification guard.
