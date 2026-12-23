-- cyberpunk - Cyberpunk banner parts (neon skyline, synthwave sun, flying cars)
-- Parts: building, sun, car.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local hex_to_ass = L.hex_to_ass
local art_shape, path_poly, lpts, lpoly, lellipse, num, color, part =
    L.art_shape, L.path_poly, L.lpts, L.lpoly, L.lellipse, L.num, L.color, L.part

local cyan, mag = hex_to_ass("00E5FF"), hex_to_ass("FF2BD6")
local body, white = hex_to_ass("1F1442"), hex_to_ass("F5F0FF")
local wins = { cyan, mag, hex_to_ass("FFE600") }

-- Tower with a neon roof line and a deterministic pattern of lit windows.
local function building(a, o, w, h, seed, edge, antenna)
    local hw = w / 2
    lpoly(a, o, { -hw, -h, hw, -h, hw, 0, -hw, 0 }, body)
    lpoly(a, o, { -hw, -h, hw, -h, hw, -h + 1.1, -hw, -h + 1.1 }, edge)
    if antenna then
        lpoly(a, o, { -0.4, -h - 7, 0.4, -h - 7, 0.4, -h, -0.4, -h }, edge)
        lellipse(a, o, 0, -h - 7.5, 1.3, 1.3, mag)
    end
    local nx, ny = math.floor((w - 2) / 4), math.floor((h - 5) / 5)
    local x0 = -(nx * 4 - 1.6) / 2
    local groups = { {}, {}, {} }
    for j = 0, ny - 1 do
        for i = 0, nx - 1 do
            local v = (i * 7 + j * 5 + seed * 3) % 7
            if v < 3 then
                local wx, wy = x0 + i * 4, -h + 4 + j * 5
                local g = groups[v + 1]
                g[#g + 1] = { wx, wy, wx + 2.4, wy, wx + 2.4, wy + 2.4, wx, wy + 2.4 }
            end
        end
    end
    for k = 1, 3 do
        local g = groups[k]
        if #g > 0 then
            art_shape(a, wins[k], 0x18, function()
                for _, p in ipairs(g) do path_poly(a, lpts(o, p)) end
            end)
        end
    end
end
-- Synthwave sun: horizontal bands with growing gaps toward the bottom.
local SUN_BANDS = {
    { -17, -10, "FFE600" }, { -10, -4, "FFB000" }, { -4, 1.5, "FF6A3D" },
    { 3.5, 6.5, "FF3D8B" }, { 8.5, 10.8, "FF2BD6" }, { 12.5, 14.2, "D81BE0" },
    { 15.5, 16.6, "A312D6" },
}
local function sun(a, o)
    local r = 17
    lellipse(a, o, 0, 0, r * 1.22, r * 1.22, mag, 0xE6)   -- soft glow
    for _, b in ipairs(SUN_BANDS) do
        local pts, n = {}, 8
        for i = 0, n do
            local y = b[1] + (b[2] - b[1]) * i / n
            pts[#pts + 1] = math.sqrt(math.max(r * r - y * y, 0))
            pts[#pts + 1] = y
        end
        for i = n, 0, -1 do
            local y = b[1] + (b[2] - b[1]) * i / n
            pts[#pts + 1] = -math.sqrt(math.max(r * r - y * y, 0))
            pts[#pts + 1] = y
        end
        lpoly(a, o, pts, hex_to_ass(b[3]))
    end
end
local function car(a, o)   -- flies to the left, light trail behind
    lpoly(a, o, { 5, -1.2, 30, -0.3, 30, 0.7, 5, 1.6 }, mag, 0x60)
    lpoly(a, o, { 5, -0.5, 18, -0.1, 18, 0.4, 5, 0.9 }, white, 0x50)
    lellipse(a, o, 0, 0, 8, 2.6, cyan)
    lellipse(a, o, -1.2, -2, 3.8, 2.4, white)
    lellipse(a, o, 6.6, 0.2, 1.2, 1, mag)
end

part("building", "base", nil, function(p) return num(p, "w", 16) / 2 end, function(p)
    local w, h, seed = num(p, "w", 16), num(p, "h", 30), num(p, "seed", 1)
    local edge, antenna = color(p, "c", "00E5FF"), (p.antenna ~= nil and p.antenna ~= "0")
    return function(a, o) building(a, o, w, h, seed, edge(), antenna) end
end)
part("sun", "at", 25, 21, function() return sun end)
part("car", "at", 15, 9, function() return car end)
