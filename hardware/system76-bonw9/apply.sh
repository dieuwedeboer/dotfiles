#!/usr/bin/env bash
set -e
[ "${VERBOSE:-0}" = 1 ] && set -x

# =========================================================================
# bonw9 = System76 Bonobo WS (Clevo P170SM-A barebone)
# Haswell i7-4810MQ + NVIDIA GTX 970M (Maxwell GM204). No iGPU fallback:
# the internal LVDS panel is wired straight to the dGPU, so runtime D3 is
# impossible and the dGPU stays in D0 across S3.
# =========================================================================
# Scope of THIS script (2026-07-08 rewrite):
#   - Install + enable Tuxedo Control Center (tccd) for the EC fan curve.
#   - Keep tccd running, and give its profile enough cooling (Cool fans,
#     no turbo) to stay clear of the 100 C thermal cutoff.
#   - Patch TCC persistence quirks (profile + keyboard backlight).
# What this script deliberately does NOT do (see Lessons learned below):
#   - Touch the kernel cmdline.
#   - Touch nvidia-suspend/resume/hibernate services.
#   - Touch NVreg_PreserveVideoMemoryAllocations.
#   - Touch the Clevo EC directly.
#   - Touch the systemd-sleep hooks.
# =========================================================================
# TCC persistence quirks (the reason the edit-tccd-config block exists):
#   1. SetTempProfileById (TCC GUI dbus call) is temporary — it updates
#      tccd's in-memory stateMap but not /etc/tcc/settings. On reboot
#      tccd reads the persisted stateMap, sees the old profile, and
#      activates that instead. We directly edit the custom profile in
#      /etc/tcc/profiles (Cool fan curve, turbo off; see the cooling note
#      below) so the persisted profile is the one that applies.
#   2. Keyboard backlight colour changes made via the TCC GUI update
#      tccd's in-memory settings but are only flushed to disk on clean
#      exit. If tccd is killed abruptly, the changes are lost. We sync
#      the live sysfs state (rgb:kbd_backlight) into the persisted
#      settings file.
# Both edits are done with tccd stopped to prevent it overwriting our
# changes on exit. tccd is restarted afterwards.
# =========================================================================
#
# =========================================================================
# Lessons learned (dead ends) — DO NOT REDO, see leads at the bottom of
# each block before touching this box again. Current plan and what to
# check next: docs/plans/bonw9-hardware.md.
# =========================================================================
#
# (A) Raw EC writes for fan duty / fan mode.
#     What we tried: clevo-ec 0xB8 0x01 (manual mode) + 0xB0 0x00 /
#     0xB1 0x00 (CPU/GPU fan off) and the inverse to restore. EC reads
#     return consistent values; writes succeed (no timeout); fan RPM
#     does not change.
#     Why it failed: register addresses 0xB0/0xB1/0xB8 are the
#     canonical Clevo ITE-EC layout from tuxedo-cc / clevo-xsm-wmi,
#     but the EC firmware on bonw9 (Clevo P170SM-A) appears to use a
#     different layout. The original clevo-ec.c header flagged this
#     as unverified; the experiment on real hardware confirmed it.
#     Leads for next time:
#       - tuxedo-cc's `tuxedo-io` kernel driver IS the path that
#         actually drives the fan on this board (it's what TCC uses
#         to apply its profile). The kernel-driver layer works; only
#         the bare-metal register addresses are unknown. So if fan
#         control ever breaks, debug tccd / tuxedo-io first, not EC
#         registers.
#       - If raw EC access ever becomes necessary, dump all 256 EC
#         registers while the fan is at a known duty and again at a
#         different duty. Registers that change in a way correlated
#         with fan duty are the real control registers. The original
#         `clevo-ec dump` was the right tool for this — re-derive it
#         from tuxedo-cc's clevo-xsm-wmi source if needed.
#
# (B) Pre-suspend EC write to silence the fan during S3.
#     What we tried: systemd system-sleep hook that flips manual mode
#     + fan-off before systemd-suspend, restores auto on resume. See
#     (A): the EC writes succeed (no timeout) but the fan behaviour
#     during S3 is unchanged.
#     Why it failed: depends on (A) being correct, so it's doubly
#     broken. Independently of the address issue, the EC firmware's
#     S3 fan behaviour may not be reachable via runtime EC writes at
#     all — the EC may switch into a different S3 mode regardless.
#     Leads for next time:
#       - Investigate whether tccd exposes a dbus method to apply a
#         different profile during S3. If tccd's profile persists
#         into suspend, the EC's own S3 fan logic might pick it up.
#       - Look at the EC firmware's documented S3 mode (if Clevo ever
#         published a spec for P170SM-A's EC). The `S3` fan mode may
#         be set by a completely different register than runtime
#         duty.
#       - The original symptom ("fan blasts at 100% during S3, often
#         forever") is also reported on similar Clevo barebones on
#         Linux; the canonical fix on those is usually BIOS/EC
#         firmware update. Check whether System76 published an EC
#         update for bonw9 that addresses it.
#     Solved 2026-12-19 through tuxedo_io instead. Before suspend,
#     tccd-sleep stops tccd, and tccd hands the fans to the EC's
#     automatic mode on exit; automatic mode is what runs them flat out
#     in S3. A system-sleep hook (fans-sleep, installed below) then
#     writes a manual duty with W_CL_FANSPEED, and the EC holds it
#     through S3 at 25%, quieter but audible. 0 does not hold: the EC
#     ran the fans well above 25% instead. tuxedo_io allows only 0 or
#     25% and up (12.5-25% is raised to 25%). Per fan, the EC takes 0
#     for the GPU fans but not the CPU fan, so the hook sets CPU 25%,
#     GPUs 0. tccd restarts on resume and takes the fans back. EC
#     command 0x99 on 0x66/0x62 (tuxedo-fan-control's route) sets duties
#     below 25%, but a CPU duty of 5% that way ran the fans flat out in
#     S3 too. Firmware options and the full results:
#     docs/plans/bonw9-hardware.md.
#
# (C) Disable nvidia-suspend / nvidia-resume / nvidia-hibernate
#     systemd services + modprobe.d override of
#     NVreg_PreserveVideoMemoryAllocations=0.
#     What we tried: `systemctl disable nvidia-suspend nvidia-resume
#     nvidia-hibernate` and an /etc/modprobe.d/nvidia-suspend-fix.conf
#     containing `options nvidia
#     NVreg_PreserveVideoMemoryAllocations=0`. Both applied to the
#     live machine.
#     Why it failed: does not prevent the suspend hang. Symptom is
#     unchanged: systemd-suspend.service hangs, fans blast at 100%
#     (EC failsafe), screen stays black, hard reset required.
#     The original hypothesis (nvidia_uvm crashes in uvm_suspend()
#     during the procfs suspend write — driver 580.159.04 bug on
#     kernel 6.18+) may be wrong, or the driver has another suspend
#     path that still triggers the crash even with the procfs path
#     bypassed.
#     Leads for next time:
#       - CAPTURE the actual hang before doing anything else. After
#         a hung suspend and a hard reset, boot and immediately run
#         `journalctl -b -1` (the previous boot) and look for the
#         last task to log before silence. Also `dmesg` for any
#         nvidia backtrace near the suspend timestamp.
#       - The hang may not be nvidia-related at all. Check whether
#         any other driver logs errors during the suspend sequence.
#         Haswell-era boards with NVIDIA dGPU also have known issues
#         with the i915 driver being loaded-but-unused; check
#         `lsmod | grep -E 'i915|nvidia'` and consider blacklisting
#         i915 if it loads but no device is present.
#       - The most reliable diagnostic is to bisect: try suspend
#         with `nvidia_uvm` rmmod'd manually first (do this from a
#         TTY, not SSH, since you'll lose the dGPU). If that fixes
#         it, nvidia_uvm is the culprit; if not, the driver layer
#         to suspect is the main `nvidia` module's PCI PM path, not
#         UVM.
#       - If nvidia_uvm IS the culprit, the proper fix is upstream
#         (driver update), not disabling services. Track the nvidia
#         driver changelog; the 580.x series had a known UVM suspend
#         regression reported on multiple forums.
#       - PreserveVideoMemoryAllocations=0 is the right setting for
#         this hardware if nvidia-suspend.service is enabled. Do not
#         re-enable both — they're independent bugs that interact
#         badly.
#     Confirmed from the journal (2026-12-19, three boots in
#     November, driver 580.x on 6.18.52-cachyos-lts):
#       - nvidia-suspend.service writes "suspend" to
#         /proc/driver/nvidia/suspend and the kernel oopses: NULL
#         dereference at nv_kthread_q_flush in nvidia_uvm, called from
#         uvm_suspend <- nv_uvm_suspend <- nv_procfs_write_suspend.
#         nvidia-sleep.sh dies with irqs disabled.
#       - With the procfs step crashed (or the services disabled), the
#         kernel's own suspend fails: nv_pmops_suspend returns -5
#         because PreserveVideoMemoryAllocations=1 is set. The deep
#         attempt aborts, systemd-sleep retries s2idle, and that one
#         never comes back: the fans-at-100%, black-screen state.
#       - So nvidia_uvm is the culprit, as the bisect lead above
#         suspected. Next: test suspend on the newer driver, then with
#         nvidia_uvm unloaded before nvidia-suspend.service.
#     2026-12-19: on driver 580.196.11 (linux-omarchy 7.3.8-4) one
#     suspend to S3 and back worked, both nvidia units succeeding, no
#     oops. See docs/plans/bonw9-hardware.md before changing anything.
#
# (D) Screen brightness — NOT SOFTWARE-CONTROLLABLE on bonw9.
#     The Clevo EC firmware drives the LVDS backlight PWM pin directly
#     via a hardware path that no software interface can reach.
#     What we tried / verified dead:
#       - ACPI _BCM (SSDT2:378): both branches are dead code. ECBL
#         is initialised to Zero and never set to non-zero in any
#         table, so the EC.OEM2 write is never taken. The GPU PWM
#         branch checks PBCC (PCI config 0x03 = GPU device ID high
#         byte = 0x13, never 1), so it's dead too.
#       - EC register 0xC9 (OEM2): direct write tested — no effect.
#         EC RAM doesn't even change when Fn brightness keys work.
#       - GPU MMIO PWM registers: blocked by CONFIG_STRICT_DEVMEM=y
#         + CONFIG_IO_STRICT_DEVMEM=y. Even if accessible, the EC
#         likely owns the PWM pin directly.
#       - NVIDIA driver nvidia_0 "raw" backlight: registers but
#         doesn't reach the panel (EC owns the PWM). Re-tested
#         2026-12-19 with brightnessctl -d nvidia_0 set 20%: no dimming.
#       - No ACPI events from Fn brightness keys — EC handles them
#         in firmware.
#     Why it failed: hardware, not software. The EC and the panel
#     are wired together with no kernel-visible control path.
#     Leads for next time (low probability of success):
#       - Physically probe the backlight PWM pin on the LVDS
#         connector to confirm EC ownership. If the EC drives the
#         pin directly, no kernel fix is possible.
#       - Clevo backlight control via SMM (System Management Mode)
#         has worked on some older Clevo barebones. Requires an SMM
#         handler hook in firmware — almost certainly not feasible
#         on a Haswell-era board without vendor cooperation.
#       - The 2026 driver landscape may have changed. Re-check
#         `ls /sys/class/backlight/` after a kernel update; a new
#         `nvidia_0` or `acpi_video0` interface showing up would be
#         a real change worth investigating.
#     Workaround (permanent): brightness is only changeable via the
#     Fn keys. Do NOT add `acpi_backlight=video` or
#     `acpi_backlight=native` to the kernel cmdline — both create
#     non-functional /sys/class/backlight devices that make KDE show
#     a useless brightness slider.
#
# (E) CD tray pops open on resume.
#     Symptom reported but unconfirmed. No `acpi_listen` log
#     captured, no reproducible steps.
#     Lead for next time: run `sudo acpi_listen` during a wake from
#     suspend. If a `cdrom` eject event appears, add a udev rule
#     under /etc/udev/rules.d/ to swallow the spurious event.
#     Reproduced 2026-12-19 on the first working S3 resume. The drive
#     is a TSSTcorp SN-208FB on ata3. The journal shows ata3's link
#     coming back up at resume and nothing else: no eject ioctl, no
#     udisks call, no DISK_EJECT_REQUEST. So the tray likely opens in the
#     drive or EC on power restore, below anything udev sees. A second
#     resume the same day, recorded with `udevadm monitor --udev
#     --kernel --property`, confirmed it: no DISK_EJECT_REQUEST, only
#     synthetic change events on sr0. Not fixable in software; leave
#     the drive empty or pull it from its bay.
# =========================================================================

