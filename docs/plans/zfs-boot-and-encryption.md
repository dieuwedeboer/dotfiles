# Plan: one ZFS box, encrypted, booted without ZFSBootMenu

- **Status:** started 19 December 2026. Step 1 done (ADR 0018). Steps 2 to 5 not started; each needs its own decision before it lands.
- **Audience:** whoever builds the next box, or moves an existing one
- **Source:** this repo on 19 December 2026; an omarchy-zfs box (HP ZBook Firefly 14 G8) read the same day: `omarchy-dev` and `omarchy-settings-dev` 4.5.0.zfs.r3147 from `[omarchy-zfs]`, `zfs-dkms` and `zfs-utils` 2.4.4 from `[archzfs]` experimental, Limine 12.10.0, `/usr/share/omarchy/install/config/zfs.sh` and the PAM helpers beside it, `/usr/bin/omarchy-snapshot`, `bootctl status`.

## Where things stand

Two kinds of box, and they disagree on almost everything below the desktop.

| | Monarchy box | omarchy-zfs box |
|---|---|---|
| Base | CachyOS, `[cachyos]` above `[omarchy]` | Arch, `[omarchy-zfs]` above `[omarchy]`, `[archzfs]` |
| Omarchy | the official package, with `omarchy-settings-monarchy` and the overlay | `berenddeboer/omarchy`, which carries ZFS inside Omarchy; no overlay |
| Encryption | the whole pool, `/boot` and kernels included; one passphrase in ZFSBootMenu, then a keyfile in the host initramfs | each home on its own, unlocked at login by the account's password (`pam_zfs_key`); root, `/var`, `/tmp`, `/srv` and docker unencrypted |
| Boot | rEFInd, then ZFSBootMenu, which rolls back to a snapshot from its menu | Limine reading kernels and initramfs from a FAT `/boot`; no rollback from the menu (`omarchy-snapshot restore` says so) |
| Kernel | `linux-cachyos` with its packaged ZFS module as fallback, `linux-omarchy` with `zfs-dkms` (ADR 0008) | `linux-omarchy` with `zfs-dkms` only |
| Snapshots | sanoid, and a pacman hook before every transaction | `omarchy-snapshot`, root and home, five kept |

Since ADR 0018 an omarchy-zfs box gets the household's user layer and nothing else.

On 19 December 2026 the omarchy-zfs box that prompted this had one snapshot, from 18 November, although it had been upgraded since. Why `omarchy-snapshot` did not run on that upgrade is not known.

## Decided

- **ZFSBootMenu goes.** Its maintainer will not take features or pull requests written with AI, and the UI work in `docs/plans/zbm-ui.md` needs at least hooks upstream would have to carry. The choice is a hard fork or another boot loader. The direction is systemd-boot (step 3).
- **An omarchy-zfs box gets the dotfiles and not the overlay.** ADR 0018.
- **The CachyOS ZFS kernels may be pulled onto an omarchy-zfs box** as its fallback (step 2).
- **Every box needs a way to full-disk encryption.** An omarchy-zfs box does not have one today (step 4).

## Steps

### 1. The user layer on an omarchy-zfs box — done

ADR 0018. `install.sh` reads the box kind first, an unknown box gets nothing, and the first dotfile link sets the box's own files aside rather than folding them into the checkout.

### 2. A fallback kernel on an omarchy-zfs box

ADR 0008's problem is worse here: one `zfs-dkms` build that fails on a `linux-omarchy` upgrade leaves an initramfs that cannot import the pool, and there is no second kernel and no menu rollback to go back to. Limine's fallback entry is the same kernel with a fuller initramfs, so it does not help.

1. Add `[cachyos]` **below** `[core]`, `[extra]` and `[multilib]`, with `cachyos-keyring` and its mirrorlist. pacman takes a package from the first repo that has it, so in that position CachyOS supplies only what no other repo has: the kernels and their modules. It must never go above `[omarchy-zfs]`.
2. Before installing anything, check that `linux-cachyos-zfs` resolves against `[archzfs]`'s `zfs-utils`: `pacman -S --print linux-cachyos linux-cachyos-zfs`. If they pin different `zfs-utils` versions, stop. Both cannot be satisfied at once, and that is its own decision.
3. Install `linux-cachyos` and `linux-cachyos-zfs`. `limine-mkinitcpio-hook` writes their entries. `BOOT_ORDER` in `/etc/default/limine` puts them after `linux-omarchy`, which is right for a fallback.
4. Give an omarchy-zfs box the parts of the system layer that do not depend on the pool layout: `etc/dkms/zfs.conf` (so DKMS builds only for `linux-omarchy`) and the three kernel hooks from `lib/zfs-kernel.sh`. Both read kernels, not datasets. This is a change to ADR 0018's split, made in that ADR.

