# The shared Steam library on this machine

Installed to `/usr/local/share/monarchy/steam-library.md` by Monarchy. A coding
agent opened from the "Steam hit a problem with the shared games" notification
reads this first.

## How it works

- Every player's `~/.local/share/Steam/steamapps/common` is a bind mount of
  `/games/steam/common`. Games, Proton versions and the Steam Linux Runtimes
  are installed there once and shared by everyone in the `games` group.
- Each player's `steamapps/downloading` and `steamapps/shadercache` are links
  into `common/.downloading/<user>` and `common/.shadercache`.
- Install records (`appmanifest_<id>.acf`), Proton prefixes and saves stay in
  each player's own home. Records are copied between players through
  `/games/steam/records` by the `monarchy-steam-records` user unit.
- Several players' Steam may run at once. Each listens on its own port (ADR
  0019), so a game reaches the Steam it was launched from. Files keep whichever player wrote
  them as owner; what matters is that the `games` group can write them. Steam
  writes files without group write, so the root timer
  `monarchy-steam-groupwrite.timer` gives it back every two minutes.
- Each player's Steam updates games in the background only in that player's
  own hours (Steam > Settings > Downloads), listed in
  `/etc/monarchy/steam-update-windows` and set at login by the
  `monarchy-steam-window` user unit. A game that needs an update when someone
  launches it is still updated then.

## What usually goes wrong

- **A game reached another player's Steam.** Each player's Steam should
  listen on its own port, `127.0.0.1:<20000 + uid>`, set at login (ADR 0019).
  When it does not, the first Steam on the box holds `127.0.0.1:57343` and
  every player's games connect to it. Signs: the game runs as the other
  player's account, or hangs at launch and quits with
  `Unable to init Steam API: ConnectToGlobalUser failed` in its own log (Path
  of Exile 2 writes `logs/Client.txt` in its game folder), whatever the
  Proton version. Check `printenv steam_master_ipc_name_override` in a
  terminal and `ss -tlne` for which ports each uid's Steam holds. If the
  variable is missing, the player has not logged in again since it was set
  up: logging out and in fixes it. If it is set and Steam still holds 57343,
  Steam has stopped honouring it: stop and explain this for whoever
  administers this machine. This agent may not close another player's
  Steam.
- **An update hit files another player's Steam wrote moments earlier**,
  before the timer gave them group write. Signs: `Access Denied`,
  `Missing file permissions`, `errno: 13`, `Permission denied` or
  `update canceled` in the logs. Waiting two minutes and retrying the update
  fixes it.
  `update canceled : Disabled (Suspended)` is not this: Steam pauses a queued
  update that way when a game starts, and nothing is broken.
- **Two players' Steam updated the same tool or game at once.** Signs: the
  same app id updating in two players' logs at the same minute.
- **A shared tool was left half-installed** by an update that stopped part
  way. Signs: `SteamLinuxRuntime_*/run: No such file or directory`, or a
  Proton folder holding little more than `files/`. Every game that uses that
  tool fails for every player.

## How to look

As the player, without root:

- Logs: `~/.local/share/Steam/logs/content_log.txt` (installs and updates),
  `console-linux.txt` (launches), `compat_log.txt` (which Proton and runtime a
  game uses). The lines that raised the notification are in
  `~/.local/state/monarchy/steam-issues.log`.
- Files still without group write:
  `find /games/steam/common -xdev \( -type f -o -type d \) ! -perm -g+w | head`.
  Some are normal for up to two minutes after an update.
- Whether the timer runs: `systemctl status monarchy-steam-groupwrite.timer`.
- Which tool a game needs: `compat_log.txt`, or the game's record in
  `~/.local/share/Steam/steamapps`.
- Whether someone else is playing: `pgrep -a -f 'reaper SteamLaunch'`.

## What you may do

1. Wait for the timer (two minutes), then retry: in Steam, Downloads, resume
   the update, or launch the game again.
2. For a half-installed tool or game, ask Steam to repair it:
   `steam steam://validate/<appid>`. App ids are in the record names. If a
   validate cannot repair it, uninstalling the tool from Steam (Library,
   Tools) and launching the game again reinstalls it. Another player in a
   game that uses that tool loses it while it reinstalls, so check with
   `pgrep` first. Uninstalling a game removes it for every player, so ask
   before you do that.
3. Restart this player's Steam if it is stuck: `steam -shutdown`, wait until
   `pgrep -u "$USER" -x steam` finds nothing, then `steam`. Never close Steam
   while a game of this player's is running without asking them first.

## What you may not do

- No `sudo` and no `pkexec`. If a fix needs root (the timer is not running,
  or files stay without group write after it has run), stop and explain what
  is needed for whoever administers this machine.
- Do not edit or delete anything in another player's home, in
  `/games/steam/records`, or in `/games/xmcl` (Minecraft).
- Do not delete saves, Proton prefixes (`steamapps/compatdata`) or anything
  under `steamapps/common/.downloading/<another user>`.
- Do not close another player's Steam.