HW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=detect.sh
source "$HW_DIR/detect.sh"

# Said only under -v. An update that changes nothing here should say nothing.
say() { [ "${VERBOSE:-0}" != 1 ] || echo "$@"; }

if ! bonw9_detected; then
    say "  not a System76 Bonobo WS (bonw9), skipping"
    exit 0
fi

say '      bonw9 (System76 Bonobo WS) setup'

# -------------------------------------------------------------------------
# AUR packages: Tuxedo Control Center for the EC fan curve.
# -------------------------------------------------------------------------
AUR_PACKAGES=(
    tuxedo-control-center-bin
)

if command -v paru &> /dev/null; then
    for pkg in "${AUR_PACKAGES[@]}"; do
        if paru -Q "$pkg" &> /dev/null; then
            say "  $pkg already installed"
        else
            echo "  Installing $pkg..."
            paru -S --noconfirm "$pkg"
        fi
    done
else
    echo "  paru not found — install paru first (run ./install.sh)"
    exit 1
fi

# -------------------------------------------------------------------------
# tccd drives the fans (tuxedo-io); without it the EC's own curve is all
# there is. Restarted if it ever dies, so a crash does not leave the fans to
# the EC for the rest of the session.
# -------------------------------------------------------------------------
TCCD_DROPIN=/etc/systemd/system/tccd.service.d/10-monarchy-restart.conf
TCCD_DROPIN_BODY='[Service]
Restart=always
RestartSec=2'
if [ "$(cat "$TCCD_DROPIN" 2>/dev/null)" != "$TCCD_DROPIN_BODY" ]; then
    printf '%s\n' "$TCCD_DROPIN_BODY" | sudo install -Dm644 /dev/stdin "$TCCD_DROPIN"
    sudo systemctl daemon-reload
    echo "  tccd now restarts if it dies"
