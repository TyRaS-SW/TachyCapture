-- support_report.lua - For TachyCapture - By TyRaS-SW
-- "Create Support Report": writes a text file with what is needed to find a problem
-- (versions, system, GPU, capture settings, shaders, last diagnostics) so the user can
-- share it when asking for help.
--
--   * Only runs when the user asks for it (menu entry or CTRL+F12). Never automatic.
--   * Nothing is sent anywhere. The report opens in Notepad to be reviewed, and it is the
--     user who decides whether to share it.
--   * No personal data: the Windows user name, the computer name and the profile paths are
--     removed. Capture devices appear with the model name Windows gives them.
--
-- Script message:  create-support-report
-- Output:          _reports\MSC_report_<date>.txt (next to the program)

local mp = require "mp"
local msg = require "mp.msg"
local utils = require "mp.utils"

if mp.get_opt("skip") == "1" then return end

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd({
    support_creating = "Creating the support report...",
    support_done     = "Support report created. Review it before sharing it",
    support_failed   = "Could not create the support report",
})

local MAX_LOG_LINES = 120

local function root_win()
    return (paths.root:gsub("/", "\\"))
end

-- At most this many bytes are read from a file: msc_debug_log.txt can grow large and only
-- its last lines are needed, so the whole file is never loaded.
local MAX_READ_BYTES = 256 * 1024

