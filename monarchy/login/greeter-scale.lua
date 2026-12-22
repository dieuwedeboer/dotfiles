
-- Monarchy: the boot splash's scale, which the desktop's startup cover keeps
-- too (splashScale in shell/startup-cover.qml): 2 for a mode at least 1200
-- pixels tall at over 192 DPI both ways, else 1. Hyprland would pick its own,
-- and the logo and field would change size between the three.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

local aspect_ratios = { ["1600x900"] = true, ["1600x1000"] = true, ["160x90"] = true, ["160x100"] = true, ["16x9"] = true, ["16x10"] = true }

local function match_splash()
  for _, monitor in ipairs(hl.get_monitors()) do
    local across, down = monitor.physical_width or 0, monitor.physical_height or 0
    if monitor.height >= 1200 and across > 0 and down > 0 and not aspect_ratios[across .. "x" .. down]
        and monitor.width / (across / 25.4) > 192 and monitor.height / (down / 25.4) > 192 and monitor.scale ~= 2 then
      hl.monitor({ output = monitor.name, mode = "preferred", position = "auto", scale = 2 })
    end
  end
end

hl.on("hyprland.start", match_splash)
hl.on("monitor.added", match_splash)
