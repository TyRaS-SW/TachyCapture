-- tachycapture.lua - For TachyCapture - By TyRaS-SW
-- Runs only on a bare launch (MPV opened without a file). It makes sure no
-- other capture session is running and then starts the real capture through
-- data\modules\TachyCapture.bat.
--
-- Single-instance guard, cheapest check first:
--   1. Short-lived lock file: stops a double click from starting two captures
--      before the first one has created its IPC pipe.
--   2. IPC pipe: the capture session is started with
--      --input-ipc-server=\\.\pipe\tachycapture-socket, so if that pipe can
--      be opened a session is running. No PowerShell is needed for this.
--   3. PowerShell process count: only when the pipe exists (or cannot be
--      tested) to confirm it is THIS installation's mpv.exe, and in ffplay
--      audio mode to clean up an ffplay left behind by a crash.

if mp.get_opt("skip") == "1" then
    mp.msg.info("[tachycapture] launcher instance detected, capture startup skipped")
    return
end

local utils = require "mp.utils"

local PIPE_PATH    = "\\\\.\\pipe\\tachycapture-socket"
local LOCK_SECONDS = 2

local function get_root_dir()
    local script_path = debug.getinfo(1, 'S').source:sub(2)
    script_path = script_path:gsub('/', '\\')
    return script_path:match('^(.+)\\[^\\]+\\[^\\]+$') or '.'
end

local function is_bare_launch()
    return (tonumber((mp.get_property('playlist-count'))) or 0) == 0
end

