-- mirror_toggle.lua - For TachyCapture - By TyRaS-SW
-- Toggles the horizontal mirror (hflip video filter) with OSD feedback and a menu tick.
-- Script message (menu.conf): toggle-mirror. No default key (M is Mute in input.conf).
-- Publishes user-data/mirror_active ("true" / "false") for the menu.
local mp = require "mp"

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd()

local function get_vf_list()
    return mp.get_property_native("vf", {})
end

local function has_hflip(list)
    for _, f in ipairs(list) do
        if type(f) == "table" and f.name == "hflip" then
            return true
        end
    end
    return false
end

local last_active = nil   -- last value published (skip redundant property writes)

local function update_mirror_user_data()
    local active = has_hflip(get_vf_list())
    if active ~= last_active then
        last_active = active
        mp.set_property("user-data/mirror_active", tostring(active))
    end
end

local function toggle_mirror()
    local vf_list = get_vf_list()
    local new_list

    if has_hflip(vf_list) then
        new_list = {}
        for _, f in ipairs(vf_list) do
            if not (type(f) == "table" and f.name == "hflip") then
                table.insert(new_list, f)
            end
        end
        osd.show("mirrortoggle_off", 1.5)
    else
        -- hflip goes first so it runs before any other filter.
        new_list = { { name = "hflip" } }
        for _, f in ipairs(vf_list) do
            table.insert(new_list, f)
        end
        osd.show("mirrortoggle_on", 1.5)
    end

    mp.set_property_native("vf", new_list)
    update_mirror_user_data()
end

mp.observe_property("vf", "native", update_mirror_user_data)
update_mirror_user_data()

mp.register_script_message("toggle-mirror", toggle_mirror)
mp.add_key_binding(nil, "toggle-mirror", toggle_mirror)
