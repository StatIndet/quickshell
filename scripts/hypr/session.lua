-- The Dock animates a snapshot. Do not also fade out the original window.
hl.window_rule({name="clavis-minimized", match={workspace="special:clavis-minimized"}, no_anim=true})

-- Load explicitly from hyprland.lua. Only pass the compositor environment.
hl.on("hyprland.start", function()
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP && systemctl --user start clavis-hyprland.target")
end)
hl.on("hyprland.shutdown", function()
    hl.exec_cmd("systemctl --user stop clavis-hyprland.target")
end)
