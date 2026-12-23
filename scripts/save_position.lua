-- save_position.lua - For TachyCapture - By TyRaS-SW
-- WINDOW -> POSITION: moves the window, ticks the position it is really in, and
-- remembers where the user left it (user/window-position.dat).
-- File contents, written here or by Setup:
--   preset=100:0              one of the nine positions (X%:Y% of the work area)
--   x= y= w= h= (one each)    the exact place saved with "Save Position"
-- Script messages (menu.conf, Stream Menu):
--   set-position X Y, save-position, clear-saved-position

local mp = require "mp"
local msg = require "mp.msg"

if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd({
    save_pos_ok         = "Window position saved",
    save_pos_cleared    = "Saved position removed",
    save_pos_error      = "Could not save the position",
    save_pos_fullscreen = "Leave fullscreen to save the position",
})

local FILE = paths.root .. "/user/window-position.dat"
local CONF = paths.root .. "/user/mpv-user.conf"
local TOLERANCE = 12   -- pixels: placing a window by hand is never exact
local PRESETS = { 0, 50, 100 }

-- ---- Win32 -----------------------------------------------------------------
local ok_ffi, ffi = pcall(require, "ffi")
local user32, dwmapi, kernel32
if ok_ffi then
    ok_ffi = pcall(function()
        ffi.cdef[[
            typedef struct { long left, top, right, bottom; } MSCRECT;
            typedef struct { unsigned long cbSize; MSCRECT rcMonitor; MSCRECT rcWork; unsigned long dwFlags; } MSCMONITORINFO;
            void* FindWindowExA(void* parent, void* after, const char* cls, const char* title);
            unsigned long GetWindowThreadProcessId(void* h, unsigned long* pid);
            unsigned long GetCurrentProcessId(void);
            int IsWindowVisible(void* h);
            int IsIconic(void* h);
            int IsZoomed(void* h);
            int GetWindowRect(void* h, MSCRECT* r);
            int SetWindowPos(void* h, void* after, int x, int y, int cx, int cy, unsigned int flags);
            void* MonitorFromWindow(void* h, unsigned long flags);
            void* MonitorFromRect(const MSCRECT* r, unsigned long flags);
            int GetMonitorInfoA(void* monitor, MSCMONITORINFO* info);
            long DwmGetWindowAttribute(void* h, unsigned long attr, void* value, unsigned long size);
        ]]
        user32 = ffi.load("user32")
        kernel32 = ffi.load("kernel32")
        dwmapi = ffi.load("dwmapi")
    end)
end
if not ok_ffi then msg.warn("[save_position] Win32 access not available: no position detection") end

local hwnd = nil
local function window()
    if not ok_ffi then return nil end
    if hwnd and user32.IsWindowVisible(hwnd) ~= 0 then return hwnd end
    local me = kernel32.GetCurrentProcessId()
    local pid = ffi.new("unsigned long[1]")
    local h = nil
    while true do
        h = user32.FindWindowExA(nil, h, "mpv", nil)
        if h == nil then return nil end
        user32.GetWindowThreadProcessId(h, pid)
        if pid[0] == me and user32.IsWindowVisible(h) ~= 0 then
            hwnd = h
            return h
        end
    end
end

-- Current window, or nil while it is fullscreen, maximized or minimized.
-- x, y, w, h are the VISIBLE frame; dx, dy is the invisible border around it.
local function geometry_now()
    local h = window()
    if not h or mp.get_property_bool("fullscreen") then return nil end
    if user32.IsIconic(h) ~= 0 or user32.IsZoomed(h) ~= 0 then return nil end
    local outer, frame = ffi.new("MSCRECT"), ffi.new("MSCRECT")
    if user32.GetWindowRect(h, outer) == 0 then return nil end
    -- 9 = DWMWA_EXTENDED_FRAME_BOUNDS
    if dwmapi.DwmGetWindowAttribute(h, 9, frame, ffi.sizeof("MSCRECT")) ~= 0 then frame = outer end
    local info = ffi.new("MSCMONITORINFO")
    info.cbSize = ffi.sizeof("MSCMONITORINFO")
    if user32.GetMonitorInfoA(user32.MonitorFromWindow(h, 2), info) == 0 then return nil end
    local wa = info.rcWork
    return {
        h_wnd = h,
        x = tonumber(frame.left), y = tonumber(frame.top),
        w = tonumber(frame.right - frame.left), h = tonumber(frame.bottom - frame.top),
        dx = tonumber(frame.left - outer.left), dy = tonumber(frame.top - outer.top),
        wx = tonumber(wa.left), wy = tonumber(wa.top),
        ww = tonumber(wa.right - wa.left), wh = tonumber(wa.bottom - wa.top),
    }
end

local function preset_point(g, px, py)
    return g.wx + math.floor((g.ww - g.w) * px / 100 + 0.5),
           g.wy + math.floor((g.wh - g.h) * py / 100 + 0.5)
end

local function near(g, x, y)
    return math.abs(g.x - x) <= TOLERANCE and math.abs(g.y - y) <= TOLERANCE
end

local function move(g, x, y)
    -- NOSIZE | NOZORDER | NOACTIVATE | ASYNCWINDOWPOS
    user32.SetWindowPos(g.h_wnd, nil, x - g.dx, y - g.dy, 0, 0, 0x4015)
