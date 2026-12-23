-- midnight - Midnight banner parts (moon, ringed planet, comet)
-- Parts: crescent, planet, comet.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local hex_to_ass, C = L.hex_to_ass, L.C
local lpoly, lellipse, color, part =
    L.lpoly, L.lellipse, L.color, L.part

local violet, sky = hex_to_ass("8B7CFF"), hex_to_ass("38BDF8")
local ice, white, lilac = hex_to_ass("E6ECFF"), hex_to_ass("FFFFFF"), hex_to_ass("B7ACFF")

local function planet(a, o)
    lellipse(a, o, 0, 0, 15.5, 3.8, sky, 0x50)          -- ring (back)
    lellipse(a, o, 0, 0, 7.6, 7.6, violet)
    lellipse(a, o, -2.4, -2.6, 3.2, 3.2, lilac, 0x60)
    local pts = {}                                      -- ring (front band)
    for i = 0, 12 do
        local t = math.pi * i / 12
        pts[#pts + 1] = math.cos(t) * 15.5
        pts[#pts + 1] = math.sin(t) * 3.8
    end
    for i = 12, 0, -1 do
        local t = math.pi * i / 12
        pts[#pts + 1] = math.cos(t) * 15.5
        pts[#pts + 1] = math.sin(t) * 1.9
    end
    lpoly(a, o, pts, sky)
end
local function comet(a, o)   -- o = head; the tail trails up and to the right
    lpoly(a, o, { 0, -1.1, 22, -9, 22, -7.4, 0, 1.1 }, sky, 0x60)
    lpoly(a, o, { 0, -0.8, 12, -5.3, 12, -4.3, 0, 0.8 }, ice, 0x30)
    lellipse(a, o, 0, 0, 1.9, 1.9, white)
end

part("crescent", "at", 24, 13, function(p)
    local col = color(p, "c", "E6ECFF")
    return function(a, o)
        lellipse(a, o, 0, 0, 12, 12, col())
        lellipse(a, o, 5.4, -2.4, 10.2, 10.2, C.panel)   -- bite that makes the crescent
    end
end)
part("planet", "at", 27, 16, function() return planet end)
part("comet", "at", 30, 4, function() return comet end)
