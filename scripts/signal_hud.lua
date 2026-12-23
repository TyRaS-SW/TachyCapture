-- signal_hud.lua - For TachyCapture - By TyRaS-SW
-- "Signal Info": a console-style performance panel in the top-left corner: signal fps,
-- frame time, GPU cost per frame, lost frames and a verdict.
--
-- Script message (menu.conf / input.conf):  toggle-signal-hud
-- Published for the menu checkbox:         user-data/signal_hud  ("yes" / "no")
--
-- Performance notes:
--   * Nothing runs while the HUD is off (no timer, no overlay).
--   * Static data (window size, native/scaled resolution, safe region, font size) is
--     cached and only recomputed when an observer marks it dirty (plus a 2 s safety
--     refresh). Each tick only reads the few values that really change.
--   * The overlay is only rebuilt/sent when the visible text or the geometry changed.

local mp = require "mp"

if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")

local osd = paths.osd({
    hud_signal       = "Signal",
    hud_format       = "Format",
    hud_output       = "Output",
    hud_frames       = "Frames",
    hud_dropped      = "dropped",
    hud_late         = "late",
    hud_nosignal     = "No signal",
    hud_fps          = "Signal FPS",
    hud_frametime    = "Frame budget",
    hud_gpu          = "GPU load per frame",
    hud_lost         = "Lost frames (10 s)",
    hud_ok           = "SMOOTH",
    hud_limit        = "NEAR THE LIMIT",
    hud_over         = "OVER THE LIMIT",
    hud_crit         = "CRITICAL",
    hud_bad          = "LOSING FRAMES",
    hud_native       = "Native",
    hud_scale        = "Scale",
    hud_window       = "Window",
    hud_unit_fps     = " FPS",
    hud_unit_ms      = " ms",
    hud_unit_hz      = " Hz",
    hud_unit_max     = "max",
    hud_no_signal    = "--",
    hud_line_ft_lost = "%s: %.1f ms · %s: %d",
    hud_line_gpu     = "%s: %.1f ms (%.0f%%) · %s %.1f ms",
    hud_line_vid     = "%s: %s → %s: %s → %dx%d · %.0f Hz",
})

local UPDATE_EVERY = 0.5      -- seconds between refreshes (the label says "10 s" window)
local WINDOW_SECS  = 10       -- lost-frames window
local SAMPLES      = math.floor(WINDOW_SECS / UPDATE_EVERY + 0.5) + 1
local STATIC_MAX_AGE = 2      -- seconds: safety refresh of cached static data
local UI = dofile(paths.root .. "/data/modules/msc_ui_util.lua")

local overlay = nil
local timer = nil
local hud_rect = nil
local last_body = nil
local last_ver = nil
local wanted = false

-- Ring buffer with the lost-frame counter of the last SAMPLES ticks.
local hist, hist_n, hist_i = {}, 0, 0

local function hist_reset()
    hist, hist_n, hist_i = {}, 0, 0
end

-- Stores v and returns the oldest stored value.
local function hist_push(v)
    hist_i = hist_i % SAMPLES + 1
    hist[hist_i] = v
    if hist_n < SAMPLES then
        hist_n = hist_n + 1
        return hist[1]
    end
    return hist[hist_i % SAMPLES + 1]
end

if mp.get_property("user-data/signal_hud") ~= "no" then
    mp.set_property("user-data/signal_hud", "no")
end

-- Reads a property as a number (nil if unavailable).
local function num(name)
    local v = mp.get_property_number(name)
    return v
end

local RES_LABELS = { [2160] = "4K", [1440] = "1440p", [1080] = "1080p", [720] = "720p", [480] = "480p" }

local function res_label(rw, rh)
    if not rw or not rh then return "?" end
    return RES_LABELS[rh] or string.format("%dp", rh)
end

-- True when (sw, sh) is a valid size that differs from the native (w, h).
local function differs(sw, sh, w, h)
    return sw and sh and sw > 0 and sh > 0 and (sw ~= w or sh ~= h)
end

