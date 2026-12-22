# Hyprland is held while Omarchy's titlebars plugin pins an older one

When the `omarchy-hyprland-titlebars` that `[omarchy]` serves depends on a
Hyprland version the repositories no longer offer, monarchy holds Hyprland
and what has to stay with it through `IgnorePkg` in `[options]` of
`pacman.conf`, between
`# BEGIN monarchy-hold` and `# END monarchy-hold`. It removes the block once
the two agree. The `pacman` unit applies it, and so does the pre-update step,
against the sync DB it has just refreshed, before `omarchy update` runs
`pacman -Syu`.

## What forced it

On 16 November 2026 the upgrade to Omarchy 4.5.0 stopped:
`installing hyprland (0.57.2-1.1) breaks dependency 'hyprland=0.56.2' required
by omarchy-hyprland-titlebars`. The plugin is a compiled Hyprland plugin and
pins one exact version. Stock Omarchy takes Hyprland from Arch through its own
snapshot mirror (`stable-mirror.omarchy.org`), which held 0.56.2-4, so the two
move together. This box takes Hyprland from `cachyos-extra-v3`, which had moved
to 0.57.2.

## Considered

- **Point `[core]` and `[extra]` at Omarchy's snapshot mirror.** Changes
  nothing for Hyprland: `cachyos-extra-v3` sits above `[extra]` and carries it.
  Real parity would mean pinning the CachyOS repositories too.
- **Deny the plugin in `packages.deny`.** Simpler, and keeps CachyOS's
  Hyprland, but floating workspaces lose their titlebars until Omarchy
  rebuilds the plugin.

## Consequences

- The held set is worked out from sonames each time (`lib/monarchy/hold.py`):
  a pending upgrade that would stop providing a library version a held
  package needs is held too, and so is one whose new build needs a library
  version only the newer stack provides. On 16 November 2026 that was
  `aquamarine`, `hyprgraphics`, `hyprland` and `hyprtoolkit`. A first version
  held `hyprland` alone, and pacman refused the upgrade because `aquamarine`
  0.16 and `hyprgraphics` 0.6 dropped the sonames 0.56.2 links against.
- The set grows whenever CachyOS bumps a library under Hyprland. A bump of
  `hyprutils` would take most of the stack with it. If the set gets large,
  denying the plugin is the cheaper answer.
- The compositor lags CachyOS until `[omarchy]` ships a plugin built for what
  CachyOS has, and each upgrade prints that hyprland was skipped.
- The hold follows the plugin's own dependency, so there is nothing to bump.
  With the plugin removed, the hold goes too.

## The plugin's own libraries

On 14 December 2026 `hyprgraphics` 0.8 replaced `libhyprgraphics.so.6` with
`.so.7` while the plugin's Hyprland pin still matched, so nothing was held.
The plugin links `libhyprgraphics.so.6` without declaring `hyprgraphics`, so
pacman could not see the break, and Hyprland showed a load error at every
login. Two things changed:

- The plugin is a second seed for the hold. The sonames its `.so` links
  against, read with `readelf`, are passed to `hold.py` with `--needs`, and an
  upgrade that would drop one is held with what has to stay with it. The
  plugin itself is not held, so a rebuild from `[omarchy]` still lands.
- A plugin that is already unloadable (`ldd` reports a library not found)
  cannot be mended by a hold. The `packages` unit removes it and records its
  version in `/var/lib/monarchy/titlebars-unloadable`, and skips reinstalling
  it while `[omarchy]` still serves that version. Floating windows go without
  titlebars until the next build.

## Since [omarchy] moved first

Since 22 December 2026 `[omarchy]` comes before CachyOS (ADR 0007), so
Hyprland and the plugin both come from `[omarchy]` and agree. The hold is normally empty. It stays for the case in
the section above: a library under Hyprland that only CachyOS carries.

It is not empty without the plugin either. On the same day `[omarchy]`'s
`hyprland` 0.57.2-12.1 still needed `libhyprgraphics.so=6`, Arch and CachyOS
had `.so=7`, and `[omarchy]` carries no `hyprgraphics`, so every `pacman -Syu`
refused. The hold therefore also takes any pending upgrade that needs a library
version no repository has, plugin or not. The box keeps the build it runs until
`[omarchy]` rebuilds.

## The Vulkan driver

On 22 December 2026 the hold kept `libdisplay-info` at 0.3 for `[omarchy]`'s
`aquamarine`, while `vulkan-radeon` 26.3.2-3 went in linked against
`libdisplay-info.so.4`. The package depends on `libdisplay-info` without a
version, so neither pacman nor the hold saw it. No 64-bit Vulkan program could
start, and games failed with `CreateDXGIFactory1 call failed`.

The hold now reads what the incoming `vulkan-radeon` links against from the
package itself. If a library it needs would be installed in another version, the
driver is held, along with whatever the installed driver needs to stay. It is
released once the versions agree. The pre-update step downloads the package to
read it; other runs use the package cache, and leave the driver unheld when the
package is not there. Libraries whose package does not list its sonames in
`Provides` cannot be checked this way. `lib32-vulkan-radeon` is not checked.
