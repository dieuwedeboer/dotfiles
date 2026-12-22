# Plan: one ZFS box, encrypted, booted without ZFSBootMenu

- **Status:** started 19 December 2026. Step 1 done (ADR 0018). Step 3 is mostly upstream's now, and the omarchy-zfs box runs it; boot counting and the Monarchy box are left; the route for a Monarchy box is written, and the first box boots with it (ADR 0020). Step 4 is the plan for an encrypted root on an omarchy-zfs box. Steps 2, 4 and 5 not started; each needs its own decision before it lands.
- **Audience:** whoever builds the next box, or moves an existing one
- **Source:** this repo on 19 December 2026; an omarchy-zfs box (HP ZBook Firefly 14 G8) read the same day: `omarchy-dev` and `omarchy-settings-dev` 4.5.0.zfs.r3147 from `[omarchy-zfs]`, `zfs-dkms` and `zfs-utils` 2.4.4 from `[archzfs]` experimental, Limine 12.10.0, `/usr/share/omarchy/install/config/zfs.sh` and the PAM helpers beside it, `/usr/bin/omarchy-snapshot`, `bootctl status`. After that box moved to 4.6.1.zfs.r4523 and `zfs-utils` 2.4.5 the same day: `/usr/lib/initcpio/install/zfs` and `hooks/zfs`, the running kernel's `/proc/config.gz`, `modinfo zfs`, `zfs-receive(8)`. Upstream's `omarchy` and `omarchy-boot-systemd` 4.6.1 from the edge channel, compared with the fork's tree; that box's switch to systemd-boot and `omarchy-boot-secure --check` on it. A Monarchy box (Gigabyte B550 GAMING X V2 desktop, AMD Radeon RX 9060 XT) read the same day, without changing anything: `omarchy` and `omarchy-settings-monarchy` 4.6.1-1 from the stable channel, `omarchy-boot-secure` 1.1.4, `systemd-boot-omarchy-signed` 262.2, `omarchy-boot-systemd` 4.6.1 unpacked from the stable repo, `/usr/bin/omarchy-boot-sync`, `/etc/initcpio/install/omarchy-splash` and `/usr/share/omarchy/default/splash/`, `linux-cachyos` 7.3.9, `-lts` 6.18.68 and `linux-omarchy` 7.3.8 (configs, `modinfo`, `sbverify`), CachyOS's `zfs-utils` 2.4.5, systemd 262, `bootctl status`, `sbctl status`, the ESP and `/boot`.

## Where things stand

Two kinds of box, and they disagree on almost everything below the desktop.

| | Monarchy box | omarchy-zfs box |
|---|---|---|
| Base | CachyOS, `[omarchy]` above `[cachyos]` (ADR 0007) | Arch, `[omarchy-zfs]` above `[omarchy]`, `[archzfs]` |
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
- **rEFInd and ZFSBootMenu become optional, per machine.** Once a Monarchy box boots systemd-boot, neither is needed. Whether a box keeps either is that box's choice, and nothing in this repo depends on them. The ESP estimate in step 3 assumes both are gone.
- **Kernels stay in the clear on the ESP, and everything secret happens after them.** The boot loader never touches the pool: it loads a UKI, and the initramfs unlocks and imports the pool. Snapshots and rollback are the initramfs's and the running system's business, so no ZFS-aware boot loader is needed. The kernels go on the ESP itself, which is kept as small as it can be: no XBOOTLDR partition, and no kernels in the pool (step 3, Considered).
- **Under Secure Boot, the CachyOS kernels are acceptable** where Omarchy has no signed kernel with ZFS. They live alongside the Omarchy kernels, and we sign the UKIs with our own key (step 4, part C).
- **The fork's ISO installer should offer an encrypted root.** It offers encrypted homes only. Step 4 ends in a proposal to `berenddeboer/omarchy`.

## Steps

### 1. The user layer on an omarchy-zfs box — done

