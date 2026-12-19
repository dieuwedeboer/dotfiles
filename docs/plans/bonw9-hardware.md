# Bonobo WS (bonw9): thermals, suspend and brightness

Where the hardware problems on the System76 Bonobo WS stood on 19 December
2026, and what to check after the next reboot. The script and its dead ends
are in `hardware/system76-bonw9/apply.sh`; this is the plan on top of them.

## Thermals

**Fixed in software, waiting on a repaste.**

Detection in `hardware/system76-bonw9/detect.sh` never matched this firmware,
so `apply.sh` skipped silently on every update and the 1 December cooling
profile never landed. The firmware pads DMI strings with spaces, puts `bonw9`
in `product_version` (`product_name` is `Bonobo WS`) and reports
`product_family` as `Not Applicable`. Fixed in `5f5a151`. tccd's restart
drop-in also landed for the first time.

tccd itself was always fine: a system service, enabled, driving the fans for
every account. The Control Center window and tray are only front ends.

| | Before | After |
|---|---|---|
| Fan profile | Quiet | Cool |
| Turbo | on, to 3.8 GHz | off, 2.8 GHz base |
| CPU package | 89–97 °C during a pacman update | 63–70 °C, about 64 °C near idle |
| CPU fan | 76% at 84 °C | 40–50% |

64 °C near idle is still warm for a Haswell i7-4810MQ; expect 45–55 °C with
clean cooling. The admin plans a CPU repaste.

### After the repaste

1. Near idle for ten minutes: the package should sit well under 60 °C.
2. Ten minutes of Minecraft, the load that hit the 100 °C cutoff: watch it
   stays clear of 90 °C.
3. If both hold, try turbo back on (`.cpu.noTurbo = false` in
   `TCC_PROFILE_EDIT` in `apply.sh`) and repeat step 2. Keep the Cool curve.

Readings: `sensors | grep Package`, and the fan from tccd:

```
busctl --system call com.tuxedocomputers.tccd /com/tuxedocomputers/tccd \
    com.tuxedocomputers.tccd GetFanDataJSON
```

### Kernels without tuxedo-drivers

tccd drives the fans through `tuxedo_io`, from `tuxedo-drivers-dkms`. A kernel
without that module leaves the fans to the EC's own curve, which is how this
box reached its thermal cutoff.

On 19 December 2026 `linux-omarchy` 7.3.8-4 arrived (ADR 0008) and
tuxedo-drivers 4.25.2 failed to build for it. `clevo_keyboard.h` and
`uniwill_keyboard.h` call `battery_hook_register`; Omarchy's 7.3.8 exports only
`acpi_battery_hook_register`, while CachyOS's 7.3.9 still has the old name. The
CachyOS kernels built fine. That is upstream's to fix, in tuxedo-drivers.

No kernel is pinned in ZFSBootMenu. With only the two CachyOS kernels it booted
`linux-cachyos-lts`, which fits a reverse sort by file name. If that is the
rule, `linux-omarchy` comes first now. Unverified; see the reboot steps below.

## Suspend

**Works on driver 580.196.11, tested once.** On 19 December 2026, on
`linux-omarchy` 7.3.8-4, `systemctl suspend` went into S3 (`deep`) at
17:28:39 and came back at 17:36:42. Both `nvidia-suspend.service` and
`nvidia-resume.service` succeeded, there was no oops, and the GPU was back at
P8. The newer driver looks to have fixed the `nvidia_uvm` crash below. Still
to do: suspend on `linux-cachyos-lts`, by closing the lid on battery, and
a few more times before calling it fixed. If it hangs again, the history and
options below still apply.

The fans ran at full speed for the whole of that suspend, as in section (B) of
`apply.sh`. On `linux-omarchy` there is no `tuxedo_io`, so tccd never touched
the fans that boot: the EC did this on its own curve. Repeat the suspend on
`linux-cachyos-lts`, where tccd drives the fans, to see whether tccd and
`tccd-sleep.service` change it.

