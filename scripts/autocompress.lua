-- autocompress.lua - For TachyCapture - By TyRaS-SW

local mp = require "mp"
local utils = require "mp.utils"
local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")

-- -------------------------------------------------------------------------
-- Load osd_messages safely
-- -------------------------------------------------------------------------
local osd = paths.osd({
    autocompress_recording_label  = "Recording",
    autocompress_finishing_label  = "Finishing...",
    autocompress_done_label       = "Done!",
    autocompress_processing       = "Processing...",
    autocompress_merge_error      = "Error while merging. Check the log.",
    autocompress_wait_processing  = "Please wait, still processing...",
    autocompress_mkdir_fail       = "Could not create the recording folder.",
    autocompress_quit_blocked     = "Recording in progress. Stop recording first.",
    autocompress_emergency_save   = "Emergency save triggered. Merge will complete after close.",
    autocompress_orphans_pending  = "Orphan recording pending recovery. Restart TachyCapture or clean _record/ before recording.",
    autocompress_no_device        = "No audio capture device configured. Run Setup first.",
    autocompress_disk_low         = "Not enough free disk space to record (%s free)",
    autocompress_disk_warn        = "Low disk space: %s free",
    autocompress_disk_stop        = "Recording stopped: low disk space",
})

-- -------------------------------------------------------------------------
-- State variables
-- -------------------------------------------------------------------------
local is_recording = false
local is_processing = false
local rec_timer = nil
local audio_async_id = nil
local merge_async_id = nil
local record_osd_timer = nil
local record_start_time = nil
local record_target_time = nil
local record_warning = nil      -- short text appended to the recording OSD (low disk space)
local disk_timer = nil
local disk_free_at_start = nil

-- When true, suppress all OSD output for this recording session.
local suppress_osd = false

local function osd_show_text(text, duration)
    if suppress_osd then return end
    mp.commandv("show-text", text, duration)
end

local function osd_show_msg(key, duration)
    if suppress_osd then return end
    osd.show(key, duration)
end

local extra_capture_seconds = 3.0
local finalize_delay_seconds = 0.5
local post_kill_delay_seconds = 0.5

-- Time we wait after ffmpeg exits before checking the output file.
-- Windows can take a few dozen to a few hundred milliseconds to
-- register a freshly-written file in the filesystem metadata (antivirus
-- scan, write-back cache flush, NTFS metadata update). Without this
-- delay, utils.file_info() sometimes returns nil for a file that was
-- actually written correctly.
local POST_MERGE_VERIFY_DELAY = 0.5

-- Minimum size (bytes) for the output to be considered valid. 1 KB is
-- well above an empty / header-only MP4 and well below any realistic
-- capture clip, no matter how short.
local MIN_VALID_OUTPUT_BYTES = 1024

-- Free disk space on the drive that holds the recordings folder (bytes).
local GB = 1024 * 1024 * 1024
local DISK_REFUSE_BELOW = 2 * GB    -- do not start a recording below this
local DISK_WARN_BELOW   = 10 * GB   -- start, but warn while recording
local DISK_STOP_BELOW   = 1 * GB    -- stop a running recording when the estimate falls below this
local DISK_CHECK_EVERY  = 5         -- seconds between checks while recording

-- Recording paths. Everything lives in the folder chosen in Setup, exactly as chosen, or by
-- default in <working dir>\\_record (the name is defined once in paths.RECORD_DIR_NAME).
local function get_cwd()
    local dir = mp.get_property("working-directory")
    if dir and dir ~= "" then
        return dir
    end
    -- Fallback: the project root that the launcher passes as config-path.
    return (paths.root:gsub("/", "\\"))
end

