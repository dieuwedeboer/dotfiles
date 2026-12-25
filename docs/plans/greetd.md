# Plan: take Omarchy's login screen, boot splash and boot tools

- **Status:** approved 18 December 2026. Steps 1 and 4 done; step 2 running on its first box since 18 December 2026; step 3 not started.
- **Audience:** whoever moves Monarchy off SDDM and Plymouth
- **Source:** Omarchy 4.6.1 on stable (`omarchy`, `omarchy-settings` 4.6.1-1), read on 18 December 2026: `bin/omarchy-system-login`, `bin/omarchy-system-login-recover`, `bin/omarchy-boot-backend`, `bin/omarchy-boot-cmdline`, `bin/omarchy-boot-switch`, `bin/omarchy-hibernation-setup`, `default/splash/{greeter,greeter.lua,login-session,ui/greeter.qml}`, `etc/mkinitcpio.conf.d/*`, `etc/systemd/system/{greetd.service.d,omarchy-splash-hold.service,systemd-user-sessions.service}`, migration `1795834060.sh`, and greetd(1) and greetd(5) from greetd 0.10.3.

## Where things stand

Omarchy 4.6.0rc2 replaced SDDM with greetd and Plymouth with `omarchy-splash`, and 4.6.1 brought both to stable. Monarchy denies the switch (`1795834060.sh`) and keeps SDDM and Plymouth alive itself: the SDDM theme in `monarchy/sddm/`, the Plymouth theme carried in `omarchy-settings-monarchy`, and about 1,500 lines of greeter, resume and splash code around them.

Omarchy's boot tools now stand aside on their own when they do not manage the boot loader. `omarchy-boot-backend` prints `none` on these boxes, because `limine-entry-tool` is absent, and `omarchy-boot-rebuild`, `omarchy-hibernation-setup` and the boot-image migrations do nothing on `none`. Much of what Monarchy denies, it no longer needs to.

## The approach

Let Omarchy do its thing. Monarchy guards four things and nothing else:

1. **The ZFS initramfs.** `zfs` in HOOKS with the keyfile in `FILES`, and never Omarchy's btrfs hooks (`encrypt`, `fsck`, `omarchy-snapshot-overlay`, `omarchy-restore`). Snapshots go to ZFS through the `omarchy-snapshot` wrap.
2. **The boot chain.** rEFInd chains ZFSBootMenu. Nothing writes the ESP or the firmware boot order: `omarchy-boot-switch`, `omarchy-system-factory-reset*` and `omarchy-reinstall*` stay denied even where they refuse by themselves, and `monarchy-boot-stub` stays.
3. **Kernels.** A ZFS-capable kernel with a packaged fallback (ADR 0008).
4. **Multi-user login.** A login screen for every person, and a way between them.

Everything else is Omarchy's. ADR 0007 is the rule; this plan is that rule applied to the login screen and the boot.

## Multi-user login: one VT per person

greetd runs one session per instance and shows the greeter again only when that session ends; there is no switch-to-greeter as SDDM has. greetd(1) answers this with an instance per VT. So:

- **Every person has a fixed VT, 1 to 5.** `/etc/monarchy/users.conf` names it (`dad 1`). Five at most: tty6 stays a plain text login for the admin, always. An account without a VT gets no login screen of its own.
- **VT 1 is Omarchy's `greetd.service`**, still `display-manager.service`, so Omarchy's drop-ins (`10-omarchy-wait-drm`, `20-omarchy-shutdown-splash`) and `omarchy-splash-hold`, which binds to `display-manager.service`, apply unchanged. Monarchy writes its `/etc/greetd/config.toml` itself rather than through `omarchy-system-login`: only Omarchy's installer and the denied migration call that, and its config would point at Omarchy's greeter, not the copy below. Never an `initial_session`.
- **VTs 2 to 5 are `greetd@<vt>.service` instances** (`monarchy/greetd/greetd@.service`), one per assigned person, each with `/etc/greetd/monarchy-vt<vt>.toml`: `vt = N`, `switch = false`, the `omarchy-login` PAM service. `switch = false` means a greeter starts only once someone switches to its VT. The template runs Omarchy's wait-drm helper and has `Conflicts=getty@tty<vt>.service`, and apply masks `autovt@tty<vt>` so logind does not start a text login over it.
- **The greeter is a Monarchy copy of Omarchy's**, in `/usr/local/share/monarchy/greeter`: Omarchy's `greeter` script, `greeter.lua`, `ui/greeter.qml` and `ui/Splash.qml` with their paths pointing at the copy, the rest of `ui/` linked. Three things are added, in the wordmark's lettering (`monarchy/login/`, drawn in QML, so no font is needed). Under the password field, `People.qml` shows the person's name, then Ctrl + Alt + the key to each other person's screen. Above the logo are the date and a clock. `greeter-scale.lua` gives each monitor the boot splash's scale, so the logo and field are where the splash and the desktop's startup cover draw theirs. The names are written into the copied script at apply time. The build fails, writing nothing, when an anchor it needs is gone from a new Omarchy release.
- **Ctrl+Alt+F*n* is the whole interface.** Your key shows your own login screen or your own session, locked or not; nobody has to know which. Switching away does not lock: each person sets their own lock behaviour. Unlocked sessions are one key away, which was accepted on 18 December 2026.
- **The lock screen** has the login screen's layout, with the date and a clock in the wordmark's lettering (`PixelClock.qml`) where that has the logo, the password field at the same height, and the same `People.qml` under it, over a dimmed wallpaper. `lib/monarchy/overlay-lock.py` puts them in, and its `--vts` mode also leaves out the switch-user key, process, IPC call and menu row: they call SDDM's switch-to-greeter, which greetd does not have. The `locked` workaround stays. On SDDM the lock is Omarchy's, plus "Super+Ctrl+U to switch user".
- **Unassigned accounts** log in on tty6 and start the desktop the way Omarchy's `login-session` does: `uwsm start -g -1 -e -D Hyprland hyprland.desktop`. Untested here; and while they do, tty6 is not free for the admin.