fi

if ! systemctl is-enabled tccd &> /dev/null; then
    sudo systemctl enable --now tccd
    echo "  enabled tccd"
else
    say "  tccd already enabled"
fi

# -------------------------------------------------------------------------
# Quiet fans in S3. tccd-sleep stops tccd before suspend, which hands the
# fans to the EC's automatic mode, and that runs them at full speed all
# night. The sleep hook sets the CPU fan to 25% and the GPU fans to 0
# through tuxedo_io after that; the EC holds it through S3. The CPU fan at
# 0 does not hold (tested 2026-12-19, see (B)).
# -------------------------------------------------------------------------
FANS_SLEEP_HOOK=/usr/lib/systemd/system-sleep/bonw9-fans
if ! cmp -s "$HW_DIR/fans-sleep" "$FANS_SLEEP_HOOK"; then
    sudo install -Dm755 "$HW_DIR/fans-sleep" "$FANS_SLEEP_HOOK"
    echo "  fans now held at 25% while suspended"
else
    say "  suspend fan hook already installed"
fi

# -------------------------------------------------------------------------
# nvidia_0 backlight. nvidia-modeset registers it on its own, and it never
# reaches the panel (D). systemd-backlight cannot restore a value to it and
# failed on every boot and resume, so its one instance is masked.
# /etc/modprobe.d/nvidia-backlight.conf (NVreg_EnableBacklightHandler=1) was
# a hand-placed attempt at this; the 580 driver ignores it as an unknown
# parameter, so it goes without an initramfs rebuild.
# -------------------------------------------------------------------------
NV_BACKLIGHT_UNIT='systemd-backlight@backlight:nvidia_0.service'
NV_BACKLIGHT_CONF=/etc/modprobe.d/nvidia-backlight.conf
if [ "$(cat "$NV_BACKLIGHT_CONF" 2>/dev/null)" = "options nvidia NVreg_EnableBacklightHandler=1" ]; then
    sudo rm -f "$NV_BACKLIGHT_CONF"
    echo "  removed $NV_BACKLIGHT_CONF (an option the driver ignores)"
