-- core.lua - Engine for the vector banner art of decorated menu themes.
-- Loaded on demand by msc_overlay.lua the first time a theme with art is drawn,
-- so sessions that use the Default theme never pay for it.
--
-- Layout of data/themes/art/:
--   core.lua ......... this file: drawing helpers, part registry, scene builder
--   <motif>.lua ...... the parts of one motif (christmas, halloween, newyear,
--                      midnight, retro, cyberpunk); each is loaded only when a
--                      theme places one of its parts
--
-- To add a motif: create <motif>.lua (copy a small one such as newyear.lua),
-- register its parts with part(...) and list the part names in PART_FILE below.
--
-- Receives from the overlay: THEMES (parsed theme table), C (live palette, read
-- when drawing so theme switches are picked up), hex_to_ass, the mp.msg logger
-- and the msc_paths module.
-- Returns { draw = function(a, name, rx, y0, h, maxw), has = function(name) }.
local THEMES, C, hex_to_ass, msg, paths = ...
local M = {}

-- ------------------------------------------------------------
-- Theme decorations (vector art drawn with ASS shapes)
-- ------------------------------------------------------------
-- Everything is plain ASS vector shapes, so it scales sharply with the
-- resolution and needs no external files.
-- Each scene is a list of { dx, ext, fn }: dx = distance (design units) from the
-- right edge to the item's center, ext = half width (used to skip items that do
-- not fit in the free space). fn(a, x, y0, u, avail): x = item center in px,
-- y0 = top of the banner in px, u = pixels per design unit (banner is 48 units tall).
local ART_H = 48      -- banner height in design units
local ART_MAX = 340   -- max banner width in design units
local ART_MIN = 90    -- below this free width nothing is drawn

local function art_style(col, alpha)
    return string.format("{\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&}", col, alpha or 0)
end

-- One ASS event with a custom path. fn() appends the sub-paths.
local function art_shape(a, col, alpha, fn)
    a:new_event()
    a:append(art_style(col, alpha))
    a:draw_start()
    fn()
    a:draw_stop()
end

local function path_poly(a, pts)
    a:move_to(pts[1], pts[2])
    for i = 3, #pts, 2 do a:line_to(pts[i], pts[i + 1]) end
end

local function path_ellipse(a, cx, cy, rx, ry)
    local k = 0.5523
    a:move_to(cx + rx, cy)
    a:bezier_curve(cx + rx, cy + ry * k, cx + rx * k, cy + ry, cx, cy + ry)
    a:bezier_curve(cx - rx * k, cy + ry, cx - rx, cy + ry * k, cx - rx, cy)
    a:bezier_curve(cx - rx, cy - ry * k, cx - rx * k, cy - ry, cx, cy - ry)
    a:bezier_curve(cx + rx * k, cy - ry, cx + rx, cy - ry * k, cx + rx, cy)
end

local function path_line(a, x1, y1, x2, y2, t)
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then return end
    local nx, ny = -dy / len * t / 2, dx / len * t / 2
    path_poly(a, { x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny })
end

-- "Local space" helpers: o = { x, y, s }; coordinates are in design units
-- relative to o.x / o.y and scaled by o.s.
local function lpts(o, pts)
    local t = {}
    for i = 1, #pts, 2 do
        t[i] = o.x + pts[i] * o.s
        t[i + 1] = o.y + pts[i + 1] * o.s
    end
    return t
end
local function lpoly(a, o, pts, col, alpha)
    art_shape(a, col, alpha, function() path_poly(a, lpts(o, pts)) end)
end
local function lellipse(a, o, cx, cy, rx, ry, col, alpha)
    art_shape(a, col, alpha, function()
        path_ellipse(a, o.x + cx * o.s, o.y + cy * o.s, rx * o.s, ry * o.s)
    end)
