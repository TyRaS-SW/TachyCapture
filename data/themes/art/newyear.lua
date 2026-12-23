-- newyear - New Year banner parts
-- Parts: burst, confetti.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local art_shape, path_poly, path_ellipse, path_line, num, color, part =
    L.art_shape, L.path_poly, L.path_ellipse, L.path_line, L.num, L.color, L.part

local function ny_burst(a, o, r, c1, c2)   -- o = center
    local rays = { {}, {} }
    for i = 0, 11 do
        local ang = i * math.pi / 6
        local cs, sn = math.cos(ang), math.sin(ang)
        local long = (i % 2 == 0)
        local r0, r1 = r * 0.3, r * (long and 0.78 or 0.6)
        local list = rays[long and 1 or 2]
        list[#list + 1] = { cs * r0, sn * r0, cs * r1, sn * r1, cs * r * 0.97, sn * r * 0.97,
                            long and 1.7 or 1.3 }
    end
    for idx, col in ipairs({ c1, c2 }) do
        art_shape(a, col, 0, function()
            for _, d in ipairs(rays[idx]) do
                path_line(a, o.x + d[1] * o.s, o.y + d[2] * o.s, o.x + d[3] * o.s, o.y + d[4] * o.s,
                    math.max(1.3 * o.s, 1))
                path_ellipse(a, o.x + d[5] * o.s, o.y + d[6] * o.s, d[7] * o.s, d[7] * o.s)
            end
            if idx == 1 then path_ellipse(a, o.x, o.y, 2.2 * o.s, 2.2 * o.s) end
        end)
    end
end

local function ny_confetti(a, o, list)  -- list of { cx, cy, angle_deg, colour }
    local seen = {}
    for _, d in ipairs(list) do
        if not seen[d[4]] then
            seen[d[4]] = true
            art_shape(a, d[4], 0, function()
                for _, e in ipairs(list) do
                    if e[4] == d[4] then
                        local ang = math.rad(e[3])
                        local cs, sn = math.cos(ang), math.sin(ang)
                        local w, h = 2.6, 1.3
                        local pts = {}
                        for _, p in ipairs({ { -w, -h }, { w, -h }, { w, h }, { -w, h } }) do
                            pts[#pts + 1] = o.x + (e[1] + p[1] * cs - p[2] * sn) * o.s
                            pts[#pts + 1] = o.y + (e[2] + p[1] * sn + p[2] * cs) * o.s
                        end
                        path_poly(a, pts)
                    end
                end
            end)
        end
    end
end

part("burst", "at", 24, function(p) return num(p, "r", 14) end, function(p)
    local r, c1, c2 = num(p, "r", 14), color(p, "c1", "FFD54A"), color(p, "c2", "FFFFFF")
    return function(a, o) ny_burst(a, o, r, c1(), c2()) end
end)
part("confetti", "top", nil, 4, function(p)
    local y, angle, col = num(p, "y", 20), num(p, "angle", 0), color(p, "c", "FFD54A")
    return function(a, o) ny_confetti(a, o, { { 0, y, angle, col() } }) end
end)