fi
if [ "$(systemctl is-enabled "$NV_BACKLIGHT_UNIT" 2>/dev/null)" != masked ]; then
    sudo systemctl mask "$NV_BACKLIGHT_UNIT"
    sudo systemctl reset-failed "$NV_BACKLIGHT_UNIT" 2>/dev/null || true
    sudo rm -f /var/lib/systemd/backlight/pci-0000:01:00.0:backlight:nvidia_0
    echo "  masked $NV_BACKLIGHT_UNIT (it can never restore a brightness)"
else
    say "  $NV_BACKLIGHT_UNIT already masked"
fi

# -------------------------------------------------------------------------
# TCC profile + keyboard backlight persistence (see header for why these
# edits are done manually instead of via the TCC GUI dbus API).
#
# Cooling (2026-12-01). The i7-4810MQ throttles on its thermal limit even at
# light load (32,656 package throttle events in 34 minutes on a desktop
# session), and Minecraft took it to the 100 C critical point, where the
# board cut power with nothing in the journal. tccd was running and following
# its curve. So the profile cools harder than it did:
#   - fanProfile Cool, not Quiet: 85% at 85 C instead of 70%, 95% at 90 C.
#   - noTurbo: the CPU stays at its 2.8 GHz base instead of boosting to
#     3.8 GHz. Most of the heat is in the boost; Minecraft is GPU-bound on
#     the 970M. Revisit after the heatsink is cleaned and repasted.
# -------------------------------------------------------------------------
TCC_SETTINGS=/etc/tcc/settings
TCC_PROFILES=/etc/tcc/profiles
TCC_PROFILE_ID=__default_custom_profile__
# jq's own $id, not the shell's.
# shellcheck disable=SC2016
TCC_PROFILE_EDIT='map(if .id == $id then .fan.fanProfile = "Cool" | .cpu.noTurbo = true else . end)'