It did not: on `linux-cachyos` 7.3.9 the fans still ran at full speed. The
journal showed why. `tccd-sleep.service` stops tccd before suspend, and tccd
sets the EC to automatic mode as it exits ("FanControlTuxedoIO: Enabling
automatic mode"). Automatic mode is what runs the fans flat out in S3, on any
kernel.

The fix is a system-sleep hook, `hardware/system76-bonw9/fans-sleep`,
installed by `apply.sh` as `/usr/lib/systemd/system-sleep/bonw9-fans`. It runs
after tccd has stopped, and sets a manual duty on all three fans through
`tuxedo_io` (`W_CL_FANSPEED`). The EC holds a manual duty through S3: at 25%
the fans stayed at 25% for the whole suspend, quieter but still audible. 0
does not hold: with the hook setting 0, the EC ran the fans well above 25%
through S3. `tuxedo_io` allows only 0 or 25% and up (it raises 12.5–25% to
25%), so 25% is the floor this path gives, and the hook sets it. tccd starts
again on resume and takes the fans back.

Per fan (byte order CPU, GPU1, GPU2, as tccd reports them), 19 December:

| Duty in S3 | What was heard |
|---|---|
| all three 25% | quieter than automatic, still audible |
| all three 0 | well above 25%, near full |
| CPU 25%, GPUs 0 | same as all three at 25% |
| CPU 0, GPUs 25% | near full |

So the EC takes 0 for the GPU fans but not for the CPU fan, and the CPU fan
at 25% is the noise. The hook sets CPU 25%, GPUs 0: no quieter, but two fans
fewer running all night.

Awake, tccd runs all three fans at 30% around 50 °C and they cannot be heard.
Asleep, 25% can. So in S3 the EC does not simply run the requested duty: it
holds manual mode but seems to put its own floor under the CPU fan, likely
because it cannot read the CPU temperature with the CPU off. That is an
inference; nothing can read the fans during S3.

### Firmware

Research on 19 December 2026 (sources in the session's research report;
nothing here verified on the box beyond the BIOS date):

- No newer firmware. `bonw9` is not in `system76-firmware`'s model list, and
  System76's open firmware and open EC do not cover it. A community archive
  lists the last Clevo P170SM-A release as EC 1.03.09 with BIOS 1.03.11,
  May 2015, with no fan or sleep change note. The BIOS here is dated
  15 May 2015, so it is probably already that release; "4.6.5" looks like the
  AMI core version. The EC version is unconfirmed.
- The EC is an ITE IT8587 (P170SM service manual). Whether its firmware has
  its own flash chip or shares the BIOS chip is unresolved.
- No modified EC firmware, reverse engineering, or report of this S3
  behaviour was found for the P1x0SM family. flashrom warns that on shared
  EC flash an erase bricks the laptop. Recovery would be an external SPI
  programmer, with no confirmed write-up for this board.
- The route below 25%, tried the same evening: the archived
  `tuxedo-fan-control` sets duty with EC command `0x99` (`0x99`, fan 1–3,
  duty 1–255) on ports `0x66`/`0x62` through `/dev/port`, and reads fan RPM
  from EC RAM `0xD0`/`0xD1` (CPU) and `0xD2`/`0xD3` (GPU) with read command
  `0x80`, RPM = 2156220 / raw. It works where dead end (A)'s RAM writes did
  not. Awake, with tccd stopped, the CPU fan read about 720–1060 RPM under
  tccd's 30% and EC automatic mode, and 0 RPM at every duty from 64 (25%)
  down to 13 (5%), twice: this fan stalls below about 30%. In S3, a CPU duty
  of 13 through `0x99` (GPU fans 0 through `tuxedo_io`) ran the fans at full
  speed, louder than the committed hook.

So the EC ramps the fans in S3 whenever the CPU fan is asked to stop or
nearly stop, by either path. Why `tuxedo_io`'s 25%, the same raw 64 that
stalls the fan awake, holds in S3 while `0x99`'s 13 does not is unexplained.
The committed hook (CPU 25%, GPUs 0 through `tuxedo_io`) is the quietest S3
found.

Rewriting the EC firmware would start from nothing, on a chip that also runs
power-on, charging and the keyboard.

A second suspend on the same boot (17:43:29 to 17:44:17) also worked, and
again the fans ran at full speed and the CD tray opened on resume.

The tray is not Linux. `udevadm monitor --udev --kernel --property` ran
through the second suspend: no `DISK_EJECT_REQUEST` or media change for any
device, and the only `sr0` events were two synthetic `change` events, one
before suspend and one after resume, which run the read-only `cdrom_id` probe.
The journal shows only the drive's SATA link (`ata3`) coming back up. So the
drive (TSSTcorp SN-208FB) or the EC opens the tray on power restore, below
anything a udev rule can stop. Leave the drive empty, or pull it: it sits in a
removable bay. `acpi_listen` was not tried; `acpid` is not installed.

The history: the cause, confirmed before the driver update.

The journal shows the same failure on three November boots (driver 580.x,
kernel 6.18.52-cachyos-lts):

1. `nvidia-suspend.service` writes `suspend` to `/proc/driver/nvidia/suspend`.
2. The kernel oopses: NULL dereference at `nv_kthread_q_flush` in
   `nvidia_uvm`, from `uvm_suspend`. `nvidia-sleep.sh` dies with irqs
   disabled, and SIGKILL cannot clear it.
3. The kernel's own suspend then fails: `nv_pmops_suspend returns -5`,
   because `PreserveVideoMemoryAllocations=1` wants the procfs step first.
4. systemd-sleep retries as `s2idle`, which never returns. That is the
   fans-at-full, black-screen state that needs a hard reset.

Nothing has tried to suspend since 28 November. On mains power the lid is
ignored (`/etc/systemd/logind.conf.d/30-lid-external-power.conf`), so closing
it does not test this.

### After the reboot

The 19 December update installed driver 580.196.11; 580.196.07 was still
loaded. The reboot is the first chance to see whether the new driver fixed it.

1. Confirm the kernel has fan control: `uname -r` is a CachyOS kernel and
   `lsmod | grep tuxedo_io` shows the module. If it booted `linux-omarchy`,
   reboot and choose `linux-cachyos-lts` in ZFSBootMenu.
2. Confirm the driver loaded: `cat /proc/driver/nvidia/version` shows
   580.196.11.
3. From a TTY, not SSH, with nothing unsaved anywhere: `systemctl suspend`.
4. If it hangs, hard reset, then read the previous boot:
   `journalctl -b -1 -k | grep -A20 'BUG:'`. The same `uvm_suspend` trace
   means the driver did not fix it.

### If it still hangs

`nvidia_uvm` is only for CUDA, NVENC and the like; the desktop and games do
not need it. It is loaded from the initramfs by
`/etc/mkinitcpio.conf.d/10-chwd.conf`.

- **Unload it around suspend.** A unit ordered before
  `nvidia-suspend.service` runs `modprobe -r nvidia_uvm`, and resume loads it
  again. Keeps CUDA, but only works when nothing has `/dev/nvidia-uvm` open.
  Something held it (refcount 2) on 19 December; find out what first.
- **Never load it.** Drop it from the initramfs and blacklist it. Simplest and
  most reliable, but no CUDA or GPU encoding on this laptop.

Open question for the admin: does anyone on this laptop need CUDA or GPU
encoding? That decides between the two.

## Brightness

**Hardware; nothing to do.** The 19 December test confirms section (D) of
`apply.sh`: writing 20% to `nvidia_0` with `brightnessctl -d nvidia_0` did not
dim the panel. Only the Fn keys change brightness.

`nvidia_0` is registered by `nvidia-modeset` itself and cannot be turned off
by a module option. `/etc/modprobe.d/nvidia-backlight.conf`
(`NVreg_EnableBacklightHandler=1`, hand-placed 6 July 2026) never did
anything: every boot logs `nvidia: unknown parameter
'NVreg_EnableBacklightHandler' ignored`. A first fix on 19 December removed
that file and rebuilt the initramfs on the assumption it created `nvidia_0`;
after the reboot `nvidia_0` was still there. What actually failed was
`systemd-backlight@backlight:nvidia_0`, on every boot and resume, because the
device rejects the saved value. `apply.sh` now masks that one unit. Re-test
only if a kernel or driver update adds a new `/sys/class/backlight` device.
