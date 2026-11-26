# HP laptop batteries

What is known about how HP business laptops limit and report battery charge
under Linux, and what that means for Monarchy. Part of this was measured on
one machine on 2026-11-20 and part is HP's word; each claim below says which.
Read this before patching the power panel or adding a charge-limit control.

Machines: an HP ZBook 14u G6 (board 8549, BIOS R70 Ver. 01.33.00), and a
second HP that exposes the same BIOS battery settings but has not yet been
measured.

## The charge limit lives in the BIOS, not the kernel

`/sys/class/power_supply/BAT0` has no `charge_control_start_threshold`,
`charge_control_end_threshold` or `charge_types`. UPower therefore reports
`ChargeThresholdSupported=false`, and anything built on UPower's charge
threshold API (the stock power panel's limit row, charge-limit plugins such as
patcastle's battery health plugin) sees no limit and offers no control.

The limit is the BIOS setting **Battery Health Manager**, which the
`hp_bioscfg` driver exposes as a firmware attribute:

```
/sys/class/firmware-attributes/hp-bioscfg/attributes/Battery Health Manager/
  current_value     Maximize my battery health
  possible_values   Maximize my battery health;Let HP manage my battery charging;Maximize my battery duration
```

- Reading `current_value` needs no privilege.
- Writing it needs root. With a BIOS setup password set, the driver also sends
  the password written to
  `authentication/Setup Password/current_password` (kernel `hp_bioscfg`
  source; not tried here). A control that changes this setting therefore
  needs root and the BIOS password.
- Other attributes nearby: `Fast Charge`, `Battery Safety Mode`, and
  `HP will balance your battery health and battery duration (read-only)`,
  which reads `Enabled` here and `Enabled & Activated` on a machine set to
  "Let HP manage". HP's documentation does not say what that attribute means.

No upstream kernel driver turns this into `charge_control_*`. The one HP charge
control merged so far, `hp-wmi: add charge_behaviour support for Spectre
8C15/8C17` (commit 929433336e0a, first in v7.4-rc1), is `charge_behaviour`
only, limited to two HP Spectre x360 boards.

## What "Maximize my battery health" does (measured)

On the ZBook 14u G6, 2026-11-20, set to "Maximize my battery health",
logging `/sys/class/power_supply/BAT0` every 30 seconds:

1. **The top of the pack reads a flat 100%.** Unplugged from a full pack,
   `capacity` stayed at 100% and `charge_now` stayed equal to `charge_full`
   (3244 mAh) for about 45 minutes, while `voltage_now` fell from 13.05 V to
   11.88 V. Then the counter let go and fell normally, about 1% every 1–1.5
   minutes. At the roughly 11–12 W being drawn that is about 8.5 Wh, about a
   fifth of the pack. The start time is approximate, so so is the fifth.
2. **It does not charge just because it is plugged in.** Plugged in at 94%,
   it sat at "Not charging" for 90 minutes with the counter and voltage still.
   That was a real hold, not the EC's charge pulsing.
3. **It does charge from lower down.** Plugged in at 70%, it charged straight
   away at 15–19 W.
4. **It stops at the cap.** It reached "Full" at 3244 mAh, held there on AC
   for 30 minutes, and the voltage settled at 12.36 V (about 4.12 V per cell,
   3S pack, 11.55 V nominal), against 13.05 V (about 4.35 V per cell) for the
   pack fully charged that morning.

So the limit works under Linux: the EC enforces it without help from the
operating system. What the operating system sees is a rescaled gauge, where
"100%" means the cap.

Not yet known:

- Where between 70% and 94% displayed it starts charging again.
- Whether the cap is 80% of the true capacity, as HP says. The voltages fit
  that, but nothing on Linux reports the true state of charge.
- Whether `charge_full` (74% of design here) is the capped capacity or the
  real one. If it is the capped one, the pack is healthier than 74% suggests.
  Charging fully on "Maximize my battery duration" and comparing `charge_full`
  would tell.
- How the pack came to be fully charged that morning with the setting on.
  HP says the cap does not discharge a pack that is already above it, so the
  likeliest answer is that the setting was changed while the pack was full.
- Whether the second HP behaves the same way.

## What HP says (not measured here)

- HP Japan FAQ (<https://jp.ext.hp.com/v-ivr/note-pc/trouble-check/faq/03/>):
  "Maximize my battery health" charges to about 80% and stops. "Let HP manage"
  adapts charging to balance battery life and runtime. "Maximize my battery
  duration" charges to 100% and resumes at 95%. BIOSes from September 2021
  onwards show the capped full as 100%, where earlier ones showed 80%.
- HP Workforce Experience
  (<https://learn.workforceexperience.hp.com/docs/managing-battery-health-manager>):
  changes take effect immediately, with no reboot. A pack above the cap should
  be run down to about 75% for the cap to apply. It also says Windows shows
  80% "by design", which disagrees with the Japan FAQ unless it describes the
  older BIOSes.
- HP Community users report the cap failing after BIOS updates on a ZBook
  Firefly G8 and G9 and an EliteBook 745 G4. HP has not confirmed these.

## What this means for Monarchy

- **The power panel is stock.** Monarchy used to patch it so "Holding" needed
  a kernel charge limit (`overlay-power.py`). The ZBook's EC flips between
  Charging and Not charging while it pulse-charges, and stock calls the
  Not-charging half a hold. The patch stopped that, but on HP it also hid the
  real holds the BIOS makes, which is worse. Stock can again show "Holding",
  with "Charge limit -", mid-charge on the ZBook.
- **0 W on battery near full is the firmware.** `hardware/hp-zbook/battery-rate`
  takes the rate from movement of the charge counter, and the EC does not move
  it in the top band. Once the counter moves, it reports real watts.
- **Battery health percentages may understate health** on HP machines with the
  cap on; see the open question on `charge_full` above.
- **A charge-limit toggle is not worth building.** It needs root and the BIOS
  password, for a setting that is changed about once a year and already works.

## Follow-up

An Omarchy plugin for HP laptops that surfaces these settings: reads
Battery Health Manager without privilege, says when "100%" is HP's capped
full, and decides "Holding" from the setting rather than from UPower's
flickering state. A plugin cannot add rows to the stock power panel (plugin
kinds are `bar`, `bar-widget`, `overlay`, `menu`, `service` and `panel`), so
it is either its own bar widget or a clone of the power panel. Gate it on the
`Battery Health Manager` attribute existing, not on DMI, so it covers every HP
that has the setting.