new_profiles=""
if [ -f "$TCC_PROFILES" ] && sudo jq empty "$TCC_PROFILES" 2>/dev/null; then
    if ! sudo jq -e --arg id "$TCC_PROFILE_ID" 'any(.[]; .id == $id)' "$TCC_PROFILES" >/dev/null; then
        echo "  WARNING: no $TCC_PROFILE_ID in $TCC_PROFILES — skipping the cooling profile"
    elif ! sudo jq -e --arg id "$TCC_PROFILE_ID" "$TCC_PROFILE_EDIT == ." "$TCC_PROFILES" >/dev/null; then
        new_profiles=$(sudo jq --arg id "$TCC_PROFILE_ID" "$TCC_PROFILE_EDIT" "$TCC_PROFILES")
    else
        say "  TCC profile already Cool fans, no turbo"
    fi
else
    echo "  WARNING: $TCC_PROFILES missing or invalid — skipping the cooling profile"
fi

# Live keyboard backlight states from sysfs, the source of truth for the
# current keyboard colour.
new_settings=""
if [ -r /sys/class/leds/rgb:kbd_backlight/multi_intensity ]; then
    KBD_BRIGHTNESS=$(cat /sys/class/leds/rgb:kbd_backlight/brightness 2>/dev/null || echo 0)
    read -r KBD_RED KBD_GREEN KBD_BLUE < /sys/class/leds/rgb:kbd_backlight/multi_intensity
    KBD_STATE="{\"mode\":0,\"brightness\":${KBD_BRIGHTNESS},\"red\":${KBD_RED:-0},\"green\":${KBD_GREEN:-0},\"blue\":${KBD_BLUE:-0}}"
    LIVE_KBD="[${KBD_STATE},${KBD_STATE},${KBD_STATE}]"
    DISK_KBD=$(sudo jq -c '.keyboardStates // empty' "$TCC_SETTINGS" 2>/dev/null)
    if [ "$LIVE_KBD" != "$DISK_KBD" ]; then
        new_settings=$(sudo jq ".keyboardStates = $LIVE_KBD" "$TCC_SETTINGS")
    else
        say "  Keyboard backlight states already in sync"
    fi
else
    say "  rgb:kbd_backlight sysfs not present — skipping keyboard backlight sync"
fi

# tccd writes both files on exit, so it is stopped around the edit, and only
# when there is one: while it is stopped only the EC drives the fans.
if [ -n "$new_profiles$new_settings" ]; then
    sudo systemctl stop tccd
    if [ -n "$new_profiles" ]; then
        printf '%s\n' "$new_profiles" | sudo install -m 644 /dev/stdin "$TCC_PROFILES"
        echo "  TCC profile: Cool fans, turbo off (thermal shutdowns under load)"
    fi
    if [ -n "$new_settings" ]; then
        printf '%s\n' "$new_settings" | sudo install -m 644 /dev/stdin "$TCC_SETTINGS"
        echo "  Synced keyboard backlight states (sysfs → settings file)"
    fi
    sudo systemctl start tccd
fi

if [ -n "$new_profiles" ]; then
    sleep 3
    if [ "$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null)" = 1 ]; then
        echo "  tccd applied it: turbo is off"
    else
        echo "  WARNING: tccd did not turn turbo off; check systemctl status tccd"
    fi
fi
