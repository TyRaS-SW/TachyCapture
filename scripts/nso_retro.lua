-- NSO Retro MPV by TyRaS-SW
-- GPU bezel (overlay-add) with the old CPU/lavfi bezel as fallback, plus the
-- ORIGIN simplified shapes/OSD behavior.

local mp = require "mp"
local msg = require "mp.msg"
local utils = require "mp.utils"

-- -------------------------------------------------------------------------
-- OSD Messages Loading
-- -------------------------------------------------------------------------
local function get_script_path()
    local info = debug.getinfo(1, "S")
    if not info or not info.source then return "" end
    local dir = info.source:match("@?(.*[/\\])")
    if not dir then return "" end
    return dir:gsub("\\", "/")
end

local script_dir = get_script_path()

local paths = dofile((mp.get_property("config-path") or "."):gsub("\\", "/") .. "/data/modules/msc_paths.lua")
local osd = paths.osd({
    nsoretro_no_bezel = "Select a bezel first.",
    nsoretro_fill_on  = "Fit Full 16:9 to Bezel: ON",
    nsoretro_fill_off = "Fit Full 16:9 to Bezel: OFF",
    nsoretro_reset    = "Bezel Fit: Reset",
    nsoretro_no_crop       = "Select a crop first.",
    nsoretro_crop_fill_on  = "Fit Full 16:9 to Crop: ON",
    nsoretro_crop_fill_off = "Fit Full 16:9 to Crop: OFF",
})

local OSD_FALLBACK = {
    nsoretro_stretch_blocked = "Stretch Window disabled while bezel is active",
    nsoretro_gpu_unavailable = "NSO Retro: GPU bezel unavailable (%s). Using the CPU bezel.",
    nsoretro_hole_failed     = "NSO Retro: bezel hole failed (%s)",
    nsoretro_ps1_missing     = "NSO Retro: bezel_to_bgra.ps1 not found (put it in the data/modules folder). Using the CPU bezel.",
    nsoretro_crop_invalid    = "NSO Retro: invalid crop values (%s)",
}

local function osd_text(key)
    local text = osd.get(key)
    if text == nil or text == key then text = OSD_FALLBACK[key] or key end
    return (text:gsub("\\n", "\n"))
end

local function osd_fmt(key, duration, ...)
    local text = osd_text(key)
    if select('#', ...) > 0 then
        local ok_fmt, res = pcall(string.format, text, ...)
        if ok_fmt then text = res end
    end
    local ms = mp.get_property_number("osd-duration") or 1000
    if ms == 0 then return end
    mp.osd_message(text, duration or (ms / 1000))
end

-- -------------------------------------------------------------------------
-- Temp Directory Resolution
-- -------------------------------------------------------------------------
local function system_temp()
    local t = os.getenv("TEMP") or os.getenv("TMP") or "/tmp"
    return (t:gsub("\\", "/"))
end

local function resolve_temp_dir()
    local ok, root = pcall(mp.command_native, { "expand-path", "~~exe_dir/" })
    
    -- Fallback: derive root from script_dir if exe_dir fails.
    if not ok or type(root) ~= "string" or root == "" or not utils.file_info(root) then
        root = script_dir:gsub("\\", "/")
        root = root:match("^(.*)/scripts/$") or root:gsub("/scripts/$", "")
    end
    
    if not root or root == "" then return system_temp() end
    
    root = root:gsub("\\", "/"):gsub("/+$", "")
    local dir = root .. "/portable_config/temp/mpv"

    local info = utils.file_info(dir)
    if not (info and info.is_dir) then
        local args
        if mp.get_property("platform") == "windows" then
            args = { "cmd", "/d", "/c", "mkdir", (dir:gsub("/", "\\")) }
        else
            args = { "mkdir", "-p", dir }
        end
        mp.command_native({
            name = "subprocess", playback_only = false,
            capture_stdout = true, capture_stderr = true, args = args,
        })
        info = utils.file_info(dir)
    end
    if not (info and info.is_dir) then return system_temp() end

    local probe = dir .. "/.write_test"
    local f = io.open(probe, "w")
    if not f then return system_temp() end
    f:close()
    os.remove(probe)
    return dir
end

local temp_dir = resolve_temp_dir()

-- -------------------------------------------------------------------------
-- Constants & State
-- -------------------------------------------------------------------------
-- Active crop spec. Crops are no longer hardcoded: every crop (NSO and personal)
-- comes from menu.conf through the "toggle-crop" script-message.
-- { id = "crop1", filter = "crop=W:H[:X:Y]" }  (numbers are in a 1920x1080 base)
local current_crop = nil

local shape_paths = {
    FRM1 = "shaders/shapes/crt-curvature-only.glsl",
    FRM2 = "shaders/shapes/crt-curvature-onlyE.glsl",
    FRM3 = "shaders/shapes/crt-widebarrel.glsl",
    FRM4 = "shaders/shapes/crt-widebarrelE.glsl",
    FRM5 = "shaders/shapes/crt-supercurvature.glsl",
    FRM6 = "shaders/shapes/rounded-corners.glsl",
    FRM7 = "shaders/shapes/crt-curvature-rounded.glsl",
    FRM8 = "shaders/shapes/tilted-crt.glsl",
    FRM9 = "shaders/shapes/tilted-crt_inv.glsl",
    FRM10 = "shaders/shapes/pinball-perspective.glsl",
    FRMO_1 = "shaders/shapes/inward-keystone-bottom.glsl"
}

local active_crop = ""
local active_bezel = nil
local active_shape = "none"
local syncing_glsl = false
local bezel_apply_serial = 0
local bezel_sync_timer = nil
local glsl_resync_timer = nil
local fill_bezel_enabled = false
local fill_crop_enabled  = false

local BEZEL_DEBUG      = false
local BEZEL_BUILD      = "build-H-menufit3"
local BEZEL_FIT_MODE   = "stretch"
local BEZEL_USE_GPU    = true
local BEZEL_OSD_INSIDE = true
local BEZEL_OVERLAY_ID = 47
local BEZEL_CACHE_MAX  = 6
-- Bitmap widths we ever generate. The window size no longer decides the file,
-- only the smallest tier that covers it, so resizing does not spawn new files.
local BEZEL_TIERS      = { 640, 960, 1280, 1920 }
-- Overlay slots (BEZEL_OVERLAY_ID .. +BEZEL_STRIPS-1): 1 normally, up to 4 while
-- the menu is open (bezel split around the menu rect, same file, zero copies).
local BEZEL_STRIPS     = 4
local BEZEL_HDR_WHITE_NITS = 203
-- Draw the bezel as strips around its transparent hole instead of one full-window
-- bitmap: the overlay pass then shades only the frame, not the (empty) video area.
-- Runtime test: script-message nsoretro-hole-test [on|off]
local BEZEL_SKIP_HOLE  = true
-- Bitmap rows by which the left/right strips overlap the top/bottom strips (hides the
-- faint line a strip edge leaves when strips are scaled). Used for the bezel hole
-- skip AND for the menu hole.
local BEZEL_STRIP_OVERLAP = 2
-- Window pixels by which the bezel strips overlap the menu on each side while the
-- menu is open. msc_overlay.lua publishes menu_rect as its border rectangle rounded
-- outward, so 0 is exact. Raise a side only if a thin line of video still shows there.
local BEZEL_MENU_INSET = { l = 0, t = 0, r = 0, b = 0 }
-- Geometry of the menu strips, logged once per change (console) to compare with a capture.
local menu_dbg, menu_dbg_last = {}, ""

local hdr_active = false
local shield_geom = nil
local shield_written = nil
local shield_disabled = false -- test only: script-message nsoretro-shield-test [on|off]

local bezel_mode = nil
local gpu_failed = false
local gpu_canvas_w, gpu_canvas_h = nil, nil
local gpu_src = nil
local gpu_bitmap = nil
local gpu_busy = false
local gpu_timer = nil
local gpu_saved = nil
local gpu_display = nil
local gpu_cache = {}
local gpu_menu_open = false
local gpu_placed_menu = nil -- menu state of the layout actually drawn (true = strips around the menu hole)
-- Two banks of overlay slots (make-before-break): a new strip layout is drawn in
-- the idle bank first and the old bank is removed only afterwards, so the bezel
-- never has a moment with a strip missing or moved (video showing through).
local gpu_bank, gpu_draw_bank = 0, 0
local gpu_cover_on = false -- solid panel-coloured rectangle hiding the bezel swap while the menu opens
local COVER_ID = BEZEL_OVERLAY_ID + 2 * BEZEL_STRIPS -- above both strip banks
mp.set_property("user-data/nso_retro_alive", "yes") -- msc_overlay uses this to know the prepare/ready handshake is available
local COVER_HOLD = 0.12       -- seconds the cover stays after the panel is requested
local READY_DELAY = 0         -- seconds between the bezel swap and the "ready" answer: lets mpv render the new strips
                              -- (and the cover) BEFORE the panel is drawn, so the old bezel never clips the panel.
                              -- Set to 0 to restore the old behaviour.