This removes `monarchy-switch-user`, the Super+Ctrl+U binding and menu entry, `monarchy-sddm-resume` and its HTTP helper, `lib/monarchy/sddm.sh`, `monarchy/sddm/`, `wrap-sddm.sh`, the AccountsService session code in `lib/monarchy/sessions.sh`, `monarchy/omarchy.desktop` and the session probe (greetd starts `login-session`, not a `.desktop` file), `sddm` in `packages.allow`, and the SDDM and `omarchy.desktop` rows in `settings.skip`.

### Moving a box

greetd has been the default since 25 December 2026; before that a box had to ask for it in `/etc/monarchy/display-manager`. The file stays: `sddm` in it keeps a box on SDDM. A box with no setting and nobody on VT 1 also stays on SDDM, and every update warns, because greetd would have no login screen to show at boot.

1. `monarchy-user-setup`, giving each person a screen (VT 1 for whoever the box shows at boot).
2. `monarchy-update`. It writes the greeter copy and the configs, enables `greetd.service` and the `greetd@` instances, disables SDDM and its resume helper, and stops nothing: the session keeps working until the next boot.
3. Reboot. To go back: `echo sddm | sudo tee /etc/monarchy/display-manager`, `monarchy-update --only=sddm` and `--only=overlay`, reboot. Back on SDDM, apply also disables the `greetd@` instances and unmasks their `autovt@` units.

If the box comes up without a working login screen, tty6 (Ctrl+Alt+F6) is a text login: `sudo systemctl disable greetd@2 greetd@3 greetd@4 greetd@5 && sudo systemctl enable --force sddm && sudo reboot` brings SDDM back without Monarchy, and the steps above tidy up afterwards.

On a greetd box apply removes `monarchy-switch-user`. The Super+Ctrl+U binding in `home/.config/hypr/bindings.lua` then does nothing; it goes with SDDM once every box has moved.

## The boot splash and the initramfs

Plymouth gives way to `omarchy-splash`. The initramfs stops being Monarchy's own HOOKS line:

- **Take `etc/mkinitcpio.conf.d`.** Stop skipping the directory. Omarchy's `00-omarchy-hooks.conf` sets its HOOKS baseline, splash included, and the rest (vconsole, compression, nvidia `omarchy-kms`, thunderbolt) come with it.
- **One Monarchy drop-in sorts last** (`zz-monarchy-zfs.conf`) and edits that baseline instead of replacing it: drop `encrypt`, `fsck`, `omarchy-snapshot-overlay` and `omarchy-restore`, put `zfs` before `filesystems`, and keep the keyfile in `FILES`. The splash goes where Omarchy puts it.
- **Apply checks the image it built**, not the config: `lsinitcpio` must list the `zfs` hook and `/etc/zfs/zroot.key` in every host image, or apply fails before anyone reboots. That is the guard that replaces skipping the directory.
- **The migration still stays denied.** Monarchy enables greetd, disables SDDM and rebuilds the images itself, under the check above; `1795834060.sh` is then marked complete for every account, as `migrations.deny` does.
- **Drop:** `lib/monarchy/splash.sh`, `monarchy/plymouth-quit-retain.conf`, the first-frame colour lua (`monarchy/sddm/hyprland.lua`, `monarchy/hypr/boot-color.lua`), `monarchy_skip_plymouth_zfs`, the Plymouth theme in `omarchy-settings-monarchy`, and the `bin.wrap` rows for the Plymouth commands. The ZFSBootMenu command line keeps `quiet splash` and Omarchy's two console fixes.

## Boot commands

