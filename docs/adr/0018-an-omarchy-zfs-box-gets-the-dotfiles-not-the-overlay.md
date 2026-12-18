# An omarchy-zfs box gets the dotfiles, not the overlay

A box built from `berenddeboer/omarchy` (the omarchy-on-zfs fork, packages
from `[omarchy-zfs]`) is a second kind of box this repo serves. It gets the
household's user layer: packages, agent home and tools, the dotfiles linked
by mise, services, firewall and hardware quirks. It never gets the overlay, and
it never gets the household's system layer: rEFInd, the initramfs and console
tweaks, sanoid and the pre-update snapshot hook, the ZFS kernel hooks, and the
shared game datasets.

The kind is read from the box, like the channel (ADR 0009):
`monarchy_box_kind` says `monarchy` for CachyOS on a ZFS root, `omarchy-zfs`
for a ZFS root with `[omarchy-zfs]` in `pacman.conf`, and `unknown` for
anything else. `install.sh` decides it before anything runs, and an `unknown`
box gets nothing.

## Why

The fork does inside Omarchy what the overlay does around it: it carries its
own settings package, its own mkinitcpio drop-ins, its own PAM-unlocked
encrypted homes and its own snapshot command. Laying the overlay over that is
two sets of patches on the same files, each moving at its own pace, and the
overlay's guards already refuse the fork on nine separate counts. They are
right to.

The dotfiles and the household's user tools are a different matter. Nothing
in them depends on how the pool is laid out or how the box boots, and they are
what makes a box feel like this household's.

## What changed with it

- On a fresh box the household refresh used to run before the overlay's
  guards, so a box the guards would refuse got packages, pacman hooks and a
  sanoid config written for another pool first, and was refused after. The
  kind check now comes first, and a Monarchy box's two layout guards
  (`monarchy_assert_zfs_layout`, `monarchy_assert_os_release`) run ahead of
  the household refresh on the fresh path too.
- The first dotfile link on any box sets the box's own differing files aside
  under `~/.local/state/monarchy/dotfiles-before/` before mise's `--force`
  links over them. Folding them back into the checkout, as a later run does
  for a live edit, would have copied a fresh box's defaults over the repo.
- `zfs-snapshot-pre-update` reads its dataset from the root mount instead of
  naming `zpcachyos`.
- The foot and Emacs shell configs no longer assume the overlay's
  `/usr/local/share/omarchy`.

## Considered

- **The overlay on the fork.** Two patch layers over one tree, and the guards
  would all have to learn exceptions. No.
- **A fork box as an unsupported box.** It leaves the dotfiles unapplied on a
  machine that is in daily use, and every box built this way after it.
- **A box-kind file in `/etc/monarchy/`.** A second record of what
  `pacman.conf` and `/etc/os-release` already say, free to disagree with them.

## Consequences

- `install.sh --check`, `--only` and `--splash-only` refuse on an omarchy-zfs
  box. `--update` runs the user layer and leaves Omarchy's update to the
  fork's own `omarchy-update`.
- AUR packages go through `paru`, or `yay` on a box that has no `paru`. The
  package lists are the same on both kinds of box, including the ones only the
  system layer uses (`sanoid`, `memtest86+-efi`, `xmcl-launcher`): installed
  and idle costs nothing.
- The tests that compare the overlay with `/usr/share/omarchy` fail on a fork
  box, because that tree is the fork's. They are about the overlay, which does
  not apply there.
- `docs/plans/zfs-boot-and-encryption.md` covers what comes next: the CachyOS
  ZFS kernels as a fallback on a fork box, a way to full-disk encryption, and
  the boot loader that replaces ZFSBootMenu on every box.
