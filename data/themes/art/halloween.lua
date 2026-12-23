-- halloween - Halloween banner parts
-- Parts: pumpkin, bat, moon, web.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local hex_to_ass, C = L.hex_to_ass, L.C
local art_shape, path_ellipse, path_line, lpoly, lellipse, num, part =
    L.art_shape, L.path_ellipse, L.path_line, L.lpoly, L.lellipse, L.num, L.part

local function hw_pumpkin(a, o)     -- o = base center, ~34 units tall
    lellipse(a, o, 0, 0, 20, 2.2, hex_to_ass("000000"), 0x70)
    lellipse(a, o, -9.5, -13, 10.5, 12.5, hex_to_ass("E85D04"))
    lellipse(a, o, 9.5, -13, 10.5, 12.5, hex_to_ass("E85D04"))
    lellipse(a, o, 0, -13.5, 10, 13.5, hex_to_ass("FF8A1F"))
    lpoly(a, o, { -2.2, -26, 2.2, -26, 3.6, -33, -0.6, -32 }, hex_to_ass("5C9A1E"))
    local face = hex_to_ass("1A0C03")
    lpoly(a, o, { -9, -15, -3.2, -15, -6.2, -21 }, face)
    lpoly(a, o, { 3.2, -15, 9, -15, 6.2, -21 }, face)
    lpoly(a, o, { -1.3, -12.5, 1.3, -12.5, 0, -14.8 }, face)
    lpoly(a, o, { -10, -10, -7, -7.4, -3.5, -10, 0, -7.4, 3.5, -10, 7, -7.4, 10, -10,
                  7.5, -4.6, 3.8, -3.2, 0, -3, -3.8, -3.2, -7.5, -4.6 }, face)
end

local function hw_bat(a, o)         -- o = center
    local c1, c2 = hex_to_ass("7B49C0"), hex_to_ass("9A6BDC")
    local wing = { 1, -1.5, 4.5, -5.5, 10, -7.5, 14, -5.5, 11.8, -3.6, 10.2, -1.2,
                   8, -3, 6, 0.4, 4, -1.2, 1.5, 1 }
    local mir = {}
    for i = 1, #wing, 2 do mir[i] = -wing[i]; mir[i + 1] = wing[i + 1] end
    lpoly(a, o, wing, c1)
    lpoly(a, o, mir, c1)
    lellipse(a, o, 0, 0.5, 2.3, 3.3, c2)
    lellipse(a, o, 0, -3, 2, 2, c2)
    lpoly(a, o, { -1.9, -4.2, -0.9, -6.8, -0.2, -4.6 }, c2)
    lpoly(a, o, { 1.9, -4.2, 0.9, -6.8, 0.2, -4.6 }, c2)
    lellipse(a, o, -0.8, -3.2, 0.55, 0.55, hex_to_ass("FFE066"))
    lellipse(a, o, 0.8, -3.2, 0.55, 0.55, hex_to_ass("FFE066"))
end

local function hw_moon(a, o, r)     -- o = center
    lellipse(a, o, 0, 0, r, r, hex_to_ass("FFE9A8"))
    lellipse(a, o, r * 0.5, -r * 0.15, r * 0.84, r * 0.84, C.panel)
end

local function hw_web(a, o)         -- o = top-right corner of the banner
    local R = 40
    local col, alpha = hex_to_ass("D8D2E6"), 0x48
    local angs = { 0, 22.5, 45, 67.5, 90 }
    local dirs = {}
    for i, d in ipairs(angs) do
        local r = math.rad(d)
        dirs[i] = { -math.cos(r), math.sin(r) }
    end
    art_shape(a, col, alpha, function()
        for _, d in ipairs(dirs) do
            path_line(a, o.x, o.y, o.x + d[1] * R * o.s, o.y + d[2] * R * o.s, math.max(0.9 * o.s, 1))
        end
        for _, f in ipairs({ 0.3, 0.55, 0.8, 1.0 }) do
            for i = 1, #dirs - 1 do
                local x1, y1 = dirs[i][1] * R * f, dirs[i][2] * R * f
                local x2, y2 = dirs[i + 1][1] * R * f, dirs[i + 1][2] * R * f
                -- slight sag toward the corner makes it read as a web
                local mx, my = (x1 + x2) / 2 * 0.94, (y1 + y2) / 2 * 0.94
                path_line(a, o.x + x1 * o.s, o.y + y1 * o.s, o.x + mx * o.s, o.y + my * o.s,
                    math.max(0.9 * o.s, 1))
                path_line(a, o.x + mx * o.s, o.y + my * o.s, o.x + x2 * o.s, o.y + y2 * o.s,
                    math.max(0.9 * o.s, 1))
            end
        end
    end)
    -- little spider hanging from the web
    local hx = dirs[4][1] * R * 0.8
    local hy = dirs[4][2] * R * 0.8
    local sy_ = 41
    local sp = hex_to_ass("B9A6DA")
    art_shape(a, sp, 0x20, function()
        path_line(a, o.x + hx * o.s, o.y + hy * o.s, o.x + hx * o.s, o.y + (sy_ - 2) * o.s,
            math.max(0.7 * o.s, 1))
        path_ellipse(a, o.x + hx * o.s, o.y + sy_ * o.s, 2.6 * o.s, 2.8 * o.s)
        for k = -1, 1, 2 do
            for j = 0, 3 do
                local yy = sy_ - 2 + j * 1.6
                path_line(a, o.x + hx * o.s, o.y + yy * o.s,
                    o.x + (hx + k * 5.2) * o.s, o.y + (yy + (j - 1.5) * 1.5) * o.s,
                    math.max(0.8 * o.s, 1))
            end
        end
    end)
end

part("pumpkin", "base", nil, 21, function() return hw_pumpkin end)
part("bat", "at", 17, 14, function() return hw_bat end)
part("moon", "at", 17, 10, function(p)
    local r = num(p, "r", 9.5)
    return function(a, o) hw_moon(a, o, r) end
end)
part("web", "top", nil, 40, function() return hw_web end)