- **Done 18 December 2026:** `omarchy-boot-cmdline` is a `bin.wrap` onto `org.zfsbootmenu:commandline` on the pool (ADR 0005), not a `bin.alias`, because Omarchy ships the name. `omarchy-apply-gpu-memory` is a passthrough wrap: since 4.6.1 it leaves discrete AMD cards alone. The three GPU memory migrations and `1792965062.sh` are in `migrations.allow`. `omarchy-hibernation-setup` and `-remove` left `bin.deny`.
- **Gone upstream, removed 18 December 2026:** `bin.wrap` rows `omarchy-keyboard-toprow`, `omarchy-plymouth-reset`, `omarchy-plymouth-set`, `omarchy-refresh-plymouth`, `omarchy-refresh-sddm`, and `bin.deny` row `omarchy-setup-direct-boot`, with their stubs.
- **A stale skip, removed 18 December 2026:** the `settings.skip` row for `usr/share/omarchy/default/systemd/zram-generator.conf.d/90-omarchy.conf`. Its comment says CachyOS owns zram, but Omarchy's live copy moved to `/usr/lib/systemd/zram-generator.conf.d/90-omarchy.conf`, which the row does not match: that file overrides CachyOS's base config and is what runs (8 GiB, lzo-rle, `discard=pages`). The row skips only a reference copy.

## The work, in order

1. **Dead rows.** Done.
2. **greetd.** Written 18 December 2026 (`lib/monarchy/greetd.sh`, `tests/monarchy/test-greetd.sh`), behind `/etc/monarchy/display-manager` until it became the default on 25 December 2026. First box 18 December 2026: three people on F1 to F3, each greeter and the legend showed, F1 to F6 switched freely. The first boot booted to frozen text: the greeter copy named the temporary folder it was built in, so Hyprland refused it and systemd gave up on greetd. Each greetd now starts the getty on its own VT once systemd gives up (`monarchy/greetd/30-monarchy-fallback.conf`, `OnFailure=` in `greetd@.service`), so a broken greeter leaves a login prompt. A second boot on 22 December 2026, on `linux-omarchy` 7.3.10, brought up all three without a failure. Still to do: the other boxes; then, once every box has moved, the SDDM removals listed above. No theme root prompt for kids: `omarchy-theme-set-splash` exits for accounts outside wheel, so their theme stays their own, and the login screens and splash wear whichever wheel account's theme changed last.
3. **Splash and initramfs.** Best done after the unlock moves into the host initramfs (`docs/plans/zfs-boot-and-encryption.md`, step 3), because the splash then has to ask for the passphrase, and the "keyfile in every host image" check below must not apply to images on the ESP. The drop-in, the image check, the HOOKS swap, the removals.
4. **Boot commands.** Done.
5. **Docs.** `docs/boot-flow.md`, `docs/monarchy.md`, `docs/monarchy-clashes.md`, `docs/monarchy-install.md`, `README.md`, and the `Exec=` and greeter wording in ADRs 0002 and 0003, once the code they describe has changed.

Steps 2 and 3 roll out like a kernel: one box with a fallback kernel and a known-good snapshot, then the others. The greeter and the initramfs are both brick paths.

## Tests

Per `CODING_STANDARDS.md`, only the stranding surface:

- Each assigned person gets a greetd config naming them on their VT, VT 1's is greetd.service's, and no config has an `initial_session` (`tests/monarchy/test-greetd.sh`).
- No two people share a VT; a VT outside 1 to 5 or an account that does not exist gets nothing; apply refuses a box with nobody on VT 1.
- The greeter copy runs its own config and QML, each person's screen carries their message, and a greeter.qml without the anchor fails the build.
- A host image without the `zfs` hook or the keyfile fails apply.
- The `omarchy-boot-cmdline` wrap leaves every parameter it did not set on the pool property (`tests/monarchy/test-boot-cmdline.sh`).

## To verify on the first box

- Confirmed 18 December 2026: the greeter copy runs, with its linked `ui/` files, and the message sits under the field; F1 to F6 switch freely. An idle greeter holds about 370 MiB (Hyprland, Quickshell, Xwayland, portals) and no CPU; it starts when someone first switches to its VT and stays until a session takes the VT.
- Ctrl+Alt+F*n* while Omarchy's lock screen holds the session.
- Whether `switch = false` waits again after a session on that VT ends, or starts the greeter in the background.
- `omarchy-system-login-recover` after sleep: it restarts `display-manager.service` only when no seat session exists, so it should leave VTs 2 to 5 alone; confirm.
- `omarchy-splash` beside `zfs`: what shows while the pool imports, the shutdown screens, and whether its 8-second wait for the GPU driver is enough after ZFSBootMenu's kexec, which leaves the GPU uninitialised.
- Host image size with sway and Quickshell inside (60 to 65 MB today). `/boot` is on ZFS, so this costs load time, not ESP space.