local gpu_settling = false
local gpu_settle_timer = nil

local current_bezel_image = nil
local current_bezel_id = nil
local current_bezel_x = nil
local current_bezel_y = nil
local current_bezel_w = nil
local current_bezel_h = nil

-- -------------------------------------------------------------------------
-- Display Lock (Disable Stretch Window)
-- -------------------------------------------------------------------------
local display_locked = false
local display_lock_values = {}

local DISPLAY_PROPS = {
    aspect = "video-aspect-override",
    zoom = "video-zoom",
    scalex = "video-scale-x",
    scaley = "video-scale-y",
    panx = "video-pan-x",
    pany = "video-pan-y",
    omx = "osd-margin-x",
    omy = "osd-margin-y",
}

local function lock_display()
    if display_locked then return end
    display_lock_values = {
        aspect = mp.get_property_number("video-aspect-override") or -1,
        zoom = mp.get_property_number("video-zoom") or 0,
        scalex = mp.get_property_number("video-scale-x") or 1,
        scaley = mp.get_property_number("video-scale-y") or 1,
        panx = mp.get_property_number("video-pan-x") or 0,
        pany = mp.get_property_number("video-pan-y") or 0,
    }
    display_locked = true
end

local function unlock_display()
    display_locked = false
    display_lock_values = {}
end

local function watch_display_lock(prop, key)
    mp.observe_property(prop, "number", function(_, val)
        if not display_locked or val == nil then return end
        local saved = display_lock_values[key]
        if saved == nil then return end
        if math.abs(val - saved) > 0.001 then
            mp.set_property_number(prop, saved)
            osd_fmt("nsoretro_stretch_blocked", 2)
        end
    end)
end

watch_display_lock("video-aspect-override", "aspect")
watch_display_lock("video-zoom", "zoom")
watch_display_lock("video-scale-x", "scalex")
watch_display_lock("video-scale-y", "scaley")
watch_display_lock("video-pan-x", "panx")
watch_display_lock("video-pan-y", "pany")

-- -------------------------------------------------------------------------
-- Helpers
-- -------------------------------------------------------------------------
local function split_shader_list_native(v)
    if type(v) == "table" then
        local out = {}
        for _, s in ipairs(v) do
            if s and s ~= "" then table.insert(out, tostring(s)) end
        end
        return out
    end
    if not v or v == "" then return {} end
    local out = {}
    for part in string.gmatch(tostring(v), "([^;]+)") do
        table.insert(out, part)
    end
    return out
end

local function path_is_shape(path)
    for _, shape_path in pairs(shape_paths) do
        if tostring(path) == shape_path then return true end
    end
    return false
end

local function current_shape_path()
    if active_shape ~= "none" and shape_paths[active_shape] then
        return shape_paths[active_shape]
    end
    return nil
end

local function shield_variant()
    if bezel_mode == "gpu" then return "gpu" end
    return hdr_active and "hdr" or "sdr"
end

local function shield_path_for(id, variant)
    return temp_dir .. "/protect_" .. (id or "default") .. "_" .. variant .. ".glsl"
end

local function get_shield_path()
    return shield_path_for(active_bezel, shield_variant())
end

local function remove_shield_files(id)
    if not id then return end
    os.remove(shield_path_for(id, "gpu"))
    os.remove(shield_path_for(id, "sdr"))
    os.remove(shield_path_for(id, "hdr"))
end

local function f6(n)
    return (string.format("%.6f", n):gsub(",", "."))
end

local function build_blackout_code(box)
    local cond = string.format("uv.x < %s || uv.x > %s || uv.y < %s || uv.y > %s",
        f6(box.x0), f6(box.x1), f6(box.y0), f6(box.y1))
    return table.concat({
        "//!HOOK MAINPRESUB\n//!DESC NSO shield (blackout)\n//!BIND HOOKED\n//!COMPONENTS 4\n",
        "vec4 hook() {\nvec2 uv = HOOKED_pos;\nif (", cond, ") {\nreturn vec4(0.0, 0.0, 0.0, 1.0);\n}\nreturn HOOKED_texOff(0.0);\n}\n",
    })
end

local HDR_HELPERS = [[
vec3 srgb_to_linear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 linear_to_pq(vec3 nits) {
    vec3 y = clamp(nits / 10000.0, 0.0, 1.0);
    vec3 p = pow(y, vec3(0.1593017578125));
    return pow((0.8359375 + 18.8515625 * p) / (1.0 + 18.6875 * p), vec3(78.84375));
}
vec3 bezel_sdr_to_hdr(vec3 c) {
    const mat3 BT709_TO_BT2020 = mat3(
        0.627404, 0.069097, 0.016391,
        0.329283, 0.919540, 0.088013,
        0.043313, 0.011362, 0.895595);
    vec3 lin = srgb_to_linear(clamp(c, 0.0, 1.0));
    return linear_to_pq(BT709_TO_BT2020 * lin * %s);
}
]]

local function build_shield_code(box, variant)
    if variant == "gpu" then return build_blackout_code(box) end
    local hdr = (variant == "hdr")

    local cond = string.format("uv.x < %s || uv.x > %s || uv.y < %s || uv.y > %s",
        f6(box.x0), f6(box.x1), f6(box.y0), f6(box.y1))

    local helpers, restore = "", "return CLEAN_FRAME_tex(uv);"
    if hdr then
        helpers = HDR_HELPERS:format(f6(BEZEL_HDR_WHITE_NITS))
        restore = "vec4 c = CLEAN_FRAME_tex(uv); return vec4(bezel_sdr_to_hdr(c.rgb), c.a);"
    end

    return table.concat({
        "//!HOOK MAINPRESUB\n//!DESC NSO shield (copy)\n//!BIND HOOKED\n//!SAVE CLEAN_FRAME\n//!COMPONENTS 4\n",
        "vec4 hook() { return HOOKED_texOff(0.0); }\n\n",
        "//!HOOK MAINPRESUB\n//!DESC NSO shield (blackout)\n//!BIND HOOKED\n//!COMPONENTS 4\n",
        "vec4 hook() {\nvec2 uv = HOOKED_pos;\nif (", cond, ") {\nreturn vec4(0.0, 0.0, 0.0, 1.0);\n}\nreturn HOOKED_texOff(0.0);\n}\n\n",
        "//!HOOK OUTPUT\n//!DESC NSO shield (restore)\n//!BIND HOOKED\n//!BIND CLEAN_FRAME\n//!COMPONENTS 4\n",
        helpers,
        "vec4 hook() {\nvec2 uv = HOOKED_pos;\nif (", cond, ") {\n", restore, "\n}\nreturn HOOKED_texOff(0.0);\n}\n",
    })
end

local function ensure_shield_file()
    if not active_bezel or not shield_geom then return false end
    local path = get_shield_path()
    if shield_written == path then return true end

    local f = io.open(path, "w")
    if not f then
        msg.warn("[nso_retro] Could not write shield shader: " .. path)
        return false
    end
    f:write(build_shield_code(shield_geom, shield_variant()))
    f:close()
    shield_written = path
    return true
end

local function update_shape_property()
    mp.set_property_native("user-data/active_shape", active_shape)
end

