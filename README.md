# Monarchy - a man's $HOME is his castle

Repeatable system setup for Arch Linux (CachyOS with ZFS) running Omarchy.

My setup is build with a few intentional principles.

1. Multi-user setup with multiple Wayland desktop environments.
2. Full native ZFS encryption of home, root, and boot.
3. An opinionated and beautiful experience for all users out of the box.

This requires a kernel with zfs modules: linux-cachoys-zfs

This setup requires a bootloader that can decrypt a zpool: zfsbootmenu

## Table of Contents

- [Installation](#installation)
  - [Initial Setup](#initial-setup)
  - [ZFS with Native Encryption](#zfs-with-native-encryption)
  - [Bootloader (rEFInd + ZFSBootMenu)](#bootloader-refind--zfsbootmenu)
  - [Dotfiles](#dotfiles)
  - [Agent Configuration](#agent-configuration)
  - [Monarchy (Omarchy session)](#monarchy-omarchy-session)
- [Legacy Setup](#legacy-setup)

## Installation

### Initial Setup

It is possible to build a system using stock Arch, ArchZFS, and a
custom ISO, but CachyOS wraps all that for you and ships many other
gaming packages and little niceties that give new users a sane experience.

1. Boot into a CachyOS Live USB (UEFI mode)
2. Use the GUI installer:
   - Create FAT32 EFI partition (1024MB, mount at `/boot/efi`)
   - Create ZFS root partition with encryption enabled
   - Select KDE Plasma* as desktop environment
3. Run some manual commands below
   - Clone this repo on the USB home

*Select hyprland if no family members want a Classic Windows experience.

### ZFS with Native Encryption

After initial install, configure ZFSBootMenu properties:

```bash
sudo zfs get encryption
sudo zfs set org.zfsbootmenu:bootfs="zpcachyos/ROOT/cos/root" zpcachyos
sudo zfs set org.zfsbootmenu:rootprefix="root=ZFS=" zpcachyos
sudo zfs set org.zfsbootmenu:commandline="rw quiet splash loglevel=0 systemd.show_status=false rd.udev.log_level=0 vt.global_cursor_default=0 initramfs_async=0 systemd.tty.term.console=dumb" zpcachyos
# Check mountpoint first, likly set to /tmp after a fresh install
sudo zfs get mountpoint
sudo zfs mount zpcachyos/ROOT/cos/root
```

### Bootloader chain (rEFInd + ZFSBootMenu)

Why run two bootloaders? You don't have to, skip refind and simply set
up zfsbootmenu if you like. I run this bootloader chain because I
sometimes dualboot and refind has a nice theme that's easier for
others to use over the motherboard's built-in boot menus. With a total
encryption approach you must use zfsbootmenu to decrypt the boot
partition and kernels. On laptops used for travel I simplify to
zbm-only with secure boot (this is not yet in the dotfiles).

Bootloaders should be configured from a chroot.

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

In ZFSBootMenu, press `Ctrl+D` to set pool as default.

The first `generate-zbm` in that chroot writes a stock image. After `./install.sh`, `lib/zfs.sh` merges the quiet tokens into the pool property and `/etc/zfsbootmenu/config.yaml`, then regenerates the image if the yaml changed. See [Boot flow](#boot-flow).

### ZFS Maintenance

**Pool feature upgrades:** after OpenZFS updates, `zpool status` will suggest `zpool upgrade`. The ZFSBootMenu EFI image embeds its own ZFS module, which must understand the pool's enabled features — so always regenerate the boot image *before* upgrading the pool, never the reverse:

```bash
sudo generate-zbm
sudo zpool upgrade zpcachyos
```

Feature flags can't be removed once enabled, and old ZBM images (and older live media) may refuse to import the pool afterwards. Keep a recent CachyOS live USB as the fallback boot path.

**Snapshots:** two independent mechanisms:

- `sanoid.timer` snapshots `zpcachyos/ROOT/cos/home` (`autosnap_*`, retention in `etc/sanoid/sanoid.conf`). Data-only, not bootable.
- The pacman hook (`etc/pacman.d/hooks/zfs-snapshot.hook`) recursively snapshots `zpcachyos/ROOT/cos` before every transaction (`pre-update-*`, keeps 3 per dataset). The `root` snapshots are bootable recovery points: boot them read-only from the ZFSBootMenu menu; clone + promote to make a rollback permanent.

`zpcachyos/games`, mounted at `/games`, is in neither: it sits beside `ROOT`, so the recursive pacman snapshot cannot reach it, and any snapshot that turns up there is destroyed on the next apply. See [Shared game library](#shared-game-library) and ADR 0006.

### Shared game library

`lib/games.sh` creates `/games` on every machine and shares Steam's game files between the king, queen and kids in `/etc/monarchy/users.conf`. They are put in the `games` group, which takes effect at their next login. `/games/steam/common` is bind-mounted over each player's `~/.local/share/Steam/steamapps/common`, so every game Steam installs lands there. Each player's `steamapps/downloading` is a relative link to `common/.downloading/<user>`, so no `/home` snapshot holds a half-finished download. It has to resolve through the same bind mount as `common`: Steam finishes an install by renaming files from `downloading` into `common`, the kernel refuses a rename between two mounts, and Steam's copy fallback fails on the directory symlinks Proton ships. A player still on the older separate `/games/steam/downloading/<user>` mount is moved over at the next apply with their Steam closed, staged downloads included. `steamapps/shadercache` is linked the same way to `common/.shadercache`, one cache for every player: they share a GPU, it is rebuilt on demand, and in `/home` it would sit in every snapshot. Whatever a player's `shadercache` was before, a folder or a link elsewhere, its per-game caches move in at the next apply with their Steam closed; a game already cached there keeps the shared copy. Everything else in `steamapps` stays per user: install records (`appmanifest_<id>.acf`), temp files, Proton prefixes and the saves in them.

A Steam with no install record for something already in `common` treats it as missing and rewrites it, and a rewritten Proton or Steam Linux Runtime breaks the other players' launches. So the `monarchy-steam-records` user unit, enabled for every account, passes records between players through `/games/steam/records`. At each login, before anything starts Steam, and whenever a player's `steamapps` changes, it publishes that player's fully installed records and, while their Steam is closed, pulls in any they lack or hold at an older build. Newest build wins. A game a player keeps in another library is never given a second record. It does nothing for an account outside the `games` group.

A `common` that already holds files is not mounted over, and a `downloading` folder that holds files is not replaced by the link; the apply warns instead. Move them across once, with Steam closed:

```fish
sudo systemctl stop sanoid.timer
mv ~/.local/share/Steam/steamapps/common/* /games/steam/common/
mv ~/.local/share/Steam/steamapps/downloading/* /games/steam/common/.downloading/$USER/
monarchy-update
sudo systemctl start sanoid.timer
```

`monarchy-update` then mounts the library and gives the `games` group write access to what was moved. The moved games keep taking space in `/home` until every `/home` snapshot taken before the move has gone (`zfs list -t snapshot zpcachyos/ROOT/cos/home`). The move itself needs that much free space, because the originals are still held while the copies are written.

Any number of players' Steam may run at once. Steam writes files without group write, so one player's Steam could not update files another's had written; the `monarchy-steam-groupwrite.timer` gives group write back across `/games/steam/common` every two minutes, as root, without changing owners. Each player's Steam updates games in the background only in that player's own two hours (from 1am, three hours apart, listed in `/etc/monarchy/steam-update-windows`), set by the `monarchy-steam-window` user unit at login, so two players' Steam rarely update the same thing at once. The `monarchy-steam-watch` user unit follows each player's Steam logs, and a permission failure or a half-installed runtime raises a notification that opens the default coding agent with the method in `/usr/local/share/monarchy/steam-library.md`. See ADR 0016.

A game another player installed shows as installed once that player's record has been published, which happens at their next login or as soon as their `steamapps` changes. Before that, it shows as not installed. Installing it to the default library still works: Steam finds the files already there, checks them, and downloads only what differs.

### Shared Minecraft

`lib/xmcl.sh` makes `/games/xmcl` the XMCL data root for every player, so every account on a box sees the same instances, versions, mods and worlds. It is the dataset `zpcachyos/games/xmcl` and, unlike the rest of `/games`, sanoid snapshots it, because worlds cannot be downloaded again. It is open to the `games` group only. See ADR 0014.

The Microsoft logins are shared per box: each player's `~/.config/xmcl/secret` and `user.json` are links into `/games/xmcl/accounts`, and XMCL is started with `--password-store=basic` so every player can read what another signed in. The first apply moves each player's own login aside to `*.before-monarchy`. Open XMCL afterwards and sign in to each Minecraft account once; every player on the box then has all of them.

The data location is not a choice. Each apply moves any player's XMCL data that is somewhere else into `/games/xmcl`, with Minecraft closed (a player with XMCL open is left until the next run). Instances and worlds never overwrite each other: one whose name is taken gets the account name added, such as `Survival (kid)`. What is left of the old folder is kept as `~/.minecraftx.before-monarchy` and can be deleted. Each player's `~/.config/xmcl/root` is then owned by root and immutable, so changing the location in XMCL Settings fails and XMCL moves the files back. To delete such an account's home, run `sudo chattr -i ~/.config/xmcl/root` first.

### First Boot Setups (todo: shift this to the chroot step)

1. Enable CachyOS updater from greeter and install the gaming packages.
2. Create user accounts for family members.
3. Run the setup script:

```bash
git clone git@github.com:dieuwedeboer/dotfiles.git
cd dotfiles
./install.sh
```

The install script will:
- Link every file in `home/` into your home directory with `mise dot` (including agent instructions), and restore global skills from the lock (see [Agent Configuration](#agent-configuration)). Live edits to a dotfile are edits to this checkout: review them with `git diff home/` and commit what you want to keep
- Install packages and configure system
- Optionally configure rEFInd with a custom theme (glow) if no custom theme is present
- Quiet the ZFSBootMenu and host kernel command lines (`docs/boot-flow.md`)
- Apply hardware quirks when DMI or a device node matches
- Install Monarchy (Omarchy is every account's session; Plasma from the CachyOS install is removed)

`./install.sh --check` is a Monarchy dry-run. After the first install, `./install.sh` and `monarchy-update` are the same command: they relink the dotfiles, then the overlay. Operator notes and rollback are in `docs/monarchy-install.md`.

### Double Password Solution

Avoid typing the ZFS password twice at boot:

```bash
sudo nano /etc/zfs/zroot.key
# Enter password (plain text, no newline at end!)
sudo chmod 600 /etc/zfs/zroot.key
sudo zfs change-key -o keylocation=file:///etc/zfs/zroot.key -o keyformat=passphrase zpcachyos
echo 'FILES+=(/etc/zfs/zroot.key)' | sudo tee -a /etc/mkinitcpio.conf
sudo mkinitcpio -P
```
