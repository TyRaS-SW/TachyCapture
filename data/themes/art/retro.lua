-- retro - Retro banner parts (pixel sprites, game controller, arcade joystick)
-- Parts: sprite, gamepad, joystick.
-- Loaded on demand by core.lua the first time a theme uses one of its parts.
-- Receives the shared drawing library from core.lua and registers its parts.
local L = ...
local hex_to_ass, C = L.hex_to_ass, L.C
local art_shape, path_poly, lpts, lpoly, lellipse, num, color, part =
    L.art_shape, L.path_poly, L.lpts, L.lpoly, L.lellipse, L.num, L.color, L.part

local amber, green, teal = hex_to_ass("D4A94A"), hex_to_ass("9CCB7A"), hex_to_ass("7FB6A4")
local red, cream = hex_to_ass("C45C4A"), hex_to_ass("DDE8CF")

local SHAPES = {
    invader = {
        "..X.....X..", "...X...X...", "..XXXXXXX..", ".XX.XXX.XX.",
        "XXXXXXXXXXX", "X.XXXXXXX.X", "X.X.....X.X", "...XX.XX...",
    },
    squid = {
        "...XX...", "..XXXX..", ".XXXXXX.", "XX.XX.XX",
        "XXXXXXXX", "..X..X..", ".X.XX.X.", "X.X..X.X",
    },
    heart = { ".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..." },
    diamond = { "..X..", ".XXX.", "XXXXX", ".XXX.", "..X.." },
}

-- Pixel sprite: one ASS event for the whole sprite, one square per "X".
local function draw_sprite(a, o, rows, px, col)
    local h, w = #rows, #rows[1]
    art_shape(a, col, 0, function()
        for r = 1, h do
            local line = rows[r]
            for c = 1, w do
                if line:sub(c, c) == "X" then
                    local x0, y0 = (c - 1 - w / 2) * px, (r - 1 - h / 2) * px
                    path_poly(a, lpts(o, { x0, y0, x0 + px, y0, x0 + px, y0 + px, x0, y0 + px }))
                end
            end
        end
    end)
end
-- Generic game controller: body, d-pad, 4 face buttons, shoulders.
local function gamepad(a, o)
    lpoly(a, o, { -14, -9, 14, -9, 19, -8, 23, -4, 26, 5, 26, 10, 23, 11.5, 19, 9, 15, 5,
                  -15, 5, -19, 9, -23, 11.5, -26, 10, -26, 5, -23, -4, -19, -8 }, green)
    lpoly(a, o, { -20, -11.5, -11, -11.5, -11, -8.5, -20, -8.5 }, teal)    -- left shoulder
    lpoly(a, o, { 11, -11.5, 20, -11.5, 20, -8.5, 11, -8.5 }, teal)        -- right shoulder
    lpoly(a, o, { -15.6, -5.5, -12.4, -5.5, -12.4, -2.6, -9.5, -2.6, -9.5, 0.6, -12.4, 0.6,
                  -12.4, 3.5, -15.6, 3.5, -15.6, 0.6, -18.5, 0.6, -18.5, -2.6, -15.6, -2.6 }, C.panel)  -- d-pad
    for _, b in ipairs({ { 14, -4.6 }, { 17.6, -1 }, { 14, 2.6 }, { 10.4, -1 } }) do
        lellipse(a, o, b[1], b[2], 2, 2, C.panel)                    -- face buttons
    end
    lpoly(a, o, { -6, -1, -2, -1, -2, 0.6, -6, 0.6 }, C.panel)       -- select / start
    lpoly(a, o, { 2, -1, 6, -1, 6, 0.6, 2, 0.6 }, C.panel)
end
-- Generic arcade joystick: base plate, shaft and red ball.
local function joystick(a, o)
    lpoly(a, o, { -10, 6, 10, 6, 12.5, 11, -12.5, 11 }, amber)
    lpoly(a, o, { -1.3, -6, 1.3, -6, 1.3, 6, -1.3, 6 }, cream)
    lellipse(a, o, 0, -9, 5, 5, red)
    lellipse(a, o, -1.6, -10.6, 1.6, 1.3, cream, 0x60)
end

local function rows_of(p) return SHAPES[p.shape or "invader"] or SHAPES.invader end
part("sprite", "at", 20, function(p) return #rows_of(p)[1] * num(p, "px", 2) / 2 end, function(p)
    local rows, px, col = rows_of(p), num(p, "px", 2), color(p, "c", "D4A94A")
    return function(a, o) draw_sprite(a, o, rows, px, col()) end
end)
part("gamepad", "at", 26, 26, function() return gamepad end)
part("joystick", "at", 26, 12, function() return joystick end)
