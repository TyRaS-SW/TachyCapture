-- monitor_move.lua - For TachyCapture - By TyRaS-SW
-- "Next Monitor" menu option: sends the capture window to the next monitor.
-- Script message (menu.conf):  msc-next-monitor
--
-- The window is moved with Win32 (data/modules/move_window.ps1). mpv's own screen options are
-- only read when the window is created, and its geometry option has known problems
-- between monitors. In fullscreen the window leaves fullscreen first, is moved, and
-- goes back to fullscreen on the new monitor.

local mp = require "mp"
local msg = require "mp.msg"

if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd({
    monitor_moved  = "🖥 Monitor %d/%d",
    monitor_single = "🖥 Only one monitor detected",
    monitor_failed = "Could not move the window",
})

local busy = false

local function finish(was_fullscreen)
    if was_fullscreen then mp.set_property_bool("fullscreen", true) end
    busy = false
end

mp.register_script_message("msc-next-monitor", function()
    if busy then return end
    busy = true
    local was_fullscreen = mp.get_property_bool("fullscreen") == true
    if was_fullscreen then mp.set_property_bool("fullscreen", false) end

    -- Give the window a moment to leave fullscreen before it is moved.
    mp.add_timeout(was_fullscreen and 0.4 or 0, function()
        mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            capture_stdout = true,
            args = { "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
                "-File", paths.root .. "/data/modules/move_window.ps1",
                "-MpvExe", (paths.root:gsub("/", "\\")) .. "\\mpv.exe" },
        }, function(success, res)
            local out = (success and res and res.stdout) or ""
            local index, total = out:match("(%d+)/(%d+)")
            index, total = tonumber(index), tonumber(total)
            if not index then
                msg.warn("[monitor_move] move failed: " .. out:gsub("%s+$", ""))
                osd.show("monitor_failed")
            elseif total < 2 then
                osd.show("monitor_single")
            else
                mp.osd_message(string.format(osd.get("monitor_moved"), index, total), 2)
            end
            finish(was_fullscreen)
        end)
    end)
end)
