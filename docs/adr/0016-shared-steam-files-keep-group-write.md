# Shared Steam files keep group write, and each player's Steam updates in its own hours

A root timer gives group write back to every file and directory in
`/games/steam/common` every two minutes. Each player's Steam updates games in
the background only in that player's own two hours, set in Steam's
`config.vdf` at login. Files keep whichever player wrote them as owner. Any
number of players' Steam may run at once, and nobody's Steam is closed or
blocked. A user unit in each player's session watches their Steam logs for
what still fails and raises a notification that opens the default coding
agent.

## Why

ADR 0006 shared the library on group write: `/games` is setgid with a default
ACL, and each apply repaired the modes. Between applies that did not hold.

- Steam creates files with explicit modes (644, 755, and 700 for a runtime's
  `var`), which override the default ACL, so nothing it writes is
  group-writable. On 12 December 2026 on one box, 13,342 files in `common`
  had no group write.
- When updating, Steam moves the installed files it can reuse into its own
  staging folder and patches them there. On 12 December 2026 one player's
  Steam updated Steam Linux Runtime 4 that way through files another player's
  Steam had written that morning without group write. Opening them for writing
  failed with `Access Denied` (errno 13) four times, the runtime was left
  without its `run` script, and no Proton game launched for any player. The
  runtime's fresh `var` was then mode 2700, which would have stopped every
  other player's runtime launches.
- No update in any player's logs, back to April 2026, failed on a `chmod` or
  a time change, which only an owner may make. Every failure was a missing
  write permission. The one owner-only failure seen was Proton's own fixups
  restore, which `monarchy-proton-fixups` already does as root (ADR 0006).
- Two players' Steam each update a shared tool soon after Valve ships it. The
  second one to start can stop half way if the first is still writing.

## Decision

- `steam-groupwrite` walks `common` as root and adds group read and write
  (and execute where the owner has it, and setgid on directories) to every
  regular file and directory that lacks it. It changes no owner. Every player
  can write anywhere in `common`, so it never follows a link, changes a mode
  only through a descriptor opened with `O_NOFOLLOW` after checking it is the
  file it examined, and stays on the one filesystem.
- A system timer runs it two minutes after boot and every two minutes after
  that, at idle priority; each apply runs it too. A walk that changes nothing
  takes under a second over about 135,000 paths.
- Each player gets two hours for background updates, three hours apart from
  the next player's, from 1am, in the order of `users.conf`. The apply writes
  them to `/etc/monarchy/steam-update-windows`, which names accounts and so
  stays on the box. The `monarchy-steam-window` user unit sets Steam's own
  "Only auto-update games between" setting (`AutoUpdateWindowEnabled`,
  `AutoUpdateWindowStart`, `AutoUpdateWindowEnd` in `config.vdf`) at login,
  while that player's Steam is closed.
- The watcher's notification opens the default coding agent with the log
  lines and `/usr/local/share/monarchy/steam-library.md`, which says what the
  agent may do: wait, retry, Steam's own validate, restart this player's
  Steam, and nothing as root.

## Considered

- **Making the player whose Steam is starting the owner of everything,
  through a polkit helper, with one Steam at a time.** Built, then dropped
  before it was applied anywhere: the logs showed ownership was never the
  failure, and it closed or blocked other players' Steam, which is what the
  household most wants to avoid.
- **Handing ownership of one folder to a player when their update starts**,
  by following their `content_log.txt`. Not needed for the same reason, and
  it depends on Steam's log wording.
- **bindfs with forced ownership.** Puts a FUSE layer under every game read.
  Declined by the admin on 12 December 2026.
- **Watching every directory with inotify.** Fixes modes within a second, but
  needs a watch on tens of thousands of directories, and a second is not
  needed: harm comes only when a different player's Steam reads those files
  later.
- **"Only update this game when I launch it" on every game.** That setting
  sits in the install records, which every player shares, and the update
  hours already keep background updates apart. It would make every launch
  after an update wait for the download.

## Consequences

- Files another player's Steam wrote less than two minutes ago can still stop
  an update. Steam retries it later, and the watcher reports it.
- A game or tool that needs an update when a player launches it is updated
  then, outside that player's hours. Two players launching the same outdated
  thing within minutes can still clash.
- Whether Steam holds back Proton and runtime updates to the update hours as
  it does for games is not confirmed. The logs show tool updates delayed by
  Steam's own scheduler, which suggests so.
- That Steam reads the hours as whole hours from 0 to 23 is not confirmed
  either; check Steam > Settings > Downloads after the first login.
- A box that is asleep through the night updates games only when they are
  launched.
- Changing a player's update hours in Steam lasts until their next login.
- The update hours and the watcher apply from each player's next login after
  the apply that installs them; the timer applies at once.