-- Return the scaled target size, falling back to native (w, h).
--
-- NOTE: with GPU scaling (shader) mpv still sees a native-sized video, so
-- dwidth/dheight and video-out-params always report the NATIVE size. They can
-- not be trusted first. The reliable sources are the ones resolution_switcher.lua
-- itself sets.
local function scaled_size(w, h)
    -- 1. Resolution chosen in the menu (published by resolution_switcher.lua).
    --    Works for both the CPU (lavfi) and the GPU (shader) modes. "auto" = native.
    local cap = mp.get_property("user-data/capture_resolution") or ""
    local cw, ch = cap:match("^(%d+)x(%d+)$")
    if cw and ch then
        cw, ch = tonumber(cw), tonumber(ch)
        if cw > 0 and ch > 0 then return cw, ch end
    end

    -- 2. GPU scale shader: file name is msc_scale_<W>x<H>_<NW>x<NH>.glsl
    local shaders = mp.get_property_native("glsl-shaders")
    if type(shaders) == "table" then
        for _, p in ipairs(shaders) do
            local sw, sh = tostring(p):match("msc_scale_(%d+)x(%d+)_%d+x%d+%.glsl")
            if sw and sh then
                sw, sh = tonumber(sw), tonumber(sh)
                if sw > 0 and sh > 0 then return sw, sh end
            end
        end
    end

    -- 3. CPU scale filter (@msc_scale lavfi graph)
    local vf = mp.get_property_native("vf")
    if vf then
        for _, f in ipairs(vf) do
            if f.enabled ~= false then
                local label = f.label or ""
                local name = f.name or ""
                local params = f.params or {}
                local gs = tostring(params.graph or params.args or "")
                if label:find("scale") or name:find("scale") or gs:find("scale=") then
                    local gw, gh = gs:match("scale=(%d+):(%d+)")
                    if not gw then
                        gw, gh = gs:match("scale=w=(%d+):h=(%d+)")
                    end
                    if gw and gh then
                        local sw, sh = tonumber(gw), tonumber(gh)
                        if sw and sh and sw > 0 and sh > 0 then
                            return sw, sh
                        end
                    end
                end
            end
        end
    end

    -- 4. Output params after filters (only if they really differ from native)
    local vow, voh = num("video-out-params/w"), num("video-out-params/h")
    if differs(vow, voh, w, h) then return vow, voh end

    local odw, odh = num("video-out-params/dw"), num("video-out-params/dh")
    if differs(odw, odh, w, h) then return odw, odh end

    -- 5. Display size (only if it differs from native)
    local dw, dh = num("dwidth"), num("dheight")
    if differs(dw, dh, w, h) then return dw, dh end

    -- 6. Video scale factors
    local sx, sy = num("video-scale-x"), num("video-scale-y")
    if sx and sy and sx > 0 and sy > 0 and (sx ~= 1 or sy ~= 1) and w and h then
        return math.floor(w * sx + 0.5), math.floor(h * sy + 0.5)
    end

    return w, h
end

-- ---------------------------------------------------------------------------
-- Cached static data
-- ---------------------------------------------------------------------------
local S = { dirty = true, time = 0, ver = 0, key = nil }

local function mark_dirty()
    S.dirty = true
end

-- Anything that can change the cached data just flags it; the work is done lazily
-- (and only while the HUD is drawing).
for _, prop in ipairs({
    "video-params", "video-out-params", "osd-dimensions",
    "glsl-shaders", "vf", "display-fps",
    "user-data/capture_resolution", "user-data/bezel_hole",
}) do
    mp.observe_property(prop, "none", mark_dirty)
end

-- Returns false if the OSD has no valid size yet.
local function refresh_static()
    local ow = num("osd-width") or 1280
    local oh = num("osd-height") or 720
    if ow <= 0 or oh <= 0 then return false end

    local w, h = num("video-params/w"), num("video-params/h")
    local vw, vh = scaled_size(w, h)
    local hx, hy, hw, hh, has_hole = UI.safe_region(ow, oh,
        mp.get_property_native("osd-dimensions"),
        mp.get_property_native("user-data/bezel_hole"))

    local fs = math.max(12, math.floor(hh * 0.022))
    local ohz = num("display-fps")

    -- Only bump the version when something visible really changed.
    local key = table.concat({
        tostring(ow), tostring(oh), tostring(w), tostring(h),
        tostring(vw), tostring(vh), tostring(hx), tostring(hy),
        tostring(hw), tostring(hh), tostring(has_hole), tostring(ohz),
    }, "|")
    if key ~= S.key then
        S.key = key
        S.ver = S.ver + 1
    end

    S.ow, S.oh, S.w, S.h, S.vw, S.vh = ow, oh, w, h, vw, vh
    S.hx, S.hy, S.hw, S.hh, S.has_hole = hx, hy, hw, hh, has_hole
    S.fs, S.m = fs, math.floor(fs * 0.9)
    S.ohz = ohz
    S.native_lbl = res_label(w, h)
    S.scale_lbl = res_label(vw, vh)
    S.dirty = false
    S.time = mp.get_time()
    return true
end