ADR 0018. `install.sh` reads the box kind first, an unknown box gets nothing, and the first dotfile link sets the box's own files aside rather than folding them into the checkout.

### 2. A fallback kernel on an omarchy-zfs box

ADR 0008's problem is worse here: one `zfs-dkms` build that fails on a `linux-omarchy` upgrade leaves an initramfs that cannot import the pool, and there is no second kernel and no menu rollback to go back to. A "fallback" image of the same kernel with a fuller initramfs does not help.

1. Add `[cachyos]` **below** `[core]`, `[extra]` and `[multilib]`, with `cachyos-keyring` and its mirrorlist. pacman takes a package from the first repo that has it, so in that position CachyOS supplies only what no other repo has: the kernels and their modules. It must never go above `[omarchy-zfs]`.
2. Before installing anything, check that `linux-cachyos-zfs` matches `[archzfs]`'s `zfs-utils`. pacman cannot do this check: `linux-cachyos-zfs` depends only on `pahole` and its exact `linux-cachyos` version, not on `zfs-utils`, so it always resolves and nothing keeps the module and the tools in step. Compare the module's OpenZFS version (`modinfo -F version` on the `zfs.ko` in the package file, fetched with `pacman -Sw`) with `[archzfs]`'s `zfs-utils`. If they differ, stop. Running a module and tools from different OpenZFS releases is its own decision. On the Monarchy box both were 2.4.5 on 19 December 2026. `linux-cachyos-lts` with `linux-cachyos-lts-zfs` is a second packaged kernel and module from the same repo, if one fallback is not enough.
3. Install `linux-cachyos` and `linux-cachyos-zfs`. Their UKIs and systemd-boot entries come from the same build as `linux-omarchy`'s, sorted after it, which is right for a fallback. Under Secure Boot the order may reverse (step 4, part C).
4. Give an omarchy-zfs box the parts of the system layer that do not depend on the pool layout: `etc/dkms/zfs.conf` (so DKMS builds only for `linux-omarchy`) and the three kernel hooks from `lib/zfs-kernel.sh`. Both read kernels, not datasets. This is a change to ADR 0018's split, made in that ADR.

Still left: having to choose a kernel at the boot menu is a brick by `CONTEXT.md`'s definition. Step 3's boot counting is what removes that.

### 3. systemd-boot in place of ZFSBootMenu

systemd-boot reads only FAT. That is the change everything else follows from: the kernel and initramfs leave the encrypted pool and sit on the ESP in the clear, as they already do on an omarchy-zfs box.

**Correction, 22 December 2026: the ZFS support is not in Omarchy's own packages.** `omarchy-boot-sync`, `omarchy-boot-switch`, `omarchy-boot-partitions`, `omarchy-boot-rebuild` and `omarchy-snapshot` contain no ZFS code in `omarchy` 4.6.1-1 (stable), `omarchy` 4.6.2rc1-1 (rc and edge) or `omarchy-dev` 4.6.0.r9543 (edge). `omarchy-boot-switch install` stops unless `/` is btrfs, and `omarchy-boot-sync` stops unless its store is the btrfs subvolume `@omarchy-boot`. The comparison below was made on 19 December 2026 and does not match these packages; the ZFS code is the fork's (`berenddeboer/omarchy`, commits of 18 December 2026). Read "upstream" below as "the fork".

**Upstream has built most of this.** Omarchy 4.6.1's boot stack (`omarchy-boot-systemd`, with `omarchy-boot-sync`, `omarchy-boot-switch` and `omarchy-boot-secure`) is systemd-boot with UKIs, and it handles a ZFS root. The fork carries these commands unchanged: all 14 `omarchy-boot*` commands are identical to upstream's 4.6.1 package. Its one addition is migration `1797574919`, which starts the switch on a ZFS box by itself; upstream leaves it to the owner to run `omarchy-boot-switch`. The omarchy-zfs box this plan started from switched on 19 December 2026: one trial boot through `BootNext`, then the next boot from the firmware's boot order, after which Limine's packages and entry were removed. The first two tries came back up on Limine, as the switch allows for, and a third went through. Nothing had to change in the firmware's setup screen.

