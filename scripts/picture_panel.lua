-- picture_panel.lua - For TachyCapture - By TyRaS-SW
-- "Picture Settings": a panel with brightness, contrast, saturation, gamma and hue bars.
-- Every capture card delivers slightly different blacks and colors, so the values are
-- saved PER CAPTURE DEVICE and applied again when mpv starts.
--
--   * Opens from the menu ("Picture Settings") or with CTRL+5.
--   * Drag a bar, use the mouse wheel over a row, or click the reset button of a row.
--   * ESC, the X, or a click outside the panel closes it.
--
-- Saved in user/menu/picture_settings.txt, one line per device:
--   <video device name> TAB brightness TAB contrast TAB saturation TAB gamma TAB hue
-- Script messages: toggle-picture-panel, picture-set <property> <value> (used by the Stream Menu)
--                  picture-load-preset <1|2|3>, picture-save-preset <1|2|3>
-- Exposed as user-data: picture_device_key (string), picture_presets (string)

local mp = require "mp"
local msg = require "mp.msg"
local assdraw = require "mp.assdraw"

if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local settings = paths.settings()
local osd = paths.osd({
    pic_title      = "Picture",
    pic_brightness = "Brightness",
    pic_contrast   = "Contrast",
    pic_saturation = "Saturation",
    pic_gamma      = "Gamma",
    pic_hue        = "Hue",
    pic_reset_all  = "Reset all",
    pic_preset     = "PRESET",
    pic_save       = "SAVE",
})

local ITEMS = {
    { prop = "brightness", key = "pic_brightness" },
    { prop = "contrast",   key = "pic_contrast" },
    { prop = "saturation", key = "pic_saturation" },
    { prop = "gamma",      key = "pic_gamma" },
    { prop = "hue",        key = "pic_hue" },
}
local FILE = "picture_settings.txt"
local MIN, MAX = -100, 100

local values = { 0, 0, 0, 0, 0 }   -- what the panel shows
local visible, overlay, dragging, hits, save_timer = false, nil, nil, nil, nil
local drag_timer, window_dragging = nil, nil
local published_rect = nil
local PRESET_FILE = "picture_presets.txt"   -- device TAB slot TAB 5 values

-- ---------------------------------------------------------------------------
-- Saved values (per capture device)
-- ---------------------------------------------------------------------------
local function device_key()
    local d = paths.devices()
    local name = (d and d.video_device) or ""
    if name == "" then name = "default" end
    return (name:gsub("[\t\r\n]", " "))
end

