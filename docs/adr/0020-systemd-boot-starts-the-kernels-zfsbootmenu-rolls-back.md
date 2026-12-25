# systemd-boot starts the kernels; ZFSBootMenu is kept for rollback

Amends ADR 0007: ZFSBootMenu is no longer what boots a box that has moved. It
is a menu entry. The root is still a ZFS pool, and there is still a way to boot
an earlier snapshot of it.

Every Monarchy box moves. Until 25 December 2026 a box moved only when
`/etc/monarchy/boot-loader` said `systemd-boot`; now it moves unless that file
says `zfsbootmenu`. Then rEFInd and ZFSBootMenu boot it as before, and nothing
here does anything. The file stays for this and any later choice.

## What a moved box looks like

- One UKI per kernel in `EFI/Linux` on the ESP, unencrypted, started by
  systemd-boot. `linux-omarchy` first, the packaged-module kernels after it
  (ADR 0008).
- The initramfs asks for the pool's passphrase, once
  (`etc/initcpio/hooks/monarchy-unlock`), through Plymouth when it is up and on
  the console when it is not.
- The pool's key is in no initramfs. The images in the pool's `/boot` are the
  ones the UKIs are built from. Started from ZFSBootMenu, they ask for the
  passphrase a second time. That was accepted on 22 December 2026: it is the
  rollback path, not the daily one.
- ZFSBootMenu and memtest86+ are entries in systemd-boot's menu. Hold Space
  while the machine starts to see it.
- No rEFInd.

## The rules

- **Nothing with a pool key in it reaches the ESP.** `lib/boot-image.sh` unpacks
  every image and looks for a key by path, by name and by content before
  publishing it. A key on the ESP is spent: deleting it does not help, only
  `zfs change-key` does.
- **An image that cannot import the pool is not published.** It needs `zfs.ko`
  for its own kernel, the `zfs` and unlock hooks, and the hostid. When a new
  kernel's image is refused, its old one goes too if its modules are gone and
  another kernel can boot, so the default falls to the fallback by itself.
- **New images are on trial.** They are published with three tries. systemd
  marks one good once the root is mounted. One that fails three times sorts last
  and the next kernel starts. An initramfs that cannot import the pool restarts
  the machine after 30 seconds, so the tries run down without anyone there.
- **`keyboard` comes before `autodetect` in `HOOKS`.** After it, the image has
  drivers only for the keyboards attached when it was built: 1 HID module
  against 141 on the first box. ZFSBootMenu used to take the passphrase, so
  this did not matter.
- **Only the pool's `bootfs` publishes.** A snapshot or clone started from
  ZFSBootMenu leaves the ESP alone.

## How a box moves

`monarchy-update` three times with a reboot after each of the first two. On a
new box the first `./install.sh` is the first of the three:

1. Takes `<root>@before-systemd-boot`, removes the key from the initramfs,
   publishes the UKIs, and sets systemd-boot to start once. rEFInd stays first,
   so a reset after a failed trial goes back to it.
2. After a boot through systemd-boot, puts it first. rEFInd is second.
3. After a boot that came through it from the boot order, removes rEFInd: its
   firmware entry, its directory on the ESP and its package.

Firmware may not honour the boot order. On the first box, an HP ZBook 14u G6,
the boot after step 2 went to rEFInd although systemd-boot was first; the admin
picked systemd-boot from the firmware's boot menu, and the boot after that
found it unaided. Step 3 cannot tell a picked boot from one that came from the
order. A copy of systemd-boot in `EFI/BOOT/BOOTX64.EFI`, written in step 2 when
nothing is there, is what a firmware that ignores the order should find.

It does not start unless the ESP has room for every kernel's UKI, one more
beside the one it replaces, and 16 MiB. Three kernels need about 350 MiB on top
of ZFSBootMenu's images; the ESP is 1022 MiB. The NVIDIA driver adds about
170 MiB to a kernel's image, and the `kms` hook would add 107 MiB of nouveau
firmware on top, so on a box that loads the NVIDIA driver step 1 first swaps
`kms` for Omarchy's `omarchy-kms`.

systemd-boot goes on the ESP only once a kernel is published there. On
25 December 2026 a box without room had it with nothing but the memory test and
ZFSBootMenu behind it, and rEFInd offered it.

The way back from a broken unlock hook is `before-systemd-boot` in
ZFSBootMenu's menu: its images still have the key inside the encrypted pool, so
it asks once. `/etc/zfs/zroot.key` and the pool's `keylocation` stay for the
same reason. Nothing prunes that snapshot; destroy it once the box has settled.

## Rolling back the root itself

The UKIs are not in the snapshot. After a rollback to a snapshot taken since the
move, start the box through ZFSBootMenu once: `monarchy-boot-image.service`
then publishes the kernels that root has. A snapshot from before the move has no
such service and carries keyed images, which are refused. Keep starting it
from ZFSBootMenu, or run `monarchy-update` on it.

## Considered

- **Omarchy's `omarchy-boot-systemd`.** It needs btrfs, in every channel on
  22 December 2026.
- **The `berenddeboer/omarchy` fork's version of it.** It boots a frozen UKI per
  ZFS clone, and unlocks through the splash. The unlock command and the image
  checks here follow it. Its boot store and clones are 1,700 lines tied to
  `omarchy-boot-sync`; they are the model for snapshot entries of our own, which
  would retire ZFSBootMenu.
- **`peteonrails/omarchy-zfs`.** Keeps ZFSBootMenu and the keyed initramfs. Its
  check inside each image on the ESP comes from an earlier build that leaked
  the key there, and is why this one looks at contents.
- **mkinitcpio's own `default_uki`.** It writes to the ESP before anything could
  look at the image.