end
local function star_pts(cx, cy, ro, ri, n, rot)
    local pts = {}
    for i = 0, n * 2 - 1 do
        local r = (i % 2 == 0) and ro or ri
        local ang = rot + i * math.pi / n
        pts[#pts + 1] = cx + r * math.cos(ang)
        pts[#pts + 1] = cy + r * math.sin(ang)
    end
    return pts
end

local function sparkle4(a, o, cx, cy, r, col)
    local q = r * 0.2
    lpoly(a, o, { cx, cy - r, cx + q, cy - q, cx + r, cy, cx + q, cy + q,
                  cx, cy + r, cx - q, cy + q, cx - r, cy, cx - q, cy - q }, col)
end

-- ---------------- Part library ----------------
-- A theme file (data/themes/<id>.dat) describes its banner with lines such as
--   art = tree  dx=24  ext=22
-- Every name registered through part() is a part a theme can place. Keys common
-- to all parts: dx (distance from the right edge), ext (half width), s (scale),
-- y (height). Each part also reads its own keys (r, c, c1, c2, w, h, shape, ...).
local PARTS = {}

local function num(p, key, default)
    local v = tonumber(p[key])
    if v == nil then return default end
    return v
end

-- Color given as RRGGBB or as the name of a theme color. Returns a function, so
-- theme colors are read when the art is drawn.
local function color(p, key, default)
    local v = p[key] or default
    local hex = hex_to_ass(v)
    if hex then return function() return hex end end
    return function() return C[v] or C.accent end
end

-- kind: "base" stands on the ground line, "top" is anchored to the top edge,
-- "at" is centered at height y. ext = default half width (number or function(p)).
-- make(p) returns draw(a, o) with o = { x, y, s } (see "local space" above).
local function part(name, kind, y, ext, make)
    PARTS[name] = { kind = kind, y = y, ext = ext, make = make }
end

-- Which motif file registers which part (loaded the first time a theme uses it).
local PART_FILE = {
    tree = "christmas", gift = "christmas", snowflake = "christmas",
    pumpkin = "halloween", bat = "halloween", moon = "halloween", web = "halloween",
    burst = "newyear", confetti = "newyear",
    crescent = "midnight", planet = "midnight", comet = "midnight",
    sprite = "retro", gamepad = "retro", joystick = "retro",
    building = "cyberpunk", sun = "cyberpunk", car = "cyberpunk",
}

-- Parts every theme can use, so they live here and not in a motif file.
part("star", "at", 12, function(p) return num(p, "r", 4.5) end, function(p)
    local r, col = num(p, "r", 4.5), color(p, "c", "FFFFFF")
    return function(a, o) sparkle4(a, o, 0, 0, r, col()) end
end)
part("dot", "at", 20, function(p) return num(p, "r", 1.2) end, function(p)
    local r, col = num(p, "r", 1.2), color(p, "c", "FFFFFF")
    local alpha = math.max(0, math.min(255, math.floor(num(p, "alpha", 0))))
    return function(a, o) lellipse(a, o, 0, 0, r, r, col(), alpha) end
end)

-- What motif files get from the engine.
local LIB = {
    hex_to_ass = hex_to_ass, C = C,
    art_shape = art_shape, path_poly = path_poly, path_ellipse = path_ellipse, path_line = path_line,
    lpts = lpts, lpoly = lpoly, lellipse = lellipse, star_pts = star_pts, sparkle4 = sparkle4,
    num = num, color = color, part = part,
}

local motif_tried = {}
local function find_part(name)
    local def = PARTS[name]
    if def then return def end
    local file = PART_FILE[name]
    if file and not motif_tried[file] then
        motif_tried[file] = true
        local chunk, err = loadfile(paths.theme_art(file))
        if not chunk then
            msg.warn("MSC overlay: cannot load art motif " .. file .. ": " .. tostring(err))
        else
            local ok, result = pcall(chunk, LIB)
            if not ok then msg.warn("MSC overlay: art motif " .. file .. " failed: " .. tostring(result)) end
        end
    end
    return PARTS[name]
end

local function make_item(def, p)
    local s = num(p, "s", 1)
    local ext = def.ext
    if type(ext) == "function" then ext = ext(p) end
    local y, kind, draw = num(p, "y", def.y or 0), def.kind, def.make(p)
    return {
        dx = num(p, "dx", 0),
        ext = num(p, "ext", ext * s),
        fn = function(a, x, y0, u)
            local oy = y0 + y * u
            if kind == "base" then oy = y0 + 47 * u elseif kind == "top" then oy = y0 end
            draw(a, { x = x, y = oy, s = u * s })
        end,
    }
end

local scenes = {}   -- theme id -> list of items, or false when the theme has no art

local function scene_for(name)
    local scene = scenes[name]
    if scene == nil then
        scene = false
        local th = THEMES[name]
        if th and th.art and #th.art > 0 then
            local list = {}
            for _, e in ipairs(th.art) do
                local def = find_part(e.name)
                local ok, item
                if def then ok, item = pcall(make_item, def, e.p) end
                if ok then
                    list[#list + 1] = item
                else
                    msg.warn("MSC overlay: skipped art '" .. e.name .. "' in theme " .. name)
                end
            end
            if #list > 0 then scene = list end
        end
        scenes[name] = scene
    end
    return scene
end

-- The art is static, so its ASS text is built once per theme/geometry and then
-- replayed. This avoids regenerating ~100 shapes on every hover re-render.
local art_cache, art_cache_n = {}, 0

function M.draw(a, name, rx, y0, h, maxw)
    local scene = scene_for(name)
    if not scene or h <= 0 then return end
    local u = h / ART_H
    local avail = math.min(maxw / u, ART_MAX)
    if avail < ART_MIN then return end

    local key = string.format("%s|%.1f|%.1f|%.1f|%.1f", name, rx, y0, h, avail)
    local cached = art_cache[key]
    if cached then
        a:new_event()
        a:append(cached)
        return
    end

    local start = #a.text
    for _, it in ipairs(scene) do
        if it.dx + it.ext <= avail then it.fn(a, rx - it.dx * u, y0, u) end
    end
    -- keep the generated text (without its leading event separator) for next time
    if art_cache_n >= 8 then art_cache, art_cache_n = {}, 0 end  -- e.g. after many resizes
    art_cache[key] = (a.text:sub(start + 1):gsub("^\n", ""))
    art_cache_n = art_cache_n + 1
end


function M.has(name) return scene_for(name) and true or false end

return M
