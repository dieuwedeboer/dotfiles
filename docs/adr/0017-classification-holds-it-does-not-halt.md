# Classification holds; it does not halt the update

A new Omarchy release can bring a binary, a migration or a base-package row
that sits on a brick path and that nobody has classified yet. The update no
longer stops on it. It holds the thing back, finishes everything else, and
says so: a yellow warning in the run, and a notification that opens the
default coding agent with a recommendation. Classifying it is still a human
call, made once in the same lists as before.

## What this replaces

`monarchy_classify_check`, the `prefix` unit and the `leaves` unit all called
`monarchy_die` on anything unclassified. The halt came after
`monarchy_build_packages`, so a stopped update left the box on the new
Omarchy package with the overlay, session and login screen still belonging
to the old one: the state ADR 0003's bracketing exists to close. Stale list
rows (an `applications.drop` or `launcher.unhides` name upstream no longer
ships, an override omarchy-dev dropped) stopped it the same way.

## The rule

What is held, and how, is what each list would do if it named it:

- **A binary** matching `MONARCHY_BIN_HAZARD_RE` and in neither `bin.deny`
  nor `bin.wrap` is denied. `monarchy_hold_unclassified` adds it to the
  in-memory deny list when the inventories load, so the overlay puts the
  refusing stub in its place, and the migration rules count it, so a
  migration that calls it is held too. That covers `--only` runs, which skip
  classification.
- **A base-package row** on a brick path (ADR 0010) and in neither
  `packages.deny` nor `packages.allow` is left out of the leaves.
- **A migration** on a brick path (ADR 0005) is left unclassified.
  `monarchy-migrate` already refuses to run any pending migration while one
  is waiting, and Omarchy keeps telling the person migrations are pending.
- **A stale row** is a warning. It is dead weight, not a hazard.

Held means held for this run only. Nothing is written to the lists, so every
run warns again until a person decides.

## The notification

When a run stops partway, or ends with something held, the EXIT trap raises
a notification, as Omarchy's crash watcher does for a crashed process.
Clicking it runs `/usr/local/lib/monarchy/monarchy-agent`
(`lib/monarchy/agent-fix.sh`), which opens the default coding agent with
what happened, where the log is, and which docs to read. For something held
it asks for a recommended row per item, and to wait for a yes before editing.
There is no notification after a dismissed polkit dialog or Ctrl-C: those
are the person's own choices.

## Considered

- **Keep halting.** Safe for the hazard, but it strands the box between two
  package trees, and a person who does not read shell sees only that the
  update failed.
- **An agent classifying on its own.** A judgement written nowhere, made
  without the person. The agent recommends; the person decides.

## Consequences

- An unclassified hazard can sit unnoticed longer than when it stopped the
  update. The warning, the statistics card and the notification are what
  keep it visible; a denied binary that something needed fails loudly at its
  call site.
- A pending migration that Omarchy needed waits, with every migration after
  it, until the held one is classified.