end

-- A saved place counts only if its center is still on a connected monitor.
local function on_screen(s)
    local r = ffi.new("MSCRECT")
    r.left = s.x + math.floor(s.w / 2)
    r.top = s.y + math.floor(s.h / 2)
    r.right, r.bottom = r.left + 1, r.top + 1
    return user32.MonitorFromRect(r, 0) ~= nil
end

-- ---- Saved file ------------------------------------------------------------
local function read_saved()
    local text = paths.read_file(FILE)
    if not text then return nil end
    local px, py = text:match("preset=(%d+):(%d+)")
    if px then return { px = tonumber(px), py = tonumber(py) } end
    local s = {}
    for k, v in text:gmatch("([xywh])=(%-?%d+)") do s[k] = tonumber(v) end
    if s.x and s.y and s.w and s.h then return s end
    return nil
end

local function write_file(text)
    local f = io.open(FILE, "wb")
    if not f then return false end
    f:write("# TachyCapture - window position\r\n", text)
    f:close()
    return true
end

-- Older versions saved "geometry=X%:Y%" in mpv-user.conf: move it to the new file.
local function migrate()
    local text = paths.read_file(CONF)
    if not text then return end
    local lines, px, py = {}, nil, nil
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        local x, y = line:match('^%s*geometry%s*=%s*"?(%d+)%%:(%d+)%%"?%s*$')
        if x then px, py = x, y else lines[#lines + 1] = line end
    end
    if not px then return end
    if not read_saved() and not write_file("preset=" .. px .. ":" .. py .. "\r\n") then return end
    while #lines > 0 and lines[#lines] == "" do table.remove(lines) end
    local f = io.open(CONF, "wb")
    if not f then return end
    f:write(table.concat(lines, "\r\n"), #lines > 0 and "\r\n" or "")
    f:close()
end

-- ---- Ticks -----------------------------------------------------------------
local published = {}
local function publish(name, value)
    if published[name] ~= value then
        published[name] = value
        mp.set_property("user-data/" .. name, value)
    end
end

local function update_state()
    local g = geometry_now()
    local current, active = "", false
    if g then
        for _, py in ipairs(PRESETS) do
            for _, px in ipairs(PRESETS) do
                -- Center wins when the window is so big that several positions coincide.
                if near(g, preset_point(g, px, py)) and (current == "" or (px == 50 and py == 50)) then
                    current = px .. "%:" .. py .. "%"
                end
            end
        end
        local s = read_saved()
        if s then
            if s.px then
                active = near(g, preset_point(g, s.px, s.py))
            else
                active = near(g, s.x, s.y)
            end
        end
    end
    publish("window_position", current)
    publish("saved_position_active", active and "yes" or "no")
end

-- ---- Placing the window ------------------------------------------------------
-- mpv can still resize the window right after a command or at startup, so the
-- position is applied again each time the size changes during a short period.
local placing = nil
local function place(target, seconds)
    if placing then placing:kill() end
    local deadline = mp.get_time() + seconds
    local size = nil
    local function step()
        local g = geometry_now()
        if g then
            local now = g.w .. "x" .. g.h
            if now ~= size then
                size = now
                if target.px then
                    move(g, preset_point(g, target.px, target.py))
                elseif on_screen(target) then
                    move(g, target.x, target.y)
                end
            end
        end
        if mp.get_time() > deadline then
            placing:kill()
            placing = nil
        end
    end
    placing = mp.add_periodic_timer(0.1, step)
    step()
end

mp.register_script_message("set-position", function(x, y)
    local px, py = tonumber(x), tonumber(y)
    if not px or not py then return end
    if not ok_ffi then
        mp.set_property("geometry", px .. "%:" .. py .. "%")
        return
    end
    if mp.get_property_bool("fullscreen") then mp.set_property_bool("fullscreen", false) end
    if mp.get_property_bool("window-maximized") then mp.set_property_bool("window-maximized", false) end
    place({ px = px, py = py }, 1)
end)

mp.register_script_message("save-position", function()
    local g = geometry_now()
    if not g then
        osd.show(ok_ffi and "save_pos_fullscreen" or "save_pos_error", 2)
        return
    end
    local text = string.format("x=%d\r\ny=%d\r\nw=%d\r\nh=%d\r\n", g.x, g.y, g.w, g.h)
    if on_screen(g) and write_file(text) then
        osd.show("save_pos_ok", 2)
        msg.info(string.format("[save_position] Saved: %d,%d", g.x, g.y))
    else
        osd.show("save_pos_error", 2)
    end
    update_state()
end)

mp.register_script_message("clear-saved-position", function()
    if read_saved() then
        osd.show(os.remove(FILE) and "save_pos_cleared" or "save_pos_error", 2)
    end
    update_state()
end)

-- ---- Startup ----------------------------------------------------------------
migrate()

if ok_ffi then
    local saved = read_saved()
    if saved then
        -- Wait for the window (the capture card can take a while), then place it.
        local waited, waiter = 0, nil
        waiter = mp.add_periodic_timer(0.1, function()
            waited = waited + 1
            if geometry_now() then
                waiter:kill()
                place(saved, 3)
            elseif waited > 200 then
                waiter:kill()
            end
        end)
    end
    mp.add_periodic_timer(0.4, update_state)
end
