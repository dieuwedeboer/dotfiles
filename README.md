```
            ▄ ▄ ▄
▄██▄ ▄██▄  ▐█▄█▄█▌   ▄█████▄    ▄███████   ▄███████   ▄███████   ▄█   █▄    ▄█   █▄
█████████  ▄█████▄  ███   ███  ███   ███  ███   ███  ███   ███  ███   ███  ███   ███
███▀█▀███ ███   ███ ███   ███  ███   ███  ███   ███  ███   █▀   ███   ███  ███   ███
███ ▀ ███ ███   ███ ███   ███ ▄███▄▄▄███ ▄███▄▄▄██▀  ███       ▄███▄▄▄███▄ ███▄▄▄███
███   ███ ███   ███ ███   ███ ▀███▀▀▀███ ▀███▀▀▀▀    ███      ▀▀███▀▀▀███  ▀▀▀▀▀▀███
███   ███ ███   ███ ███   ███  ███   ███ ██████████  ███   █▄   ███   ███  ▄██   ███
███   ███ ███   ███ ███   ███  ███   ███  ███   ███  ███   ███  ███   ███  ███   ███
 ▀█   █▀   ▀█████▀   ▀█   █▀   ███   █▀   ███   ███  ███████▀   ███   █▀    ▀█████▀
                                          ███   █▀
```

# Monarchy

*A man's `$HOME` is his castle.*

