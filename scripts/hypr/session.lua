-- The Dock animates a snapshot. Do not also fade out the original window.
hl.window_rule({name="clavis-minimized", match={workspace="special:clavis-minimized"}, no_anim=true})

-- Zero alpha can stop frame callbacks. Keep the client rendering its new
-- tile size at less than one 8-bit alpha step during the Dock transition.
hl.window_rule({name="clavis-restoring", match={tag="clavis-restoring"},
                opacity="0.001 override", no_anim=true, no_blur=true, no_shadow=true})

hl.window_rule({name="clavis-reveal", match={tag="clavis-reveal"}, no_anim=true})

local restores, reveals = {}, {}
local function clear_reveal(selector)
    reveals[selector] = nil
    if hl.get_window(selector) then
        hl.dispatch(hl.dsp.window.tag({window=selector, tag="-clavis-reveal"}))
    end
end

function clavis_finish_restore(selector)
    local timer = restores[selector]
    if not timer then return end
    restores[selector] = nil
    timer:set_enabled(false)
    if hl.get_window(selector) then
        -- Removing opacity and no_anim together starts Hyprland's own fade.
        -- Keep no_anim until the compositor has applied the opacity change.
        hl.dispatch(hl.dsp.window.tag({window=selector, tag="+clavis-reveal"}))
        hl.dispatch(hl.dsp.window.tag({window=selector, tag="-clavis-restoring"}))
        reveals[selector] = hl.timer(function() clear_reveal(selector) end,
                                      {timeout=90, type="oneshot"})
    end
end

hl.on("config.unload", function()
    for selector in pairs(restores) do clavis_finish_restore(selector) end
    for selector in pairs(reveals) do clear_reveal(selector) end
end)

function clavis_dock_dispatch(action, selector)
    if selector then
        -- Also reveal the client if the shell exits during the transition.
        restores[selector] = hl.timer(function() clavis_finish_restore(selector) end,
                                      {timeout=1500, type="oneshot"})
        hl.dispatch(hl.dsp.window.tag({window=selector, tag="+clavis-restoring"}))
    end

    -- Restrict no_warps to this synchronous Dock action, including workspace changes.
    local old = hl.get_config("cursor.no_warps")
    hl.config({cursor={no_warps=true}})
    local ok, err = pcall(hl.dispatch, action)
    hl.config({cursor={no_warps=old}})
    if not ok then error(err) end

    if selector then
        -- Lua exposes layout goals even while the other tiles are still moving.
        local w = hl.get_window(selector)
        if w and w.monitor then
            hl.dispatch(hl.dsp.event(table.concat({"clavis-restore", w.address,
                w.at.x - w.monitor.x, w.at.y - w.monitor.y, w.size.x, w.size.y}, ",")))
        end
    end
end

-- Load explicitly from hyprland.lua. Only pass the compositor environment.
hl.on("hyprland.start", function()
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP && systemctl --user start clavis-hyprland.target")
end)
hl.on("hyprland.shutdown", function()
    hl.exec_cmd("systemctl --user stop clavis-hyprland.target")
end)