local RECORD_BASE  = paths.custom_dir("records_dir.txt")   -- folder chosen in Setup, or nil
local RECORD_DIR   = RECORD_BASE or ((paths.root:gsub("/", "\\")) .. "\\" .. paths.RECORD_DIR_NAME)
local RECORD_VIDEO = RECORD_DIR .. "\\record.mkv"
local RECORD_AUDIO = RECORD_DIR .. "\\audio_temporal.wav"
-- stream-record takes a path relative to the working directory; with a folder chosen in
-- Setup it needs the full path.
local RECORD_VIDEO_REL = RECORD_BASE and RECORD_VIDEO or (paths.RECORD_DIR_NAME .. "\\record.mkv")

-- Recording settings (seconds, file-name date format) come from
-- user/record.dat through msc_paths, which also holds the defaults.
-- The audio device comes from the launcher (.bat): see paths.devices().

-- -------------------------------------------------------------------------
-- Utility functions
-- -------------------------------------------------------------------------
local function update_menu_state(state)
    is_recording = state
    mp.set_property_bool("user-data/is_recording", state)
end

local function set_processing_state(state)
    is_processing = state
    mp.set_property_bool("user-data/is_processing", state)
end

local function fmt_time(sec)
    sec = math.max(0, math.floor(sec or 0))
    local m = math.floor(sec / 60)
    local s = sec % 60
    return string.format("%02d:%02d", m, s)
end

local function stop_recording_osd()
    if record_osd_timer then
        record_osd_timer:kill()
        record_osd_timer = nil
    end
end

local function start_recording_osd(total)
    stop_recording_osd()
    record_start_time = mp.get_time()
    record_target_time = tonumber(total) or 0

    mp.set_property_number("user-data/record_target_seconds", record_target_time)
    mp.set_property_number("user-data/record_elapsed_seconds", 0)

    -- The clock only shows whole seconds, so everything below runs once per second
    -- (the timer just checks, at 4 Hz, whether the displayed text changed).
    local last_txt = nil
    record_osd_timer = mp.add_periodic_timer(0.25, function()
        if not is_recording then
            stop_recording_osd()
            return
        end

        local elapsed = mp.get_time() - record_start_time
        local total_now = record_target_time or 0

        if elapsed > total_now then
            elapsed = total_now
        end

        local label = osd.get("autocompress_recording_label")
        local txt = string.format("%s %s / %s", label, fmt_time(elapsed), fmt_time(total_now))
        if record_warning then txt = txt .. "   " .. record_warning end
        if txt == last_txt then return end   -- same second, same warning: nothing to redraw
        last_txt = txt

        mp.set_property_number("user-data/record_elapsed_seconds", elapsed)
        -- 1.5 s (not 1 s) so the text never disappears between two refreshes.
        osd_show_text(txt, "1500")
    end)
end

local function dir_exists(path)
    local info = utils.file_info(path)
    return info and info.is_dir
end

local function ensure_record_dir(path)
    if dir_exists(path) then
        return true
    end

    utils.subprocess({
        args = { "cmd", "/c", "mkdir", path },
        playback_only = false
    })

    return dir_exists(path)
end

-- Free bytes on the drive of `dir`, or nil when it cannot be read. "dir /-c" prints the
-- free space as the last number of its last line, without thousands separators and in
-- any Windows language.
local function free_bytes(dir)
    local res = utils.subprocess({
        args = { "cmd", "/c", "dir", "/-c", dir },
        playback_only = false,
    })
    if not res or res.status ~= 0 or not res.stdout then return nil end
    local last
    for line in res.stdout:gmatch("[^\r\n]+") do
        if line:match("%d") then last = line end
    end
    if not last then return nil end
    local digits
    for number in last:gmatch("%d+") do digits = number end
    return digits and tonumber(digits) or nil
end

local function human_bytes(n)
    if n >= GB then return string.format("%.1f GB", n / GB) end
    return string.format("%.0f MB", n / (1024 * 1024))
end

local function file_size(path)
    local info = utils.file_info(path)
    return (info and info.size) or 0
end

local function stop_disk_monitor()
    if disk_timer then
        disk_timer:kill()
        disk_timer = nil
    end
    disk_free_at_start = nil
    record_warning = nil
