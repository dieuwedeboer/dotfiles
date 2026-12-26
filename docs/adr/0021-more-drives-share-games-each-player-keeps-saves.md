# More drives can share games, and saves stay in each player's home

A box can hold Steam games on more drives than `/games`. The admin lists each
drive's mount point in `/etc/monarchy/steam-drives`, one per line. Apply then
gives that drive a shared game folder and gives every player a Steam library
on it, which their Steam picks up at login. Which drives a box has is a fact
about the box, so apply never writes the list.

## Why

Adding one ordinary Steam library folder to several accounts does not work:

- Steam writes files without group write, so another player's updates fail
  (ADR 0016).
- The library holds one set of Proton prefixes. Wine refuses a prefix owned by
  another user, and prefixes hold saves.
- Every player's Steam would write the same install records and staging folder.

`/games` avoids all three by sharing only `common` (ADR 0006). This does the
same on each drive.

## Layout

    <drive>/steam/common                       shared, as /games/steam/common
    <drive>/steam/records                      shared, as /games/steam/records
    <drive>/steam/players/<user>/steamapps     one library per player
        common                                 bind mount of the shared common
        downloading, shadercache               links into common, as in /games
        compatdata                             link into the player's home

- The library is on the drive because Steam takes free space from the
  library's own path.
- Prefixes are in `~/.local/share/monarchy/steam/<drive>/compatdata`, so saves
  kept in a prefix are on the pool and in the `/home` snapshots. Games that
  write saves into their own folder still leave them on the drive.
- Each drive has its own prefix folder. Steam moves a game's prefix with the
  game; two libraries linked to one folder would have it copy the prefix onto
  itself and then delete it.
- Players may pass through the top of the drive but not list it, so what else
  is there is no more visible than its own modes make it.
- The mounts are `nofail` and nothing at boot requires them. A dead or
  unplugged drive must not stop anyone reaching a desktop. A listed drive that
  is not mounted keeps its units.

## When a game changes drive

One player moves a game in Steam, and everyone else's record still points at
the old drive. `steam-records` moves their record and prefix to the drive the
game is on now, at login or when Steam next changes something, with their
Steam closed. If a prefix is already at the destination, neither is touched
and the old one stays.

Steam leaves a stub behind when the game wrote files of its own, so a folder
counts as the game only when it holds at least half the size in its record.

## Consequences

- A player whose Steam was open during someone else's move sees the game where
  it was until they close Steam and log in again.
- A player who removes a drive's library in Steam keeps it removed.
- An account whose Steam has never started gets the libraries at the first
  login after it has.
- Workshop items are per player on each drive, and are downloaded again by
  each player who wants them.
- Proton and the runtimes belong in `/games`. The Proton fixups unit watches
  only there.
- Only `/games` is part of the encrypted pool. Game files on another drive are
  as private as that drive is.
- Not confirmed: that Steam accepts a library entry it did not write itself.
