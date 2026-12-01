# Plan: Omarchy's greetd login screen and boot splash

- **Status:** plan. Not scheduled. Start only once kingfisher, anya and absalom all run 4.6 cleanly on SDDM and Plymouth.
- **Audience:** whoever moves Monarchy off SDDM and Plymouth
- **Source:** Omarchy 4.6.0rc2 (`omarchy` and `omarchy-settings` 4.6.0rc2-1 from the rc channel), read on 2026-12-01: migration `1795834060.sh`, `bin/omarchy-system-login`, `default/splash/{greeter,greeter.lua,login-session,sway.conf,ui/greeter.qml}`, `etc/initcpio/{hooks,install}/omarchy-splash`, `bin/omarchy-theme-set-splash-colors`.

## Where things stand

4.6.0rc2 replaced two things Monarchy builds on:

| | 4.6.0rc1 and stable | 4.6.0rc2 |
| --- | --- | --- |
| Display manager | SDDM, Omarchy theme | greetd, Quickshell greeter under Hyprland |
| Boot splash | Plymouth | `omarchy-splash` initramfs hook (sway + Quickshell, patched wlroots) |
| Switch | | migration `1795834060.sh`, which enables greetd, disables SDDM, swaps HOOKS and rebuilds every image |

Monarchy denies `1795834060.sh` and keeps SDDM and Plymouth. Omarchy's SDDM theme is no longer in the package, so Monarchy carries the rc1 copy in `monarchy/sddm/theme/` beside its own `Main.qml`. `greetd`, `sway`, `seatd` and `wlroots0.20` are installed as dependencies of `omarchy` and nothing enables them.

That holds until upstream drops something Monarchy still needs, most likely Plymouth's theme (`usr/share/plymouth/themes/omarchy`, still in rc2) or the SDDM recovery bits Monarchy replaced with `monarchy-sddm-resume`.

## Why not take it as shipped

- **One account.** rc2's greeter shows a password field for the single user `/etc/greetd/config.toml` names (`omarchy-system-login <user>`). There is no user list and no session list. On a household box that is one person able to sign in from the login screen, which is the problem `monarchy/sddm/Main.qml` exists to solve (Tab cycles users).
- **The initramfs.** `omarchy-splash` copies sway, Quickshell and their libraries into the image and draws the LUKS prompt. These boxes unlock in ZFSBootMenu, not the initramfs, and Monarchy places Plymouth around the `zfs` hook (`lib/monarchy/splash.sh`). How the splash behaves around `zfs`, and how large the images get with it, is untested.
- **The theme step reaches for root.** Every `omarchy-theme-set` and every first-run calls `omarchy-theme-set-splash-colors`, which re-execs through a passwordless sudoers rule for wheel and through `pkexec` for anyone else. A kid's first login would raise an admin password dialog. On these boxes it writes nothing to the ESP (`omarchy-boot-backend --managed` is `none`, and `/boot` is ZFS, not FAT), so only the login screen's colours file is at stake.

## The work

1. **A user picker on Omarchy's greeter.** Overlay `default/splash/ui/greeter.qml` the way the SDDM `Main.qml` is overlaid: the same password field and splash window, plus Tab to cycle the accounts from UID 1000 and the session list (Omarchy, and Plasma while it is still installed). `Greetd.createSession(user)` already takes the user as an argument; the greeter only reads it from `OMARCHY_GREETER_USER`. Keep the rule that the greeter reads no files at runtime: generate any list into the deployed QML at apply time, as the old Plasma list was. Then offer it upstream: every multi-user Omarchy box has the same gap, and an upstream picker removes the overlay.
2. **greetd's config.** Write `/etc/greetd/config.toml` with `omarchy-system-login`, never autologin, and with the user the picker starts on (the king). `monarchy_assert_sddm_runtime` becomes an assertion that `display-manager.service` is greetd and SDDM is gone.
3. **The splash and ZFS.** Build an image with `omarchy-splash` in HOOKS beside `zfs` on a box with a fallback kernel, and check the order the hooks need, the image size, the shutdown screens and resume. Only then let `lib/monarchy/splash.sh` own the new HOOKS instead of Plymouth's.
4. **The theme's root step.** Decide between Omarchy's sudoers rule (wheel only) plus a polkit rule that lets a kid's session run `omarchy-theme-set-splash-colors` without asking, or wrapping it to skip for accounts outside wheel.
5. **Take the migration.** Move `1795834060.sh` from `migrations.deny` to `migrations.allow`, or replace it with a Monarchy step that does the switch, the HOOKS change and the rebuild under the ZFS guards. Drop `monarchy/sddm/`, `monarchy-sddm-resume`, the `?etc/sddm.conf.d` rows in `settings.skip`, and `sddm` from `packages.allow`; move `plasma-login-manager` handling with it.
6. **Roll out like the kernel.** One box first with a second kernel and a known-good snapshot, then the others. The greeter is the brick path: a box whose login screen fails to start has no way in but a TTY.

## Open

- Whether upstream wants a user picker at all, or keeps the single-owner design and expects multi-user boxes to configure greetd themselves.
- Whether Plasma is gone by then (CONTEXT.md deprecates it); if so the session list can go.
