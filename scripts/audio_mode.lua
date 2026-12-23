-- audio_mode.lua - Selects and controls the capture-audio architecture.
-- WASAPI plugin mode is the default: low latency and capturable by other
-- apps (Discord, OBS, etc.). FFplay is the fallback for systems where the
-- WASAPI plugin cannot be used.
--
-- Original design and implementation by z-er.
-- Fixes, refactoring and ongoing maintenance by TyRaS-SW.

local mp = require "mp"

local MIN_BOOST, MAX_BOOST = 100, 400

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local settings = paths.settings()

-- ------------------------------------------------------------
-- OSD helper
-- ------------------------------------------------------------
-- All user-facing messages go through osd.safe_osd_message so they respect
-- the "Hide OSD Messages" toggle (osd-duration == 0). The loader (with its
-- fallback) lives in msc_paths.lua.
local osd = paths.osd()

-- ------------------------------------------------------------
-- Minimal localization (mirrors msc_overlay's MENUMSG loader)
-- ------------------------------------------------------------
local MM, MM_SORTED = {}, {}

local function current_lang_code()
    local f = io.open(paths.root .. "/user/OSDLang.dat", "r")
    if not f then return "en" end
    local s = (f:read("*a") or ""):gsub("^\239\187\191", ""):gsub("^%s+", ""):gsub("%s+$", "")
    f:close()
    return s == "" and "en" or s
end

local function reload_messages()
    local lang = current_lang_code()
    local base = paths.root .. "/data/lang/"
    MM = paths.load_kv(base .. "MENUMSG_" .. lang .. ".dat")
    local en = paths.load_kv(base .. "MENUMSG_en.dat")
    for k, v in pairs(en) do if MM[k] == nil then MM[k] = v end end
    MM_SORTED = {}
    for k, v in pairs(MM) do MM_SORTED[#MM_SORTED + 1] = { k, v } end
    table.sort(MM_SORTED, function(a, b) return #a[1] > #b[1] end)
end

local function T(s)
    if not s or s == "" then return s end
    local r = s
    for _, p in ipairs(MM_SORTED) do
        if r:find(p[1], 1, true) then
            r = paths.replace_plain(r, p[1], p[2])
        end
    end
    return r
end

reload_messages()

-- msc_overlay fires this when the user switches language.
mp.register_script_message("reload-osd-messages", reload_messages)

-- ------------------------------------------------------------
-- Mode handling
-- ------------------------------------------------------------
-- Only two modes exist: "plugin" (WASAPI, default) and "ffplay". Any other
-- stored value means "plugin".
local function normalize_mode(value)
    value = tostring(value or ""):lower():gsub("%s+", "")
    if value == "ffplay" then return "ffplay" end
    return "plugin"
end

local function write_file(name, value)
    local ok, err = settings.write(name, value .. "\n")
    if not ok then mp.msg.error("[audio_mode] Cannot write " .. name .. ": " .. tostring(err)) end
    return ok
end

local function get_mode()
    return normalize_mode(settings.read("audio_mode.txt"))
end

-- Selecting a mode changes the next launch. Keep controls attached to the
-- backend that this process actually started until it is restarted.
local active_mode = get_mode()

local function publish_mode(mode)
    mp.set_property("user-data/audio-mode", mode)
end

local function clamp(value, min, max)
    value = tonumber(value) or min
    return math.max(min, math.min(max, value))
end

local function get_boost()
    return math.floor(clamp(settings.read("boost.txt"), MIN_BOOST, MAX_BOOST) + 0.5)
end

local function save_boost(value)
    return write_file("boost.txt", tostring(math.floor(value + 0.5)))
end

local function boost_to_db(boost)
    return 20 * math.log(boost / 100) / math.log(10)
end

local function apply_native_boost(boost)
    boost = math.floor(clamp(boost, MIN_BOOST, MAX_BOOST) / 25 + 0.5) * 25
    -- Derive the plugin's gain ceiling from MAX_BOOST so the two stay in
    -- sync if the maximum ever changes. The +0.1 dB margin lets the plugin
    -- accept the highest allowed value without clamping it internally.
    mp.set_property_number("volume-gain-max", boost_to_db(MAX_BOOST) + 0.1)
    mp.set_property_number("volume-gain", boost_to_db(boost))
    -- Only hit the disk when the value actually changed. This avoids a
    -- write on startup (where the value read from disk is re-applied) and
    -- on drag bursts that converge on the same step.
    if get_boost() ~= boost then save_boost(boost) end
    mp.set_property("user-data/audio-boost", tostring(boost))
    return boost
end

-- done(res) receives the subprocess result (res.stdout) or nil on failure.
local function ps(rel, args, done)
    local command = { "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
        "-File", paths.root .. "/" .. rel }
    for _, value in ipairs(args or {}) do command[#command + 1] = tostring(value) end
    mp.command_native_async({ name = "subprocess", args = command, playback_only = false,
        capture_stdout = true },
        function(success, res) if done then done(success and res or nil) end end)
end

-- user-data/audio-volume is the volume of the ACTIVE backend as seen by the
-- other scripts and the Stream Menu (the "volume" property only means something
-- with the WASAPI plugin; with ffplay the real volume lives in ffplay's session).
local function publish_volume(value)
    mp.set_property("user-data/audio-volume", tostring(value))
end

local function parse_number(text)
    return tonumber(tostring(text or ""):match("^%s*(-?%d+%.?%d*)"))
end

-- True for the in-process backend (WASAPI plugin). False for ffplay.
local function native()
    return active_mode ~= "ffplay"
end

-- ffplay backend: every volume change is a powershell.exe process (~200 ms,
-- ~30 MB each). A mouse wheel, a held key or a slider drag can fire dozens of
-- changes per second, so they are merged and sent in a single process; while one
-- is running, new changes just accumulate for the next one.
--   ff_set     : absolute value waiting to be sent (wins over relative steps)
--   ff_pending : relative steps waiting to be sent
local FFPLAY_VOL_WINDOW = 0.12
local ff_pending, ff_set, ff_busy, ff_timer = 0, nil, false, nil
local ff_flush

local function ff_schedule()
    if ff_timer or ff_busy then return end
    ff_timer = mp.add_timeout(FFPLAY_VOL_WINDOW, function()
        ff_timer = nil
        ff_flush()
    end)
end

local function ff_done(res)
    ff_busy = false
    local n = res and parse_number(res.stdout)
    -- ffplayvol.ps1 prints the resulting volume. Trust it only when nothing newer is queued.
    if n and n >= 0 and ff_set == nil and ff_pending == 0 then
        publish_volume(math.floor(n + 0.5))
    end
    if ff_set ~= nil or ff_pending ~= 0 then ff_schedule() end
end

ff_flush = function()
    if ff_busy then return end
    if ff_set ~= nil then
        local value = ff_set
        ff_set = nil
        ff_busy = true
        ps("data/modules/ffplayvol.ps1", { "set", "ffplay", value }, ff_done)
    elseif ff_pending ~= 0 then
        local delta = ff_pending
        ff_pending = 0
        ff_busy = true
        ps("data/modules/ffplayvol.ps1", { delta > 0 and "up" or "down", "ffplay", math.abs(delta) }, ff_done)
    end
end

local function set_volume(value)
    value = math.floor(clamp(value, 0, 100) + 0.5)
    if native() then
        mp.set_property_number("volume", value)
        publish_volume(value)
    else
        -- An absolute value replaces any relative steps still waiting.
        ff_pending = 0
        ff_set = value
        publish_volume(value)      -- show it right away; ff_done confirms it
        ff_schedule()
    end
end

local function change_volume(delta)
    if native() then
        set_volume((mp.get_property_number("volume") or 100) + delta)
    elseif ff_set ~= nil then
        ff_set = math.floor(clamp(ff_set + delta, 0, 100) + 0.5)
        publish_volume(ff_set)
        ff_schedule()
    else
        ff_pending = ff_pending + delta
        local current = tonumber((mp.get_property("user-data/audio-volume")))
        if current then publish_volume(math.floor(clamp(current + delta, 0, 100) + 0.5)) end
        ff_schedule()
    end
end

local function toggle_mute()
    if native() then
        mp.command("cycle mute")
    else
        ps("data/modules/ffplayvol.ps1", { "togglemute", "ffplay" })
    end
end

local function set_boost(value)
    value = math.floor(clamp(value, MIN_BOOST, MAX_BOOST) / 25 + 0.5) * 25
    if native() then
        apply_native_boost(value)
    else
        -- boost.txt is only rewritten once ffplay has restarted, so publish the new
        -- level now for the menus.
        mp.set_property("user-data/audio-boost", tostring(value))
        ps("data/modules/ffplayboost.ps1", { "set", value })
    end
end

local function change_boost(delta)
    -- Build on the last requested level (not the file, which lags behind in ffplay mode).
    local base = tonumber((mp.get_property("user-data/audio-boost"))) or get_boost()
    set_boost(base + delta)
end

-- Mode selection from the menu. Persists the choice for the next launch and
-- tells the user a restart is needed. Refuses to switch to "plugin" if the
-- native DLL is missing.
mp.register_script_message("set-audio-mode", function(value)
    local mode = normalize_mode(value)
    if mode == "plugin" then
        local dll = io.open(paths.root .. "/scripts/msc_audio.dll", "rb")
        if not dll then
            osd.safe_osd_message(T("Audio plugin not found (scripts/msc_audio.dll). Reinstall TachyCapture or select FFplay audio."), 5)
            return
        end
        dll:close()
    end
    if write_file("audio_mode.txt", mode) then
        publish_mode(mode)
        local msg = (mode == "ffplay")
            and T("FFplay low-latency audio selected. Restart TachyCapture to apply.")
            or  T("WASAPI Audio Plugin selected. Restart TachyCapture to apply.")
        osd.safe_osd_message(msg, 4)
    end
end)

-- Volume / mute / boost endpoints. These are called from msc_overlay.lua
-- (and from the edge slider rail), and dispatch to whichever backend is
-- currently active.
mp.register_script_message("audio-volume-set", function(value) set_volume(value) end)
mp.register_script_message("audio-volume-up", function(value) change_volume(tonumber(value) or 10) end)
mp.register_script_message("audio-volume-down", function(value) change_volume(-(tonumber(value) or 10)) end)
mp.register_script_message("audio-mute", toggle_mute)
mp.register_script_message("audio-boost-set", function(value) set_boost(value) end)
mp.register_script_message("audio-boost-up", function(value) change_boost(tonumber(value) or 25) end)
mp.register_script_message("audio-boost-down", function(value) change_boost(-(tonumber(value) or 25)) end)
mp.register_script_message("audio-boost-reset", function() set_boost(MIN_BOOST) end)

-- Starts the WASAPI plugin on the configured capture device. Triggered on
-- file-loaded (so it starts with the first stream) and from the "Restart
-- WASAPI Audio Plugin" menu action. Silent no-op if the active mode is
-- ffplay.
local function start_plugin()
    if active_mode ~= "plugin" then return end
    -- The capture device comes straight from the launcher (.bat).
    local device = paths.devices()
    if device.audio_device == "" then
        osd.safe_osd_message(T("Audio plugin: no capture device configured. Run Setup first."), 6)
        return
    end
    mp.commandv("script-message", "msc-audio-start", device.audio_device)
end
mp.register_event("file-loaded", start_plugin)
mp.register_script_message("audio-plugin-restart", start_plugin)
mp.register_script_message("audio-plugin-status", function()
    -- "not loaded" is a short technical fallback; left untranslated on purpose
    -- to avoid substring collisions with other MENUMSG entries.
    osd.safe_osd_message(T("Audio plugin:") .. " "
        .. tostring(mp.get_property_native("user-data/audio-plugin-status") or "not loaded")
        .. "\n" .. tostring(mp.get_property_native("user-data/audio-plugin-details") or "")
        .. "\n" .. tostring(mp.get_property_native("user-data/audio-plugin-stats") or ""), 8)
end)

-- ffplay only: learn ffplay's real volume once it is running (it takes a few
-- seconds after launch), so the menus start from the right value.
local function ffplay_sync_volume(attempt)
    if native() then return end
    ps("data/modules/ffplayvol.ps1", { "get", "ffplay" }, function(res)
        local n = res and parse_number(res.stdout)
        if n and n >= 0 then
            if ff_set == nil and ff_pending == 0 then publish_volume(math.floor(n + 0.5)) end
        elseif attempt < 20 then
            mp.add_timeout(1.0, function() ffplay_sync_volume(attempt + 1) end)
        end
    end)
end
mp.register_script_message("audio-volume-refresh", function() ffplay_sync_volume(1) end)

-- ------------------------------------------------------------
-- Startup
-- ------------------------------------------------------------
-- Publish the mode and boost the plugin will use. If the WASAPI plugin is
-- active, schedule the initial boost application on a short delay so the
-- DLL has time to register its properties before we set volume-gain.
publish_mode(active_mode)
mp.set_property("user-data/audio-active-mode", active_mode)
mp.set_property("user-data/audio-boost", tostring(get_boost()))
if active_mode ~= "ffplay" then
    mp.add_timeout(0.2, function()
        apply_native_boost(get_boost())
    end)
else
    mp.add_timeout(0.5, function() ffplay_sync_volume(1) end)
end
mp.msg.info("[audio_mode] active mode: " .. active_mode)