end

local function clean_temporals()
    os.remove(RECORD_AUDIO)
    os.remove(RECORD_VIDEO)
    mp.msg.verbose("Temporary files cleaned.")
end

local function kill_audio_ffmpeg()
    utils.subprocess({
        args = { "taskkill", "/IM", "ffmpeg.exe", "/F" },
        playback_only = false
    })
    utils.subprocess({
        args = { "taskkill", "/IM", "ffprobe.exe", "/F" },
        playback_only = false
    })
end

-- Non-blocking variant used during shutdown: we cannot wait for the
-- process to finish, so fire and forget.
local function kill_audio_ffmpeg_detached()
    utils.subprocess_detached({
        args = { "taskkill", "/IM", "ffmpeg.exe", "/F" }
    })
    utils.subprocess_detached({
        args = { "taskkill", "/IM", "ffprobe.exe", "/F" }
    })
end

-- File-name stamp: the date format comes from record.dat (set by Setup).
local function make_stamp()
    return os.date(paths.record().date_format)
end

local function get_output_path()
    return string.format("%s\\TC_%s.mp4", RECORD_DIR, make_stamp())
end

-- Encoder settings, shared by the normal merge, the orphan recovery and the emergency save.
--   * yuv420p + faststart: plays on any player, the browser and Discord. Without an explicit
--     pixel format, 4:2:2 capture input would give a 4:2:2 MP4 that many players refuse.
--   * Limited threads: the merge starts right after the recording stops, while the live view
--     is still running. Using every core would make the picture stutter.
local ENCODE_THREADS = math.max(2, math.floor((tonumber(os.getenv("NUMBER_OF_PROCESSORS")) or 4) / 2))
local ENCODE_ARGS = {
    "-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-pix_fmt", "yuv420p",
    "-threads", tostring(ENCODE_THREADS),
    "-c:a", "aac", "-b:a", "192k",
    "-movflags", "+faststart",
}

