-- toggle_motion_interpolation.lua - For TachyCapture - By TyRaS-SW

local mp = require "mp"

-- -------------------------------------------------------------------------
-- Load osd_messages safely
-- -------------------------------------------------------------------------
local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd()

-- -------------------------------------------------------------------------
-- Main functions
-- -------------------------------------------------------------------------
local function is_on()
    return mp.get_property_bool("user-data/motion_interpolation", false)
end

local function set_on()
    mp.set_property("interpolation", "yes")
    mp.set_property("tscale", "oversample")
    mp.set_property_bool("user-data/motion_interpolation", true)
    osd.show("motioninterp_on", 1.5)
end

local function set_off()
    mp.set_property("interpolation", "no")
    mp.set_property("tscale", "linear")
    mp.set_property_bool("user-data/motion_interpolation", false)
    osd.show("motioninterp_off", 1.5)
end

local function toggle_motion_interpolation()
    if is_on() then
        set_off()
    else
        set_on()
    end
end

mp.register_script_message("toggle-motion-interpolation", toggle_motion_interpolation)