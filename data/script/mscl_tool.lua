-- mscl_tool.lua - For TachyCapture - By TyRaS-SW
-- Single shortcut host for every MSC program. The .vbs files (and the Launcher)
-- start it hidden as:
--
--     mpv.exe --script="<...>\data\script\mscl_tool.lua" --script-opts=skip=1,tool=<name>
--
-- and it starts the PowerShell program that belongs to <name>, then quits.
-- To add a program: add one line to TOOLS.

local mp = require "mp"
local msg = require "mp.msg"

-- name       -> PowerShell program (in data\script), window title, needs -STA
local TOOLS = {
    install       = { ps1 = "Install_MSCGUI.ps1",       title = "Installer" },
    setup         = { ps1 = "Setup_MSCGUI.ps1",         title = "Setup" },
    launcher      = { ps1 = "Launcher_MSCGUI.ps1",      title = "Launcher", sta = true },
    capturescue   = { ps1 = "CaptureRescue_MSCGUI.ps1", title = "Capture Rescue" },
    cardcheck     = { ps1 = "CardCheck_MSCGUI.ps1",     title = "CardCheck" },
    video         = { ps1 = "Video_MSCGUI.ps1",         title = "Video Manager" },
    bezel         = { ps1 = "Bezel_MSCGUI.ps1",         title = "Bezel & Crop Manager" },
    ffplaystream  = { ps1 = "FFPlayStream_MSCGUI.ps1",  title = "FFPlay Stream Helper" },
    streammenu    = { ps1 = "StreamMenu_MSC.ps1",       title = "Stream Menu", sta = true },
}

local function normalize_path(path)
    return (path or ""):gsub("\\", "/")
end

local function get_application_root()
    local info = debug.getinfo(1, "S")
    local source = info and info.source or nil
    local script_path = source and source:match("^@(.*)$") or nil

    if not script_path then
        return nil
    end

    -- This script is stored in <root>\data\script\.
    local root = script_path:match("^(.*)[/\\]data[/\\]script[/\\][^/\\]+$")
    if not root or root == "" then
        return nil
    end

    return normalize_path(root):gsub("/+$", "")
end

local function fail(message)
    msg.error("[mscl_tool] " .. message)
    mp.osd_message("Launcher error: " .. message, 5)
    return false
end

local function launch(tool_name)
    local tool = TOOLS[tool_name or ""]
    if not tool then
        return fail("unknown tool '" .. tostring(tool_name) .. "' (script-opts: tool=...)")
    end

    local root = get_application_root()
    if not root then
        return fail(tool.title .. ": application folder not found")
    end

    local ps1_path = root .. "/data/script/" .. tool.ps1
    local file = io.open(ps1_path, "r")
    if not file then
        return fail(tool.title .. ": " .. tool.ps1 .. " not found")
    end
    file:close()

    -- Detached: the program can stay open after this mpv exits.
    -- -STA is required by WPF in the programs that do not relaunch themselves.
    local args = { "powershell.exe" }
    if tool.sta then args[#args + 1] = "-STA" end
    for _, a in ipairs({ "-ExecutionPolicy", "Bypass", "-NoProfile", "-WindowStyle", "Hidden", "-File", ps1_path }) do
        args[#args + 1] = a
    end

    local res = mp.command_native({
        name = "subprocess",
        playback_only = false,
        detach = true,
        args = args,
    })
    if res == nil then
        return fail(tool.title .. ": could not start PowerShell")
    end

    msg.info("[mscl_tool] Launch requested: " .. ps1_path)
    return true
end

mp.add_timeout(0.2, function()
    local launched = launch(mp.get_opt("tool"))

    if launched then
        mp.add_timeout(0.8, function()
            mp.commandv("quit")
        end)
    else
        mp.add_timeout(0.5, function()
            mp.commandv("quit", 1)
        end)
    end
end)
