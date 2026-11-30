-- Personal Hyprland overrides. Loaded from ~/.config/hypr/bindings.lua (added by dotfiles/install.sh).
-- YouTube in Brave (built-in ad blocking) instead of the Chromium web app.
o.rebind("SUPER + SHIFT + Y", "YouTube", { launch = "brave --app=https://youtube.com/" })

-- Synced workspaces: SUPER+N switches every monitor to its own workspace N (Omarchy gives each
-- monitor a block of 1-10, see $OMARCHY_PATH/default/hypr/monitor-workspaces.lua). The focused
-- monitor goes last so focus stays where you are. Moving windows (SUPER+SHIFT+N) is unchanged.
function o.focus_all_monitors(slot)
  local fn = function()
    local focused = hl.get_active_monitor()
    for _, monitor in ipairs(hl.get_monitors()) do
      if not monitor.is_mirror and (not focused or monitor.name ~= focused.name) then
        o.workspaces.focus(slot, monitor.name)()
      end
    end
    if focused then o.workspaces.focus(slot, focused.name)() end
  end
  o.bind_expressions[fn] = "o.focus_all_monitors(" .. slot .. ")"
  return fn
end
for slot = 1, 10 do
  o.rebind("SUPER + code:" .. (slot + 9), "Switch all monitors to workspace " .. slot, o.focus_all_monitors(slot))
end
