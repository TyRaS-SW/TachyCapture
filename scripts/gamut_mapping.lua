-- gamut_mapping.lua - For TachyCapture - By TyRaS-SW
-- "Fast Gamut Mapping (clip)" menu option, remembered between sessions.
--
--   Default : whatever mpv.conf says (gamut-mapping-mode=clip).
--   Saved   : user/menu/gamut_mapping.txt holds "clip" or "auto". When the file exists
--             it replaces the mpv.conf value at startup. It is written every time the
--             option is toggled; delete the file to go back to the mpv.conf default.
--
-- Script message (menu.conf):
--   toggle-gamut-mapping

local mp = require "mp"
local msg = require "mp.msg"

-- Tool-launcher instances (skip=1) never show video: nothing to configure there.
if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local settings = paths.settings()
local osd = paths.osd({
    gamutmap_clip = "Gamut mapping: clip (fast)",
    gamutmap_auto = "Gamut mapping: auto (accurate)",
})

local FILE  = "gamut_mapping.txt"      -- setting name (user/menu/), see msc_settings
local PROP  = "gamut-mapping-mode"
local MODES = { clip = true, auto = true }   -- the two choices of the menu

-- Returns "clip" / "auto" from the saved file, or nil when there is none (or it is invalid).
local function read_saved()
    local text = settings.read(FILE)
    local mode = text and text:match("^%s*(%a+)")
    mode = mode and mode:lower()
    if mode and MODES[mode] then return mode end
    return nil
end

local saved = read_saved()
if saved and mp.get_property(PROP) ~= saved then
    mp.set_property(PROP, saved)
    msg.info("[gamut_mapping] restored saved mode: " .. saved)
end

mp.register_script_message("toggle-gamut-mapping", function()
    local new_mode = (mp.get_property(PROP) == "clip") and "auto" or "clip"
    mp.set_property(PROP, new_mode)
    local ok, err = settings.write(FILE, new_mode .. "\n")
    if not ok then
        msg.warn("[gamut_mapping] cannot write " .. FILE .. ": " .. tostring(err))
    end
    osd.show(new_mode == "clip" and "gamutmap_clip" or "gamutmap_auto")
end)