What upstream's stack does, read from that box:

- **UKIs.** Every initramfs build goes through `omarchy-boot-rebuild`, which stores a boot image under `/var/lib/omarchy/boot` (on the root dataset, on ZFS) and has `omarchy-boot-sync` publish it to the ESP as a UKI. The kernel command line lives in `/etc/kernel/cmdline`.
- **ZFS snapshot entries, by clone.** `omarchy-snapshot` asks `omarchy-boot-sync zfs-snapshot` for a root snapshot (`@omarchy-boot-<time>`), a writable clone of it (`<pool>/ROOT/omarchy-<time>`), and a frozen UKI whose command line names the clone. Booting the entry boots the clone, never a `zfs rollback`. `omarchy-snapshot restore` then stages and commits the restore from the running system. Snapshots taken before the switch are not offered. This is the design the earlier version of this step asked for, done.
- **Secure Boot.** `omarchy-boot-secure` enrolls keys, signs systemd-boot and the UKIs, and checks the box first. It refuses a box whose active DKMS modules would not load under lockdown, which is every omarchy-zfs box today (step 4, part C).
- **An encrypted root.** When the root dataset has an encryption root, `omarchy-boot-sync` adds `disablehooks=plymouth` to the command line, because the ArchZFS hook reads the passphrase from the console and Plymouth would compete for the keystrokes. The prompt works, without a splash.

**The stable channel's copy is different.** The Monarchy box tracks `omarchy` on stable. Its `omarchy-boot-sync`, also 4.6.1, has no ZFS code at all: no `zfs-snapshot`, no clones and no `disablehooks`. Its snapshot entries are btrfs-only (snapper, `rootflags=subvol=`). What upstream's stable build does have:

- **One UKI per boot image, with each snapshot as a profile inside it** (`.profile` sections, each with its own `.cmdline`; systemd 257 or later, and the box has 262). systemd-stub ignores a command line from outside the image under Secure Boot, so this puts each snapshot's root inside the signature. That answers the question the earlier version of this step left open (a UKI addon per snapshot, or Type #1 entries): neither is needed. Snapshots of the same kernel build share one image.
- **A different Secure Boot mode.** `linux-omarchy`'s `vmlinuz` and `systemd-boot-omarchy-signed` are signed by an "Omarchy Secure Boot CA" (Omacom Foundation), which `omarchy-boot-secure` adds to the firmware's db. With Secure Boot enabled, `omarchy-boot-sync` publishes Type #1 entries rather than UKIs. The kernel is signed by that CA, and the initramfs and command line built on the box are not signed at all (it says they are measured into PCR 9 and 12). It adds `lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1` to every command line. It skips any kernel the Omarchy CA did not sign, and refuses to publish at all if the default kernel is unsigned. Parts C and D of step 4 depend on this.
- **A local-key mode exists but is not reachable.** `omarchy-boot-sync` signs UKIs with `/var/lib/omarchy/boot/keys/db.key` when the store's `signing` state is `required`. Nothing in the stable build sets that state; `omarchy-boot-switch` only keeps it if it is already there.

Whether edge's `omarchy-boot-sync` has the same Secure Boot mode as stable is unverified. Read it on the omarchy-zfs box before part C relies on either.

**ESP space, once rEFInd and ZFSBootMenu are gone.** Read on the Monarchy box on 19 December 2026. Kernels are 17.8 MB (`linux-cachyos`), 17.9 MB (`-lts`) and 19.9 MB (`linux-omarchy`). Host initramfs images are 54.8, 56.7 and 59.2 MB, with Plymouth. With 0.3 MB of microcode, a UKI is 73 to 79 MB, larger than the 60 to 65 MB `docs/plans/zbm-ui.md` measured. The ESP is 1022 MiB (1071 MB) and holds 166 MiB today, of which ZFSBootMenu is 159 MiB and rEFInd 6 MiB. With both gone:

| | MB |
|---|---|
| Three kernels, one UKI each (74.8 + 73.0 + 79.4) | ~227 |
| One build staged beside the image it replaces (`omarchy-boot-sync` writes before it renames) | ~80 |
| Snapshot entries, as profiles in those UKIs | ~0 |
| Snapshot entries, as one frozen image each, at the default limit of 6 (`MAX_SNAPSHOTS`) | ~480 |
| systemd-boot, `loader/`, memtest86+ | <1 |

As profiles, that is about 307 MB of 1071. With one frozen image per snapshot, as the edge build's ZFS snapshots are described above, it is about 787 MB: it fits, with room for about three more images and not a fourth kernel plus its snapshots. Before the limit is raised, or a kernel is added, measure the edge build's snapshot images on the omarchy-zfs box. Omarchy's splash puts sway, Quickshell and part of Qt into the initramfs, so the host image will grow when a Monarchy box takes it (below). Measure it then.

**What is still ours:**

1. **No key in an initramfs on the ESP.** A Monarchy box's host initramfs carries `/etc/zfs/zroot.key` in `FILES`, which is safe only because ZFSBootMenu keeps that image inside the encrypted pool. Written to the ESP, it would hand the pool's key to anyone holding the disk. The key comes out of `FILES`, and the unlock moves into the initramfs (below), before any image lands on the ESP. This is the step whose mistake cannot be taken back: a key that was on a readable disk is spent, and the pool has to be rekeyed (`zfs change-key`).
2. **Boot counting.** Upstream's boot code does not use systemd-boot's boot assessment: no tries in the entry names, and no `systemd-bless-boot` wiring was found. Boot assessment (`+3` in the entry name, blessed at `boot-complete.target`) falls back by itself to the next good entry after failed boots. Point that at ADR 0008: a `linux-omarchy` whose DKMS build failed falls back to the packaged-module kernel without anyone choosing it. An initramfs that cannot import the pool must end in a reboot, not a waiting emergency shell, or the count never runs down. That is what turns a kernel brick into a slow boot. It belongs upstream, offered there before it is carried here.
3. **A Monarchy box on upstream's stack.** Adopting `omarchy-boot-systemd` on a Monarchy box means taking it out of `monarchy/packages.deny`, and `omarchy-boot-switch` and friends out of `monarchy/bin.deny`, once the rest of this plan reaches that kind of box. Its ZFSBootMenu layout (encrypted `/boot` inside the pool, rEFInd) is not what `omarchy-boot-switch` expects to start from; how it gets there is unplanned. Read on the Monarchy box on 19 December 2026:
   - Its firmware (AMI, 1 October 2025) is in Setup Mode with no vendor keys enrolled, so it takes custom keys. It has a TPM 2.0 (firmware TPM, SHA-256 bank) and an AMD IOMMU table (`IVRS`), both of which `omarchy-boot-secure` checks for.
   - With no Microsoft keys in the firmware, the graphics card's option ROM, which Microsoft normally signs, may be refused under Secure Boot, leaving no display. Microsoft's keys must be enrolled on this box (`sbctl enroll-keys --microsoft`). `omarchy-boot-secure` appears to pass `--microsoft` in Setup Mode (read from the binary's strings, not run).
   - Omarchy installed `omarchy-boot-secure`, `sbctl` and `systemd-boot-omarchy-signed` on 7 December 2026. The overlay does not classify them, and `sbctl`'s pacman hook (`zz-sbctl.hook`, `sbctl sign-all -g` on every kernel or EFI change) runs on each transaction. Both do nothing today: there are no `sbctl` keys and its file list is empty. Both write the ESP or the firmware's keys, so ADR 0007 asks for them to be classified. `omarchy-boot-secure`'s own messages say it refuses a box that does not boot systemd-boot; not run.
   - The splash. Omarchy 4.6 replaced Plymouth with its own `omarchy-splash` initcpio hook (migration `1795834060`). Monarchy denies that migration and keeps Plymouth in front of `zfs` in `HOOKS`, which `monarchy_skip_plymouth_zfs` allows only while the key is in `FILES`. Point 1 removes the key, so that guard will then refuse Plymouth. Taking `omarchy-splash` at that point is part A's job.

**A Monarchy box without upstream's stack.** Decided and written on 22 December 2026: ADR 0020, `lib/boot-image.sh`, `lib/monarchy/boot-loader.sh`, `etc/initcpio/`. The first box moved on 22 December 2026. It is an HP ZBook 14u G6 laptop: Intel and AMD graphics, 1022 MiB ESP at `/boot/efi`, TPM 2.0, Secure Boot off. Its `linux-omarchy` UKI, built off to one side, is 89 MB with Plymouth and every keyboard driver.

Left to do:

1. The other Monarchy boxes.
2. Snapshot entries of our own: a frozen UKI per ZFS clone, as the fork's `omarchy-boot-sync zfs-snapshot` does (commit `9d2935b2a`, 18 December 2026). At 89 MB each beside three kernels, about four fit on this ESP. Then ZFSBootMenu can go, the key file with it, and `keylocation` becomes `prompt`.
3. Omarchy's splash in place of Plymouth. The fork's provider (commit `9e39cca60`, 20 December 2026) needs the ArchZFS hook; `monarchy-unlock` calls the same `plymouth ask-for-password`, which Omarchy's splash also answers. Not tried.

Security does not get worse. ZFSBootMenu's own kernel and initramfs are already in the clear on the ESP and take the passphrase, so they can be tampered with today exactly as a UKI could be. Neither ZFSBootMenu image on this ESP contains the pool's key file (listed 22 December 2026).

**Boot time on that laptop,** one boot, 22 December 2026:

| Phase | Seconds | What is in it |
|---|---|---|
| Firmware | 11.1 | Outside this repo; only the firmware's setup screen can change it |
| rEFInd, and loading ZFSBootMenu | 4.1 | `refind.conf` has `timeout 10`, so a key was probably pressed |
| ZFSBootMenu | up to 15 | Not in systemd's total. 30 s from the old journal stopping to the new kernel starting, less the two rows above; includes the end of the shutdown and typing the passphrase |
| Kernel, to `/init` | 0.8 | |
| Initramfs | 5.6 | Graphics ready at 3.7 s, systemd at 6.4 s. The `zfs` hook scans every disk for the pool, then imports it. How the time divides is not measured |
| systemd, to greetd starting | 3.7 | 1.3 s of it is `systemd-udev-settle.service` |

**The same laptop with systemd-boot,** 22 December 2026, the first restart nobody steered:

| Phase | Seconds | What is in it |
|---|---|---|
| Firmware | 11.0 | |
| systemd-boot, and loading the UKI | 5.4 | 2.0 s before it starts the image |
| Kernel, to `/init` | 1.1 | |
| Initramfs, to the prompt | 4.5 | Importing the pool is 0.3 s of it. The rest is before `monarchy-unlock` starts: drivers, Plymouth, the `zfs` hook. How that divides is not measured |
| Prompt to unlocked | 3.7 | About 2 s of typing |
| To greetd starting | 4.8 | 1.4 s of it waits for Plymouth to quit |
| **Firmware to login screen** | **30.6** | Up to 40 with rEFInd and ZFSBootMenu |

`journalctl -k -b -t monarchy-unlock` has the unlock times for any boot. The two boots before this one are not comparable: the firmware took 21 s on the trial, and the second went through the firmware's boot menu.

- **ZFSBootMenu is the largest part we control.** systemd-boot removes the second kernel and its countdown, not the typing. TPM2 removes the typing (step 4, part D).
- **`systemd-udev-settle` is waste here.** Only `zfs-import-cache.service` wants it, and that unit is skipped at every boot because `/etc/zfs/zpool.cache` does not exist: the initramfs has already imported the pool. `/home` waited 1.3 s for it. `lib/zfs.sh` now disables that unit on a box with no cache file. systemd to greetd went from 3.9 s to 3.1 s on the next boot.
- **The initramfs is next.** The scan is not the cost: `zpool import` takes 0.07 s on the running system. A cache file or `zfs_import_dir=` would shorten the scan, but a stale one could stop the pool importing, which is a brick.
- **Omarchy's splash adds sway and Quickshell to the image.** Measure this phase again before and after it lands (`docs/plans/greetd.md`, step 3).

**Unlock in the initramfs.** ZFS native encryption gets nothing from `systemd-cryptenroll`, which is LUKS-only. Three ways, to decide by testing:

- **A passphrase prompt.** Simplest, and working today: upstream drops Plymouth from an encrypted root's command line so the busybox `zfs` hook's console prompt can be typed into. What is missing is the splash; a key provider that asks through it is step 4, part A.
- **A TPM2-sealed key.** The pool's key encrypted with `systemd-creds --with-key=tpm2`, decrypted in the initramfs and given to `zfs load-key`. There is no PIN: `systemd-creds` in systemd 262 has no PIN option (`systemd-cryptenroll`, which is LUKS-only, has `--tpm2-with-pin`). `[archzfs]`'s zfs-utils 2.4.5 packages this as a key provider for the busybox hook. CachyOS's build of the same version does not (step 4, part A).
- **LUKS under the pool.** `systemd-cryptenroll` with TPM2, FIDO2 and recovery keys all work. The cost is ZFS native encryption: per-dataset keys (and so `pam_zfs_key` homes) and raw `zfs send -w` backups that stay encrypted.

Recommendation, still to be decided: native encryption, unlocked by the typed passphrase on laptops (TPM2 with a PIN is not available through `systemd-creds`) and by TPM2 alone on household desktops. A desktop then boots to the login screen with nobody typing anything, and step 5's per-person homes keep each person's data locked until they log in.

**Considered:**

- **A hard fork of ZFSBootMenu.** It keeps encrypted `/boot` and the menu rollback, and makes this repo the maintainer of a boot loader, alone, from now on.
- **Kernels on a plaintext ZFS dataset, with only systemd-boot on the ESP.** No less secure than kernels on the ESP. But systemd-boot reads kernels only from the ESP or an XBOOTLDR partition, through the firmware's FAT support. Reading a pool would take a UEFI ZFS driver in `/EFI/systemd/drivers/`. The one known is efifs, which reuses GRUB's read-only ZFS code. It brings GRUB's limits: the pool held back with `compatibility=grub2`, or a separate boot pool; no encrypted datasets; the pool's partition carrying XBOOTLDR's type; and a driver to sign under Secure Boot. None of that was tried. The alternative is a ZFS-aware loader (ZFSBootMenu, GRUB), which puts the pool back in the boot path. A plaintext dataset also cannot sit under an encrypted parent, as far as is known (unverified), so on a Monarchy box, whose encryption root is the pool's top dataset, it would mean rebuilding the pool. Rejected on 19 December 2026 for its complexity.
- **An XBOOTLDR partition for the kernels.** Supported by systemd-boot and by upstream's `omarchy-boot-sync`, and kept in reserve if the ESP runs out. Still a fixed-size FAT partition, so it adds a partition and gains nothing over a larger ESP.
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

zfs-utils 2.4.5's initramfs hook already prompts for the passphrase of the root's encryption root (`zfs load-key` in a loop, in the busybox initramfs). It also sources key providers from `/etc/zfs/initramfs-tools-load-key.d/` before it prompts, copies them into the image, and ships one: `tpm2-systemd-creds`, which decrypts a `systemd-creds` TPM2 credential (`FILES+=(/etc/zfs/zfs-key.creds)`) and feeds it to `zfs load-key`. It works without mkinitcpio's systemd hook. TPM2 unlock is therefore a packaged path now, not our own glue as step 3 assumed. That is `[archzfs]`'s build. CachyOS's `zfs-utils` 2.4.5, read on the Monarchy box, has neither the provider directory nor the provider: its hook tries the key file and then prompts. A Monarchy box that stays on CachyOS's `zfs-utils` would have to carry the provider itself.

**The prompt works, without a splash.** The hook asks on the console, which `plymouth`, or Omarchy's own `omarchy-splash`, would cover. Upstream's `omarchy-boot-sync` deals with that already: when the root dataset has an encryption root, it adds `disablehooks=plymouth` to the UKI's command line (step 3). The passphrase is typed at a plain console.

What is left is cosmetic, and belongs upstream: a key provider that asks through the splash, and fails when there is no splash, so the hook falls back to the console. With it, `omarchy-boot-sync` could stop disabling Plymouth. Test it in a VM before any box depends on it.

Since 4.6 Omarchy's splash is `omarchy-splash`, not Plymouth: sway and Quickshell in the busybox initramfs (`/etc/initcpio/install/omarchy-splash`, which refuses to build alongside the `plymouth` hook). It ships a stand-in for Plymouth's client (`/usr/share/omarchy/default/splash/plymouth`) that answers `plymouth --ping` and `plymouth ask-for-password --command=…`. It shows its unlock field, hands the typed password to the command on stdin, and falls back to the console when the splash is not up. So the provider can be the one line Plymouth would have needed, and the same line works under either splash:

```
plymouth --ping && plymouth ask-for-password --command="zfs load-key -L prompt $ENCRYPTIONROOT"
```

`zfs load-key` reads the passphrase from stdin when stdin is not a terminal. Not tried: whether the stand-in's retry loop behaves for `zfs load-key`, which it does not recognise as a `cryptsetup open` (it then never takes the volume as unlocked elsewhere). Also unverified: whether `disablehooks=plymouth`, the edge build's fix, does anything once the hook is named `omarchy-splash`. If it does not, the console prompt is covered again, and this provider is no longer cosmetic but needed.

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
2. **Otherwise, the CachyOS kernel with its packaged ZFS module**, installed alongside `linux-omarchy` as in step 2. Read on the Monarchy box on 19 December 2026: `modinfo -F signer` gives "Build time autogenerated kernel key" (sha512) for the `zfs.ko` of both `linux-cachyos-zfs` 7.3.9 and `linux-cachyos-lts-zfs` 6.18.68, so the kernel trusts its module. Neither CachyOS kernel locks down by itself under Secure Boot. Their configs have no `CONFIG_LOCK_DOWN_IN_EFI_SECURE_BOOT`, have `CONFIG_LOCK_DOWN_KERNEL_FORCE_NONE=y`, and do not set `CONFIG_MODULE_SIG_FORCE`. Unlike `linux-omarchy`, they also have `CONFIG_INTEGRITY_MACHINE_KEYRING=y`, which matters only with shim. A CachyOS UKI therefore needs `lockdown=integrity` in its signed command line, as Omarchy's Secure Boot mode adds to every entry. The build-key-signed `zfs.ko` should load under it; not tested with Secure Boot on.

In both cases the UKIs are signed with the box's own Secure Boot key, never the kernels' vendors' keys. The firmware trusts that key, and each kernel trusts the key its own modules were signed with.

**`omarchy-boot-secure` cannot do the CachyOS route, as built on stable.** Read from the stable build of `omarchy-boot-sync` (step 3): under Secure Boot it publishes only kernels signed by the Omarchy CA, as Type #1 entries, and signs nothing with a local key. It would leave every CachyOS kernel out of the menu, and it would refuse outright while a CachyOS kernel is the default. The second route above therefore needs UKIs signed with a key of our own: either the local-key mode upstream's code already has (`signing=required`, not reachable from any command on stable) made reachable upstream, or `sbctl` and `ukify` beside upstream's stack. The first is better, and is a proposal to make upstream, not a patch to carry.

**Which UKIs get signed is itself a guard.** A `linux-omarchy` UKI with an unsigned DKMS `zfs.ko` boots, locks down, and cannot import the pool. Left unsigned, the firmware refuses it, systemd-boot moves to the next entry, and boot counting (step 3) keeps that from becoming a loop. So under Secure Boot the build signs only the UKIs whose ZFS module the kernel will accept, and the default entry is the first of those: the CachyOS kernel until a signed Omarchy one exists. `linux-omarchy` stays installed for the day Secure Boot is off, or a signed variant arrives.

Rejected: **our own key built into our own kernel.** It works, and makes this repo a kernel maintainer, which is what step 3 refused to be for a boot loader.

Then, in order:

1. Set a firmware administrator password. Without one, anyone can switch Secure Boot off.
2. Put the firmware in setup mode. Whether the ZBook Firefly 14 G8's firmware takes custom keys is unverified, though HP's business firmware generally does. The Monarchy box's (Gigabyte B550, AMI) is in Setup Mode already, with no keys at all. There Microsoft's keys have to go in with ours, or the graphics card's option ROM may not run (step 3).
3. Run `omarchy-boot-secure`, which enrolls Omarchy's keys next to Microsoft's (`sbctl enroll-keys --append`) and signs systemd-boot and the UKIs. Its check has to pass first, which is the point of the signed kernel above. On stable, it publishes only kernels the Omarchy CA signed. So it does what the guard above needs for the first route, a signed `linux-omarchy-zfs`, and nothing for the second (see above). Check whether edge differs.
4. Before rebooting, confirm with `omarchy-boot-secure --check` and `sbctl verify` that systemd-boot and the default entry are signed.
5. Turn Secure Boot on. `bootctl status` should say enabled, and `/sys/kernel/security/lockdown` should read `[integrity]`.

#### D. TPM2 unlock, after Secure Boot

Only once Secure Boot is on does sealing to the TPM mean anything: PCR 7 records the Secure Boot state and its keys, so a credential sealed to PCR 7 opens only on this machine, booting images signed by our key, with Secure Boot on.

1. Seal the passphrase: write it to a file on `/run` (never into shell history), run `systemd-creds encrypt --with-key=tpm2 --tpm2-pcrs=7 --name=zfs-key` on it into `/etc/zfs/zfs-key.creds`, then remove the file. `systemd-creds` cannot add a PIN to a TPM2 credential (systemd 262, read on the Monarchy box), so the choice per box is TPM2 alone or the typed passphrase.
2. Install the packaged provider to `/etc/zfs/initramfs-tools-load-key.d/tpm2-systemd-creds`, add the credential to `FILES`, and rebuild. The credential is sealed, so it is safe on the ESP in a way a key file is not.
3. The typed passphrase stays as the fallback. When the provider fails (a firmware update changed PCR 7, the TPM was cleared), the hook prompts, which is why part A's prompt has to work through the splash first.

PCR 7 alone survives kernel updates, because the kernel's hash is not in it. It does not prove the command line or the initramfs, except through the UKI's signature. **So sealing to PCR 7 alone is safe only on a UKI signed with the box's own key.** Under Omarchy's own Secure Boot mode, the initramfs and command line are not signed (step 3). Anyone holding the disk could swap the initramfs for one that prints the key, PCR 7 would read the same, and the TPM would unseal. There the credential would have to be sealed to PCR 9 as well, and PCR 9 changes with every initramfs rebuild. Binding to systemd-stub's measurements as well (PCR 11, with a signed PCR policy from `ukify`) is stronger and is a later step.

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