local function lists_equal(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if tostring(a[i]) ~= tostring(b[i]) then return false end
    end
    return true
end

local function build_stack(list)
    local clean = {}
    local scaler = {}
    for _, s in ipairs(list) do
        local str = tostring(s)
        -- The GPU scaler (msc_scale_) is preserved and goes first.
        if str:find("msc_scale_") then
            table.insert(scaler, str)
        elseif not str:find("protect_") and not path_is_shape(str) then
            table.insert(clean, str)
        end
    end

    local shape_path = current_shape_path()
    local final = {}
    for _, s in ipairs(scaler) do table.insert(final, s) end

    local needs_shield = false
    if active_bezel and shield_geom and not shield_disabled then
        if bezel_mode == "gpu" then
            needs_shield = (not fill_bezel_enabled) and (shape_path ~= nil or #clean > 0)
        else
            needs_shield = hdr_active or shape_path ~= nil or #clean > 0
        end
    end
    if needs_shield and ensure_shield_file() then
        table.insert(final, get_shield_path())
    end
    -- Process the clean shaders (RPMSC5x) on the flat image first
    for _, s in ipairs(clean) do table.insert(final, s) end
    -- Apply the shape (curvature) LAST so it distorts the already upscaled image
    if shape_path then table.insert(final, shape_path) end
    return final
end

local function sync_glsl_stack(force)
    if syncing_glsl then return end
    syncing_glsl = true

    local current = split_shader_list_native(mp.get_property_native("glsl-shaders", {}) or {})
    local final = build_stack(current)

    local has_shield = false
    for _, v in ipairs(final) do
        if tostring(v):find("protect_") then has_shield = true break end
    end
    if (force and has_shield) or not lists_equal(current, final) then
        mp.set_property_native("glsl-shaders", final)
    end
    update_shape_property()
    syncing_glsl = false
end

local function toggle_shape(id)
    if not shape_paths[id] and id ~= "none" then return end
    if active_shape == id then active_shape = "none" else active_shape = id end
    sync_glsl_stack()
end

local function clear_shapes()
    active_shape = "none"
    sync_glsl_stack()
end

mp.register_script_message("nsoretro-shield-test", function(v)
    if v == "off" then shield_disabled = true
    elseif v == "on" then shield_disabled = false
    else shield_disabled = not shield_disabled end
    sync_glsl_stack(true)
    mp.osd_message("NSO shield: " .. (shield_disabled and "OFF (test)" or "ON"), 2)
end)

mp.register_script_message("toggle-addon-shader", toggle_shape)
mp.register_script_message("clear-addon-shaders", clear_shapes)

-- -------------------------------------------------------------------------
-- Crop Helpers
-- -------------------------------------------------------------------------
local function parse_crop_filter(filter_str)
    local args = filter_str:match("^crop=(.+)$")
    if not args then return nil end

    local parts = {}
    for p in args:gmatch("[^:]+") do table.insert(parts, p) end

    local has_expression = false
    for _, p in ipairs(parts) do
        if p:match("[%*%+%-%/a-zA-Z]") then
            has_expression = true
            break
        end
    end

    if has_expression then
        return { name = "lavfi", params = { graph = "crop=" .. args } }
    end

    local w, h = tonumber(parts[1]), tonumber(parts[2])
    local x, y = tonumber(parts[3]), tonumber(parts[4])

    if w and h then
        local expr = string.format(
            "crop=iw*%d/1920:ih*%d/1080%s%s",
            w, h,
            x and string.format(":iw*%d/1920", x) or "",
            y and string.format(":ih*%d/1080", y) or ""
        )
        return { name = "lavfi", params = { graph = expr } }
    end

    return { name = "lavfi", params = { graph = "crop=" .. args } }
end

local function eval_simple_expr(expr, base_w, base_h)
    local s = tostring(expr):gsub("ih", tostring(base_h)):gsub("iw", tostring(base_w))
    local fn = load("return " .. s)
    if not fn then return nil end
    local ok, result = pcall(fn)
    if ok and type(result) == "number" then
        return math.floor(result)
    end
    return nil
end

local function crop_rect_string(c)
    if not c then return "" end
    local args = c.filter:match("^crop=(.+)$")
    if not args then return "" end

    local parts = {}
    for p in args:gmatch("[^:]+") do table.insert(parts, p) end

    local function val(s, base_w, base_h)
        if not s then return nil end
        return tonumber(s) or eval_simple_expr(s, base_w, base_h)
    end

    local W = val(parts[1], 1920, 1080)
    local H = val(parts[2], 1920, 1080)
    if not W or not H or W < 1 or H < 1 then return "" end
    local X = val(parts[3], 1920, 1080) or math.floor((1920 - W) / 2)
    local Y = val(parts[4], 1920, 1080) or math.floor((1080 - H) / 2)

    return table.concat({ f6(X / 1920), f6(Y / 1080), f6(W / 1920), f6(H / 1080) }, "|")
end

local function get_video_size()
    local vf = mp.get_property_native("vf", {})
    for _, f in ipairs(vf) do
        if f.label == "msc_scale" and f.params and f.params.graph then
            local w, h = f.params.graph:match("scale=(%d+):(%d+)")
            if w and h then return tonumber(w), tonumber(h) end
        end
    end
    
    local vw = mp.get_property_number("width") or mp.get_property_number("video-params/w") or 1920
    local vh = mp.get_property_number("height") or mp.get_property_number("video-params/h") or 1080
    if vw <= 0 then vw = 1920 end
    if vh <= 0 then vh = 1080 end
    return math.max(1, vw), math.max(1, vh)
end

local function get_crop_filter(c, use_fit)
    if not c then return nil end
    local filter_str = c.filter
    local args = filter_str:match("^crop=(.+)$")
    if not args then return nil end

    if not use_fit then
        return parse_crop_filter(filter_str)
    end

    local parts = {}
    for p in args:gmatch("[^:]+") do table.insert(parts, p) end
    local w_str, h_str = parts[1], parts[2]
    local x_str, y_str = parts[3], parts[4]
    if not w_str or not h_str then return nil end

    local vw, vh = get_video_size()

    local W, H
    local w_num = tonumber(w_str)
    local h_num = tonumber(h_str)
    if w_num then W = math.floor(w_num * vw / 1920) else W = eval_simple_expr(w_str, vw, vh) end
    if h_num then H = math.floor(h_num * vh / 1080) else H = eval_simple_expr(h_str, vw, vh) end
    if not W or not H or W < 1 or H < 1 then return nil end

    local X, Y
    if x_str and x_str ~= "" then
        local xn = tonumber(x_str)
        X = xn and math.floor(xn * vw / 1920) or eval_simple_expr(x_str, vw, vh)
    end
    if y_str and y_str ~= "" then
        local yn = tonumber(y_str)
        Y = yn and math.floor(yn * vh / 1080) or eval_simple_expr(y_str, vw, vh)
    end
    if not X then X = math.floor((vw - W) / 2) end
    if not Y then Y = math.floor((vh - H) / 2) end

    W = math.max(1, math.min(W, vw))
    H = math.max(1, math.min(H, vh))
    X = math.max(0, math.min(X, vw - W))
    Y = math.max(0, math.min(Y, vh - H))

    if W % 2 ~= 0 then W = math.min(vw, W + 1) end
    if H % 2 ~= 0 then H = math.min(vh, H + 1) end
    if X % 2 ~= 0 then X = math.max(0, X - 1) end
    if Y % 2 ~= 0 then Y = math.max(0, Y - 1) end

    if X + W > vw then X = vw - W end
    if Y + H > vh then Y = vh - H end
    if X < 0 then X = 0 end
    if Y < 0 then Y = 0 end

    local graph = string.format("scale=%d:%d,setsar=1", W, H)
    return { name = "lavfi", params = { graph = graph } }
end

local function remove_all_crops(vf_list)
    local clean = {}
    for _, f in ipairs(vf_list or {}) do
        local is_crop = false
        if type(f) == "table" then
            if f.name == "crop" or f.label == "croptag" then
                is_crop = true
            elseif f.name == "lavfi" and f.params and f.params.graph then
                local g = f.params.graph
                if g:match("^crop=") or (g:match("^scale=") and g:find("pad=", 1, true)) then
                    is_crop = true
                end
            end
        end
        if not is_crop then table.insert(clean, f) end
    end
    return clean
end

local function insert_crop_filter(vf_list, crop_table)
    local pos = 1
    for i, f in ipairs(vf_list) do
        if type(f) == "table" and f.label == "msc_scale" then
            pos = i + 1
            break
        end
    end
    table.insert(vf_list, pos, crop_table)
end

local function vf_signature(list)
    local parts = {}
    for _, f in ipairs(list or {}) do
        if type(f) == "table" then
            local graph = (f.params and f.params.graph) or ""
            parts[#parts + 1] = tostring(f.name) .. "|" .. tostring(f.label) .. "|" .. tostring(graph)
        end
    end
    return table.concat(parts, "\n")
end

local function set_vf_if_changed(new_list)
    local current = mp.get_property_native("vf", {}) or {}
    if vf_signature(current) == vf_signature(new_list) then return false end
    mp.set_property_native("vf", new_list)
    return true
end

local function remove_bezeltag(vf_list)
    local clean = {}
    for _, f in ipairs(vf_list or {}) do
        if not (type(f) == "table" and f.label == "bezeltag") then
            table.insert(clean, f)
        end
    end
    return clean
end

local function scale_from_base_1080(px, py, pw, ph)
    local vw, vh = get_video_size()
    local sx = vw / 1920
    local sy = vh / 1080

    local x1 = math.floor(px * sx)
    local y1 = math.floor(py * sy)
    local x2 = math.ceil((px + pw) * sx)
    local y2 = math.ceil((py + ph) * sy)

    x1 = math.max(0, math.min(x1, vw - 1))
    y1 = math.max(0, math.min(y1, vh - 1))
    x2 = math.max(x1 + 1, math.min(x2, vw))
    y2 = math.max(y1 + 1, math.min(y2, vh))

    local is_1080p = (vw == 1920 and vh == 1080)
    if not is_1080p then
        local ext = 2
        x1 = math.max(0, x1 - ext)
        y1 = math.max(0, y1 - ext)
        x2 = math.min(vw, x2 + ext)
        y2 = math.min(vh, y2 + ext)
    end

    local w = x2 - x1
    local h = y2 - y1
    if w % 2 ~= 0 then
        if x1 >= 1 then x1 = x1 - 1 else x2 = x2 + 1 end
        w = w + 1
    end
    if h % 2 ~= 0 then
        if y1 >= 1 then y1 = y1 - 1 else y2 = y2 + 1 end
        h = h + 1
    end

    return x1, y1, w, h, vw, vh
end

local function remove_protect_shader()
    local shaders = mp.get_property_native("glsl-shaders", {}) or {}
    local clean = {}
    for _, s in ipairs(shaders) do
        if not tostring(s):find("protect_") then table.insert(clean, s) end
    end
    mp.set_property_native("glsl-shaders", clean)
end

local apply_bezel
local function round(n) return math.floor(n + 0.5) end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- The converter ships in <MSC folder>/data/modules/.
local function find_ps1()
    local p = mp.command_native({ "expand-path", "~~exe_dir/data/modules/bezel_to_bgra.ps1" })
    if p then
        p = p:gsub("\\", "/")
        if utils.file_info(p) then return p end
    end
    return nil
end

local function bitmap_file_ok(path, size)
    local f = io.open(path, "rb")
    if not f then return false end
    local len = f:seek("end")
    f:close()
    return len == size
end

-- Hash function to generate short filenames
local function get_short_hash(str)
    local h = 0
    for i = 1, #str do
        h = (h * 31 + str:byte(i)) % 0xFFFFFFFF
    end
    return string.format("%08x", h)
end

local function cache_touch(path)
    for i, p in ipairs(gpu_cache) do
        if p == path then table.remove(gpu_cache, i) break end
    end
    table.insert(gpu_cache, path)
    while #gpu_cache > BEZEL_CACHE_MAX do
        local old = table.remove(gpu_cache, 1)
        if not (gpu_bitmap and gpu_bitmap.path == old) then os.remove(old) end
    end
end

local function cleanup_old_bitmaps()
    local files = utils.readdir(temp_dir, "files")
    if not files then return end
    local now = os.time()
    for _, name in ipairs(files) do
        if name:find("^nso_bezel_") and (name:find("%.bgra$") or name:find("%.tmp$")) then
            local path = temp_dir .. "/" .. name
            local fi = utils.file_info(path)
            if fi and fi.mtime and now - fi.mtime > 3 * 86400 then
                os.remove(path)
            end
        end
    end
end
cleanup_old_bitmaps()

local function gpu_save_display()
    if gpu_saved then return end
    gpu_saved = {
        aspect = mp.get_property_number("video-aspect-override") or -1,
        zoom = mp.get_property_number("video-zoom") or 0,
        scalex = mp.get_property_number("video-scale-x") or 1,
        scaley = mp.get_property_number("video-scale-y") or 1,
        panx = mp.get_property_number("video-pan-x") or 0,
        pany = mp.get_property_number("video-pan-y") or 0,
        omx = mp.get_property_number("osd-margin-x") or 25,
        omy = mp.get_property_number("osd-margin-y") or 22,
    }
    gpu_display = {}
end

local function gpu_set_display(vals)
    for key, prop in pairs(DISPLAY_PROPS) do
        local v = vals[key]
        if v ~= nil then
            v = tonumber(string.format("%.6f", v))
            if not gpu_display or gpu_display[key] ~= v then
                mp.set_property_number(prop, v)
                if gpu_display then gpu_display[key] = v end
                if display_locked then display_lock_values[key] = v end
            end
        end
    end
end

local function gpu_bank_remove(bank, from)
    for i = from, BEZEL_STRIPS - 1 do
        mp.commandv("overlay-remove", BEZEL_OVERLAY_ID + bank * BEZEL_STRIPS + i)
    end
end

local function gpu_cover_hide()
    if gpu_cover_on then
        gpu_cover_on = false
        mp.commandv("overlay-remove", COVER_ID)
    end
end

local function gpu_overlay_clear()
    gpu_placed_menu = nil
    gpu_bank_remove(0, 0)
    gpu_bank_remove(1, 0)
    gpu_cover_hide()
end

local function gpu_teardown()
    if gpu_timer then gpu_timer:kill() gpu_timer = nil end
    if gpu_settle_timer then gpu_settle_timer:kill() gpu_settle_timer = nil end
    gpu_settling = false
    mp.set_property("user-data/bezel_hole", "")
    gpu_overlay_clear()
    if gpu_saved then
        local saved = gpu_saved
        gpu_saved = nil
        gpu_display = nil
        gpu_set_display(saved)
    end
    gpu_bitmap = nil
    unlock_display()
end

local function gpu_fail(reason)
    msg.warn("[nso_retro] GPU bezel disabled (" .. tostring(reason) .. "); using the CPU bezel.")
    if not gpu_failed then
        osd_fmt("nsoretro_gpu_unavailable", 5, tostring(reason))
    end
    gpu_failed = true
    gpu_teardown()
    bezel_mode = nil
    if active_bezel and current_bezel_image then
        apply_bezel(current_bezel_image, current_bezel_id,
            current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
    end
end

-- Size of the bitmap we generate for a given on-screen bezel width.
-- Smallest tier >= bw (max 1920). Height follows the canvas aspect so the result
-- is stable: it never depends on the exact window size.
local function gpu_gen_size(bw)
    local gw = BEZEL_TIERS[#BEZEL_TIERS]
    for _, tier in ipairs(BEZEL_TIERS) do
        if bw <= tier then gw = tier break end
    end
    local gh = math.max(2, round(gw * gpu_canvas_h / gpu_canvas_w))
    return gw, gh
end

local function gpu_target()
    if not shield_geom or not gpu_canvas_w or not gpu_src then return nil end
    local W = mp.get_property_number("osd-width") or 0
    local H = mp.get_property_number("osd-height") or 0
    if W < 2 or H < 2 then return nil end

    local s = math.min(W / gpu_canvas_w, H / gpu_canvas_h)
    local rw, rh = gpu_canvas_w * s, gpu_canvas_h * s
    local rx, ry = (W - rw) / 2, (H - rh) / 2
    local bw, bh = math.max(2, round(rw)), math.max(2, round(rh))

    -- Generated bitmap geometry (independent of the window)
    local gw, gh = gpu_gen_size(bw)
    local N = shield_geom
    local ghx0 = clamp(math.floor(N.x0 * gw), 0, gw - 1)
    local ghy0 = clamp(math.floor(N.y0 * gh), 0, gh - 1)
    local ghx1 = clamp(math.ceil(N.x1 * gw), ghx0 + 1, gw)
    local ghy1 = clamp(math.ceil(N.y1 * gh), ghy0 + 1, gh)

    local fi = utils.file_info(gpu_src)
    local stamp = fi and (tostring(fi.size) .. "_" .. tostring(math.floor(fi.mtime or 0))) or "0"
    local id = tostring(current_bezel_id):gsub("[^%w_%-]", "_")

    -- The key only holds what changes the pixels of the file.
    local param_str = string.format("%s|%d|%d|%d|%d|%d|%d|%s", id, gw, gh, ghx0, ghy0, ghx1, ghy1, stamp)
    local path = temp_dir .. "/" .. string.format("nso_bezel_%s_%s.bgra", id, get_short_hash(param_str))

    return {
        W = W, H = H, rx = rx, ry = ry, bw = bw, bh = bh,
        gw = gw, gh = gh, ghx0 = ghx0, ghy0 = ghy0, ghx1 = ghx1, ghy1 = ghy1,
        path = path,
    }
end

-- Menu hole in bitmap coordinates, or nil. Nothing is written to disk: while the
-- menu is open the SAME bitmap is shown as up to 4 strips around the hole
-- (overlay-add offset/stride), so there are no extra files or large Lua strings.
-- Panels other than the menu (Picture Settings, Signal Info) publish the rectangle they
-- need; the bezel strips leave it open like the menu hole. Menu first, then panel, then HUD.
local function gpu_extra_rect()
    -- Panel and Signal Info can be open at the same time: open ONE hole that contains both
    -- (union of the rectangles) so neither stays under the bezel.
    local x0, y0, x1, y1
    for _, key in ipairs({ "user-data/panel_rect", "user-data/hud_rect" }) do
        local r = mp.get_property(key)
        local a, b, c, d = (r or ""):match("^(-?%d+),(-?%d+),(-?%d+),(-?%d+)$")
        if a then
            a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
            x0, y0 = math.min(x0 or a, a), math.min(y0 or b, b)
            x1, y1 = math.max(x1 or c, c), math.max(y1 or d, d)
        end
    end
    if not x0 then return nil end
    return string.format("%d,%d,%d,%d", x0, y0, x1, y1)
end

local function gpu_menu_hole(bm, t, ox, oy, extra)
    local a, b, c, d
    local r = extra or mp.get_property("user-data/menu_rect")
    if r then
        a, b, c, d = r:match("^(-?%d+),(-?%d+),(-?%d+),(-?%d+)$")
    end
    if a then
        a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    else
        local sc = math.min(t.W / 1280, t.H / 720)
        local mx, my = (t.W - 1280 * sc) / 2, (t.H - 720 * sc) / 2
        a = math.floor(mx + 140 * sc) - 1
        b = math.floor(my + 64 * sc) - 1
        c = math.ceil(mx + 1140 * sc) + 1
        d = math.ceil(my + 656 * sc) + 1
    end

    local kx, ky = t.bw / bm.w, t.bh / bm.h
    -- Shrink the rect by the inset: the strips overlap the margin of menu_rect.
    local ia, ib = a + BEZEL_MENU_INSET.l, b + BEZEL_MENU_INSET.t
    local ic, id = c - BEZEL_MENU_INSET.r, d - BEZEL_MENU_INSET.b
    -- Rounded INWARD to whole bitmap pixels (strips reach into the hole, never
    -- short of it); the caller then stretches each strip (less than 1 bitmap px)
    -- so its edge lands exactly on ia/ib/ic/id in window pixels.
    local x0 = clamp(math.ceil((ia - ox) / kx), 0, bm.w)
    local x1 = clamp(math.floor((ic - ox) / kx), 0, bm.w)
    local y0 = clamp(math.ceil((ib - oy) / ky), 0, bm.h)
    -- Keep at least 1 row below the hole: a strip that starts at x > 0 and ends on
    -- the last row would make offset + h*stride go past the end of the file.
    local y1 = clamp(math.floor((id - oy) / ky), 0, bm.h - 1)
    if x1 <= x0 or y1 <= y0 then return nil end
    return x0, y0, x1, y1, ia, ib, ic, id
end

-- Show the bitmap sub-rectangle [sx0,sx1) x [sy0,sy1) in overlay slot `slot`.
-- Returns ok, used. Destination edges come from the same rounded formula, so
-- neighbouring strips share edges (no seams, no overlap).
local function gpu_add_rect(slot, bm, t, ox, oy, sx0, sy0, sx1, sy1, o)
    local sw, sh = sx1 - sx0, sy1 - sy0
    if sw <= 0 or sh <= 0 then return true, false end
    local kx, ky = t.bw / bm.w, t.bh / bm.h
    local dx0, dy0 = ox + round(sx0 * kx), oy + round(sy0 * ky)
    local dx1, dy1 = ox + round(sx1 * kx), oy + round(sy1 * ky)
    -- `o` (menu hole only): exact destination edges in window pixels. Used only
    -- when within one bitmap pixel of the rounded edge, so clamped cases (menu
    -- reaching past the bezel) keep the normal geometry.
    if o then
        local tol = math.max(kx, ky) + 1
        if o.dx0 and math.abs(o.dx0 - dx0) <= tol then dx0 = o.dx0 end
        if o.dy0 and math.abs(o.dy0 - dy0) <= tol then dy0 = o.dy0 end
        if o.dx1 and math.abs(o.dx1 - dx1) <= tol then dx1 = o.dx1 end
        if o.dy1 and math.abs(o.dy1 - dy1) <= tol then dy1 = o.dy1 end
    end
    local dw = dx1 - dx0
    local dh = dy1 - dy0
    if dw <= 0 or dh <= 0 then return true, false end
    if gpu_menu_open then
        menu_dbg[#menu_dbg + 1] = string.format("slot%d src[%d,%d,%d,%d] dst[%d,%d,%d,%d]",
            slot, sx0, sy0, sx1, sy1, dx0, dy0, dx0 + dw, dy0 + dh)
    end

    local stride = bm.w * 4
    local offset = sy0 * stride + sx0 * 4
    local id = BEZEL_OVERLAY_ID + gpu_draw_bank * BEZEL_STRIPS + slot
    local ok
    if sw == dw and sh == dh then
        ok = mp.commandv("overlay-add", id, dx0, dy0, bm.path, offset, "bgra", sw, sh, stride)
    else
        ok = mp.commandv("overlay-add", id, dx0, dy0, bm.path, offset, "bgra", sw, sh, stride, dw, dh)
    end
    return ok and true or false, true
end

local function gpu_place(t)
    local bm = gpu_bitmap
    if not bm then return true end

    local ox, oy = round(t.rx), round(t.ry)
    do  -- transparent window of the bezel, for Signal Info / Picture Settings
        local k1, k2 = t.bw / bm.w, t.bh / bm.h
        local hole = string.format("%d,%d,%d,%d", math.floor(ox + bm.hx0 * k1 + 0.5), math.floor(oy + bm.hy0 * k2 + 0.5),
            math.floor(ox + bm.hx1 * k1 + 0.5), math.floor(oy + bm.hy1 * k2 + 0.5))
        if mp.get_property("user-data/bezel_hole") ~= hole then mp.set_property("user-data/bezel_hole", hole) end
    end
    if gpu_settling then
        gpu_overlay_clear()
    else
        local x0, y0, x1, y1, ha, hb, hc, hd
        local ov = BEZEL_STRIP_OVERLAP
        local extra = (not gpu_menu_open) and gpu_extra_rect() or nil
        if gpu_menu_open or extra then x0, y0, x1, y1, ha, hb, hc, hd = gpu_menu_hole(bm, t, ox, oy, extra) end
        if not x0 and BEZEL_SKIP_HOLE then
            -- Inside its hole the bitmap is fully transparent: skip it.
            -- Keep 1 row below the hole (same reason as in gpu_menu_hole).
            x0, y0, x1, y1 = bm.hx0, bm.hy0, bm.hx1, math.min(bm.hy1, bm.h - 1)
            if x1 <= x0 or y1 <= y0 then x0 = nil end
        end

        for i = #menu_dbg, 1, -1 do menu_dbg[i] = nil end
        local nb = 1 - gpu_bank
        gpu_draw_bank = nb
        local n, all_ok = 0, true
        local function add(sx0, sy0, sx1, sy1, o)
            local ok, used = gpu_add_rect(n, bm, t, ox, oy, sx0, sy0, sx1, sy1, o)
            if not ok then all_ok = false end
            if used then n = n + 1 end
        end
        if x0 then
            -- left/right reach `ov` rows up and down, over the top/bottom strips
            -- (drawn first), so no strip edge falls on the visible frame. They
            -- never reach into the hole. The last row is kept free (file end).
            local ya, yb = math.max(y0 - ov, 0), math.min(y1 + ov, bm.h - 1)
            -- ha..hd are set only for the menu hole: the strips then end exactly
            -- on the menu rect, with no sliver of video between menu and bezel.
            add(0, 0, bm.w, y0, ha and { dy1 = hb })       -- top
            add(0, y1, bm.w, bm.h, ha and { dy0 = hd })    -- bottom
            add(0, ya, x0, yb, ha and { dx1 = ha })        -- left
            add(x1, ya, bm.w, yb, ha and { dx0 = hc })     -- right
        else
            add(0, 0, bm.w, bm.h)
        end
        if all_ok then
            -- New layout is complete: only now drop the old one.
            gpu_bank_remove(gpu_bank, 0)
            gpu_bank_remove(nb, n)
            gpu_bank = nb
            gpu_placed_menu = gpu_menu_open and true or false
        end
        if gpu_menu_open and #menu_dbg > 0 then
            local line = string.format("win %dx%d bezel-dst %dx%d@%d,%d bitmap %dx%d menu_rect %s,%s,%s,%s | %s",
                t.W, t.H, t.bw, t.bh, ox, oy, bm.w, bm.h,
                tostring(ha), tostring(hb), tostring(hc), tostring(hd), table.concat(menu_dbg, " | "))
            if line ~= menu_dbg_last then
                menu_dbg_last = line
                msg.info("[nso_retro] menu strips: " .. line)
            end
        end
        if not all_ok then return false end
    end

    local kx, ky = t.bw / bm.w, t.bh / bm.h
    local wx0, wy0 = ox + bm.hx0 * kx, oy + bm.hy0 * ky
    local wx1, wy1 = ox + bm.hx1 * kx, oy + bm.hy1 * ky

    gpu_save_display()
    local vals = {
        aspect = gpu_saved.aspect,
        zoom = gpu_saved.zoom, panx = gpu_saved.panx, pany = gpu_saved.pany,
        scalex = gpu_saved.scalex, scaley = gpu_saved.scaley,
    }
    if fill_bezel_enabled then
        local ow, oh = wx1 - wx0, wy1 - wy0
        local hole_A = ow / oh
        local vw = mp.get_property_number("video-params/w")
        local vh = mp.get_property_number("video-params/h")
        local A = (gpu_saved.aspect and gpu_saved.aspect > 0) and gpu_saved.aspect
            or ((vw and vh and vh > 0) and vw / vh) or (16 / 9)
        local tw, th
        if BEZEL_FIT_MODE == "stretch" then
            tw, th = ow, oh
        elseif BEZEL_FIT_MODE == "contain" then
            if A > hole_A then tw, th = ow, ow / A else tw, th = oh * A, oh end
        else
            if A > hole_A then tw, th = oh * A, oh else tw, th = ow, ow / A end
        end
        if mp.get_property_number("video-scale-x") ~= nil then
            local base_w = math.min(t.W, t.H * A)
            local base_h = base_w / A
            vals.aspect = gpu_saved.aspect
            vals.zoom = 0
            vals.scalex = tw / base_w
            vals.scaley = th / base_h
        else
            local TA = tw / th
            vals.aspect = TA
            local base_w = math.min(t.W, t.H * TA)
            vals.zoom = math.log(tw / base_w) / math.log(2)
        end
        vals.panx = ((wx0 + wx1) / 2 - t.W / 2) / tw
        vals.pany = ((wy0 + wy1) / 2 - t.H / 2) / th
    end
    if BEZEL_OSD_INSIDE then
        local k = 720 / t.H
        vals.omx = clamp(math.floor(gpu_saved.omx + math.max(wx0, t.W - wx1) * k + 0.5), 0, 300)
        vals.omy = clamp(math.floor(gpu_saved.omy + math.max(wy0, t.H - wy1) * k + 0.5), 0, 300)
    end
    gpu_set_display(vals)
    return true
end

local function gpu_convert(t, done)
    local ps1 = find_ps1()
    if not ps1 then done(false, "bezel_to_bgra.ps1 not found") return end

    local gw, gh = t.gw, t.gh
    local ghx0, ghy0, ghx1, ghy1 = t.ghx0, t.ghy0, t.ghx1, t.ghy1

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = {
            "powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
            "-WindowStyle", "Hidden", "-File", ps1,
            "-Src", gpu_src, "-Dest", t.path,
            "-W", string.format("%d", gw), "-H", string.format("%d", gh),
            "-HoleX", string.format("%d", ghx0), "-HoleY", string.format("%d", ghy0),
            "-HoleW", string.format("%d", ghx1 - ghx0), "-HoleH", string.format("%d", ghy1 - ghy0),
        },
    }, function(success, res, err)
        if success and res and res.status == 0 and bitmap_file_ok(t.path, gw * gh * 4) then
            cache_touch(t.path)
            done(true)
        else
            local detail = res and res.stderr
            if not detail or detail == "" then detail = err or (res and res.error_string) or "no output" end
            msg.warn("[nso_retro] bezel_to_bgra.ps1 failed: " .. tostring(detail))
            done(false, "conversion failed")
        end
    end)
end

local function gpu_refresh()
    if bezel_mode ~= "gpu" or not active_bezel then return end
    local t = gpu_target()
    if not t then return end

    if not (gpu_bitmap and gpu_bitmap.path == t.path) and bitmap_file_ok(t.path, t.gw * t.gh * 4) then
        gpu_bitmap = { path = t.path, w = t.gw, h = t.gh,
            hx0 = t.ghx0, hy0 = t.ghy0, hx1 = t.ghx1, hy1 = t.ghy1 }
        cache_touch(t.path)
    end

    if gpu_bitmap then
        if not gpu_place(t) then gpu_fail("overlay-add failed") return end
        if gpu_bitmap.path == t.path then return end
    end

    if gpu_busy then return end
    gpu_busy = true
    gpu_convert(t, function(ok, why)
        gpu_busy = false
        if bezel_mode ~= "gpu" then return end
        if not ok then gpu_fail(why) return end
        gpu_refresh()
    end)
end

local function gpu_schedule(delay)
    if bezel_mode ~= "gpu" then return end
    if gpu_timer then gpu_timer:kill() end
    gpu_timer = mp.add_timeout(delay, function()
        gpu_timer = nil
        gpu_refresh()
    end)
end

local function gpu_settle_end()
    gpu_settle_timer = nil
    gpu_settling = false
    gpu_refresh()
end

local function gpu_begin_settle(delay)
    if bezel_mode ~= "gpu" then return end
    if not gpu_settling then
        gpu_settling = true
        gpu_overlay_clear()
    end
    if gpu_settle_timer then gpu_settle_timer:kill() end
    gpu_settle_timer = mp.add_timeout(delay, gpu_settle_end)
end

local function gpu_on_osd_size()
    if bezel_mode ~= "gpu" then return end
    if gpu_settling then
        gpu_begin_settle(0.4)
        return
    end
    if gpu_bitmap then
        local t = gpu_target()
        if t then gpu_place(t) end
    end
    gpu_schedule(0.25)
end
mp.register_script_message("nsoretro-hole-test", function(v)
    if v == "off" then BEZEL_SKIP_HOLE = false
    elseif v == "on" then BEZEL_SKIP_HOLE = true
    else BEZEL_SKIP_HOLE = not BEZEL_SKIP_HOLE end
    if bezel_mode == "gpu" and gpu_bitmap then
        local t = gpu_target()
        if t then gpu_place(t) end
    end
    mp.osd_message("Bezel hole skip: " .. (BEZEL_SKIP_HOLE and "ON" or "OFF (test)"), 2)
end)

mp.observe_property("osd-width", "number", gpu_on_osd_size)
mp.observe_property("osd-height", "number", gpu_on_osd_size)

mp.observe_property("user-data/capture_resolution", "string", function()
    gpu_begin_settle(0.8)
end)
mp.observe_property("video-params/h", "number", function()
    gpu_begin_settle(0.8)
end)

-- Menu open/close swaps are coalesced: handlers only record the wanted state and a
-- single short timer does the (expensive) strip swap once, for the FINAL state. Rapid
-- open/close/open therefore costs nothing instead of queuing two full swaps per press.
local menu_swap_timer, prepare_waiting = nil, false
local cover_timer, cover_file_color = nil, nil

local function cover_hide_later(t)
    if cover_timer then cover_timer:kill() end
    cover_timer = mp.add_timeout(t, function()
        cover_timer = nil
        gpu_cover_hide()
    end)
end

local function menu_swap_flush()
    menu_swap_timer = nil
    if bezel_mode == "gpu" and gpu_placed_menu ~= gpu_menu_open then
        local t0 = mp.get_time()
        gpu_refresh()
        local ms = (mp.get_time() - t0) * 1000
        msg.info(string.format("[nso_retro] flush: swap done in %.0f ms (menu_open=%s, prepare_waiting=%s)",
            ms, tostring(gpu_menu_open), tostring(prepare_waiting)))
        if BEZEL_DEBUG or ms > 30 then
            msg.info(string.format("[nso_retro] menu %s: bezel swap took %.0f ms",
                gpu_menu_open and "open" or "close", ms))
        end
    end
    if prepare_waiting then
        prepare_waiting = false
        if READY_DELAY > 0 then
            mp.add_timeout(READY_DELAY, function()
                mp.commandv("script-message-to", "msc_overlay", "nso-menu-ready")
            end)
        else
            mp.commandv("script-message-to", "msc_overlay", "nso-menu-ready")
        end
    end
end

local function menu_swap_request()
    if not menu_swap_timer then
        menu_swap_timer = mp.add_timeout(0.02, menu_swap_flush)
    end
end

local function gpu_set_menu(open, how)
    if open and gpu_cover_on then
        -- The panel has been requested: keep the cover just long enough for its
        -- first frame to be presented, then uncover.
        cover_hide_later(COVER_HOLD)
    elseif not open then
        if cover_timer then cover_timer:kill() cover_timer = nil end
        gpu_cover_hide()
    end
    if BEZEL_DEBUG then
        msg.info("[nso_retro] menu open=" .. tostring(open) .. " via " .. how .. " bezel_mode=" .. tostring(bezel_mode))
    end
    if open == gpu_menu_open then return end
    gpu_menu_open = open
    if bezel_mode ~= "gpu" then return end
    menu_swap_request()
end

-- Phase 1 of opening: msc_overlay has published menu_rect and has NOT drawn the panel
-- yet. When a swap is needed, cover the menu rectangle with a solid rectangle in the
-- panel colour, swap the bezel strips underneath it (nobody can see the swap), then
-- answer. The panel is drawn next; "msc-menu-visible yes" arrives and the cover is
-- removed shortly after. When the strips are already in the menu layout (e.g. a quick
-- close/reopen) nothing is swapped and the answer is immediate.
mp.register_script_message("msc-menu-prepare", function()
    msg.info(string.format("[nso_retro] prepare received: mode=%s bitmap=%s placed_menu=%s",
        tostring(bezel_mode), tostring(gpu_bitmap ~= nil), tostring(gpu_placed_menu)))
    if bezel_mode == "gpu" and gpu_bitmap then
        if gpu_placed_menu ~= true then
            local r = mp.get_property("user-data/menu_rect")
            local a, b, c, d
            if r then a, b, c, d = r:match("^(-?%d+),(-?%d+),(-?%d+),(-?%d+)$") end
            local col = mp.get_property("user-data/menu_panel_color") or ""
            local bb, gg, rr = col:match("^(%x%x)(%x%x)(%x%x)$")
            if a and bb then
                a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
                local path = temp_dir .. "/nso_menu_cover.bgra"
                if cover_file_color ~= col then -- write the 1-pixel file once per colour
                    local f = io.open(path, "wb")
                    if f then
                        f:write(string.char(tonumber(bb, 16), tonumber(gg, 16), tonumber(rr, 16), 255))
                        f:close()
                        cover_file_color = col
                    end
                end
                if cover_file_color == col and c > a and d > b then
                    gpu_cover_on = mp.commandv("overlay-add", COVER_ID, a, b, path, 0, "bgra", 1, 1, 4,
                        c - a, d - b) and true or false
                end
            end
            cover_hide_later(0.8) -- safety net if the panel never comes
        end
        gpu_menu_open = true
        if gpu_placed_menu == true then
            mp.commandv("script-message-to", "msc_overlay", "nso-menu-ready")
            return
        end
        prepare_waiting = true   -- menu_swap_flush() answers once the swap is done
        menu_swap_request()
        return
    end
    mp.commandv("script-message-to", "msc_overlay", "nso-menu-ready")
end)

for _, key in ipairs({ "user-data/panel_rect", "user-data/hud_rect" }) do
    mp.observe_property(key, "string", function()
        if bezel_mode == "gpu" and not gpu_menu_open then gpu_refresh() end
    end)
end

mp.observe_property("user-data/menu_rect", "string", function()
    if gpu_menu_open and bezel_mode == "gpu" then gpu_refresh() end
end)
mp.observe_property("user-data/menu_visible", "string", function(_, v)
    if v == "yes" or v == "no" then gpu_set_menu(v == "yes", "user-data") end
end)
mp.register_script_message("msc-menu-visible", function(v)
    gpu_set_menu(v == "yes", "script-message")
end)

local function clear_bezel_only()
    set_vf_if_changed(remove_bezeltag(mp.get_property_native("vf", {}) or {}))

    gpu_teardown()
    bezel_mode = nil
    gpu_canvas_w, gpu_canvas_h = nil, nil
    gpu_src = nil

    local old_bezel = active_bezel
    active_bezel = nil
    shield_geom = nil
    shield_written = nil
    fill_bezel_enabled = false

    current_bezel_image = nil
    current_bezel_id = nil
    current_bezel_x = nil
    current_bezel_y = nil
    current_bezel_w = nil
    current_bezel_h = nil

    mp.set_property("user-data/bezel_fit", "none")
    mp.set_property("user-data/active_bezel", "none")

    if bezel_sync_timer then
        bezel_sync_timer:kill()
        bezel_sync_timer = nil
    end

    remove_protect_shader()
    remove_shield_files(old_bezel)
end

local function clear_crop_only()
    local vf_list = remove_all_crops(mp.get_property_native("vf", {}) or {})
    mp.set_property_native("vf", vf_list)

    active_crop = ""
    current_crop = nil
    fill_crop_enabled = false
    mp.set_property("user-data/crop_rect", "")
    mp.set_property("user-data/crop_fit", "none")
    mp.set_property("user-data/crop-active", "")
end

apply_bezel = function(image_file, bezel_id, px, py, pw, ph)
    px, py, pw, ph = tonumber(px), tonumber(py), tonumber(pw), tonumber(ph)
    if not px or not py or not pw or not ph then return end

    local src = mp.command_native({ "expand-path", "~~exe_dir/bezels/" .. image_file })
    if not src or not utils.file_info(src) then
        msg.warn("[nso_retro] Bezel image not found: " .. tostring(src))
        return
    end

    current_bezel_image = image_file
    current_bezel_id = bezel_id
    current_bezel_x = px
    current_bezel_y = py
    current_bezel_w = pw
    current_bezel_h = ph

    local previous_bezel = active_bezel

    local vf_list = mp.get_property_native("vf", {}) or {}
    vf_list = remove_bezeltag(remove_all_crops(vf_list))

    local inner_x, inner_y, inner_w, inner_h, vw, vh = scale_from_base_1080(px, py, pw, ph)

    if vw == 1920 and vh == 1080 then
        local right_base = px + pw
        local right_margin = 1920 - right_base
        if right_margin >= 280 and right_margin <= 320 and inner_w > 1 then
            inner_w = inner_w - 1
        end
    end

    shield_geom = {
        x0 = inner_x / vw,
        x1 = (inner_x + inner_w) / vw,
        y0 = inner_y / vh,
        y1 = (inner_y + inner_h) / vh,
    }
    shield_written = nil

    local serial = bezel_apply_serial + 1
    bezel_apply_serial = serial

    active_bezel = bezel_id
    active_crop = ""
    current_crop = nil
    mp.set_property("user-data/active_bezel", bezel_id)
    mp.set_property("user-data/crop_rect", "")
    mp.set_property("user-data/crop-active", "")

    local use_gpu = BEZEL_USE_GPU and not gpu_failed
    if use_gpu and not find_ps1() then
        msg.warn("[nso_retro] bezel_to_bgra.ps1 not found; using the CPU bezel.")
        osd_fmt("nsoretro_ps1_missing", 5)
        use_gpu = false
    end

    if use_gpu then
        bezel_mode = "gpu"
        gpu_canvas_w, gpu_canvas_h = vw, vh
        gpu_src = src
        gpu_bitmap = nil
        if previous_bezel ~= bezel_id then
            gpu_overlay_clear()
        end
        set_vf_if_changed(vf_list)
        lock_display()
    else
        if bezel_mode == "gpu" then gpu_teardown() end
        bezel_mode = "cpu"
        gpu_canvas_w, gpu_canvas_h = nil, nil
        gpu_src = nil

        local path = src:gsub("\\", "/"):gsub(":", "\\:")
        local graph_str

        if fill_bezel_enabled then
            graph_str = string.format(
                "movie='%s'[bz];" ..
                "[bz][in]scale2ref=iw:ih[bzfull][base];" ..
                "[base]scale=%d:%d:flags=bicubic,setsar=1[vidwin];" ..
                "[bzfull][vidwin]overlay=%d:%d",
                path, inner_w, inner_h, inner_x, inner_y
            )
        else
            graph_str = string.format(
                "movie='%s'[bz];" ..
                "[bz][in]scale2ref=iw:ih[bzfull][base];" ..
                "[base]crop=%d:%d:%d:%d:exact=1,setsar=1[vidwin];" ..
                "[bzfull][vidwin]overlay=%d:%d",
                path, inner_w, inner_h, inner_x, inner_y, inner_x, inner_y
            )
        end

        table.insert(vf_list, {
            name = "lavfi",
            label = "bezeltag",
            params = { graph = graph_str }
        })

        set_vf_if_changed(vf_list)
    end

    if bezel_sync_timer then
        bezel_sync_timer:kill()
        bezel_sync_timer = nil
    end

    bezel_sync_timer = mp.add_timeout(0.05, function()
        bezel_sync_timer = nil
        if serial ~= bezel_apply_serial then return end

        sync_glsl_stack(true)

        if previous_bezel and previous_bezel ~= bezel_id then
            remove_shield_files(previous_bezel)
        end

        if bezel_mode == "gpu" then gpu_refresh() end
    end)
end

-- Builds a crop spec from the menu.conf arguments: id W H [X Y]
-- W/H/X/Y are in a 1920x1080 base. X and Y are optional (both or none): when
-- they are missing the crop is centered.
local function build_crop_spec(id, w, h, x, y)
    w, h = tonumber(w), tonumber(h)
    local xn, yn = tonumber(x), tonumber(y)
    local function invalid(reason)
        msg.warn("[nso_retro] Invalid crop " .. tostring(id) .. ": " .. reason)
        osd_fmt("nsoretro_crop_invalid", 4, tostring(id))
        return nil
    end
    if not id or id == "" then return invalid("missing id") end
    if not w or not h or w < 1 or h < 1 or w > 1920 or h > 1080 then
        return invalid("bad width/height")
    end
    local filter
    if x ~= nil or y ~= nil then
        if not xn or not yn or xn < 0 or yn < 0 or xn + w > 1920 or yn + h > 1080 then
            return invalid("bad x/y")
        end
        filter = string.format("crop=%d:%d:%d:%d", w, h, xn, yn)
    else
        filter = string.format("crop=%d:%d", w, h)
    end
    return { id = id, filter = filter }
end

local function toggle_crop(id, w, h, x, y)
    if active_bezel then clear_bezel_only() end

    local vf_list = remove_all_crops(mp.get_property_native("vf", {}) or {})
    if active_crop == id then
        mp.set_property_native("vf", vf_list)
        active_crop = ""
        current_crop = nil
        fill_crop_enabled = false
        mp.set_property("user-data/crop_rect", "")
        mp.set_property("user-data/crop_fit", "none")
        mp.set_property("user-data/crop-active", "")
        return
    end

    local spec = build_crop_spec(id, w, h, x, y)
    if not spec then return end

    local crop_table = get_crop_filter(spec, fill_crop_enabled)
    if crop_table then
        crop_table.label = "croptag"
        insert_crop_filter(vf_list, crop_table)
        mp.set_property_native("vf", vf_list)
    else
        mp.commandv("vf", "add", spec.filter)
    end

    active_crop = id
    current_crop = spec
    mp.set_property("user-data/crop_rect", crop_rect_string(spec))
    mp.set_property("user-data/crop_fit", fill_crop_enabled and "fill" or "none")
    mp.set_property("user-data/crop-active", id)
end

mp.register_script_message("toggle-crop", toggle_crop)

mp.register_script_message("toggle-bezel", function(image_file, bezel_id, px, py, pw, ph)
    if active_bezel == bezel_id then
        clear_bezel_only()
        return
    end
    apply_bezel(image_file, bezel_id, px, py, pw, ph)
end)

mp.register_script_message("clear-bezel", function()
    clear_bezel_only()
end)

mp.register_script_message("clear-crop", function()
    clear_crop_only()
end)

mp.register_script_message("reapply-bezel-shield", function()
    sync_glsl_stack()
end)

mp.register_script_message("bezel-fill-full-image", function()
    if not active_bezel or not current_bezel_image then
        osd.show("nsoretro_no_bezel", 3)
        return
    end
    fill_bezel_enabled = true
    mp.set_property("user-data/bezel_fit", "fill")
    apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
    osd.show("nsoretro_fill_on", 2)
end)

mp.register_script_message("bezel-reset-video-fit", function()
    fill_bezel_enabled = false
    mp.set_property("user-data/bezel_fit", "none")
    if active_bezel and current_bezel_image then
        apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
    end
    osd.show("nsoretro_reset", 2)
end)

mp.register_script_message("bezel-fill-toggle", function()
    if not active_bezel or not current_bezel_image then
        osd.show("nsoretro_no_bezel", 3)
        return
    end
    fill_bezel_enabled = not fill_bezel_enabled
    if fill_bezel_enabled then
        mp.set_property("user-data/bezel_fit", "fill")
        apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
        osd.show("nsoretro_fill_on", 2)
    else
        mp.set_property("user-data/bezel_fit", "none")
        apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
        osd.show("nsoretro_fill_off", 2)
    end
end)

mp.register_script_message("crop-fill-toggle", function()
    if not active_crop or active_crop == "" then
        osd.show("nsoretro_no_crop", 3)
        return
    end
    fill_crop_enabled = not fill_crop_enabled
    if fill_crop_enabled then
        mp.set_property("user-data/crop_fit", "fill")
    else
        mp.set_property("user-data/crop_fit", "none")
    end
    local id = active_crop
    local vf_list = remove_all_crops(mp.get_property_native("vf", {}) or {})
    local crop_table = get_crop_filter(current_crop, fill_crop_enabled)
    if crop_table then
        crop_table.label = "croptag"
        insert_crop_filter(vf_list, crop_table)
        mp.set_property_native("vf", vf_list)
    end
    if fill_crop_enabled then
        osd.show("nsoretro_crop_fill_on", 2)
    else
        osd.show("nsoretro_crop_fill_off", 2)
    end
end)

mp.observe_property("glsl-shaders", "native", function(_, value)
    if syncing_glsl or bezel_sync_timer then return end
    local current = split_shader_list_native(value or {})
    if lists_equal(current, build_stack(current)) then return end
    if glsl_resync_timer then
        glsl_resync_timer:kill()
        glsl_resync_timer = nil
    end
    glsl_resync_timer = mp.add_timeout(0.05, function()
        glsl_resync_timer = nil
        sync_glsl_stack()
    end)
end)

mp.observe_property("user-data/sdr_to_hdr", "string", function(_, value)
    local now = (value == "yes")
    if now == hdr_active then return end
    hdr_active = now
    if bezel_mode == "cpu" and active_bezel and shield_geom then sync_glsl_stack() end
end)

mp.register_script_message("reapply-vf", function()
    if active_bezel and current_bezel_image then
        apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
    elseif active_crop and active_crop ~= "" then
        local id = active_crop
        local vf_list = remove_all_crops(mp.get_property_native("vf", {}) or {})
        local crop_table = get_crop_filter(current_crop, fill_crop_enabled)
        if crop_table then
            crop_table.label = "croptag"
            insert_crop_filter(vf_list, crop_table)
            set_vf_if_changed(vf_list)
        end
    end
end)

local vf_heal_timer = nil
local function vf_has_label(vf_list, label)
    for _, f in ipairs(vf_list or {}) do
        if type(f) == "table" and f.label == label then return true end
    end
    return false
end

mp.observe_property("vf", "native", function()
    if vf_heal_timer then vf_heal_timer:kill() end
    vf_heal_timer = mp.add_timeout(0.5, function()
        vf_heal_timer = nil
        local vf_list = mp.get_property_native("vf", {}) or {}
        if active_bezel and current_bezel_image then
            if bezel_mode == "gpu" then
                local vw, vh = get_video_size()
                if vw ~= gpu_canvas_w or vh ~= gpu_canvas_h then
                    apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
                end
            elseif not vf_has_label(vf_list, "bezeltag") then
                apply_bezel(current_bezel_image, current_bezel_id, current_bezel_x, current_bezel_y, current_bezel_w, current_bezel_h)
            end
        elseif active_crop and active_crop ~= "" then
            if not vf_has_label(vf_list, "croptag") then
                local crop_table = get_crop_filter(current_crop, fill_crop_enabled)
                if crop_table then
                    crop_table.label = "croptag"
                    local clean = remove_all_crops(vf_list)
                    insert_crop_filter(clean, crop_table)
                    mp.set_property_native("vf", clean)
                end
            end
        end
    end)
end)

msg.info("[nso_retro] NSO Retro MPV (GPU bezel via overlay-add, CPU bezel as fallback) " .. BEZEL_BUILD)

mp.set_property("user-data/active_bezel", "none")
mp.set_property("user-data/crop-active", "")
mp.set_property("user-data/crop_rect", "")
mp.set_property("user-data/active_shape", "none")
mp.set_property("user-data/bezel_fit", "none")
mp.set_property("user-data/crop_fit", "none")
sync_glsl_stack()

-- Cleanup on exit
mp.register_event("shutdown", function()
    pcall(gpu_overlay_clear)
    if shield_written then os.remove(shield_written) end
    remove_shield_files(active_bezel)
    for _, p in ipairs(gpu_cache) do os.remove(p) end
    if gpu_bitmap and gpu_bitmap.path then os.remove(gpu_bitmap.path) end
end)