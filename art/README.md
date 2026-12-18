# Art

Beauty matters.

## Screensaver

Copy custom ASCII art into omarchy's branding directory:

  cp art/monarchy.txt ~/.config/omarchy/branding/screensaver.txt

## Update banner

`monarchy-banner.txt` opens `monarchy-update`. Omarchy's update window shows
Omarchy's own logo first; `monarchy_banner` dissolves it into this one, so the
`ARCHY` tail is Omarchy's logo verbatim, shifted three columns to make room
for M, o and n, and the crown sits on rows 0 and 1 above the o (columns
10–18), where it is drawn in the theme's yellow.

It is 84 columns, the width of the floating terminal the Omarchy update widget
opens on a 1440p screen with foot at size 12. A narrower window skips the
animation and keeps whatever is on screen; `monarchy.txt` is 100 and wraps
there.
