# Plan: take Omarchy's login screen, boot splash and boot tools

- **Status:** approved 18 December 2026. Not started. Steps land in order, each on one box first.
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

- **Every person has a fixed VT, 1 to 5.** A third column in `/etc/monarchy/users.conf` names it (`king king 1`). Five at most: tty6 stays a plain text login for the king, always. An account without a VT gets no login screen of its own.
- **VT 1 is stock Omarchy.** `greetd.service` stays `display-manager.service`, and Monarchy writes its config by calling `omarchy-system-login <user>` for the person on VT 1, never with `--autologin`. Omarchy's drop-ins (`10-omarchy-wait-drm`, `20-omarchy-shutdown-splash`) and `omarchy-splash-hold`, which binds to `display-manager.service`, apply unchanged.
- **VTs 2 to 5 are `greetd@.service` instances**, one per assigned person, with their own config: `vt = N`, `switch = false`, the `omarchy-login` PAM service, and `command = "/usr/share/omarchy/default/splash/greeter <user>"`. `switch = false` means a greeter starts only once someone switches to its VT. The template carries the wait-drm drop-in and `Conflicts=getty@ttyN.service`.
- **Ctrl+Alt+F*n* is the whole interface.** Your key shows your own login screen or your own session, locked or not; nobody has to know which. Switching away does not lock: each person sets their own lock behaviour. Unlocked sessions are one key away, which was accepted on 18 December 2026.
- **The legend.** The lock screen and the greeter show the same line, generated at apply time from `users.conf` (no file read at runtime): "Not you? Ctrl+Alt+F1 king · F2 queen · …". On the lock it replaces "Super+Ctrl+U to switch user" in `lib/monarchy/overlay-lock.py`. On the greeter it is a small overlay of `default/splash/ui/greeter.qml`, the only change to Omarchy's greeter. Nothing else changes on the lock.
- **Unassigned accounts** log in on tty6 and start the desktop the way Omarchy's `login-session` does: `uwsm start -g -1 -e -D Hyprland hyprland.desktop`. Untested here; and while they do, tty6 is not free for the king.

This removes `monarchy-switch-user`, the Super+Ctrl+U binding and menu entry, `monarchy-sddm-resume` and its HTTP helper, `lib/monarchy/sddm.sh`, `monarchy/sddm/`, `wrap-sddm.sh`, the AccountsService session code in `lib/monarchy/sessions.sh`, `monarchy/omarchy.desktop` and the session probe (greetd starts `login-session`, not a `.desktop` file), `sddm` in `packages.allow`, and the SDDM and `omarchy.desktop` rows in `settings.skip`.

## The boot splash and the initramfs

Plymouth gives way to `omarchy-splash`. The initramfs stops being Monarchy's own HOOKS line:

- **Take `etc/mkinitcpio.conf.d`.** Stop skipping the directory. Omarchy's `00-omarchy-hooks.conf` sets its HOOKS baseline, splash included, and the rest (vconsole, compression, nvidia `omarchy-kms`, thunderbolt) come with it.
- **One Monarchy drop-in sorts last** (`zz-monarchy-zfs.conf`) and edits that baseline instead of replacing it: drop `encrypt`, `fsck`, `omarchy-snapshot-overlay` and `omarchy-restore`, put `zfs` before `filesystems`, and keep the keyfile in `FILES`. The splash goes where Omarchy puts it.
- **Apply checks the image it built**, not the config: `lsinitcpio` must list the `zfs` hook and `/etc/zfs/zroot.key` in every host image, or apply fails before anyone reboots. That is the guard that replaces skipping the directory.
- **The migration still stays denied.** Monarchy enables greetd, disables SDDM and rebuilds the images itself, under the check above; `1795834060.sh` is then marked complete for every account, as `migrations.deny` does.
- **Drop:** `lib/monarchy/splash.sh`, `monarchy/plymouth-quit-retain.conf`, the first-frame colour lua (`monarchy/sddm/hyprland.lua`, `monarchy/hypr/boot-color.lua`), `monarchy_skip_plymouth_zfs`, the Plymouth theme in `omarchy-settings-monarchy`, and the `bin.wrap` rows for the Plymouth commands. The ZFSBootMenu command line keeps `quiet splash` and Omarchy's two console fixes.

