-- screenshot_tools.lua - For TachyCapture - By TyRaS-SW
-- Helpers for screenshots and recordings:
--   * Screenshot format chosen in Setup. user/menu/screenshot_format.txt holds "jpg" or
--     "png" and user/menu/screenshot_png_compression.txt holds 0..9 (PNG only). Without
--     the files mpv.conf decides (jpg).
--   * Folders chosen in Setup: user/menu/screenshots_dir.txt (screenshots) and
--     user/menu/records_dir.txt (recordings folder). Missing = defaults.
--   * open-folder <screenshots|records> : opens that folder in Explorer.
--   * msc-clipboard-image <image path>  : puts the image on the Windows clipboard and
--     deletes the file. Sent by msc-screenshot / msc-window-screenshot "clipboard".

local mp = require "mp"
local msg = require "mp.msg"
local utils = require "mp.utils"

-- Tool-launcher instances (skip=1) never show video: nothing to do there.
if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local settings = paths.settings()
local osd = paths.osd({
    shot_copied        = "📋 Screenshot copied to the clipboard",
    shot_copy_failed   = "Could not copy the screenshot to the clipboard",
    folder_open_failed = "Could not open the folder",
})

-- ---------------------------------------------------------------------------
-- Screenshot format (Setup)
-- ---------------------------------------------------------------------------
local function read_choice(name, valid)
    local text = settings.read(name)
    local value = text and text:match("^%s*(%w+)")
    value = value and value:lower()
    if value and valid[value] then return value end
    return nil
end

local LEVELS = {}
for i = 0, 9 do LEVELS[tostring(i)] = true end

-- Folder chosen in Setup (user/menu/screenshots_dir.txt); otherwise mpv.conf decides.
local custom_shots = paths.custom_dir("screenshots_dir.txt")
if custom_shots then
    mp.set_property("screenshot-directory", custom_shots)
    msg.info("[screenshot_tools] screenshot folder from Setup: " .. custom_shots)
end

local fmt = read_choice("screenshot_format.txt", { jpg = true, png = true })
if fmt then
    mp.set_property("screenshot-format", fmt)
    if fmt == "png" then
        local level = read_choice("screenshot_png_compression.txt", LEVELS)
        if level then mp.set_property("screenshot-png-compression", level) end
    end
    msg.info("[screenshot_tools] screenshot format from Setup: " .. fmt)
end

-- ---------------------------------------------------------------------------
-- Open folders
-- ---------------------------------------------------------------------------
local function working_dir()
    local dir = mp.get_property("working-directory")
    if dir and dir ~= "" then return dir end
    return (paths.root:gsub("/", "\\"))
end

local function screenshots_dir()
    local dir = mp.get_property("screenshot-directory") or ""
    if dir ~= "" then
        local ok, expanded = pcall(mp.command_native, { "expand-path", dir })
        if ok and type(expanded) == "string" and expanded ~= "" then
            return (expanded:gsub("/", "\\"))
        end
    end
    return working_dir()
end

local FOLDERS = {
    screenshots = screenshots_dir,
    -- Same rule as autocompress.lua: the folder chosen in Setup, or <working dir>\_record.
    records     = function()
        return paths.custom_dir("records_dir.txt") or ((paths.root:gsub("/", "\\")) .. "\\" .. paths.RECORD_DIR_NAME)
    end,
}

local function is_dir(path)
    local info = utils.file_info(path)
    return info ~= nil and info.is_dir
end

mp.register_script_message("open-folder", function(which)
    local resolve = FOLDERS[which or ""]
    if not resolve then
        msg.warn("[screenshot_tools] unknown folder: " .. tostring(which))
        return
    end
    local dir = resolve()
    -- Nothing has been saved yet: the folder may not exist. Create it, so the
    -- button always works.
    if not is_dir(dir) then
        mp.command_native({ name = "subprocess", playback_only = false,
            args = { "cmd", "/c", "mkdir", dir } })
    end
    if not is_dir(dir) then
        osd.show("folder_open_failed")
        return
    end
    mp.command_native({ name = "subprocess", playback_only = false, detach = true,
        args = { "explorer.exe", dir } })
end)

-- ---------------------------------------------------------------------------
-- Clipboard
-- ---------------------------------------------------------------------------
mp.register_script_message("msc-clipboard-image", function(path)
    if not path or path == "" then return end
    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = { "powershell.exe", "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", paths.root .. "/data/modules/clipboard_image.ps1", path },
    }, function(success, res)
        if success and res and res.status == 0 then
            osd.show("shot_copied")
        else
            msg.warn("[screenshot_tools] clipboard copy failed")
            osd.show("shot_copy_failed")
        end
    end)
end)
