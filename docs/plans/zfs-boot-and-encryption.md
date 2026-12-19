# Plan: one ZFS box, encrypted, booted without ZFSBootMenu

- **Status:** started 19 December 2026. Step 1 done (ADR 0018). Step 3 is mostly upstream's now, and the omarchy-zfs box runs it; boot counting and the Monarchy box are left. Step 4 is the plan for an encrypted root on an omarchy-zfs box. Steps 2, 4 and 5 not started; each needs its own decision before it lands.
- **Audience:** whoever builds the next box, or moves an existing one
- **Source:** this repo on 19 December 2026; an omarchy-zfs box (HP ZBook Firefly 14 G8) read the same day: `omarchy-dev` and `omarchy-settings-dev` 4.5.0.zfs.r3147 from `[omarchy-zfs]`, `zfs-dkms` and `zfs-utils` 2.4.4 from `[archzfs]` experimental, Limine 12.10.0, `/usr/share/omarchy/install/config/zfs.sh` and the PAM helpers beside it, `/usr/bin/omarchy-snapshot`, `bootctl status`. After that box moved to 4.6.1.zfs.r4523 and `zfs-utils` 2.4.5 the same day: `/usr/lib/initcpio/install/zfs` and `hooks/zfs`, the running kernel's `/proc/config.gz`, `modinfo zfs`, `zfs-receive(8)`. Upstream's `omarchy` and `omarchy-boot-systemd` 4.6.1 from the edge channel, compared with the fork's tree; that box's switch to systemd-boot and `omarchy-boot-secure --check` on it.

## Where things stand

Two kinds of box, and they disagree on almost everything below the desktop.

