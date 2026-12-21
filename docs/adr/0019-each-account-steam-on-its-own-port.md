# Each account's Steam listens on its own port

Every account's user manager sets `steam_master_ipc_name_override` to
`127.0.0.1:<20000 + uid>`, through the user environment generator
`/etc/systemd/user-environment-generators/60-monarchy-steam-port`. Steam and
every game it launches inherit it, so a game always reaches the Steam it was
launched from.

## Why

Steam's 64-bit client listens on `127.0.0.1:57343`, and a game connects there
to reach Steam. Loopback is shared by every account on the box, so only the
first Steam to start gets the port, and a game launched from any later Steam
reaches the first one instead
([ValveSoftware/steam-for-linux#13914](https://github.com/ValveSoftware/steam-for-linux/issues/13914),
open and unanswered by Valve on 21 December 2026). Either the game runs as
the first account, with its saves, achievements and online identity, or it
fails with `ConnectToGlobalUser failed` when the first account may not play
it.

On 19 December 2026 a kid's Steam started first, and Path of Exile 2, which
the kid's family controls block, would not start for another player. On
21 December 2026 the admin's Steam started first, and the same player's game
ran as the admin. Started with the override, that player's Steam listened on
its own port, the game connected there, and it ran as that player.

This is not caused by the shared library: two people's Steam on one box is
enough, and the step runs on a box without the games dataset too.

## Considered

- **One Steam at a time.** Works, and is what had to be done by hand. Not
  practical in a household.
- **A private SysV IPC namespace per account** (`PrivateIPC=yes` on
  `user@.service`). Tried on 21 December 2026. The first Steam's semaphore
  `0xe93c17d9` is world-writable and shared, but isolating it changed nothing:
  the port is what crosses.
- **A network namespace per account** (`pasta` + `unshare`, from the issue).
  Isolates everything, but loses LAN discovery for Remote Play and needs a
  wrapper around every Steam launch.
- **The `Steam3Master` variable.** Steam does not honour it (per the issue).

## Consequences

- An account's port is fixed by its uid. A uid above 12767 would put it in the
  ephemeral range, so such an account keeps 57343, and the bug, as before.
- The override is undocumented by Valve. If a Steam update drops it, every
  Steam goes back to 57343 and the first one wins again, with nothing
  failing loudly. The signs are in `lib/steam-library.md`.
- It takes effect at each account's next login, when the user manager starts.