local function merge_args(video, audio, output, duration)
    local args = { "ffmpeg.exe", "-y", "-i", video, "-i", audio, "-map", "0:v", "-map", "1:a" }
    if duration then
        args[#args + 1] = "-t"
        args[#args + 1] = string.format("%.3f", duration)
    end
    for _, a in ipairs(ENCODE_ARGS) do args[#args + 1] = a end
    args[#args + 1] = output
    return args
end

-- Names of the files a crashed recording leaves behind after being renamed.
local function orphan_video(stamp) return RECORD_DIR .. "\\record_orphan_" .. stamp .. ".mkv" end
local function orphan_audio(stamp) return RECORD_DIR .. "\\audio_temporal_orphan_" .. stamp .. ".wav" end

-- Decide whether a finished ffmpeg run produced a valid output file.
-- Order of preference:
--   1. ffmpeg exited with code 0 -> definitely success.
--   2. The output file exists on disk with a plausible size -> success,
--      even if ffmpeg reported a non-zero exit code (this happens on
--      harmless warnings like DTS jitter, and the file is fine).
--   3. Otherwise -> failure.
--
-- Callers should invoke this after POST_MERGE_VERIFY_DELAY seconds to
-- give Windows time to register the file metadata.
local function merge_succeeded(result, output_path)
    if result and result.status == 0 then
        return true
    end
    local info = utils.file_info(output_path)
    if info and info.size and info.size >= MIN_VALID_OUTPUT_BYTES then
        mp.msg.warn(string.format(
            "Merge reported failure (status=%s) but output exists (%d bytes). Treating as success.",
            tostring(result and result.status), info.size))
        return true
    end
    if info then
        mp.msg.warn(string.format(
            "Merge output exists but is too small (%d bytes, need %d). Treating as failure.",
            info.size or 0, MIN_VALID_OUTPUT_BYTES))
    else
        mp.msg.warn("Merge output not found at: " .. output_path)
    end
    return false
end

-- -------------------------------------------------------------------------
-- Orphan detection helpers
-- -------------------------------------------------------------------------
-- Returns true only when a complete (video + audio) pair is present,
-- either in "fresh" form (record.mkv + audio_temporal.wav) or in
-- "renamed" form (record_orphan_<stamp>.mkv + audio_temporal_orphan_<stamp>.wav).
--
-- Lone files (video without audio, or audio without video) do NOT count
-- as pending orphans: there is nothing to recover from them, and
-- collect_orphans() will delete them on the next recovery pass. Keeping
-- them out of this check avoids blocking a new recording for a state
-- that the recovery cannot actually fix.
local function has_pending_orphans()
    -- Fresh pair: both halves present.
    local gv = utils.file_info(RECORD_VIDEO)
    local ga = utils.file_info(RECORD_AUDIO)
    if gv and ga and gv.size > 0 and ga.size > 0 then
        return true
    end

    -- Renamed pairs: both halves present for the same stamp.
    local files = utils.readdir(RECORD_DIR, "files")
    if files then
        local seen_v = {}
        local seen_a = {}
        for _, name in ipairs(files) do
            local stamp_v = name:match("^record_orphan_(.+)%.mkv$")
            if stamp_v then seen_v[stamp_v] = true end
            local stamp_a = name:match("^audio_temporal_orphan_(.+)%.wav$")
            if stamp_a then seen_a[stamp_a] = true end
        end
        for stamp, _ in pairs(seen_v) do
            if seen_a[stamp] then return true end
        end
    end

    return false
end

-- -------------------------------------------------------------------------
-- Finalize and merge (for a normal, just-finished recording)
-- -------------------------------------------------------------------------
local function finalize_and_merge(target_time)
    stop_recording_osd()
    osd_show_text("", "1")

    osd_show_msg("autocompress_processing", 3)

    mp.set_property("stream-record", "")

    local temp_audio = RECORD_AUDIO
    local abs_video = RECORD_VIDEO
    local output = get_output_path()
    local final_duration = tonumber(target_time) or paths.record().max_record_time

    set_processing_state(true)

    local finishing_label = osd.get("autocompress_finishing_label")
    osd_show_text(finishing_label, "6000")

    mp.add_timeout(finalize_delay_seconds, function()
        kill_audio_ffmpeg()

        mp.add_timeout(post_kill_delay_seconds, function()
            merge_async_id = mp.command_native_async({
                name = "subprocess",
                playback_only = false,
                args = merge_args(abs_video, temp_audio, output, final_duration)
            }, function(success, result, err)
                set_processing_state(false)

                mp.add_timeout(POST_MERGE_VERIFY_DELAY, function()
                    if merge_succeeded(result, output) then
                        local done_label = osd.get("autocompress_done_label")
                        osd_show_text(done_label, "2000")
                        mp.add_timeout(2, clean_temporals)
                    else
                        osd_show_msg("autocompress_merge_error", 3)
                        if err then
                            mp.msg.error("Merge error: " .. tostring(err))
                        end
                        if result and result.status then
                            mp.msg.error("Merge status: " .. tostring(result.status))
                        end
                    end
                end)
            end)
        end)
    end)
end

-- -------------------------------------------------------------------------
-- Stop recording
-- -------------------------------------------------------------------------
local function stop_recording()
    if not is_recording then
        return
    end

    update_menu_state(false)
    stop_recording_osd()
    stop_disk_monitor()

    if rec_timer then
        rec_timer:kill()
        rec_timer = nil
    end

    finalize_and_merge(record_target_time)
end

-- While recording, the free space is estimated from what has been written so far: the
-- video file plus the audio file, against the free space measured when it started. One
-- cheap file-size read every few seconds (no process is started).
local function start_disk_monitor(free)
    stop_disk_monitor()
    disk_free_at_start = free
    disk_timer = mp.add_periodic_timer(DISK_CHECK_EVERY, function()
        if not is_recording or not disk_free_at_start then return end
        local written = file_size(RECORD_VIDEO) + file_size(RECORD_AUDIO)
        if disk_free_at_start - written < DISK_STOP_BELOW then
            mp.msg.warn("Low disk space: stopping the recording")
            osd_show_msg("autocompress_disk_stop", 5)
            stop_recording()
        end
    end)
end

-- -------------------------------------------------------------------------
-- Toggle record (shared implementation)
-- -------------------------------------------------------------------------
local function do_toggle_record_inner()
    if is_processing and not is_recording then
        osd_show_msg("autocompress_wait_processing", 2)
        return
    end

    if not is_recording then
        if has_pending_orphans() then
            osd_show_msg("autocompress_orphans_pending", 4)
            return
        end

        -- The audio device is the one in the launcher (.bat). With none
        -- configured there is nothing to record the sound from: say so
        -- instead of trying a made-up device.
        local audio_device = paths.devices().audio_device
        if audio_device == "" then
            osd_show_msg("autocompress_no_device", 4)
            return
        end

        update_menu_state(true)

        local target_time = paths.record().max_record_time
        local capture_time = target_time + extra_capture_seconds

        if not ensure_record_dir(RECORD_DIR) then
            update_menu_state(false)
            osd_show_msg("autocompress_mkdir_fail", 3)
            return
        end

        -- Disk space: refuse when almost full, warn when low. If it cannot be read,
        -- record anyway.
        local free = free_bytes(RECORD_DIR)
        if free and free < DISK_REFUSE_BELOW then
            update_menu_state(false)
            osd_show_text(string.format(osd.get("autocompress_disk_low"), human_bytes(free)), 4)
            return
        end

        kill_audio_ffmpeg()

        audio_async_id = mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            args = {
                "ffmpeg.exe",
                "-y",
                "-t", string.format("%.3f", capture_time),
                "-f", "dshow",
                "-i", "audio=" .. audio_device,
                "-c:a", "pcm_s16le",
                RECORD_AUDIO
            }
        }, function(success, result, err)
            if result and result.status ~= 0 then
                mp.msg.error("Audio ffmpeg failed: " .. tostring(result.status))
                if err then
                    mp.msg.error("Audio error: " .. tostring(err))
                end
            end
        end)

        mp.set_property("stream-record", RECORD_VIDEO_REL)
        start_recording_osd(target_time)
        if free then
            start_disk_monitor(free)   -- (it clears any old warning: set ours afterwards)
            if free < DISK_WARN_BELOW then
                record_warning = "⚠ " .. string.format(osd.get("autocompress_disk_warn"), human_bytes(free))
            end
        end

        if rec_timer then
            rec_timer:kill()
            rec_timer = nil
        end

        rec_timer = mp.add_timeout(capture_time, stop_recording)
    else
        stop_recording()
    end
end

mp.register_script_message("toggle-record", function()
    if mp.get_property_number("osd-duration") == 0 then
        return
    end
    suppress_osd = false
    do_toggle_record_inner()
end)

mp.register_script_message("force-toggle-record", function()
    suppress_osd = (mp.get_property_number("osd-duration") == 0)
    do_toggle_record_inner()
end)

-- -------------------------------------------------------------------------
-- Quit protection
-- -------------------------------------------------------------------------
local function safe_quit()
    if is_recording or is_processing then
        osd_show_msg("autocompress_quit_blocked", 2)
        return
    end
    mp.commandv("quit")
end

mp.add_forced_key_binding("q",        "ac_quit_q",     safe_quit)
mp.add_forced_key_binding("Ctrl+q",   "ac_quit_ctrlq", safe_quit)
mp.add_forced_key_binding("CLOSE_WIN","ac_quit_close", safe_quit)

mp.register_event("shutdown", function()
    if not (is_recording or is_processing) then
        return
    end

    mp.msg.warn("Shutdown during recording/processing. Attempting emergency save.")

    pcall(function() mp.set_property("stream-record", "") end)
    kill_audio_ffmpeg_detached()

    local temp_audio = RECORD_AUDIO
    local abs_video = RECORD_VIDEO
    local output = get_output_path()

    local info_video = utils.file_info(abs_video)
    local info_audio = utils.file_info(temp_audio)

    if info_video and info_audio
       and info_video.size > 0 and info_audio.size > 0 then
        local function ps_quote(s) return "'" .. s:gsub("'", "''") .. "'" end

        local ps_cmd = string.format(
            "Start-Sleep -Seconds 2; " ..
            "if ((Test-Path %s) -and (Test-Path %s)) { " ..
            "& ffmpeg.exe -y -i %s -i %s -map 0:v -map 1:a " ..
            table.concat(ENCODE_ARGS, " ") .. " %s; " ..
            "if ($LASTEXITCODE -eq 0) { " ..
            "Remove-Item %s -Force -ErrorAction SilentlyContinue; " ..
            "Remove-Item %s -Force -ErrorAction SilentlyContinue } }",
            ps_quote(abs_video), ps_quote(temp_audio),
            ps_quote(abs_video), ps_quote(temp_audio),
            ps_quote(output),
            ps_quote(abs_video), ps_quote(temp_audio))

        utils.subprocess_detached({
            args = {
                "powershell.exe",
                "-NoProfile",
                "-WindowStyle", "Hidden",
                "-Command", ps_cmd
            }
        })

        osd_show_msg("autocompress_emergency_save", 3)
    else
        mp.msg.warn("Emergency save skipped: temp files missing or empty.")
    end
end)

-- -------------------------------------------------------------------------
-- Recovery of orphaned temp files on startup (silent)
-- -------------------------------------------------------------------------
-- Runs on every mpv launch with a media file loaded. Two categories:
--
--   1. "Fresh" orphans: record.mkv + audio_temporal.wav, left behind by
--      a hard crash (taskkill /F, power loss, OS crash). Renamed to
--      record_orphan_<stamp>.mkv / audio_temporal_orphan_<stamp>.wav
--      so a future recording cannot overwrite them.
--
--   2. "Renamed" orphans: record_orphan_*.mkv + audio_temporal_orphan_*.wav
--      left behind by a previous recovery that did not complete.
--
-- Silent operation: no OSD messages are shown for success or failure.
-- The user should not be interrupted by background housekeeping. Only
-- the log (mp.msg) records what happened, in case the user needs to
-- diagnose something.
--
-- Each complete pair gets exactly one merge attempt. If it fails, the
-- pair is deleted immediately along with any partial .mp4. Lone files
-- (a video without its audio, or an audio without its video) are
-- deleted outright: there is nothing to recover from them, and leaving
-- them around would accumulate indefinitely. _record/ always ends up
-- in a consistent state: it either contains pairs currently being
-- processed, or nothing.
--
-- Output naming uses get_output_path(), the same MSC_<date>_<time>.mp4
-- scheme as a normal recording, so a recovered file is indistinguish-
-- able from a fresh one.
--
-- Guard: skip when no media file is loaded (tool launcher hosts spin up
-- an mpv instance with no video and quit within ~1s).
local function collect_orphans()
    local queue = {}

    -- --- Fresh orphans: rename the pair if both halves are present ---
    local fresh_v = RECORD_VIDEO
    local fresh_a = RECORD_AUDIO
    local iv = utils.file_info(fresh_v)
    local ia = utils.file_info(fresh_a)

    if iv and ia and iv.size > 0 and ia.size > 0 then
        -- Complete pair: rename both halves and enqueue.
        local stamp = make_stamp()
        local rv = orphan_video(stamp)
        local ra = orphan_audio(stamp)
        if os.rename(fresh_v, rv) and os.rename(fresh_a, ra) then
            queue[#queue + 1] = { video = rv, audio = ra, stamp = stamp }
        else
            mp.msg.warn("Recovery: could not rename fresh orphan pair.")
        end
    else
        -- Any fresh half without its partner is unusable. Delete it so
        -- it does not stay on disk forever.
        if iv then
            mp.msg.warn("Recovery: deleting lone fresh video record.mkv")
            os.remove(fresh_v)
        end
        if ia then
            mp.msg.warn("Recovery: deleting lone fresh audio audio_temporal.wav")
            os.remove(fresh_a)
        end
    end

    -- --- Renamed orphans: process complete pairs, delete leftovers ---
    local files = utils.readdir(RECORD_DIR, "files")
    if files then
        local seen_v = {}
        local seen_a = {}

        for _, name in ipairs(files) do
            local stamp_v = name:match("^record_orphan_(.+)%.mkv$")
            if stamp_v then seen_v[stamp_v] = true end
            local stamp_a = name:match("^audio_temporal_orphan_(.+)%.wav$")
            if stamp_a then seen_a[stamp_a] = true end
        end

        -- Complete pairs: enqueue.
        for stamp, _ in pairs(seen_v) do
            if seen_a[stamp] then
                local rv = orphan_video(stamp)
                local ra = orphan_audio(stamp)
                local iv2 = utils.file_info(rv)
                local ia2 = utils.file_info(ra)
                if iv2 and ia2 and iv2.size > 0 and ia2.size > 0 then
                    queue[#queue + 1] = { video = rv, audio = ra, stamp = stamp }
                else
                    mp.msg.warn("Recovery: deleting incomplete orphan pair " .. stamp)
                    os.remove(rv)
                    os.remove(ra)
                end
            else
                -- Video without its audio partner: delete.
                mp.msg.warn("Recovery: deleting lone orphan video " .. stamp)
                os.remove(orphan_video(stamp))
            end
        end

        -- Audio without its video partner: delete.
        for stamp, _ in pairs(seen_a) do
            if not seen_v[stamp] then
                mp.msg.warn("Recovery: deleting lone orphan audio " .. stamp)
                os.remove(orphan_audio(stamp))
            end
        end
    end

    return queue
end

local function process_orphan_queue(queue, index)
    if index > #queue then
        mp.msg.info("Recovery: queue processed (" .. #queue .. " entries).")
        return
    end

    local entry = queue[index]
    local output = get_output_path()

    mp.msg.warn("Recovery: processing " .. entry.video)

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = merge_args(entry.video, entry.audio, output)
    }, function(success, result, err)
        mp.add_timeout(POST_MERGE_VERIFY_DELAY, function()
            if merge_succeeded(result, output) then
                os.remove(entry.video)
                os.remove(entry.audio)
                mp.msg.info("Recovery: merged to " .. output)
            else
                os.remove(output)
                os.remove(entry.video)
                os.remove(entry.audio)
                mp.msg.error("Recovery: merge failed for " .. entry.stamp .. ". Files deleted.")
                if err then mp.msg.error("Recovery error: " .. tostring(err)) end
                if result and result.status then
                    mp.msg.error("Recovery status: " .. tostring(result.status))
                end
            end

            process_orphan_queue(queue, index + 1)
        end)
    end)
end

local function recover_orphaned_recording(attempt)
    attempt = attempt or 1

    local path = mp.get_property("path")
    if not path or path == "" then
        if attempt <= 3 then
            mp.add_timeout(1.0, function() recover_orphaned_recording(attempt + 1) end)
        else
            mp.msg.info("Recovery skipped: no media file loaded after 3 retries.")
        end
        return
    end

    local queue = collect_orphans()
    if #queue == 0 then
        return
    end

    process_orphan_queue(queue, 1)
end

mp.add_timeout(2.0, function() recover_orphaned_recording(1) end)

update_menu_state(false)
set_processing_state(false)