local function gpu_cost()
    local passes = mp.get_property_native("vo-passes")
    if not (passes and passes.fresh and #passes.fresh > 0) then return nil end
    local avg, peak = 0, 0
    for _, p in ipairs(passes.fresh) do
        avg = avg + (p.avg or 0)
        peak = peak + (p.peak or 0)
    end
    return avg / 1e6, peak / 1e6
end

local function L(key) return osd.get(key) end

local function render()
    if not overlay then return end

    if S.dirty or mp.get_time() - S.time > STATIC_MAX_AGE then
        if not refresh_static() then return end
    end
    local ow, oh, w = S.ow, S.oh, S.w
    local fs, m = S.fs, S.m

    local fps = num("estimated-vf-fps") or num("container-fps")
    local avg, peak = gpu_cost()

    local lost = (num("frame-drop-count") or 0)
        + (num("decoder-frame-drop-count") or 0)
        + (num("vo-delayed-frame-count") or 0)
    local recent = math.max(0, lost - hist_push(lost))

    local budget = (fps and fps > 0) and 1000 / fps or 16.7

    local verdict, colour = "hud_ok", "3FB030"
    if recent > 0 then
        verdict, colour = "hud_bad", "4444FF"
    elseif avg and avg > budget * 1.2 then
        verdict, colour = "hud_crit", "4444FF"
    elseif avg and avg > budget then
        verdict, colour = "hud_over", "30FFFF"
    elseif avg and avg > budget * 0.9 then
        verdict, colour = "hud_limit", "40FFC0"
    end
    if not w then
        verdict, colour = "hud_nosignal", "30B0FF"
    end

    local lines = {}
    lines[1] = string.format("{\\fs%d\\b1\\1c&H%s&}%.0f%s{\\fs%d}  %s{\\b0\\1c&HFFFFFF&\\fs%d}",
        fs * 2, colour,
        fps or 0, L("hud_unit_fps"),
        fs, L(verdict), fs)

    if w then
        lines[#lines + 1] = string.format(L("hud_line_ft_lost"),
            L("hud_frametime"), budget, L("hud_lost"), recent)
        if avg then
            lines[#lines + 1] = string.format(L("hud_line_gpu"),
                L("hud_gpu"), avg, avg / budget * 100, L("hud_unit_max"), peak)
        end
        lines[#lines + 1] = string.format(L("hud_line_vid"),
            L("hud_native"), S.native_lbl,
            L("hud_scale"), S.scale_lbl,
            ow, oh, S.ohz or fps or 60)
    end

    -- Nothing visible changed (same text, same geometry): skip all the work below.
    local body = table.concat(lines, "\\N")
    if body == last_body and S.ver == last_ver then return end
    last_body, last_ver = body, S.ver

    local hx, hy, hw, hh = S.hx, S.hy, S.hw, S.hh

    local maxc = 0
    for _, ln in ipairs(lines) do
        local plain = ln:gsub("{[^}]*}", "")
        maxc = math.max(maxc, #plain:gsub("[\128-\191]", ""))
    end
    local rw_ = math.max(maxc * fs * 0.6, fs * 2 * 0.65 * 16)
    local rh_ = fs * (2.6 + 1.3 * (#lines - 1)) + m

    local fits = S.has_hole and (m + rw_ <= hw) and (m + rh_ <= hh)
    local rect = fits and "" or string.format("%d,%d,%d,%d",
        math.floor(hx), math.floor(hy),
        math.floor(math.min(ow, hx + m + rw_)),
        math.floor(math.min(oh, hy + m + rh_)))
    if rect ~= hud_rect then
        hud_rect = rect
        mp.set_property("user-data/hud_rect", rect)
    end

    overlay.res_x, overlay.res_y = ow, oh
    overlay.data = string.format("{\\an7\\pos(%d,%d)\\fs%d\\bord2\\shad0\\1c&HFFFFFF&\\3c&H000000&}%s",
        math.floor(hx + m), math.floor(hy + m), fs, body)
    if not pcall(overlay.update, overlay) then
        if timer then timer:kill() timer = nil end
        overlay = nil
        last_body = nil
    end
end

local function osd_hidden()
    return mp.get_property_number("osd-duration") == 0
end

local function stop_drawing()
    hud_rect = nil
    pcall(mp.set_property, "user-data/hud_rect", "")
    if timer then timer:kill() timer = nil end
    if overlay then
        local o = overlay
        overlay = nil
        pcall(o.remove, o)
    end
    last_body, last_ver = nil, nil
    hist_reset()
end

local function start_drawing()
    if overlay then return end
    if osd_hidden() then return end
    hist_reset()
    last_body, last_ver = nil, nil
    S.dirty = true
    overlay = mp.create_osd_overlay("ass-events")
    overlay.z = -100
    pcall(render)
    timer = mp.add_periodic_timer(UPDATE_EVERY, function()
        pcall(render)
    end)
end

local function set_wanted(v)
    wanted = v and true or false
    mp.set_property("user-data/signal_hud", wanted and "yes" or "no")
    if wanted then
        start_drawing()
    else
        stop_drawing()
    end
end

mp.register_script_message("toggle-signal-hud", function()
    set_wanted(not wanted)
end)

mp.observe_property("osd-duration", "number", function()
    if not wanted then return end
    if osd_hidden() then
        stop_drawing()
    else
        start_drawing()
    end
end)

mp.observe_property("user-data/bezel_hole", "string", function()
    if wanted and overlay and not osd_hidden() then
        S.dirty = true
        pcall(render)
    end
end)

-- Stop drawing immediately when the old file ends: the OSD overlay is invalidated.
mp.register_event("end-file", function()
    stop_drawing()
end)

-- After any file reload (FPS switch, resolution switch, etc.), leave Signal Info off.
mp.register_event("file-loaded", function()
    wanted = false
    pcall(mp.set_property, "user-data/signal_hud", "no")
    stop_drawing()
end)
