# ZFS and ZFSBootMenu are the only hard rules from outside Omarchy

Monarchy is Omarchy on a ZFS root. Two things from outside Omarchy are hard
rules: the root is a ZFS pool, and ZFSBootMenu boots it. Everything else that
does not come from Omarchy is current practice, not a rule, and the direction
is to depend on less of it over time.

## Why

Every rule from another vendor is a place where Omarchy's own choices get
refused, wrapped or shimmed, and each of those is maintenance that grows with
every Omarchy release. ZFS and ZFSBootMenu earn that cost: snapshots before
every update and a boot menu that can roll back to them are why this repo
exists. Most of the rest was taken on because CachyOS was the quickest way to
a ZFS install, not because it is wanted for itself.

## What this means for new work

- When Omarchy and another vendor both offer a thing, prefer Omarchy's, unless
  taking it would put the ZFS root or ZFSBootMenu at risk.
- A guard that refuses an Omarchy choice says which of the two rules it
  protects. One that protects neither is a candidate for removal.
- Where Omarchy's own tools already stand aside on a boot loader they do not
  manage (`omarchy-boot-backend` prints `none`), Monarchy does not deny them
  as well. In practice the two rules need guards on three things only: the
  ZFS initramfs, anything that writes the ESP or the firmware boot order, and
  kernels. `docs/plans/greetd.md` applies this to the login screen, the boot
  splash and the boot commands.
- Moving off a non-Omarchy dependency is done one at a time, each with its own
  decision. This ADR does not schedule any of them.

## Current dependencies outside the two rules

Recorded so they are visible, not because they are permanent:

- CachyOS as the base: `/etc/os-release` must say `cachyos`. Since
  22 December 2026 `[omarchy]` sits above CachyOS in `pacman.conf`, not below
  it; see the next section.
- CachyOS's Qt and other builds, which is why stable Omarchy cannot take a full
  upgrade while CachyOS ships Qt 6.12 (ADR 0003, track-omarchy-dev-on-edge).
- `linux-cachyos-zfs` as the fallback kernel's ZFS module (ADR 0008). This one
  serves the ZFS rule directly: a module that needs no DKMS build. Another
  vendor's packaged module would serve it equally well.

## [omarchy] comes before CachyOS

Since 22 December 2026 `[omarchy]` is the first repository in `pacman.conf`,
above `[cachyos-v3]`, `[cachyos]`, `[core]`, `[extra]` and `[multilib]`.
pacman takes a package from the first repository that has it, so a name
`[omarchy]` carries comes from Omarchy, and CachyOS and Arch supply the rest.
Until then `[cachyos]` sat above `[omarchy]`.

Keeping CachyOS first had become a steady cost. Quickshell had to be pulled
from `[omarchy]` by name, because 4.6's shell does not load under CachyOS's
build. Hyprland ran ahead of the titlebars plugin and needed the hold in
ADR 0012. Packages installed from the Omarchy menu, such as `claude-code`,
followed CachyOS's schedule. Omarchy's migration `1791403252.sh` makes this
same move and had to be denied.

What is still wanted from CachyOS is the kernels, `linux-cachyos-zfs`
(ADR 0008), `chwd` and its gaming packages such as `cachyos-gaming-meta`.
None of these are in `[omarchy]`, so CachyOS still supplies them from below.
`steam` is in both, and now comes from Omarchy.

- The `pacman` unit places the marker block above every other repository and
  moves it there on boxes that have it last. `monarchy_preserve_pacman_conf`
  no longer checks the order. It still requires the CachyOS repositories and
  their mirrorlist Includes, which the fallback kernel needs.
- Migration `1791403252.sh` moves from `migrations.deny` to
  `migrations.allow`. Its reorder finds nothing to do.
- `monarchy/packages.from-omarchy` and `monarchy_take_from_omarchy` are gone.
  Plain first-match does what they did.
- On the first update after the change, every installed package both sides
  carry moves to Omarchy's build: on 22 December 2026 that was `hyprland`,
  `greetd`, `expat`, `chromium`, `firefox`, `ghostty`, `kmscon`, `steam` and
  `claude-code`, among others. Where CachyOS's build is newer, such as
  `aquamarine` and `wlroots0.20`, pacman keeps the installed one until
  `[omarchy]` catches up.
- `[omarchy]` also carries NVIDIA drivers, and its `nvidia-580xx-dkms` lists
  CachyOS's `linux-cachyos-*-nvidia` modules in `Replaces`. No NVIDIA box was
  checked when this was decided. Before updating one, look at what
  `pacman -Syu` proposes for the driver. The pre-transaction ZFS snapshot is
  the way back.
- The real `limine` packages do not come in. `monarchy-boot-stub` provides
  their names, pacman upgrades by name, and no `[omarchy]` package lists the
  stub in `Replaces`.
- Pulling more packages from `[omarchy]` by name, as was done for Quickshell,
  was the alternative. It grows a list row and a pass per package, and each
  row lags until someone notices. `[omarchy]` below CachyOS but above `[core]`
  would change almost nothing, because CachyOS's v3 repositories carry
  Hyprland and most of what differs.

## Considered

- **CachyOS as a third hard rule.** It would make every CachyOS-specific guard
  permanent by default, which is the opposite of the direction wanted.
- **No hard rules, everything negotiable.** ZFS and ZFSBootMenu are what the
  rollback story rests on; treating them as negotiable would mean
  re-arguing them every time an Omarchy release touches the boot path.