Repeatable setup for Arch Linux on ZFS, running [Omarchy](https://omarchy.org).
One household, many accounts, one desktop that looks after itself.

Three principles:

1. **Many people, one machine.** Every account gets Omarchy and the shared games; the only per-person setting is which screen their login lives on.
2. **ZFS underneath.** Snapshots before every update, and a way back from the boot menu.
3. **Opinionated and beautiful.** It should feel finished on the first login.

## Two kinds of box

`./install.sh` reads what it is running on and does only what fits.

| | Monarchy box | omarchy-zfs box |
|---|---|---|
| Built from | CachyOS with an encrypted ZFS root | [berenddeboer/omarchy](https://github.com/berenddeboer/omarchy) |
| Gets | everything: dotfiles, packages, the Omarchy overlay, ZFS snapshots, boot theming, shared games | the user layer: dotfiles, packages, agent tools, services, firewall, hardware quirks |
| Updates with | `monarchy-update` | the fork's own `omarchy-update`, then `./install.sh` |

Anything else is refused before a single file is touched. The two are meant to become one; where that is heading, including the move off ZFSBootMenu and full-disk encryption for every box, is in [`docs/plans/zfs-boot-and-encryption.md`](docs/plans/zfs-boot-and-encryption.md).

## A Monarchy box

### Install CachyOS on ZFS

CachyOS wraps Arch, OpenZFS and a sane desktop into one installer. From the live USB, in UEFI mode:

- a 1024 MB FAT32 EFI partition, mounted at `/boot/efi`
- a ZFS root with encryption enabled
- any desktop; Monarchy replaces it

Then set ZFSBootMenu's pool properties. The mountpoint is often `/tmp` after a fresh install, so check it first:

```bash
sudo zfs set org.zfsbootmenu:bootfs="zpcachyos/ROOT/cos/root" zpcachyos
sudo zfs set org.zfsbootmenu:rootprefix="root=ZFS=" zpcachyos
sudo zfs get mountpoint
sudo zfs mount zpcachyos/ROOT/cos/root
```

### Boot: rEFInd, then ZFSBootMenu

ZFSBootMenu unlocks the pool and boots from inside it, so `/boot` and the kernels are encrypted too. rEFInd in front is optional: a friendlier menu for dual-booting. Both are only where a box starts from: `./install.sh` moves it to systemd-boot; see "Moving to systemd-boot" below.

From a chroot into the new install:

```bash
sudo arch-chroot /tmp/calamares-root-XXX
mount /dev/nvme0n1p1 /boot/efi
refind-install
pacman -S zfsbootmenu
generate-zbm --enable
generate-zbm
exit
sudo zpool export zpcachyos
reboot
```

In ZFSBootMenu, `Ctrl+D` makes the pool the default. `./install.sh` later quiets both command lines and rebuilds the image ([`docs/boot-flow.md`](docs/boot-flow.md)).

### One passphrase, not two

ZFSBootMenu asks once; without a keyfile the host initramfs asks again. A keyfile inside the initramfs fixes that:

```bash
sudo nano /etc/zfs/zroot.key   # the passphrase, no trailing newline
sudo chmod 600 /etc/zfs/zroot.key
sudo zfs change-key -o keylocation=file:///etc/zfs/zroot.key -o keyformat=passphrase zpcachyos
echo 'FILES+=(/etc/zfs/zroot.key)' | sudo tee -a /etc/mkinitcpio.conf
sudo mkinitcpio -P
```

This is safe only because ZFSBootMenu keeps the initramfs inside the encrypted pool. Never do it on a box whose kernel sits on the ESP (Limine, systemd-boot): the pool's key would sit on an unencrypted partition.

### Moving to systemd-boot

This happens by itself, one `monarchy-update` at a time. It is faster, and still one passphrase: the kernels go on the ESP, the initramfs unlocks the pool, the key comes out of it, and rEFInd goes. ZFSBootMenu stays in the menu for rollback.

```bash
monarchy-update   # or the first ./install.sh; then reboot: systemd-boot is tried once
monarchy-update   # then reboot: it is first in the boot order
monarchy-update   # removes rEFInd
```

To keep a box on rEFInd and ZFSBootMenu, run `echo zfsbootmenu | sudo tee /etc/monarchy/boot-loader` before the first of these. If the trial fails, reset the machine and it starts as before. What each step does, and the way back, is in [ADR 0020](docs/adr/0020-systemd-boot-starts-the-kernels-zfsbootmenu-rolls-back.md).

### Run it

Create the household's accounts, then as the admin:

```bash
git clone git@github.com:dieuwedeboer/dotfiles.git
cd dotfiles
./install.sh
```

After the first run, `./install.sh` and `monarchy-update` are the same command: snapshot, household refresh, Omarchy's own update, then the overlay over the top. `./install.sh --check` is a dry run; `--help` lists the rest. Operator notes and rollback are in [`docs/monarchy-install.md`](docs/monarchy-install.md), and how the overlay is built is [`docs/monarchy.md`](docs/monarchy.md).

## An omarchy-zfs box

Install from the fork, clone this repo, run `./install.sh`. That is all.

You get the dotfiles, packages, agent tools, services, firewall and hardware quirks. You do not get the overlay, rEFInd, ZFSBootMenu or the shared game datasets: the fork owns the system. On the first run, any of the box's own files that a dotfile replaces are kept under `~/.local/state/monarchy/dotfiles-before/`. See [ADR 0018](docs/adr/0018-an-omarchy-zfs-box-gets-the-dotfiles-not-the-overlay.md).

## Dotfiles

Every file in `home/` is linked into `$HOME` by `mise dot` ([ADR 0011](docs/adr/0011-mise-links-user-config.md)). A live edit is an edit to this checkout: review it with `git diff home/` and commit what you want to keep.

## ZFS upkeep

**Pool upgrades.** ZFSBootMenu's image carries its own ZFS module, which must understand the pool's features. Regenerate the image first, upgrade the pool second, never the reverse:

```bash
sudo generate-zbm
sudo zpool upgrade zpcachyos
```

Features cannot be turned off again. Keep a recent CachyOS live USB as the way back in.

**Snapshots.** A pacman hook snapshots `zpcachyos/ROOT/cos` before every transaction and keeps three; the `root` snapshots boot from the ZFSBootMenu menu. Sanoid snapshots `/home` on a schedule (`etc/sanoid/sanoid.conf`). Neither touches `/games` ([ADR 0006](docs/adr/0006-games-are-never-snapshotted.md)).

## Shared games

**Steam.** Every player's games live once, in `/games/steam/common`, bind-mounted into each account's Steam library. Install records are passed between players so nobody's Steam re-downloads what another installed, a timer keeps group write on the shared files, and each player's background updates get their own window of the night. The details, and what to do when a launch breaks, are in [`lib/steam-library.md`](lib/steam-library.md) and [ADR 0016](docs/adr/0016-shared-steam-files-keep-group-write.md).

An existing library is not mounted over. Move it across once, with Steam closed:

```fish
sudo systemctl stop sanoid.timer
mv ~/.local/share/Steam/steamapps/common/* /games/steam/common/
mv ~/.local/share/Steam/steamapps/downloading/* /games/steam/common/.downloading/$USER/
monarchy-update
sudo systemctl start sanoid.timer
```

The old copies keep using space in `/home` until the snapshots taken before the move expire.

To share games on more drives, list their mount points, one per line, in `/etc/monarchy/steam-drives` and run `monarchy-update`. Each player's Steam gets a library on each drive at their next login, with Proton saves kept in their home ([ADR 0021](docs/adr/0021-more-drives-share-games-each-player-keeps-saves.md)).

**Minecraft.** XMCL's data lives in `/games/xmcl` for everyone, with the Microsoft sign-ins shared per box: sign in to each account once and every player has it. Unlike the rest of `/games` it is snapshotted, because worlds cannot be downloaded again ([ADR 0014](docs/adr/0014-minecraft-is-shared-and-snapshotted.md)). The location is enforced; to delete an account's home, run `sudo chattr -i ~/.config/xmcl/root` first.

## Further reading

- [`CONTEXT.md`](CONTEXT.md): what the words mean
- [`docs/adr/`](docs/adr/): why things are the way they are
- [`docs/plans/`](docs/plans/): what comes next
- [`CODING_STANDARDS.md`](CODING_STANDARDS.md): what is worth a test
