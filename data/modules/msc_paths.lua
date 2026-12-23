-- msc_paths.lua - Single place for the project root, module loading and
-- configuration defaults. Every script loads it with one line:
--
--   local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
--
-- (mpv loads each script in its own Lua state, so every script gets its own
-- copy; the 5 s device cache below is therefore per script.)
--
-- Sources of truth:
--   * Capture devices ........ user/capturecard.dat (video_device=... / audio_device=...)
--   * Recording settings ..... user/record.dat (max_record_time, date_format)
--   * Menu state ............. user/menu/*.txt (through data/modules/msc_settings.lua)
-- The defaults for everything above live in M.DEFAULTS and nowhere else.

local mp = require "mp"
local M = {}

-- ------------------------------------------------------------
-- Defaults (the only place they are defined)
-- ------------------------------------------------------------
M.DEFAULTS = {
    max_record_time = 30,                  -- seconds
    date_format     = "%d-%m-%Y_%H%M%S",   -- os.date() format of recorded file names
}

-- Folder (relative to the working directory) where recordings are written.
M.RECORD_DIR_NAME = "_record"

-- ------------------------------------------------------------
-- Root
-- ------------------------------------------------------------
-- Same source of truth for every script: mpv's config-path, which the
-- launcher points at the project folder with --config-dir.
local root = (mp.get_property("config-path") or "."):gsub("\\", "/"):gsub("/+$", "")
M.root = root

function M.data(rel)   return root .. "/data/" .. rel end
function M.module(name) return root .. "/data/modules/" .. name .. ".lua" end
-- Vector banner art of the menu themes (core engine + one file per motif).
function M.theme_art(name) return root .. "/data/themes/art/" .. name .. ".lua" end

-- ------------------------------------------------------------
-- Small file helpers
-- ------------------------------------------------------------
-- Whole file as text, without a UTF-8 BOM. nil when it cannot be read.
function M.read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return ((text or ""):gsub("^\239\187\191", ""))
end

-- Runs a module that lives in data/modules/ and returns what it returns.
-- Errors are logged and reported as nil instead of killing the caller.
-- Modules are not cached: callers that need a cache keep the result.
function M.load(name)
    local chunk, err = loadfile(M.module(name))
    if not chunk then
        mp.msg.warn("msc_paths: cannot load module " .. name .. ": " .. tostring(err))
        return nil
    end
    local ok, result = pcall(chunk)
    if not ok then
        mp.msg.warn("msc_paths: module " .. name .. " failed: " .. tostring(result))
        return nil
    end
    return result
end

-- Menu state module (user/menu/*.txt). Loaded once per script; the chunk
-- receives this module so it does not need to find the root on its own.
local settings_cache = nil
function M.settings()
    if settings_cache then return settings_cache end
    local chunk, err = loadfile(M.module("msc_settings"))
    if not chunk then error("msc_paths: cannot load msc_settings: " .. tostring(err), 2) end
    settings_cache = chunk(M)
    return settings_cache
end

-- ------------------------------------------------------------
-- Shared helpers (translation files and OSD messages)
-- ------------------------------------------------------------
-- Reads a "key=value" .dat file (lines starting with # are comments).
function M.load_kv(path)
    local d = {}
    local f = io.open(path, "r")
    if not f then return d end
    for line in f:lines() do
        local clean = line:gsub("^\239\187\191", "")
        if not clean:match("^%s*#") and not clean:match("^%s*$") then
            local k, v = clean:match("^%s*(.-)%s*=%s*(.-)%s*$")
            if k and v and k ~= "" then d[k] = v end
        end
    end
    f:close()
    return d
end

-- Replaces every plain occurrence of `key` in `text` with `value`.
-- Neither string is treated as a Lua pattern or replacement template, so a
-- translation that contains "%" cannot raise "invalid use of '%'".
function M.replace_plain(text, key, value)
    if key == "" then return text end
    local out, pos = {}, 1
    while true do
        local s, e = text:find(key, pos, true)
        if not s then break end
        out[#out + 1] = text:sub(pos, s - 1)
        out[#out + 1] = value
        pos = e + 1
    end
    if pos == 1 then return text end
    out[#out + 1] = text:sub(pos)
    return table.concat(out)
end

-- OSD helper (scripts/osd_messages.lua) with a guarded fallback, so every
-- script does not need its own copy of the loader. Cached per script.
-- The returned table always has get / show / safe_osd_message.
-- `defaults` (optional) is a { key = "English text" } table used ONLY when
-- osd_messages.lua cannot be loaded.
local osd_cache = nil
function M.osd(defaults)
    if osd_cache then return osd_cache end
    local ok, loaded = pcall(dofile, root .. "/scripts/osd_messages.lua")
    if ok and type(loaded) == "table"
       and type(loaded.get) == "function"
       and type(loaded.show) == "function"
       and type(loaded.safe_osd_message) == "function" then
        osd_cache = loaded
        return osd_cache
    end
    mp.msg.warn("msc_paths: osd_messages.lua not loaded, using fallback: " .. tostring(loaded))
    local function raw(text, duration)
        local ms = mp.get_property_number("osd-duration") or 1000
        if ms == 0 then return end
        if duration == nil then duration = ms / 1000 end
        mp.osd_message(text, duration)
    end
    local function get(key)
        return (defaults and defaults[key]) or key
    end
    osd_cache = {
        get = get,
        show = function(key, duration) raw(get(key), duration) end,
        safe_osd_message = raw,
    }
    return osd_cache
end

-- Folder chosen in Setup: user/menu/<name> holds one absolute path. Returns nil when the
-- file is missing, empty or not a usable path: the caller then keeps its default folder.
function M.custom_dir(name)
    local text = M.read_file((M.root .. "/user/menu/" .. name))
    local dir = text and text:match("^%s*(.-)%s*$")
    if not dir or dir == "" then return nil end
    if not (dir:match("^%a:[\\/]") or dir:match("^\\\\")) then return nil end
    if dir:find('[<>"|?*]') then return nil end
    dir = dir:gsub("/", "\\")
    dir = dir:gsub("\\+$", "")
    return dir
end

-- ------------------------------------------------------------
-- Capture devices (read from user/capturecard.dat, cached for 5 s)
-- ------------------------------------------------------------
local DEVICE_CACHE_SECONDS = 5
local devices_cache, devices_stamp = nil, nil

local function parse_devices(text)
    local d = { video_device = "", audio_device = "" }
    for line in (text or ""):gmatch("[^\r\n]+") do
        local key, value = line:match("^([%a_]+)=(.*)$")
        if key then
            key = key:lower()
            if key == "video_device" or key == "audio_device" then
                d[key] = value
            end
        end
    end
    return d
end

-- Returns { video_device = "...", audio_device = "..." }. An empty string
-- means "not configured": there is deliberately no invented fallback.
-- Pass force = true to skip the cache.
function M.devices(force)
    local now = mp.get_time()
    if not force and devices_cache and devices_stamp and now - devices_stamp < DEVICE_CACHE_SECONDS then
        return devices_cache
    end
    -- A missing file just means Setup has not been run yet.
    local text = M.read_file((M.root .. "/user/capturecard.dat"))
    devices_cache = parse_devices(text)
    devices_stamp = now
    return devices_cache
end

-- ------------------------------------------------------------
-- Recording settings (user/record.dat + defaults)
-- ------------------------------------------------------------
-- os.date() on some platforms aborts on unknown conversion specifiers, and the
-- result becomes a file name, so only a small safe set is accepted.
local function valid_date_format(fmt)
    if type(fmt) ~= "string" or fmt == "" or #fmt > 40 then return false end
    local rest = fmt:gsub("%%[YymdHMSjbB]", "")
    return rest:find("[^%w_%-%.]") == nil and rest:find("%%") == nil
end

-- Returns { max_record_time = <seconds>, date_format = <os.date format> },
-- always valid: anything missing or invalid falls back to M.DEFAULTS.
function M.record()
    local data = {}
    for key, value in (M.read_file((M.root .. "/user/record.dat")) or ""):gmatch("([%a_]+)=([^\r\n]*)") do
        data[key] = value
    end

    local seconds = tonumber(data.max_record_time)
    if not seconds or seconds <= 0 or seconds ~= seconds or seconds > 86400 then
        seconds = M.DEFAULTS.max_record_time
    end

    local fmt = data.date_format
    if not valid_date_format(fmt) then fmt = M.DEFAULTS.date_format end

    return { max_record_time = seconds, date_format = fmt }
end

-- Text for the "{record_time}" placeholder of the menu label: "30", "120", "7.5".
function M.record_time_label()
    local seconds = M.record().max_record_time
    if seconds == math.floor(seconds) then return string.format("%d", seconds) end
    return string.format("%.1f", seconds)
end

return M