local function read_all()
    local entries, order = {}, {}
    local text = settings.read(FILE) or ""
    for line in text:gmatch("[^\r\n]+") do
        local fields = {}
        for field in (line .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = field end
        if #fields >= 6 then
            local vals = {}
            for i = 1, 5 do vals[i] = tonumber(fields[i + 1]) or 0 end
            if not entries[fields[1]] then order[#order + 1] = fields[1] end
            entries[fields[1]] = vals
        end
    end
    return entries, order
end

local function property_value(i)
    local v = mp.get_property_number(ITEMS[i].prop)
    return math.floor((v or 0) + 0.5)
end

local function save_current()
    local entries, order = read_all()
    local key = device_key()
    if not entries[key] then order[#order + 1] = key end
    local vals = {}
    for i = 1, #ITEMS do vals[i] = property_value(i) end
    entries[key] = vals
    local lines = {}
    for _, k in ipairs(order) do
        local v = entries[k]
        lines[#lines + 1] = string.format("%s\t%d\t%d\t%d\t%d\t%d", k, v[1], v[2], v[3], v[4], v[5])
    end
    local ok, err = settings.write(FILE, table.concat(lines, "\n") .. "\n")
    if not ok then msg.warn("[picture_panel] cannot save " .. FILE .. ": " .. tostring(err)) end
end

local function schedule_save()
    if save_timer then save_timer:kill() end
    save_timer = mp.add_timeout(0.5, function()
        save_timer = nil
        save_current()
        if publish_presets then publish_presets() end
    end)
end

local function apply_saved()
    local saved = read_all()[device_key()]
    if saved then
        for i, item in ipairs(ITEMS) do mp.set_property_number(item.prop, saved[i]) end
    end
end

-- At startup, and again whenever sdrtohdr_convert resets contrast/saturation.
apply_saved()

-- Three presets per capture device.
local function read_presets()
    local all = {}
    for line in (settings.read(PRESET_FILE) or ""):gmatch("[^\r\n]+") do
        local f = {}
        for field in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
        if #f >= 7 then
            local v = {}
            for i = 1, 5 do v[i] = tonumber(f[i + 2]) or 0 end
            all[f[1] .. "\t" .. f[2]] = v
        end
    end
    return all
end

local presets = read_presets()
local function preset_key(n) return device_key() .. "\t" .. n end

-- ---------------------------------------------------------------------------
-- State exposed to the Stream Menu (external WPF window)
-- ---------------------------------------------------------------------------
-- The Stream Menu cannot compute device_key() itself (it does not read msc_paths.lua),
-- so the key and the presets are published as user-data properties. The menu shows
-- the same three presets the panel has, per capture device.
-- Format of user-data/picture_presets: "slot\tb\tc\ts\tg\th;slot\t..." for the
-- current device only. Empty string when the device has no presets yet.
local function publish_device_key()
    mp.set_property("user-data/picture_device_key", device_key())
end

publish_presets = function()
    local parts = {}
    for n = 1, 3 do
        local p = presets[preset_key(n)]
        if p then
            parts[#parts + 1] = string.format("%d\t%d\t%d\t%d\t%d\t%d",
                n, p[1], p[2], p[3], p[4], p[5])
        end
    end
    mp.set_property("user-data/picture_presets", table.concat(parts, ";"))
end

publish_device_key()
publish_presets()

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
local C = {  -- ASS colours are BGR
    panel = "1C1C1C", title = "FFFFFF", label = "D8D8D8", track = "4B4B4B",
    accent = "30A6F1", knob = "FFFFFF", button = "3A3A3A", dark = "1C1C1C",
}

local function shape(a, x, y, w, h, radius, colour, alpha)
    a:new_event()
    a:append(string.format("{\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&}", colour, alpha or 0))
    a:draw_start()
    if radius and radius > 0 then
        a:round_rect_cw(x, y, x + w, y + h, radius)
    else
        a:rect_cw(x, y, x + w, y + h)
    end
    a:draw_stop()
end

local function label_text(a, x, y, s, size, bold, align, colour)
    a:new_event()
    a:append(string.format("{\\pos(%.1f,%.1f)\\an%d\\bord0\\shad0\\fs%.1f\\b%d\\1c&H%s&\\fnSegoe UI}",
        x, y, align or 4, size, bold and 1 or 0, colour))
    a:append(tostring(s))
end

local function inside(r, x, y)
    return r ~= nil and x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4]
end

local UI = dofile(paths.root .. "/data/modules/msc_ui_util.lua")

-- Area where text stays visible: the video window, inside the bezel's transparent window.
local function safe_region(ow, oh)
    return UI.safe_region(ow, oh, mp.get_property_native("osd-dimensions"),
        mp.get_property_native("user-data/bezel_hole"))
end

local function layout()
    local ow = tonumber((mp.get_property("osd-width"))) or 1280
    local oh = tonumber((mp.get_property("osd-height"))) or 720
    local u = math.max(0.6, math.min(2.5, oh / 1080))
    local PW, PH = 470, 64 + #ITEMS * 62 + 156          -- panel size in design units
    local hx, hy, hw, hh, known = safe_region(ow, oh)
    -- Centred in the visible area of the video/bezel, shrunk if that area is small.
    u = math.max(0.3, math.min(u, (hw * 0.96) / PW, (hh * 0.96) / PH))
    local pw, ph = PW * u, PH * u
    return { ow = ow, oh = oh, u = u, pw = pw, ph = ph, inhole = known,
             px = hx + (hw - pw) / 2, py = hy + (hh - ph) / 2 }
end

local function render()
    if not (visible and overlay) then return end
    local L = layout()
    local u = L.u
    local a = assdraw.ass_new()
    hits = { sliders = {}, resets = {}, rows = {}, load = {}, save = {} }
    hits.panel = { L.px, L.py, L.pw, L.ph }
    -- Inside the bezel window no hole is needed (""); otherwise ask nso_retro to open one.
    local rect = L.inhole and "" or
        string.format("%d,%d,%d,%d", L.px - 1, L.py - 1, L.px + L.pw + 1, L.py + L.ph + 1)
    if rect ~= published_rect then   -- opens a hole in the bezel so it cannot cover the panel
        published_rect = rect
        mp.set_property("user-data/panel_rect", rect)
    end

    shape(a, L.px, L.py, L.pw, L.ph, 14 * u, C.panel, 0x1E)
    label_text(a, L.px + 24 * u, L.py + 32 * u, osd.get("pic_title"), 26 * u, true, 4, C.title)

    local cs = 30 * u
    local cx, cy = L.px + L.pw - 24 * u - cs, L.py + 14 * u
    label_text(a, cx + cs / 2, cy + cs / 2, "✕", 20 * u, false, 5, C.label)
    hits.close = { cx, cy, cs, cs }

    local tx, tw = L.px + 24 * u, L.pw - 96 * u
    for i, item in ipairs(ITEMS) do
        local row_y = L.py + (64 + (i - 1) * 62) * u
        hits.rows[i] = { L.px, row_y, L.pw, 60 * u }

        label_text(a, tx, row_y + 14 * u, osd.get(item.key), 20 * u, false, 4, C.label)
        label_text(a, L.px + L.pw - 24 * u, row_y + 14 * u,
            string.format("%+d", values[i]):gsub("^%+0$", "0"), 20 * u, true, 6, C.title)

        local ty, th = row_y + 38 * u, 8 * u
        shape(a, tx, ty, tw, th, th / 2, C.track)
        local frac = (values[i] - MIN) / (MAX - MIN)
        local kx = tx + tw * frac
        local zx = tx + tw / 2
        if kx >= zx then
            shape(a, zx, ty, kx - zx, th, 0, C.accent)
        else
            shape(a, kx, ty, zx - kx, th, 0, C.accent)
        end
        shape(a, zx - 1 * u, ty - 3 * u, 2 * u, th + 6 * u, 0, C.label, 0x60)   -- zero mark
        shape(a, kx - 9 * u, ty - 6 * u, 18 * u, th + 12 * u, 9 * u, C.knob)
        hits.sliders[i] = { tx - 9 * u, row_y + 26 * u, tw + 18 * u, 30 * u }

        local bx, by, bw, bh = L.px + L.pw - 24 * u - 36 * u, row_y + 26 * u, 36 * u, 30 * u
        shape(a, bx, by, bw, bh, 6 * u, C.button)
        label_text(a, bx + bw / 2, by + bh / 2, "↺", 20 * u, false, 5, C.label)
        hits.resets[i] = { bx, by, bw, bh }
    end

    local rx, ry, rw, rh = L.px + 24 * u, L.py + L.ph - 140 * u, L.pw - 48 * u, 36 * u
    shape(a, rx, ry, rw, rh, 8 * u, C.accent)
    label_text(a, rx + rw / 2, ry + rh / 2, osd.get("pic_reset_all"), 20 * u, true, 5, C.dark)
    hits.reset_all = { rx, ry, rw, rh }

    local gap = 10 * u
    local bw = (rw - 2 * gap) / 3
    for n = 1, 3 do
        local x = rx + (n - 1) * (bw + gap)
        local p = presets[preset_key(n)]
        local active = p ~= nil
        for i = 1, #ITEMS do active = active and p[i] == values[i] end
        local y1, y2 = ry + 46 * u, ry + 88 * u
        shape(a, x, y1, bw, 36 * u, 8 * u, active and C.accent or C.button)
        label_text(a, x + bw / 2, y1 + 18 * u, osd.get("pic_preset") .. " " .. n, 18 * u, true, 5,
            active and C.dark or (p and C.title or "777777"))
        shape(a, x, y2, bw, 30 * u, 6 * u, C.button)
        label_text(a, x + bw / 2, y2 + 15 * u, osd.get("pic_save") .. " " .. n, 16 * u, false, 5, C.label)
        hits.load[n] = { x, y1, bw, 36 * u }
        hits.save[n] = { x, y2, bw, 30 * u }
    end

    overlay.res_x, overlay.res_y = L.ow, L.oh
    overlay.data = a.text
    overlay:update()
end

-- ---------------------------------------------------------------------------
-- Values
-- ---------------------------------------------------------------------------
local function set_value(i, v)
    v = math.max(MIN, math.min(MAX, math.floor(v + 0.5)))
    if v == values[i] then return end
    values[i] = v
    mp.set_property_number(ITEMS[i].prop, v)
    render()
end

local function set_from_x(i, x)
    local r = hits and hits.sliders[i]
    if not r then return end
    local tx, tw = r[1] + 9 * layout().u, r[3] - 18 * layout().u
    set_value(i, MIN + (x - tx) / tw * (MAX - MIN))
end

local function reset_all()
    for i = 1, #ITEMS do set_value(i, 0) end
    schedule_save()
end

-- ---------------------------------------------------------------------------
-- Input (only while the panel is open)
-- ---------------------------------------------------------------------------
local hide

local function stop_drag()
    if drag_timer then drag_timer:kill(); drag_timer = nil end
    if dragging then
        dragging = nil
        schedule_save()
    end
end

local function on_click(ev)
    if not (visible and hits) then return end
    if ev.event == "up" then
        stop_drag()
        return
    end
    if ev.event ~= "down" then return end
    local pos = mp.get_property_native("mouse-pos")
    if not pos then return end
    local x, y = pos.x, pos.y
    if inside(hits.close, x, y) then hide() return end
    if inside(hits.reset_all, x, y) then reset_all() return end
    for n = 1, 3 do
        if inside(hits.load[n], x, y) then
            local p = presets[preset_key(n)]
            if p then
                for i = 1, #ITEMS do set_value(i, p[i]) end
                schedule_save()
            end
            return
        end
        if inside(hits.save[n], x, y) then
            local v = {}
            for i = 1, #ITEMS do v[i] = values[i] end
            presets[preset_key(n)] = v
            local lines = {}
            for k, p in pairs(presets) do
                lines[#lines + 1] = k .. "\t" .. table.concat(p, "\t")
            end
            table.sort(lines)
            local ok, err = settings.write(PRESET_FILE, table.concat(lines, "\n") .. "\n")
            if not ok then msg.warn("[picture_panel] cannot save preset: " .. tostring(err)) end
            publish_presets()
            render()
            return
        end
    end
    for i = 1, #ITEMS do
        if inside(hits.resets[i], x, y) then
            set_value(i, 0)
            schedule_save()
            return
        end
        if inside(hits.sliders[i], x, y) then
            dragging = i
            set_from_x(i, x)
            if drag_timer then drag_timer:kill() end
            drag_timer = mp.add_periodic_timer(0.03, function()
                local p = dragging and mp.get_property_native("mouse-pos")
                if p then set_from_x(dragging, p.x) end
            end)
            return
        end
    end
    if not inside(hits.panel, x, y) then hide() end
end

local function on_wheel(direction)
    local pos = mp.get_property_native("mouse-pos")
    if not (pos and hits) then return end
    for i = 1, #ITEMS do
        if inside(hits.rows[i], pos.x, pos.y) then
            set_value(i, values[i] + direction * 2)
            schedule_save()
            return
        end
    end
end

local BIND_NAMES = { "msc_pic_click", "msc_pic_dbl", "msc_pic_wup", "msc_pic_wdn", "msc_pic_esc" }

local function bind()
    mp.add_forced_key_binding("MBTN_LEFT", "msc_pic_click", on_click, { complex = true })
    -- A double click on a bar must not toggle fullscreen (input.conf).
    mp.add_forced_key_binding("MBTN_LEFT_DBL", "msc_pic_dbl", function() end)
    mp.add_forced_key_binding("WHEEL_UP", "msc_pic_wup", function() on_wheel(1) end)
    mp.add_forced_key_binding("WHEEL_DOWN", "msc_pic_wdn", function() on_wheel(-1) end)
    mp.add_forced_key_binding("ESC", "msc_pic_esc", function() hide() end)
    -- Otherwise dragging a bar moves the capture window.
    window_dragging = mp.get_property_bool("window-dragging", true)
    mp.set_property("window-dragging", "no")
end

local function unbind()
    for _, name in ipairs(BIND_NAMES) do mp.remove_key_binding(name) end
    mp.set_property_bool("window-dragging", window_dragging ~= false)
end

local function show()
    if visible then return end
    mp.commandv("script-message-to", "msc_overlay", "close-overlay")   -- one panel at a time
    for i = 1, #ITEMS do values[i] = property_value(i) end
    overlay = mp.create_osd_overlay("ass-events")
    visible = true
    bind()
    publish_device_key()
    publish_presets()
    render()
end

hide = function()
    if not visible then return end
    visible = false
    published_rect = nil
    mp.set_property("user-data/panel_rect", "")
    stop_drag()
    unbind()
    if overlay then
        overlay:remove()
        overlay = nil
    end
    save_current()
    publish_presets()
end

-- Remote control: the Stream Menu (external window) shows the same five bars.
--   script-message-to picture_panel picture-set <brightness|contrast|saturation|gamma|hue> <-100..100>
-- Applies the value and saves it per capture device, exactly like dragging a bar here.
local ITEM_INDEX = {}
for i, item in ipairs(ITEMS) do ITEM_INDEX[item.prop] = i end

mp.register_script_message("picture-set", function(prop, value)
    local i = ITEM_INDEX[prop or ""]
    local n = tonumber(value)
    if not i or not n then
        msg.warn("[picture_panel] picture-set: bad arguments: " .. tostring(prop) .. " " .. tostring(value))
        return
    end
    n = math.max(MIN, math.min(MAX, math.floor(n + 0.5)))
    values[i] = n                       -- keeps an open panel in step
    mp.set_property_number(prop, n)
    if visible then render() end
    schedule_save()
end)

-- Changes made elsewhere (Stream Menu, sdr-to-hdr reset, ...) show up in an open panel.
-- Ignored while a bar is being dragged here: the echo of an older step would make it jump.
for i, item in ipairs(ITEMS) do
    mp.observe_property(item.prop, "number", function(_, v)
        if not (visible and v) or dragging then return end
        local n = math.floor(v + 0.5)
        if n ~= values[i] then
            values[i] = n
            render()
        end
    end)
end

mp.register_script_message("picture-reapply", function()
    apply_saved()
    if visible then
        for i = 1, #ITEMS do values[i] = property_value(i) end
        render()
    end
end)

mp.register_script_message("toggle-picture-panel", function()
    if visible then hide() else show() end
end)

-- Presets 1/2/3 driven from the Stream Menu. Same file, same per-device key as the
-- panel's own buttons. The menu cannot read msc_paths.lua, so these two messages do
-- the load/save on this side and the result is published back as user-data/picture_presets.
mp.register_script_message("picture-load-preset", function(n)
    n = tonumber(n)
    if not n or n < 1 or n > 3 then return end
    local p = presets[preset_key(n)]
    if not p then return end
    for i = 1, #ITEMS do
        values[i] = p[i]
        mp.set_property_number(ITEMS[i].prop, p[i])
    end
    if visible then render() end
    schedule_save()
end)

mp.register_script_message("picture-save-preset", function(n)
    n = tonumber(n)
    if not n or n < 1 or n > 3 then return end
    local v = {}
    for i = 1, #ITEMS do
        v[i] = property_value(i)
        values[i] = v[i]
    end
    presets[preset_key(n)] = v
    local lines = {}
    for k, p in pairs(presets) do
        lines[#lines + 1] = k .. "\t" .. table.concat(p, "\t")
    end
    table.sort(lines)
    local ok, err = settings.write(PRESET_FILE, table.concat(lines, "\n") .. "\n")
    if not ok then msg.warn("[picture_panel] cannot save preset: " .. tostring(err)) end
    publish_presets()
    if visible then render() end
end)

mp.observe_property("user-data/bezel_hole", "string", function() if visible then render() end end)
mp.observe_property("osd-dimensions", "native", function() if visible then render() end end)
mp.observe_property("osd-width", "native", function() if visible then render() end end)
mp.observe_property("osd-height", "native", function() if visible then render() end end)