| | Monarchy box | omarchy-zfs box |
|---|---|---|
| Base | CachyOS, `[cachyos]` above `[omarchy]` | Arch, `[omarchy-zfs]` above `[omarchy]`, `[archzfs]` |
| Omarchy | the official package, with `omarchy-settings-monarchy` and the overlay | `berenddeboer/omarchy`, which carries ZFS inside Omarchy; no overlay |
| Encryption | the whole pool, `/boot` and kernels included; one passphrase in ZFSBootMenu, then a keyfile in the host initramfs | each home on its own, unlocked at login by the account's password (`pam_zfs_key`); root, `/var`, `/tmp`, `/srv` and docker unencrypted |
| Boot | rEFInd, then ZFSBootMenu, which rolls back to a snapshot from its menu | systemd-boot with UKIs on the ESP since 19 December 2026 (upstream's `omarchy-boot-systemd`, switched from Limine), with ZFS snapshot entries that boot a clone |
| Kernel | `linux-cachyos` with its packaged ZFS module as fallback, `linux-omarchy` with `zfs-dkms` (ADR 0008) | `linux-omarchy` with `zfs-dkms` only |
| Snapshots | sanoid, and a pacman hook before every transaction | `omarchy-snapshot`, root and home, five kept |

Since ADR 0018 an omarchy-zfs box gets the household's user layer and nothing else.

On 19 December 2026 the omarchy-zfs box that prompted this had one snapshot, from 18 November, although it had been upgraded since. Why `omarchy-snapshot` did not run on that upgrade is not known.

## Decided

- **ZFSBootMenu goes.** Its maintainer will not take features or pull requests written with AI, and the UI work in `docs/plans/zbm-ui.md` needs at least hooks upstream would have to carry. The choice is a hard fork or another boot loader. The direction is systemd-boot (step 3).
- **An omarchy-zfs box gets the dotfiles and not the overlay.** ADR 0018.
- **The CachyOS ZFS kernels may be pulled onto an omarchy-zfs box** as its fallback (step 2).
- **Every box needs a way to full-disk encryption.** An omarchy-zfs box does not have one today (step 4).
- **systemd-boot is the boot loader on both kinds of box.** Limine is gone from the omarchy-zfs box, and nothing below plans for it.
- **Kernels stay in the clear on the ESP, and everything secret happens after them.** The boot loader never touches the pool: it loads a UKI, and the initramfs unlocks and imports the pool. Snapshots and rollback are the initramfs's and the running system's business, so no ZFS-aware boot loader is needed.
- **Under Secure Boot, the CachyOS kernels are acceptable** where Omarchy has no signed kernel with ZFS. They live alongside the Omarchy kernels, and we sign the UKIs with our own key (step 4, part C).
- **The fork's ISO installer should offer an encrypted root.** It offers encrypted homes only. Step 4 ends in a proposal to `berenddeboer/omarchy`.

## Steps

### 1. The user layer on an omarchy-zfs box — done

ADR 0018. `install.sh` reads the box kind first, an unknown box gets nothing, and the first dotfile link sets the box's own files aside rather than folding them into the checkout.

### 2. A fallback kernel on an omarchy-zfs box

ADR 0008's problem is worse here: one `zfs-dkms` build that fails on a `linux-omarchy` upgrade leaves an initramfs that cannot import the pool, and there is no second kernel and no menu rollback to go back to. A "fallback" image of the same kernel with a fuller initramfs does not help.

1. Add `[cachyos]` **below** `[core]`, `[extra]` and `[multilib]`, with `cachyos-keyring` and its mirrorlist. pacman takes a package from the first repo that has it, so in that position CachyOS supplies only what no other repo has: the kernels and their modules. It must never go above `[omarchy-zfs]`.
2. Before installing anything, check that `linux-cachyos-zfs` resolves against `[archzfs]`'s `zfs-utils`: `pacman -S --print linux-cachyos linux-cachyos-zfs`. If they pin different `zfs-utils` versions, stop. Both cannot be satisfied at once, and that is its own decision.
3. Install `linux-cachyos` and `linux-cachyos-zfs`. Their UKIs and systemd-boot entries come from the same build as `linux-omarchy`'s, sorted after it, which is right for a fallback. Under Secure Boot the order may reverse (step 4, part C).
4. Give an omarchy-zfs box the parts of the system layer that do not depend on the pool layout: `etc/dkms/zfs.conf` (so DKMS builds only for `linux-omarchy`) and the three kernel hooks from `lib/zfs-kernel.sh`. Both read kernels, not datasets. This is a change to ADR 0018's split, made in that ADR.

Still left: having to choose a kernel at the boot menu is a brick by `CONTEXT.md`'s definition. Step 3's boot counting is what removes that.

### 3. systemd-boot in place of ZFSBootMenu

systemd-boot reads only FAT. That is the change everything else follows from: the kernel and initramfs leave the encrypted pool and sit on the ESP in the clear, as they already do on an omarchy-zfs box.

**Upstream has built most of this.** Omarchy 4.6.1's boot stack (`omarchy-boot-systemd`, with `omarchy-boot-sync`, `omarchy-boot-switch` and `omarchy-boot-secure`) is systemd-boot with UKIs, and it handles a ZFS root. The fork carries these commands unchanged: all 14 `omarchy-boot*` commands are identical to upstream's 4.6.1 package. Its one addition is migration `1797574919`, which starts the switch on a ZFS box by itself; upstream leaves it to the owner to run `omarchy-boot-switch`. The omarchy-zfs box this plan started from switched on 19 December 2026: one trial boot through `BootNext`, then the next boot from the firmware's boot order, after which Limine's packages and entry were removed. The first two tries came back up on Limine, as the switch allows for, and a third went through. Nothing had to change in the firmware's setup screen.

What upstream's stack does, read from that box:

- **UKIs.** Every initramfs build goes through `omarchy-boot-rebuild`, which stores a boot image under `/var/lib/omarchy/boot` (on the root dataset, on ZFS) and has `omarchy-boot-sync` publish it to the ESP as a UKI. The kernel command line lives in `/etc/kernel/cmdline`.
- **ZFS snapshot entries, by clone.** `omarchy-snapshot` asks `omarchy-boot-sync zfs-snapshot` for a root snapshot (`@omarchy-boot-<time>`), a writable clone of it (`<pool>/ROOT/omarchy-<time>`), and a frozen UKI whose command line names the clone. Booting the entry boots the clone, never a `zfs rollback`. `omarchy-snapshot restore` then stages and commits the restore from the running system. Snapshots taken before the switch are not offered. This is the design the earlier version of this step asked for, done.
- **Secure Boot.** `omarchy-boot-secure` enrolls keys, signs systemd-boot and the UKIs, and checks the box first. It refuses a box whose active DKMS modules would not load under lockdown, which is every omarchy-zfs box today (step 4, part C).
- **An encrypted root.** When the root dataset has an encryption root, `omarchy-boot-sync` adds `disablehooks=plymouth` to the command line, because the ArchZFS hook reads the passphrase from the console and Plymouth would compete for the keystrokes. The prompt works, without a splash.

**What is still ours:**

1. **No key in an initramfs on the ESP.** A Monarchy box's host initramfs carries `/etc/zfs/zroot.key` in `FILES`, which is safe only because ZFSBootMenu keeps that image inside the encrypted pool. Written to the ESP, it would hand the pool's key to anyone holding the disk. The key comes out of `FILES`, and the unlock moves into the initramfs (below), before any image lands on the ESP. This is the step whose mistake cannot be taken back: a key that was on a readable disk is spent, and the pool has to be rekeyed (`zfs change-key`).
2. **Boot counting.** Upstream's boot code does not use systemd-boot's boot assessment: no tries in the entry names, and no `systemd-bless-boot` wiring was found. Boot assessment (`+3` in the entry name, blessed at `boot-complete.target`) falls back by itself to the next good entry after failed boots. Point that at ADR 0008: a `linux-omarchy` whose DKMS build failed falls back to the packaged-module kernel without anyone choosing it. An initramfs that cannot import the pool must end in a reboot, not a waiting emergency shell, or the count never runs down. That is what turns a kernel brick into a slow boot. It belongs upstream, offered there before it is carried here.
3. **A Monarchy box on upstream's stack.** Adopting `omarchy-boot-systemd` on a Monarchy box means taking it out of `monarchy/packages.deny`, and `omarchy-boot-switch` and friends out of `monarchy/bin.deny`, once the rest of this plan reaches that kind of box. Its ZFSBootMenu layout (encrypted `/boot` inside the pool, rEFInd) is not what `omarchy-boot-switch` expects to start from; how it gets there is unplanned.

**Unlock in the initramfs.** ZFS native encryption gets nothing from `systemd-cryptenroll`, which is LUKS-only. Three ways, to decide by testing:

- **A passphrase prompt.** Simplest, and working today: upstream drops Plymouth from an encrypted root's command line so the busybox `zfs` hook's console prompt can be typed into. What is missing is the splash; a key provider that asks through it is step 4, part A.
- **A TPM2-sealed key.** The pool's key encrypted with `systemd-creds --with-key=tpm2`, optionally with a PIN, decrypted in the initramfs and given to `zfs load-key`. zfs-utils 2.4.5 packages this as a key provider for the busybox hook (step 4, part A).
- **LUKS under the pool.** `systemd-cryptenroll` with TPM2, FIDO2 and recovery keys all work. The cost is ZFS native encryption: per-dataset keys (and so `pam_zfs_key` homes) and raw `zfs send -w` backups that stay encrypted.

Recommendation, still to be decided: native encryption, unlocked by TPM2 with a PIN on laptops and by TPM2 alone on household desktops. A desktop then boots to the login screen with nobody typing anything, and step 5's per-person homes keep each person's data locked until they log in.

**Considered:**

- **A hard fork of ZFSBootMenu.** It keeps encrypted `/boot` and the menu rollback, and makes this repo the maintainer of a boot loader, alone, from now on.
- **Limine.** What Omarchy and the fork shipped until 4.6. No boot counting, so a failed kernel still needs someone at the menu. Dropped on 19 December 2026; upstream's own stack has moved off it too.

### 4. An encrypted root on an omarchy-zfs box

The pool encrypted except for what the firmware has to read: the ESP holds systemd-boot and the UKIs, in the clear and holding nothing secret. Each home keeps its own key, unlocked at login (`pam_zfs_key`), so a box like this asks for two secrets until TPM2 (part D) replaces the first.

Encrypting the root this way adds the system's own state to what is already encrypted in the homes: `/etc` (Wi-Fi keys, SSH host keys, VPN profiles), `/var` (journal, docker, caches) and `/tmp`. Native encryption still leaves dataset names, sizes and snapshot names readable, as it does for the homes today.

**Target layout.** One new encryption root, and everything except the homes received under it:

```
zroot/enc                    encryptionroot, aes-256-gcm, passphrase, canmount=off, mountpoint=none
zroot/enc/ROOT/default       /
zroot/enc/var/...            /var, /var/cache, /var/log, /var/lib/docker, ...
zroot/enc/data/{root,srv,tmp}
zroot/data/home/<account>    unchanged: its own encryption root, unlocked at login
```

`zroot/data/home` itself stays unencrypted; it holds no data, only the homes beneath it.

#### A. The unlock

zfs-utils 2.4.5's initramfs hook already prompts for the passphrase of the root's encryption root (`zfs load-key` in a loop, in the busybox initramfs). It also sources key providers from `/etc/zfs/initramfs-tools-load-key.d/` before it prompts, copies them into the image, and ships one: `tpm2-systemd-creds`, which decrypts a `systemd-creds` TPM2 credential (`FILES+=(/etc/zfs/zfs-key.creds)`) and feeds it to `zfs load-key`. It works without mkinitcpio's systemd hook. TPM2 unlock is therefore a packaged path now, not our own glue as step 3 assumed.

**The prompt works, without a splash.** The hook asks on the console, which `plymouth`, or the fork's `omarchy-splash`, would cover. Upstream's `omarchy-boot-sync` deals with that already: when the root dataset has an encryption root, it adds `disablehooks=plymouth` to the UKI's command line (step 3). The passphrase is typed at a plain console.

What is left is cosmetic, and belongs upstream: a key provider that asks through the splash (`plymouth ask-for-password --command="zfs load-key -L prompt $ENCRYPTIONROOT"`, or whatever `omarchy-splash` offers for its LUKS field), and fails when there is no splash, so the hook falls back to the console. With it, `omarchy-boot-sync` could stop disabling Plymouth. Test it in a VM before any box depends on it.

A provider must never read a key file from the image. An initramfs on the ESP is readable by anyone holding the disk (step 3, point 1).

#### B. Moving this box

An existing dataset cannot be encrypted in place. Two ways:

**Clean (recommended for a work laptop that holds client material).** Send each home raw to external storage (`zfs send -w -R`). Secure-erase the drive (`nvme format --ses=1`, or `nvme sanitize`, as the drive supports). Install with an encrypted root, by the fork's ISO once it offers one (part E), or by its current ISO followed by the in-place steps. Receive the homes back. With 37 GB used, a few hours.

**In place.** It leaves the old plaintext blocks on the drive until they happen to be overwritten: freed space is not erased, and TRIM does not guarantee it is. That is why the clean way is recommended here.

1. Raw-send the homes and a full send of the system datasets to external storage first. This is the way back if the switch goes wrong.
2. Create the encryption root. A passphrase typed at `zfs create` is fine. `keylocation=prompt` is the default for a passphrase.

   ```
   zfs create -o encryption=aes-256-gcm -o keyformat=passphrase \
       -o canmount=off -o mountpoint=none zroot/enc
   ```

3. While running, copy the bulk: snapshot `zroot/ROOT`, `zroot/var` and `zroot/data/{root,srv,tmp}` recursively, and receive each under `zroot/enc` with `-u -x encryption`. `-x encryption` makes the received datasets inherit encryption from `zroot/enc` (`zfs-receive(8)`), and `-u` keeps them from mounting over the running ones.

   ```
   zfs snapshot -r zroot/ROOT@enc1
   zfs send -R zroot/ROOT@enc1 | zfs receive -u -x encryption zroot/enc/ROOT
   ```

4. From a live USB with ZFS, so that nothing writes to the root meanwhile, import the pool, load the key, take a second snapshot of each and send it incrementally (`send -R -I @enc1 …@enc2`, received with `-F -u -x encryption`). Only the minutes since step 3 travel.
5. Still on the USB: set `canmount=off` on every old dataset. Received datasets keep their mountpoints, so two would claim `/var` at the next boot. Set `bootfs=zroot/enc/ROOT/default`. Chroot into the new root, set `root=ZFS=zroot/enc/ROOT/default` in `/etc/kernel/cmdline` (systemd-boot reads the command line from the UKI), and rebuild the boot images with `omarchy-boot-rebuild`. The boot store under `/var/lib/omarchy/boot` names the old root (`zfs_root=` in its `state`), and snapshot clones are made beside it, so check how `omarchy-boot-sync` takes a new root dataset before doing this; unverified.
6. Boot, type the passphrase at the console (upstream turns Plymouth off for an encrypted root), then log in, which unlocks the home as before. Check that `zfs get encryptionroot` names `zroot/enc` for everything mounted except the home.
7. Keep the old datasets for a week, then destroy them and run `zpool trim zroot`.

#### C. Secure Boot, and what blocks it

The kernel decides this one, not the boot loader. `linux-omarchy` is built with `CONFIG_LOCK_DOWN_IN_EFI_SECURE_BOOT=y`. As soon as Secure Boot is on, the kernel locks itself down and loads only modules signed by a key it trusts: its own build key, or `certs/omarchy-modules.pem`, which Omarchy builds in for the modules it ships as kernel variants (`linux-omarchy-xpadneo`, `-nvidia-open`, `-openrazer`). The DKMS `zfs.ko` is signed by a key generated on the box (`/var/lib/dkms/mok.key`, "DKMS module signing key"). The kernel does not trust it: `CONFIG_INTEGRITY_MACHINE_KEYRING` is off, so not even a MOK enrolled through shim would count.

**Confirmed on 19 December 2026:** after the switch to systemd-boot, Omarchy's own `omarchy-boot-secure --check` refused to set up Secure Boot on this box. It checks for this and stops: "Active DKMS modules (%s) cannot load under lockdown=integrity". Secure Boot does not work on an omarchy-zfs box with `linux-omarchy` and `zfs-dkms`.

**Forcing Secure Boot on (by hand, past that check) leaves a kernel that cannot load ZFS, which is a brick.** Before it is turned on, the ZFS module has to come signed by a key the kernel trusts. Decided, in this order:

1. **A signed Omarchy kernel with ZFS**, if one exists: a `linux-omarchy-zfs` variant built and signed the way Omarchy builds its other module variants. None exists on 19 December 2026. It is part of the proposal (part E).
2. **Otherwise, the CachyOS kernel with its packaged ZFS module**, installed alongside `linux-omarchy` as in step 2. `linux-cachyos-zfs` is built alongside its kernel, so it should be signed with that kernel's build key. Unverified: run `modinfo -F signer zfs` against the CachyOS module on a Monarchy box. Also unverified: whether that kernel locks down under Secure Boot at all; if it does not, it boots anyway, but with lockdown off.

In both cases the UKIs are signed with the box's Secure Boot keys (`omarchy-boot-secure`, below), never the kernels' vendors' keys. The firmware trusts those, and each kernel trusts the key its own modules were signed with.

**Which UKIs get signed is itself a guard.** A `linux-omarchy` UKI with an unsigned DKMS `zfs.ko` boots, locks down, and cannot import the pool. Left unsigned, the firmware refuses it, systemd-boot moves to the next entry, and boot counting (step 3) keeps that from becoming a loop. So under Secure Boot the build signs only the UKIs whose ZFS module the kernel will accept, and the default entry is the first of those: the CachyOS kernel until a signed Omarchy one exists. `linux-omarchy` stays installed for the day Secure Boot is off, or a signed variant arrives.

Rejected: **our own key built into our own kernel.** It works, and makes this repo a kernel maintainer, which is what step 3 refused to be for a boot loader.

Then, in order:

1. Set a firmware administrator password. Without one, anyone can switch Secure Boot off.
2. Put the firmware in setup mode. Whether the ZBook Firefly 14 G8's firmware takes custom keys is unverified, though HP's business firmware generally does.
3. Run `omarchy-boot-secure`, which enrolls Omarchy's keys next to Microsoft's (`sbctl enroll-keys --append`) and signs systemd-boot and the UKIs. Its check has to pass first, which is the point of the signed kernel above. Whether it signs only some kernels' UKIs, as the guard above needs while `linux-omarchy` stays installed with an unsigned DKMS module, is unverified. If it signs every UKI, the CachyOS route needs `linux-omarchy`'s UKI kept out of Secure Boot some other way, or that kernel removed.
4. Before rebooting, confirm with `omarchy-boot-secure --check` and `sbctl verify` that systemd-boot and the default entry are signed.
5. Turn Secure Boot on. `bootctl status` should say enabled, and `/sys/kernel/security/lockdown` should read `[integrity]`.

#### D. TPM2 unlock, after Secure Boot

Only once Secure Boot is on does sealing to the TPM mean anything: PCR 7 records the Secure Boot state and its keys, so a credential sealed to PCR 7 opens only on this machine, booting images signed by our key, with Secure Boot on.

1. Seal the passphrase: write it to a file on `/run` (never into shell history), run `systemd-creds encrypt --with-key=tpm2 --tpm2-pcrs=7 --name=zfs-key` on it into `/etc/zfs/zfs-key.creds`, then remove the file. Whether `systemd-creds` can add a PIN to a TPM2 credential, as step 3 recommends for laptops, is unverified. Without one, the choice per box is TPM2 alone or the typed passphrase.
2. Install the packaged provider to `/etc/zfs/initramfs-tools-load-key.d/tpm2-systemd-creds`, add the credential to `FILES`, and rebuild. The credential is sealed, so it is safe on the ESP in a way a key file is not.
3. The typed passphrase stays as the fallback. When the provider fails (a firmware update changed PCR 7, the TPM was cleared), the hook prompts, which is why part A's prompt has to work through the splash first.

PCR 7 alone survives kernel updates, because the kernel's hash is not in it. It does not prove the command line or the initramfs, except through the UKI's signature. Binding to systemd-stub's measurements as well (PCR 11, with a signed PCR policy from `ukify`) is stronger and is a later step.

#### E. The proposal to the fork's ISO installer

The installer lives in one of `berenddeboer`'s repositories and offers encrypted homes only. The proposal: an option for an encrypted root by the layout above (`zroot/enc` as the encryption root, homes as their own encryption roots under `zroot/data/home`), asking for the disk passphrase alongside the account's password. It comes with:

- the splash-aware key provider from part A, which the fork needs anyway for its own prompt;
- a `linux-omarchy-zfs` variant signed like Omarchy's other module variants, so that Secure Boot is possible without the CachyOS kernel (part C);
- the `tpm2-systemd-creds` provider wired up as an opt-in once Secure Boot is on (part D).

Start by reading the installer's current flow, and open an issue there before any pull request, since the passphrase changes the first boot for everyone who chooses it.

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
