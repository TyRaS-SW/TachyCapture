-- msc_colorfix.lua - For TachyCapture - By TyRaS-SW
-- Dynamic BT.601 to BT.709 color correction
-- Uses mpv's native format filter to avoid runtime bracket parsing issues.

local mp = require 'mp'
local msg = require 'mp.msg'

local filter_label = "@msc_colorfix"
local filter_str = "@msc_colorfix:format=colormatrix=bt.709"
local updating = false
local last_state = nil   -- last line written to the log

local function check_colorfix()
    if updating then return end
    
    local vp = mp.get_property_native("video-params")
    if not vp then return end
    
    local matrix = vp["colormatrix"]
    local h = vp["h"]
    local gamma = vp["gamma"]
    
    if not matrix or not h then return end
    
    -- Apply only when source is mislabeled BT.601, HD or higher, and not HDR
    local should_apply = (matrix == "bt.601" and h >= 720 and gamma ~= "pq")
    
    local vf = mp.get_property("vf") or ""
    local has_filter = vf:find(filter_label, 1, true) ~= nil
    local has_any_colorfix = vf:find("colormatrix=bt.709", 1, true) ~= nil

    local state = string.format("matrix=%s h=%s gamma=%s apply=%s active=%s",
        tostring(matrix), tostring(h), tostring(gamma), tostring(should_apply), tostring(has_any_colorfix))
    if state ~= last_state then
        last_state = state
        msg.info(state)
    end

    if should_apply and not has_any_colorfix then
        updating = true
        mp.commandv("vf", "add", filter_str)
        updating = false
    elseif not should_apply and has_filter then
        updating = true
        mp.commandv("vf", "remove", filter_label)
        updating = false
    end
end

-- One shared, delayed check. It runs only when something it depends on changes
-- (video params or the filter chain); there is no permanent polling timer.
-- A pending check is never restarted: restarting it on every change could postpone
-- it forever if changes keep arriving faster than the delay.
local pending = nil
local function schedule_check(delay)
    if pending then return end
    pending = mp.add_timeout(delay, function()
        pending = nil
        check_colorfix()
    end)
end

mp.register_event("file-loaded", function()
    schedule_check(0.2)
end)

-- "none": we only need to know that it changed, not its value (no conversion cost).
mp.observe_property("video-params", "none", function()
    schedule_check(0.1)
end)

mp.observe_property("vf", "none", function()
    schedule_check(0.1)
end)