-- First `n` or last `n` lines of a text file (nil when it does not exist).
local function read_lines(path, n, from_end)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text, partial
    if from_end then
        local size = f:seek("end") or 0
        local start = math.max(0, size - MAX_READ_BYTES)
        f:seek("set", start)
        text = f:read("*a") or ""
        partial = start > 0          -- the first line may be cut in half
    else
        text = f:read(MAX_READ_BYTES) or ""
    end
    f:close()

    local all = {}
    if text ~= "" then
        if text:sub(-1) ~= "\n" then text = text .. "\n" end
        for line in text:gmatch("(.-)\n") do
            all[#all + 1] = (line:gsub("\r$", ""))
        end
        if partial and #all > 0 then table.remove(all, 1) end
    end
    local out = {}
    local first, last = 1, math.min(n, #all)
    if from_end then first, last = math.max(1, #all - n + 1), #all end
    for i = first, last do out[#out + 1] = all[i] end
    return out
end

local function prop(name)
    local v = mp.get_property(name)
    if v == nil or v == "" then return "n/a" end
    return v
end

-- ---------------------------------------------------------------------------
-- mpv side
-- ---------------------------------------------------------------------------
local function collect_mpv()
    local L = {}
    local function add(label, value) L[#L + 1] = string.format("%-14s: %s", label, tostring(value)) end

    L[#L + 1] = "== MPV =="
    add("mpv", prop("mpv-version"))
    add("ffmpeg", prop("ffmpeg-version"))
    add("platform", prop("platform"))
    add("vo / api", prop("current-vo") .. " / " .. prop("gpu-api") .. " / " .. prop("current-gpu-context"))
    add("hwdec", prop("hwdec-current"))
    add("osd size", prop("osd-width") .. "x" .. prop("osd-height"))
    add("display fps", prop("display-fps"))
    add("window-scale", prop("window-scale"))
    add("fullscreen", prop("fullscreen"))
    L[#L + 1] = ""

    L[#L + 1] = "== VIDEO INPUT =="
    add("signal", prop("video-params/w") .. "x" .. prop("video-params/h") ..
        " @ " .. prop("estimated-vf-fps") .. " fps")
    add("pixel format", prop("video-params/pixelformat"))
    add("range / matrix", prop("video-params/colorlevels") .. " / " .. prop("video-params/colormatrix"))
    add("primaries/gamma", prop("video-params/primaries") .. " / " .. prop("video-params/gamma"))
    add("output", prop("video-out-params/w") .. "x" .. prop("video-out-params/h"))
    add("frames", string.format("dropped %s, decoder-dropped %s, late %s, missed %s",
        prop("frame-drop-count"), prop("decoder-frame-drop-count"),
        prop("vo-delayed-frame-count"), prop("vo-missed-frame-count")))
    L[#L + 1] = ""

    L[#L + 1] = "== VIDEO OPTIONS =="
    for _, name in ipairs({ "gamut-mapping-mode", "cscale", "scale", "dscale", "tone-mapping",
                            "target-colorspace-hint", "video-sync", "interpolation", "deband",
                            "screenshot-format", "vf" }) do
        add(name, prop(name))
    end
    local shaders = mp.get_property_native("glsl-shaders")
    if type(shaders) == "table" and #shaders > 0 then
        L[#L + 1] = string.format("glsl-shaders  : %d", #shaders)
        for _, s in ipairs(shaders) do
            L[#L + 1] = "    " .. tostring(s):match("[^/\\]+$")
        end
    else
        L[#L + 1] = "glsl-shaders  : none"
    end
    L[#L + 1] = ""

    L[#L + 1] = "== CAPTURE SETUP =="
    local dev = paths.devices(true)
    add("video device", dev.video_device ~= "" and dev.video_device or "(not set)")
    add("audio device", dev.audio_device ~= "" and dev.audio_device or "(not set)")
    local versions = read_lines(root_win() .. "\\data\\.installed-versions.json", 20)
    if versions then
        L[#L + 1] = "installed      :"
        for _, line in ipairs(versions) do L[#L + 1] = "    " .. line end
    end
    L[#L + 1] = ""

    L[#L + 1] = "== SETTINGS (user\\menu) =="
    local files = utils.readdir(root_win() .. "\\user\\menu", "files") or {}
    table.sort(files)
    for _, name in ipairs(files) do
        if name:lower():match("%.txt$") then
            local content = read_lines(root_win() .. "\\user\\menu\\" .. name, 1)
            add(name, (content and content[1] or ""):sub(1, 80))
        end
    end
    L[#L + 1] = ""

    local scripts = mp.get_property_native("script-names")
    if type(scripts) == "table" then
        L[#L + 1] = "== SCRIPTS =="
        L[#L + 1] = table.concat(scripts, ", ")
        L[#L + 1] = ""
    end

    local debug_log = read_lines(root_win() .. "\\msc_debug_log.txt", MAX_LOG_LINES, true)
    if debug_log then
        L[#L + 1] = "== LAST msc_debug_log.txt =="
        for _, line in ipairs(debug_log) do L[#L + 1] = line end
        L[#L + 1] = ""
    end

    -- Latest Capture Card Check report, if the tool has been used.
    local dir = root_win() .. "\\user\\tools\\results"
    local names = utils.readdir(dir, "files") or {}
    local newest, newest_time = nil, -1
    for _, name in ipairs(names) do
        if name:lower():match("%.txt$") then
            local info = utils.file_info(dir .. "\\" .. name)
            if info and info.mtime and info.mtime > newest_time then newest, newest_time = name, info.mtime end
        end
    end
    if newest then
        local report = read_lines(dir .. "\\" .. newest, MAX_LOG_LINES)
        if report then
            L[#L + 1] = "== LAST CAPTURE CARD CHECK REPORT (" .. newest .. ") =="
            for _, line in ipairs(report) do L[#L + 1] = line end
            L[#L + 1] = ""
        end
    end
    return L
end

-- ---------------------------------------------------------------------------
-- Privacy: remove the user name, the computer name and profile paths
-- ---------------------------------------------------------------------------
local function sanitize(text, user, computer)
    text = text:gsub("([Uu][Ss][Ee][Rr][Ss][\\/])([^\\/%s\"'<>|]+)", "%1<user>")
    if user and #user >= 3 then text = paths.replace_plain(text, user, "<user>") end
    if computer and #computer >= 4 then text = paths.replace_plain(text, computer, "<computer>") end
    return text
end

-- ---------------------------------------------------------------------------
-- Entry point
-- ---------------------------------------------------------------------------
local busy = false

local function write_report(system_text)
    local user, computer = nil, nil
    local system_lines = {}
    for line in (system_text or ""):gmatch("[^\r\n]+") do
        local u, c = line:match("^##IDENT|([^|]*)|(.*)$")
        if u then
            user, computer = u, c
        else
            system_lines[#system_lines + 1] = line
        end
    end

    local out = {
        "TachyCapture - support report",
        "Created: " .. os.date("%Y-%m-%d %H:%M:%S"),
        "",
        "This report contains NO personal data: the Windows user name, the computer name",
        "and the profile paths are removed. Nothing has been sent anywhere. Review it, and",
        "share it only if you want to.",
        "",
    }
    for _, line in ipairs(system_lines) do out[#out + 1] = line end
    out[#out + 1] = ""
    for _, line in ipairs(collect_mpv()) do out[#out + 1] = line end

    local text = sanitize(table.concat(out, "\r\n") .. "\r\n", user, computer)

    local dir = root_win() .. "\\_reports"
    local info = utils.file_info(dir)
    if not (info and info.is_dir) then
        mp.command_native({ name = "subprocess", playback_only = false, args = { "cmd", "/c", "mkdir", dir } })
    end
    local path = dir .. "\\MSC_report_" .. os.date("%Y%m%d_%H%M%S") .. ".txt"
    local f = io.open(path, "wb")
    if not f then
        msg.warn("[support_report] cannot write " .. path)
        osd.show("support_failed")
        return
    end
    f:write(text)
    f:close()

    osd.show("support_done")
    mp.command_native({ name = "subprocess", playback_only = false, detach = true,
        args = { "notepad.exe", path } })
end

mp.register_script_message("create-support-report", function()
    if busy then return end
    busy = true
    osd.show("support_creating")
    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        args = { "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", paths.root .. "/data/modules/support_info.ps1" },
    }, function(success, res)
        -- If the system part fails, the report is still useful with the mpv part.
        local ok, err = pcall(write_report, (success and res and res.stdout) or "")
        if not ok then
            msg.error("[support_report] " .. tostring(err))
            osd.show("support_failed")
        end
        busy = false
    end)
end)
