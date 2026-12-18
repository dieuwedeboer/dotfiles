# Context

Glossary for this repo. Terms only — no implementation detail. How the Omarchy
overlay is built is `docs/monarchy.md`; this file is what the words mean.

## Brick

A change **bricks** a machine if, after an apply that reported success, at least
one user cannot reach a usable desktop without intervention that a
non-technical household member cannot perform — a ZFSBootMenu rollback, a TTY,
or the machine's admin.

Bricking is about *reachability of a desktop*, not about correctness. An apply
that leaves the wrong wallpaper, stale branding, a wrong version string, or a
missing webapp is broken but not bricking. An apply that leaves the greeter
unable to start, the session `Exec=` pointing at nothing, the lock screen
unable to authenticate, or a needed command replaced by a deny stub is
bricking, because the person in front of the machine has no way forward.

The distinction is load-bearing: it is the sole criterion for whether a
behaviour is covered by a test. The test suite protects the bricking surface
and deliberately leaves everything else uncovered.

## Admin

Whoever administers a box: runs `install.sh` and `monarchy-update`, owns the
checkout, and commits. One per machine, recorded nowhere in the repo. Whether
an account is in `wheel` or may use `sudo` is set on each machine by hand; the
repo never adds or removes it.

## Login screen

Which console (VT 1 to 5, Ctrl+Alt+F*n*) a person's login lives on. The only
per-account fact the repo reads, kept in `/etc/monarchy/users.conf` on each
machine and never in the repo. An account without one logs in on tty6.

There are no roles. Until 19 December 2026 every account held one (king, queen,
kid, serf), but by then the only thing a role still decided was who got the
shared games, and every account gets those now.

## Session preference

Which desktop an account gets at the greeter.

Every account gets Omarchy at every login. Decided
28 November 2026; until then the co-adult and kid roles were overridden to Plasma. Plasma
was removed on 15 December 2026, once every account was on Omarchy.

## Box kind

Which of the two kinds of machine this repo serves, read from the machine.

- **Monarchy box** — CachyOS on a ZFS root. Gets the household layer and the
  overlay.
- **omarchy-zfs box** — built from the omarchy-on-zfs fork (`berenddeboer/omarchy`),
  which carries ZFS inside Omarchy. Gets the household's user layer only.

Anything else is neither, and nothing is applied to it. ADR 0018.