Still left: choosing a kernel in Limine's menu is a brick by `CONTEXT.md`'s definition. Step 3's boot counting is what removes that.

### 3. systemd-boot in place of ZFSBootMenu

systemd-boot reads only FAT. That is the change everything else follows from: the kernel and initramfs leave the encrypted pool and sit on the ESP in the clear, as they already do on an omarchy-zfs box.

**What has to hold, in this order:**

1. **No key in an initramfs on the ESP.** Today the host initramfs carries `/etc/zfs/zroot.key` in `FILES`, which is safe only because ZFSBootMenu keeps that image inside the encrypted pool. Written to the ESP, it would hand the pool's key to anyone holding the disk. The key comes out of `FILES`, and the unlock moves into the initramfs (below), before any image lands on the ESP. This is the step whose mistake cannot be taken back: a key that was on a readable disk is spent, and the pool has to be rekeyed (`zfs change-key`).
2. **Secure Boot with signed UKIs** (`sbctl`, or `ukify` with our own keys), so the image on the ESP cannot be swapped. ZFSBootMenu's encrypted `/boot` gave that for free. Whether each box's firmware takes custom keys is unverified.
3. **Snapshot rollback without ZBM.** systemd-boot cannot list ZFS snapshots, so the entries have to exist before they are needed:
   - The pre-update snapshot also keeps the kernel image it booted with on the ESP, and writes one loader entry per kept snapshot. This is `limine-snapper-sync`'s model, with ZFS in place of snapper.
   - Choosing a snapshot entry boots a **clone** of it, never a `zfs rollback`. An initramfs hook reads something like `monarchy.snapshot=<dataset>@<snap>`, clones the snapshot to a new boot environment if that has not been done yet, and mounts that as root. Making it permanent (`zfs promote`, a new default entry) happens afterwards, from a running desktop, as ZBM does.
   - Space: host images are 60 to 65 MB (`docs/plans/zbm-ui.md`). A 1 GB ESP holds the current kernel, the fallback and two or three snapshot images. Entries share an image when the kernel has not changed between snapshots.
   - Open question: a signed UKI ignores the command line the loader passes, so a per-snapshot `monarchy.snapshot=` needs either a signed UKI addon per snapshot (systemd-stub supports these; untested here) or Type #1 entries (kernel and initrd as separate files, outside the UKI's signature).
4. **Boot counting.** systemd-boot's boot assessment (`+3` tries in the entry name, `systemd-bless-boot` at `boot-complete.target`) falls back by itself to the next good entry after failed boots. Point that at ADR 0008: a `linux-omarchy` whose DKMS build failed falls back to the packaged-module kernel without anyone choosing it. An initramfs that cannot import the pool must end in a reboot, not a waiting emergency shell, or the count never runs down. That is what turns a kernel brick into a slow boot. Limine has no boot counting (`bootctl status`: ✗ Boot counting).

**Unlock in the initramfs.** ZFS native encryption gets nothing from `systemd-cryptenroll`, which is LUKS-only. Three ways, to decide by testing:

- **A passphrase prompt.** Simplest. It has to reach the screen through Omarchy's splash, which already draws a password field for LUKS. That needs the prompt to go through `systemd-ask-password` in a systemd initramfs, not through the busybox `zfs` hook behind Plymouth (the reason `plymouth-zfs` is refused today).
- **A TPM2-sealed key.** The pool's key encrypted with `systemd-creds --with-key=tpm2`, optionally with a PIN, decrypted in the initramfs and given to `zfs load-key`. This is our own glue, not a packaged path.
- **LUKS under the pool.** `systemd-cryptenroll` with TPM2, FIDO2 and recovery keys all work. The cost is ZFS native encryption: per-dataset keys (and so `pam_zfs_key` homes) and raw `zfs send -w` backups that stay encrypted.