local function ps_capture(ps)
    return mp.command_native({
        name = 'subprocess',
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = {'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ps}
    })
end

-- Escapes a string for inclusion inside a single-quoted PowerShell string
-- literal. Doubling the apostrophes is the PS escape rule.
local function ps_escape(s)
    return (s:gsub("'", "''"))
end

-- true  = the capture IPC pipe exists
-- false = it certainly does not (file not found)
-- nil   = the test itself failed for another reason: ask PowerShell instead
local function capture_pipe_state()
    local f, _, errno = io.open(PIPE_PATH, "r")
    if f then
        f:close()
        return true
    end
    if errno == 2 then return false end
    return nil
end

-- Audio backend chosen in the menu (user\menu\audio_mode.txt). Anything that
-- is not "ffplay" means the WASAPI plugin, as in the .bat.
local function audio_mode_is_ffplay(root)
    local f = io.open(root .. '\\user\\menu\\audio_mode.txt', 'r')
    if not f then return false end
    local text = (f:read('*a') or ''):lower()
    f:close()
    return text:find('ffplay', 1, true) ~= nil
end

-- One PowerShell round-trip: how many mpv.exe and ffplay.exe processes belong
-- to this installation. Returns (mpv_count, ffplay_count).
local function count_processes(root)
    local mpv_exe    = ps_escape(root .. '\\mpv.exe')
    local ffplay_exe = ps_escape(root .. '\\ffplay.exe')

    local ps = table.concat({
        "$mpvExe = [System.IO.Path]::GetFullPath('" .. mpv_exe .. "')",
        "$ffplayExe = [System.IO.Path]::GetFullPath('" .. ffplay_exe .. "')",
        "$mpvCount = (Get-Process -Name 'mpv' -ErrorAction SilentlyContinue | " ..
            "Where-Object { $_.Path -eq $mpvExe } | Measure-Object).Count",
        "$ffplayCount = (Get-Process -Name 'ffplay' -ErrorAction SilentlyContinue | " ..
            "Where-Object { $_.Path -eq $ffplayExe } | Measure-Object).Count",
        "Write-Output ('mpv=' + $mpvCount + ' ffplay=' + $ffplayCount)"
    }, '; ')

    local res = ps_capture(ps)
    local out = (res and res.status == 0 and res.stdout) or ''
    return tonumber(out:match('mpv=(%d+)')) or 0, tonumber(out:match('ffplay=(%d+)')) or 0
end

-- Lightweight ffplay count, used only to confirm the watchdog actually
-- stopped an orphaned audio process.
local function count_ffplay(root)
    local ffplay_exe = ps_escape(root .. '\\ffplay.exe')
    local ps = "$ffplayExe = [System.IO.Path]::GetFullPath('" .. ffplay_exe .. "'); " ..
               "(Get-Process -Name 'ffplay' -ErrorAction SilentlyContinue | " ..
               "Where-Object { $_.Path -eq $ffplayExe } | Measure-Object).Count"
    local res = ps_capture(ps)
    if not res or res.status ~= 0 or not res.stdout then return 0 end
    return tonumber((res.stdout:gsub('%s+', ''))) or 0
end

if not is_bare_launch() then
    mp.msg.info('[tachycapture] capture instance detected, script ignored')
    return
end

local root = get_root_dir()
local bat = root .. '\\data\\modules\\TachyCapture.bat'
-- Outside temp\mpv on purpose: --clean empties that folder on every launch.
local lock = root .. '\\portable_config\\temp\\launch.lock'

local function lock_is_recent()
    local info = utils.file_info(lock)
    if not (info and info.is_file and info.mtime) then return false end
    local age = os.time() - info.mtime
    return age >= 0 and age < LOCK_SECONDS
end

local function take_lock()
    -- Best effort: the folder may not exist on the very first launch.
    local f = io.open(lock, 'w')
    if f then f:write('1'); f:close() end
end

-- All the checks are deferred. mpv blocks on every script's top-level code
-- until it finishes its own init, so doing this work here would delay the
-- window instead of running in the background.
mp.add_timeout(0, function()
    if lock_is_recent() then
        mp.msg.warn('[tachycapture] another launch is in progress, blocking launch')
        mp.commandv('quit')
        return
    end

    local pipe = capture_pipe_state()
    local ffplay_mode = audio_mode_is_ffplay(root)
    mp.msg.info(string.format('[tachycapture] pipe=%s ffplay_mode=%s',
        tostring(pipe), tostring(ffplay_mode)))

    local mpv_count, ffplay_count = 0, 0
    if pipe ~= false or ffplay_mode then
        mpv_count, ffplay_count = count_processes(root)
        mp.msg.info(string.format('[tachycapture] precheck -> mpv=%d ffplay=%d', mpv_count, ffplay_count))
    end

    -- The launcher counts itself: 2 or more means a capture is running.
    if mpv_count >= 2 then
        mp.msg.warn('[tachycapture] active session detected, blocking launch')
        mp.commandv('quit')
        return
    end

    if ffplay_count >= 1 then
        -- No capture MPV is running (the one counted above is this launcher).
        -- Recover audio left behind by a crash or an older watchdog.
        mp.msg.info('[tachycapture] cleaning up orphaned capture audio')
        mp.command_native({
            name = 'subprocess', playback_only = false,
            capture_stdout = true, capture_stderr = true,
            args = {'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                '-File', root .. '\\data\\modules\\ffplay_watchdog.ps1', '-CleanupOnly'}
        })
        if count_ffplay(root) >= 1 then
            mp.msg.error('[tachycapture] could not stop orphaned capture audio')
            mp.commandv('quit')
            return
        end
    end

    local f = io.open(bat, 'r')
    if not f then
        mp.msg.error('[tachycapture] .bat not found: ' .. bat)
        mp.commandv('quit')
        return
    end
    f:close()

    take_lock()
    mp.msg.info('[tachycapture] launching bat: ' .. bat)
    mp.command_native({
        name = 'subprocess',
        playback_only = false,
        detach = true,
        -- --clean: the .bat empties portable_config\temp\mpv and prunes old files in
        -- portable_config\cache. Only this path passes it, after the checks above.
        -- 'call' keeps cmd from stripping the quotes around a path with spaces/parentheses
        args = {'cmd.exe', '/d', '/c', 'call', bat, '--clean'}
    })

    mp.add_timeout(0.15, function()
        mp.commandv('quit')
    end)
end)
