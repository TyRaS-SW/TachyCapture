-- msc_logo.lua - Header logo for the menu: vector monitor with the version inside.
-- Used by msc_overlay.lua. All sizes are design units (1280x720), scaled by s.
local M = {}

-- Fixed brand colors (ASS BGR order).
local BLUE   = "FF9E4A"   -- #4A9EFF frame and stand
local BEZEL  = "221A14"   -- #141A22
local SCREEN = "783A1B"   -- #1B3A78 dark blue
local LED    = "7FD035"   -- #35D07F
local WHITE  = "FFFFFF"

-- Icon size: 1.0 = original, 1.1 = 10% bigger, 1.15 = recommended maximum.
local ICON_SCALE = 1.1

-- Centers icon (50 wide) + gap (8) + name (142) in the 232 wide title block.
local LEFT = (232 - (50 * ICON_SCALE + 8 + 142)) / 2
local CENTER = LEFT + 25 * ICON_SCALE
M.title_x = LEFT + 50 * ICON_SCALE + 8

-- Version text. Tune these if it looks too big or too small.
local FONT_SIZE = 17      -- size used by short versions such as 8.0.0
local MAX_WIDTH = 36      -- the screen is 42 wide

local function shape(a, colour, draw)
    a:new_event()
    a:append(string.format("{\\an7\\pos(0,0)\\bord0\\shad0\\1a&H00&\\1c&H%s&}", colour))
    a:draw_start()
    draw()
    a:draw_stop()
end

-- Estimated width of the text for a font size of 1 (Segoe UI Bold).
local function width_factor(str)
    local w = 0
    for ch in str:gmatch(".") do
        if ch:match("%d") then w = w + 0.44
        elseif ch == "." then w = w + 0.21
        else w = w + 0.48 end
    end
    return w
end

-- "v8.0.0" -> "8.0.0"; "vUnknown" (no version in mpv.conf) -> "?"
function M.label(version)
    return tostring(version or ""):match("^[vV]?(%d.*)$") or "?"
end

function M.font_size(label)
    return math.min(FONT_SIZE, MAX_WIDTH / math.max(width_factor(label), 0.01))
end

-- x, y: top-left corner of the header in screen pixels.
-- text_raw: U.text_raw, so the number uses the same font as the rest of the menu.
function M.draw(a, x, y, s, version, text_raw)
    -- The shapes below are laid out around the point (41.5, 32); scale around it.
    x = x + (CENTER - 41.5 * ICON_SCALE) * s
    y = y + 32 * (1 - ICON_SCALE) * s
    s = s * ICON_SCALE
    local function box(colour, x0, y0, x1, y1, r)
        shape(a, colour, function()
            a:round_rect_cw(x + x0 * s, y + y0 * s, x + x1 * s, y + y1 * s, r * s)
        end)
    end

    -- Stand: neck and foot.
    shape(a, BLUE, function()
        a:move_to(x + 37.5 * s, y + 44 * s)
        a:line_to(x + 45.5 * s, y + 44 * s)
        a:line_to(x + 47.5 * s, y + 48 * s)
        a:line_to(x + 35.5 * s, y + 48 * s)
    end)
    box(BLUE, 33, 47.5, 50, 50.5, 1.5)

    -- Monitor: blue frame, dark bezel, blue screen and led.
    box(BLUE,   16.5, 13.5, 66.5, 44.5, 5)
    box(BEZEL,  18.3, 15.3, 64.7, 42.7, 3.5)
    box(SCREEN, 20.5, 17,   62.5, 40.3, 2)
    box(LED,    40.6, 40.8, 42.4, 42.2, 0.7)

    local label = M.label(version)
    local size = M.font_size(label)
    -- The small offset centers the digits optically inside the screen.
    text_raw(a, x + 41.5 * s, y + (28.65 - size * 0.05) * s,
             "{\\1c&H" .. WHITE .. "&}" .. label, size * s, true, 5)
end

return M
