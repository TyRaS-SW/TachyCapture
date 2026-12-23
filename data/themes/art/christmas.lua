-- christmas - Christmas banner parts
-- Parts: tree, gift, snowflake.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local hex_to_ass = L.hex_to_ass
local art_shape, path_ellipse, path_line, lpoly, lellipse, star_pts, num, part =
    L.art_shape, L.path_ellipse, L.path_line, L.lpoly, L.lellipse, L.star_pts, L.num, L.part

-- ---------------- Christmas ----------------
local function xmas_tree(a, o)      -- o = base center, ~46 units tall
    lellipse(a, o, 0, 0, 20, 2.6, hex_to_ass("FFFFFF"), 0x58)
    lpoly(a, o, { -2.6, -7, 2.6, -7, 2.6, 0, -2.6, 0 }, hex_to_ass("7A4A24"))
    lpoly(a, o, { -16, -6, 16, -6, 0, -21 }, hex_to_ass("1B7F3C"))
    lpoly(a, o, { -13, -15, 13, -15, 0, -30 }, hex_to_ass("24A04E"))
    lpoly(a, o, { -10, -25, 10, -25, 0, -39 }, hex_to_ass("34C760"))
    -- snow on the tips of the tiers
    lpoly(a, o, { -3.2, -34, 3.2, -34, 0, -39 }, hex_to_ass("F4FBFF"), 0x30)
    lpoly(a, o, { -5.2, -25.8, 5.2, -25.8, 2.8, -30, -2.8, -30 }, hex_to_ass("F4FBFF"), 0x50)
    lpoly(a, o, star_pts(0, -40.5, 5.2, 2.3, 5, -math.pi / 2), hex_to_ass("FFD24A"))
    local orn = {
        { -8, -9, "E63946" }, { 8, -10, "FFD24A" }, { -4, -19, "5AC8FA" },
        { 5, -20, "E63946" }, { -1.5, -31, "FFD24A" }, { 3, -29, "5AC8FA" },
    }
    for _, d in ipairs(orn) do
        lellipse(a, o, d[1], d[2], 1.9, 1.9, hex_to_ass(d[3]))
    end
end

local function xmas_gift(a, o)      -- o = base center
    lellipse(a, o, 0, 0, 12, 2.2, hex_to_ass("FFFFFF"), 0x58)
    lpoly(a, o, { -8, -11, 8, -11, 8, 0, -8, 0 }, hex_to_ass("D62839"))
    lpoly(a, o, { -9, -15, 9, -15, 9, -10.5, -9, -10.5 }, hex_to_ass("A81C2C"))
    lpoly(a, o, { -1.6, -15, 1.6, -15, 1.6, 0, -1.6, 0 }, hex_to_ass("FFD24A"))
    lellipse(a, o, -3.4, -17.4, 3.4, 2.3, hex_to_ass("FFD24A"))
    lellipse(a, o, 3.4, -17.4, 3.4, 2.3, hex_to_ass("FFD24A"))
    lellipse(a, o, 0, -16.2, 1.7, 1.7, hex_to_ass("E8B923"))
end

local function snowflake(a, o, cx, cy, r)
    art_shape(a, hex_to_ass("E6F6FF"), 0x20, function()
        for k = 0, 2 do
            local ang = k * math.pi / 3
            local dx, dy = math.cos(ang) * r, math.sin(ang) * r
            path_line(a, o.x + (cx - dx) * o.s, o.y + (cy - dy) * o.s,
                o.x + (cx + dx) * o.s, o.y + (cy + dy) * o.s, math.max(1.1 * o.s, 1))
        end
        path_ellipse(a, o.x + cx * o.s, o.y + cy * o.s, 1.2 * o.s, 1.2 * o.s)
    end)
end

part("tree", "base", nil, 22, function() return xmas_tree end)
part("gift", "base", nil, 13, function() return xmas_gift end)
part("snowflake", "at", 12, 4, function(p)
    local r = num(p, "r", 3)
    return function(a, o) snowflake(a, o, 0, 0, r) end
end)
