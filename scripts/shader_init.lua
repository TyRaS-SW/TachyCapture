-- shader_init.lua by TyRaS-SW - Initialization of shader and OSD control

local mp = require "mp"

-- -------------------------------------------------------------------------
-- Load osd_messages safely
-- -------------------------------------------------------------------------
local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd()

-- -------------------------------------------------------------------------
-- Initialize active shader
-- -------------------------------------------------------------------------
-- Mark in the menu whatever shader mpv loaded at startup (user/mpv-user.conf)
local active = "none"
for _, s in ipairs(mp.get_property_native("glsl-shaders") or {}) do
    if s:find("sharpen_lite_msc.glsl", 1, true) then active = "SH_SPN_1"
    elseif s:find("aa_lite_msc.glsl", 1, true) then active = "SH_AA_1" end
end
mp.set_property("user-data/active_shader", active)

-- Variable to track if Info Stream window is visible
local stats_visible = false

-- -------------------------------------------------------------------------
-- FUNCTION: toggle OSD (show/hide messages)
-- -------------------------------------------------------------------------
local function toggle_osd()
    local dur = mp.get_property_number("osd-duration")
    if dur == 0 then
        mp.set_property_number("osd-duration", 1000)
        local msg_text = osd.get("shaderinit_osd_on")
        mp.osd_message(msg_text, 2.0)
    else
        mp.set_property_number("osd-duration", 0)

        -- If Info Stream is visible, close it automatically
        if stats_visible then
            mp.commandv("script-binding", "stats/display-page-1-toggle")
            stats_visible = false
        end

        local msg_text = osd.get("shaderinit_osd_off")
        mp.osd_message(msg_text, 2.0)
    end
end

mp.register_script_message("toggle-osd", toggle_osd)

-- -------------------------------------------------------------------------
-- FUNCTION: Info Stream (locked in hidden mode)
-- -------------------------------------------------------------------------
local function toggle_stats()
    local dur = mp.get_property_number("osd-duration")

    -- If in hidden mode, do not allow opening Info Stream
    if dur == 0 then
        -- If visible for some reason (rare case), close it
        if stats_visible then
            mp.commandv("script-binding", "stats/display-page-1-toggle")
            stats_visible = false
        end
        return
    end

    -- Normal Mode: Toggle Info Stream
    mp.commandv("script-binding", "stats/display-page-1-toggle")
    stats_visible = not stats_visible
end

mp.register_script_message("toggle-stats", toggle_stats)