## Boot commands

- **`omarchy-boot-cmdline` becomes a `bin.alias`.** A named group of parameters is written into `org.zfsbootmenu:commandline` on the pool, where `lib/zbm/boot.sh` merges its own and every boot environment inherits it, `get` and `unset` read and remove that group, and no boot image needs rebuilding. Omarchy's kernel-parameter migrations can then run here. The three denied for going through it (`1794855305.sh`, `1795354093.sh`, `1796559010.sh`) are re-read when it lands, not moved automatically: the AMD one's test also matches discrete cards.
- **`omarchy-hibernation-setup` and `-remove` leave `bin.deny`.** Both exit on `none` by themselves, so `1792965062.sh` is re-read with them.
- **Gone upstream, removed now:** `bin.wrap` rows `omarchy-keyboard-toprow`, `omarchy-plymouth-reset`, `omarchy-plymouth-set`, `omarchy-refresh-plymouth`, `omarchy-refresh-sddm`, and `bin.deny` row `omarchy-setup-direct-boot`, with their stubs.
- **A stale skip, removed now:** the `settings.skip` row for `usr/share/omarchy/default/systemd/zram-generator.conf.d/90-omarchy.conf`. Its comment says CachyOS owns zram, but Omarchy's live copy moved to `/usr/lib/systemd/zram-generator.conf.d/90-omarchy.conf`, which the row does not match: that file overrides CachyOS's base config and is what runs (8 GiB, lzo-rle, `discard=pages`). The row skips only a reference copy.

## The work, in order

1. **Dead rows.** The six rows and the zram skip above. No behaviour changes.
2. **greetd.** The VT column in `users.conf` and `monarchy-user-setup`, greetd on VT 1 through `omarchy-system-login`, the `greetd@` instances, SDDM disabled, the legend on the lock and the greeter, and the removals listed above. `monarchy_assert_sddm_runtime` becomes an assertion that `display-manager.service` is greetd and that every assigned person has a greeter on their VT. The theme step's root prompt (`omarchy-theme-set-splash-colors` goes through pkexec for accounts outside wheel) is settled before any kid logs in at greetd: either a polkit rule for that one helper, or skip it outside wheel.
3. **Splash and initramfs.** The drop-in, the image check, the HOOKS swap, the removals.
4. **Boot commands.** The `omarchy-boot-cmdline` alias and the hibernation rows, then the four migrations re-read.
5. **Docs.** `docs/boot-flow.md`, `docs/monarchy.md`, `docs/monarchy-clashes.md`, `docs/monarchy-install.md`, `README.md`, and the `Exec=` and greeter wording in ADRs 0002 and 0003, once the code they describe has changed.

Steps 2 and 3 roll out like a kernel: one box with a fallback kernel and a known-good snapshot, then the others. The greeter and the initramfs are both brick paths.

## Tests

Per `CODING_STANDARDS.md`, only the stranding surface:

- Each assigned person gets a greetd config naming them on their VT, and VT 1 is `display-manager.service`.
- No greetd instance is configured with autologin, and no two instances share a VT or a person.
- A host image without the `zfs` hook or the keyfile fails apply.
- The `omarchy-boot-cmdline` alias leaves every parameter it did not set on the pool property.

## To verify on the first box

- Ctrl+Alt+F*n* while Omarchy's lock screen holds the session.
- Whether `switch = false` waits again after a session on that VT ends, or starts the greeter in the background.
- Memory held by a greeter left running on a VT nobody is looking at.
- `omarchy-system-login-recover` after sleep: it restarts `display-manager.service` only when no seat session exists, so it should leave VTs 2 to 5 alone; confirm.
- `omarchy-splash` beside `zfs`: what shows while the pool imports, the shutdown screens, and whether its 8-second wait for the GPU driver is enough after ZFSBootMenu's kexec, which leaves the GPU uninitialised.
- Host image size with sway and Quickshell inside (60 to 65 MB today). `/boot` is on ZFS, so this costs load time, not ESP space.
- Who calls `omarchy-system-login` besides setup, and whether anything re-enables autologin through it.