Recommendation, still to be decided: native encryption, unlocked by TPM2 with a PIN on laptops and by TPM2 alone on household desktops. A desktop then boots to the login screen with nobody typing anything, and step 5's per-person homes keep each person's data locked until they log in.

**Considered:**

- **A hard fork of ZFSBootMenu.** It keeps encrypted `/boot` and the menu rollback, and makes this repo the maintainer of a boot loader, alone, from now on.
- **Limine.** What Omarchy and the fork ship, and its snapshot-entry model is the one above. No boot counting, so a failed kernel still needs someone at the menu. The entry generator should not care which loader it writes for, so Limine stays possible for an omarchy-zfs box that keeps it.

### 4. Full-disk encryption on an omarchy-zfs box

An existing dataset cannot be encrypted in place; only a new dataset can. Two ways there:

**A. Clean (recommended for a work laptop that holds client material).**

1. Send each home raw to external storage: `zfs send -w -R zroot/data/home/<account>@<snap>`. Raw keeps it encrypted under the account's own key.
2. Secure-erase the drive (`nvme format --ses=1`, or `nvme sanitize`, as the drive supports).
3. Install with the whole pool encrypted, by step 3's boot design once it exists, or by the omarchy-zfs installer followed by B.
4. Receive the homes back.

The cost is a reinstall. With 28 GB used on a 1.8 TB pool, that is a few hours.

**B. In place.**

1. Create an encryption root: `zfs create -o encryption=aes-256-gcm -o keyformat=passphrase -o keylocation=prompt -o canmount=off -o mountpoint=none zroot/enc`.
2. From a live USB with ZFS (sending a root that is running loses whatever is written after the snapshot), snapshot `zroot/ROOT`, `zroot/var` and `zroot/data/{root,srv,tmp}` recursively, and receive each under `zroot/enc` so it inherits encryption. With `send -R`, receive with `-x encryption`; check this against `zfs-receive(8)` before doing it. Homes stay where they are, already encrypted.
3. Set `canmount=off` on every old dataset **before** rebooting. Two datasets with the same mountpoint are a mount race at boot.
4. Point `bootfs` and `root=ZFS=` in `/etc/default/limine` at `zroot/enc/ROOT/default`, rebuild the images, and check that the initramfs prompts for the passphrase. With `plymouth` before `zfs` in `HOOKS`, the busybox prompt sits behind the splash, as in step 3.
5. Keep the old datasets for a week as the way back, then destroy them.

What B leaves behind: the old plaintext blocks stay on the drive until they are overwritten. Freed space is not erased, and TRIM does not guarantee it. That is the reason for A on a work laptop that holds client material.

### 5. One kind of box

Where both kinds go. Unverified pieces are marked.

- **Plain Arch with `[archzfs]` and the official `[omarchy]` package, with the overlay.** Not CachyOS, which ADR 0007 already treats as a dependency to shed. Not the fork either: it depends on one maintainer, its packages are installed unsigned (`[omarchy-zfs]` is `SigLevel = Optional TrustAll`), and on 19 December 2026 its build dated from 6 November. If the fork's ZFS work is merged into Omarchy upstream, this changes.
- **The CachyOS ZFS kernels as the packaged fallback**, from `[cachyos]` at the bottom, as in step 2. Or `[archzfs]`'s `zfs-linux-lts` if it is kept in step with Arch's `linux-lts`, which is unverified.
- **The whole pool encrypted, booted by systemd-boot** (step 3).
- **Per-person encrypted homes, taken from the fork** (`pam_zfs_key` is OpenZFS's, not the fork's). This suits a household box: a kid's home stays locked to the admin until the kid logs in. It reverses a guard: `monarchy_refuse_dataset_rename` refuses `/etc/pam.d/zfs-key` today. Before it can land, check:
  - The PAM service list. The fork's `zfs-key` matches only `sddm`, `login`, `sshd` and `su-l`, so greetd (`docs/plans/greetd.md`) has to be added, or nobody's home unlocks at the greeter, which is a brick.
  - sanoid, the shared game datasets and switching users, all with homes that are locked.
  - How a password change rekeys the home (the fork's `password` stack calls `pam_zfs_key`).

When step 5 is reached, ADR 0007's two hard rules become ZFS with an encrypted pool, plus a boot loader that can roll back. That is a new ADR, superseding 0007.
