-- check_version.lua - For TachyCapture - By TyRaS-SW
-- Check for latest MSC version. Reads script-opts from command line or mpv.conf.

local mp = require "mp"
local utils = require "mp.utils"
local msg = require "mp.msg"

-- -------------------------------------------------------------------------
-- Load osd_messages in secure mode
-- -------------------------------------------------------------------------
local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd()

-- 🔧 DURATION OF FINAL MESSAGE (in seconds)
local FINAL_MSG_DURATION = 4.0

-- Read script-opts for auto-check
local function get_script_opt(key)
    local script_opts = mp.get_property("options/script-opts") or ""
    for part in script_opts:gmatch("[^,]+") do
        local k, v = part:match("^(.-)=(.*)$")
        if k == key then
            return v
        end
    end
    return nil
end

local auto_check = tonumber(get_script_opt("msc_check_version_auto")) or 0

-- Online mpv.conf URL
local VERSION_URL = "https://raw.githubusercontent.com/TyRaS-SW/TachyCapture/main/mpv.conf"
-- Old repository name, used while the new one does not answer
local VERSION_URL_OLD = "https://raw.githubusercontent.com/TyRaS-SW/MPV-SW-Capture/main/mpv.conf"

-- Get script directory (for local mpv.conf)
local function get_script_dir()
    local info = debug.getinfo(1, "S")
    if info and info.source then
        local path = info.source:match("^@(.*)$")
        if path then
            path = path:gsub("\\", "/")
            local dir = path:match("^(.*)/[^/]+$")
            if dir then
                return dir
            end
        end
    end
    return nil
end

-- Extract version from mpv.conf content
local function get_version_from_conf(content)
    for line in content:gmatch("[^\r\n]+") do
        local version = line:match("^%s*#%s*v([%d.]+)%s*$")
        if version then
            return version
        end
    end
    return nil
end

-- Parse version string into a comparable number
local function parse_version(v)
    if not v then return 0 end
    local major, minor, patch = string.match(v, "v?(%d+)%.(%d+)%.?(%d*)")
    return (tonumber(major) or 0) * 10000 + (tonumber(minor) or 0) * 100 + (tonumber(patch) or 0)
end

-- Seconds to wait for the server before giving up (no internet / bad network).
local DOWNLOAD_TIMEOUT = 8

-- Downloads `url` without blocking mpv and without showing a command window.
-- callback(content) receives the text, or nil when it could not be downloaded
-- (no internet, DNS failure, timeout, HTTP error...).
local function download_content_async(url, callback)
    local args
    if mp.get_property_native("platform") == "windows" then
        args = {"powershell", "-NoProfile", "-Command",
            "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; " ..
            "(Invoke-WebRequest -Uri '" .. url .. "' -UseBasicParsing -TimeoutSec " ..
            DOWNLOAD_TIMEOUT .. ").Content"}
    else
        args = {"curl", "-s", "-f", "-m", tostring(DOWNLOAD_TIMEOUT), url}
    end

    local finished = false
    local handle
    local function finish(content)
        if finished then return end
        finished = true
        callback(content)
    end

    handle = mp.command_native_async({
        name = "subprocess",
        args = args,
        capture_stdout = true,
        capture_stderr = true,
        playback_only = false,
    }, function(success, res)
        if success and res and res.status == 0 and res.stdout and res.stdout ~= "" then
            finish(res.stdout)
        else
            finish(nil)
        end
    end)

    -- Safety net: if the process hangs past the timeout, stop it and report failure.
    mp.add_timeout(DOWNLOAD_TIMEOUT + 4, function()
        if not finished then
            if handle then mp.abort_async_command(handle) end
            finish(nil)
        end
    end)
end

local checking = false

local function report_error(err)
    local err_msg = tostring(err)
    osd.safe_osd_message("ERROR: " .. err_msg, FINAL_MSG_DURATION)
    msg.error("Version check error: " .. err_msg)
end

-- Compares the local and online versions and shows the result.
local function show_comparison(local_version_str, online_content)
    local online_version_str = get_version_from_conf(online_content)
    if not online_version_str then
        osd.show("checkversion_error_online_version", FINAL_MSG_DURATION)
        return
    end

    local local_ver = parse_version(local_version_str)
    local online_ver = parse_version(online_version_str)

    local msg_text
    if online_ver > local_ver then
        msg_text = string.format(osd.get("checkversion_new_version"), online_version_str, local_version_str)
        -- "# cleanbelow=X.Y.Z": older installations need a clean install
        local clean_below = online_content:match("#%s*cleanbelow%s*=%s*v?([%d.]+)")
        if clean_below and local_ver < parse_version(clean_below) then
            msg_text = osd.get("checkversion_important") .. " " .. msg_text
        end
    elseif online_ver == local_ver then
        msg_text = string.format(osd.get("checkversion_latest"), local_version_str)
    else
        msg_text = string.format(osd.get("checkversion_newer_local"), local_version_str, online_version_str)
    end
    osd.safe_osd_message(msg_text, FINAL_MSG_DURATION)
end

-- Main version check function
local function show_version_status()
    if checking then return end   -- a check is already running

    local success, err = pcall(function()
        osd.show("checkversion_checking")

        -- Get local mpv.conf path
        local script_dir = get_script_dir()
        if not script_dir then
            osd.show("checkversion_error_dir", FINAL_MSG_DURATION)
            return
        end

        local conf_path = script_dir .. "/../mpv.conf"
        local file = io.open(conf_path, "r")
        if not file then
            osd.show("checkversion_error_conf", FINAL_MSG_DURATION)
            return
        end
        local local_content = file:read("*all")
        file:close()

        local local_version_str = get_version_from_conf(local_content)
        if not local_version_str then
            osd.show("checkversion_error_local", FINAL_MSG_DURATION)
            return
        end

        osd.show("checkversion_checking_online")

        checking = true
        local function on_content(online_content)
            checking = false
            if not online_content or online_content == "" then
                -- No internet, no DNS, timeout or server unreachable.
                osd.show("checkversion_error_online", FINAL_MSG_DURATION)
                return
            end
            local ok2, err2 = pcall(show_comparison, local_version_str, online_content)
            if not ok2 then report_error(err2) end
        end
        download_content_async(VERSION_URL, function(content)
            if content and content:match("#%s*v%d+%.%d+%.%d+") then
                on_content(content)
            else
                download_content_async(VERSION_URL_OLD, on_content)
            end
        end)
    end)

    if not success then
        checking = false
        report_error(err)
    end
end

-- Register script-message for menu integration
mp.register_script_message("check-version", function()
    show_version_status()
end)

-- Auto-check on startup if enabled
if auto_check == 1 then
    mp.add_timeout(1.5, function()
        show_version_status()
    end)
end