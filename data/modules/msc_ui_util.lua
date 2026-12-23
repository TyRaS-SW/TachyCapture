-- msc_ui_util.lua - For TachyCapture - By TyRaS-SW
-- Pure helper functions of msc_overlay.lua (string, geometry and ASS drawing
-- helpers). They keep no state and do not depend on anything in the overlay, so
-- they live here: the overlay chunk has a hard Lua limit of 200 local variables,
-- and every helper moved out frees one slot for the overlay itself.
-- Loaded once by msc_overlay.lua:  local U = dofile(<root>/data/modules/msc_ui_util.lua)

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function hex_to_ass(hex)
    local r, g, b = tostring(hex or ""):match("^#?(%x%x)(%x%x)(%x%x)$")
    if not r then return nil end
    return (b .. g .. r):upper()
end

-- ------------------------------------------------------------
-- Localization (T)
-- ------------------------------------------------------------
local function keyof(s)
    return trim((s or ""):gsub("[^%w ]", "")):lower()
end

local function num(s)
    if not s or s:match("EXCEPTION") or s:match("ERROR") then return nil end
    local out
    for line in s:gmatch("[^\r\n]+") do
        local n = line:match("^%s*(%d+)%s*$")
        if n then out = tonumber(n) end
    end
    return out
end

local function checked(s)
    if not s then return nil end
    local p, v = s:match('get%(%s*"([^"]+)"%s*%)%s*==%s*(.-)%s*$')
    if not p then return nil end
    return p, (v:match('^"(.*)"$') or v)
end

-- Guard against nil AND boolean false (tostring(v or "") broke ==false).
local function canon(v)
    if v == nil then return "" end
    if type(v) == "boolean" then
        return v and "yes" or "no"
    end
    v = tostring(v)
    if v == "true" or v == "yes" or v == "1" then return "yes" end
    if v == "false" or v == "no" or v == "0" then return "no" end
    local a, b = v:match("^(%d+%.?%d*):(%d+%.?%d*)$")
    if a then return string.format("%.6g", tonumber(a) / tonumber(b)) end
    local n = tonumber(v)
    return n and string.format("%.6g", n) or v
end

local function hierarchy(items)
    local rootnode = { indent = -1, children = {} }
    local st = { rootnode }
    for _, x in ipairs(items) do
        while #st > 1 and x.indent <= st[#st].indent do
            table.remove(st)
        end
        st[#st].children[#st[#st].children + 1] = x
        if not x.command then
            st[#st + 1] = x
        end
    end
    return rootnode.children
end

-- Commands that close the overlay immediately after running.
local function is_close_after_command(c)
    if not c then return false end
    local lower = c:lower()
    if lower == "screenshot" or lower:match("^screenshot%s") then
        return true
    end
    if lower:match("^script%-message%s+msc%-screenshot") then
        return true
    end
    if lower:find("screenshot%s+window") or lower:match("^script%-message%s+msc%-window%-screenshot") then
        return true
    end
    if lower:find("autocompress", 1, true) and lower:find("toggle%-record") then
        return true
    end
    if lower:find("toggle%-stats") then
        return true
    end
    return false
end

-- ------------------------------------------------------------
-- Auto-hide (SHADERS / SHAPES / CROPS / BEZELS only)
-- ------------------------------------------------------------
local function is_auto_hide_section(s)
    local k = s and s.key_en or ""
    return k == "shaders" or k == "shapes" or k == "crops" or k == "bezels"
end

-- ------------------------------------------------------------
-- Drawing helpers
-- ------------------------------------------------------------
local function rect(a, x, y, w, h, colour, alpha)
    a:new_event()
    a:append(string.format("{\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%02X&}", colour, alpha or 0))
    a:draw_start()
    a:rect_cw(x, y, x + w, y + h)
    a:draw_stop()
end

-- No brace escaping: only for fully script-controlled strings (inline tags).
local function text_raw(a, x, y, s, size, bold, align)
    a:new_event()
    a:append(string.format(
        "{\\pos(%.1f,%.1f)\\an%d\\bord0\\shad0\\fs%.1f\\b%d\\fnSegoe UI}",
        x, y, align or 4, size, bold and 1 or 0))
    a:append(tostring(s))
end

local function cross(a, x, y, r, t, colour)
    local st = string.format("{\\pos(0,0)\\bord0\\shad0\\1c&H%s&}", colour)
    a:new_event()
    a:append(st)
    a:draw_start()
    a:move_to(x - r, y - r + t)
    a:line_to(x - r + t, y - r)
    a:line_to(x + r, y + r - t)
    a:line_to(x + r - t, y + r)
    a:draw_stop()
    a:new_event()
    a:append(st)
    a:draw_start()
    a:move_to(x - r, y + r - t)
    a:line_to(x - r + t, y + r)
    a:line_to(x + r, y - r + t)
    a:line_to(x + r - t, y - r)
    a:draw_stop()
end

-- ------------------------------------------------------------
-- Text truncation
-- ------------------------------------------------------------
-- ------------------------------------------------------------
-- Text width estimation (calibrated against real renders of Segoe UI at 1920x1080)
-- Width of a char = advance (em/1000) * EM_TO_FS * font_size. EM_TO_FS converts the
-- font's em into libass "\\fs" units (the cell height is ~1.33 em).
-- Measured on real screenshots: 0.743-0.753 for every sample, so 0.755 leaves a hair of safety.
-- ------------------------------------------------------------
local EM_TO_FS = 0.755
local ASCII_EM = { [" "]=274, ["!"]=300, ["\""]=390, ["#"]=620, ["%"]=830, ["&"]=740, ["\'"]=220, ["("]=310, [")"]=310, ["*"]=410, ["+"]=570, [","]=250, ["-"]=320, ["."]=250, ["/"]=380, [":"]=260, [";"]=260, ["?"]=470, ["_"]=500, ["0"]=550, ["1"]=550, ["2"]=550, ["3"]=550, ["4"]=550, ["5"]=550, ["6"]=550, ["7"]=550, ["8"]=550, ["9"]=550, ["A"]=690, ["B"]=600, ["C"]=640, ["D"]=720, ["E"]=530, ["F"]=500, ["G"]=730, ["H"]=720, ["I"]=260, ["J"]=330, ["K"]=590, ["L"]=470, ["M"]=880, ["N"]=740, ["O"]=770, ["P"]=570, ["Q"]=770, ["R"]=590, ["S"]=540, ["T"]=540, ["U"]=710, ["V"]=650, ["W"]=980, ["X"]=610, ["Y"]=560, ["Z"]=560, ["a"]=500, ["b"]=590, ["c"]=440, ["d"]=590, ["e"]=520, ["f"]=330, ["g"]=590, ["h"]=580, ["i"]=250, ["j"]=250, ["k"]=500, ["l"]=250, ["m"]=880, ["n"]=580, ["o"]=570, ["p"]=590, ["q"]=590, ["r"]=350, ["s"]=410, ["t"]=350, ["u"]=580, ["v"]=480, ["w"]=770, ["x"]=460, ["y"]=480, ["z"]=410 }
local LATIN1_EM = { [241]=580, [225]=500, [233]=520, [237]=250, [243]=570, [250]=580, [252]=580, [209]=740, [193]=690, [201]=530, [211]=770, [191]=470, [161]=300 }

local function decode_cp(ch)
    local n, b1 = #ch, ch:byte(1)
    if n == 1 then return b1 end
    if n == 2 then return (b1 % 0x20) * 0x40 + (ch:byte(2) % 0x40) end
    if n == 3 then return (b1 % 0x10) * 0x1000 + (ch:byte(2) % 0x40) * 0x40 + (ch:byte(3) % 0x40) end
    return (b1 % 0x08) * 0x40000 + (ch:byte(2) % 0x40) * 0x1000 + (ch:byte(3) % 0x40) * 0x40 + (ch:byte(4) % 0x40)
end

-- Advance of one character, in em/1000.
local function char_em(ch, cp)
    if cp < 0x80 then return ASCII_EM[ch] or 550 end
    if LATIN1_EM[cp] then return LATIN1_EM[cp] end
    if cp < 0x2E80 then return 560 end                      -- other latin / symbols
    if cp == 0x3001 or cp == 0x3002 or cp == 0xFF0C or cp == 0xFF0E then return 600 end  -- 、。，．
    if cp == 0xFF08 or cp == 0xFF09 or cp == 0x300C or cp == 0x300D then return 600 end  -- （）「」
    if cp == 0x30FB or cp == 0xFF1A or cp == 0xFF1B then return 600 end                  -- ・：；
    if (cp >= 0x3040 and cp <= 0x30FF) then return 770 end  -- hiragana / katakana (proportional in the UI font)
    return 1000                                             -- kanji / full-width
end

-- Splits a UTF-8 string into characters: { {ch=, em=, wide=}, ... }
local function utf8_chars(str)
    local out, i, n = {}, 1, #str
    while i <= n do
        local b = str:byte(i)
        local len = 1
        if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
        local ch = str:sub(i, i + len - 1)
        local cp = decode_cp(ch)
        out[#out + 1] = { ch = ch, em = char_em(ch, cp), wide = cp >= 0x2E80 }
        i = i + len
    end
    return out
end

local function text_width(str, font_size)
    local w = 0
    for _, c in ipairs(utf8_chars(str)) do w = w + c.em end
    return w / 1000 * EM_TO_FS * font_size
end

local function truncate_text(str, max_width, font_size)
    if text_width(str, font_size) <= max_width then return str end
    local limit = max_width - text_width("...", font_size)
    local w, out = 0, {}
    for _, c in ipairs(utf8_chars(str)) do
        w = w + c.em / 1000 * EM_TO_FS * font_size
        if w > limit then break end
        out[#out + 1] = c.ch
    end
    return table.concat(out) .. "..."
end

-- Wraps a label into at most 2 lines. Line 2 is truncated with "..." if it
-- still does not fit. Breaks at spaces for latin text; text without spaces
-- (Japanese) breaks between characters. Returns line1, line2 (nil if it fits).
local NO_LINE_START = {
    ["、"]=true, ["。"]=true, [","]=true, ["."]=true, ["）"]=true, [")"]=true,
    ["」"]=true, ["』"]=true, ["】"]=true, ["・"]=true, ["ー"]=true, ["！"]=true, ["？"]=true,
    ["，"]=true, ["．"]=true, ["："]=true, ["；"]=true, ["!"]=true, ["?"]=true, [":"]=true,
}
local function first_char(s)
    local c = utf8_chars(s)[1]
    return c and c.ch or ""
end
local function count_char(s, ch)
    local n = 0
    for _, c in ipairs(utf8_chars(s)) do if c.ch == ch then n = n + 1 end end
    return n
end

local function wrap_label(str, max_width, font_size)
    if text_width(str, font_size) <= max_width then return str, nil end
    -- tokens: latin words / spaces / single wide chars
    local tokens, cur = {}, nil
    for _, c in ipairs(utf8_chars(str)) do
        if c.ch == " " then
            if cur then tokens[#tokens + 1] = cur; cur = nil end
            tokens[#tokens + 1] = { text = " ", space = true }
        elseif c.wide then
            if cur then tokens[#tokens + 1] = cur; cur = nil end
            tokens[#tokens + 1] = { text = c.ch, wide = true }
        else
            cur = cur or { text = "" }
            cur.text = cur.text .. c.ch
        end
    end
    if cur then tokens[#tokens + 1] = cur end

    local function join(from, to)
        local t = {}
        for j = from, to do t[#t + 1] = tokens[j].text end
        return table.concat(t)
    end

    -- i = index of the first token that goes to line 2
    local i, line1 = 1, ""
    while i <= #tokens do
        local t = tokens[i]
        local try = line1 .. t.text
        if t.space then
            if line1 == "" then i = i + 1 else
                local nxt = tokens[i + 1]
                if nxt and text_width(line1 .. " " .. nxt.text, font_size) <= max_width then
                    line1 = line1 .. " "; i = i + 1
                else i = i + 1; break end
            end
        elseif text_width(try, font_size) <= max_width then
            line1 = try; i = i + 1
        elseif line1 == "" then
            -- one single word longer than the line: break it by characters
            local acc = ""
            for _, c in ipairs(utf8_chars(t.text)) do
                if text_width(acc .. c.ch, font_size) > max_width then break end
                acc = acc .. c.ch
            end
            if acc == "" then acc = first_char(t.text) end
            line1 = acc
            tokens[i] = { text = t.text:sub(#acc + 1), wide = t.wide }
            if tokens[i].text == "" then i = i + 1 end
            break
        else
            break
        end
    end

    -- Nicer break #1: the break fell INSIDE a "(...)" written in Japanese (no spaces):
    -- move the whole parenthesis to line 2 when it fits there.
    if i > 2 and tokens[i] and not tokens[i].space and tokens[i - 1].wide then
        local depth, k = 0, nil
        for j = 1, i - 1 do
            local o, c = count_char(tokens[j].text, "("), count_char(tokens[j].text, ")")
            if depth == 0 and o > c then k = j end
            depth = depth + o - c
        end
        if depth > 0 and k and k > 1 and tokens[k - 1].space
           and text_width(join(k, #tokens), font_size) <= max_width then
            i = k
        end
    end
    -- Nicer break #2: never start line 2 with a closing mark (")", "、", "。" ...):
    -- carry the last character of line 1 down with it.
    while i > 2 and tokens[i] and NO_LINE_START[first_char(tokens[i].text)] and not tokens[i - 1].space do
        i = i - 1
    end

    local l1 = join(1, i - 1):gsub("%s+$", "")
    local l2 = join(i, #tokens):gsub("^%s+", "")
    if l2 == "" then return l1, nil end
    return l1, truncate_text(l2, max_width, font_size)
end

-- Estimated text width in "units": bytes are not characters in UTF-8.
-- 1-byte and 2-byte chars (latin, accents) = latin; 3/4-byte chars (CJK, kana) = wide.
local function text_units(name, latin, wide)
    local n = 0
    for i = 1, #name do
        local b = name:byte(i)
        if b < 0x80 or (b >= 0xC0 and b < 0xE0) then n = n + latin
        elseif b >= 0xE0 then n = n + wide end
        -- 0x80..0xBF are continuation bytes: already counted by their lead byte
    end
    return n
end

local function card_lock_key(h)
    if not h then return nil end
    return string.format("%.0f:%.0f:%.0f:%.0f",
        h[1] or 0, h[2] or 0, h[3] or 0, h[4] or 0)
end

-- 1px frame as four strips: each is a tiny bitmap. One shape (or a full rectangle
-- under the panel) costs the whole area at 4K.
local function frame(a, x, y, w, h, colour, alpha)
    rect(a, x, y, w, 1, colour, alpha)
    rect(a, x, y + h - 1, w, 1, colour, alpha)
    rect(a, x, y + 1, 1, h - 2, colour, alpha)
    rect(a, x + w - 1, y + 1, 1, h - 2, colour, alpha)
end

-- Rectangle where text can be drawn without a bezel covering it (a bezel is an image drawn
-- above all text). `dims` = osd-dimensions, `hole` = user-data/bezel_hole ("x0,y0,x1,y1").
-- Returns x, y, w, h, known; known is true only when the area really is narrower than the window.
local function safe_region(ow, oh, dims, hole)
    local x0, y0, x1, y1, known = 0, 0, ow, oh, false
    if type(dims) == "table" and (dims.w or 0) > 0 and (dims.h or 0) > 0 then
        local sx, sy = ow / dims.w, oh / dims.h
        local ml, mt = math.max(0, dims.ml or 0), math.max(0, dims.mt or 0)
        local mr, mb = math.max(0, dims.mr or 0), math.max(0, dims.mb or 0)
        local vx0, vy0, vx1, vy1 = ml * sx, mt * sy, ow - mr * sx, oh - mb * sy
        if vx1 - vx0 > 100 and vy1 - vy0 > 100 then
            x0, y0, x1, y1 = vx0, vy0, vx1, vy1
            known = ml > 0 or mt > 0 or mr > 0 or mb > 0
        end
    end
    local a, b, c, e = (type(hole) == "string" and hole or ""):match("^(-?%d+),(-?%d+),(-?%d+),(-?%d+)$")
    a, b, c, e = tonumber(a), tonumber(b), tonumber(c), tonumber(e)
    if a and c > a and e > b then
        local ix0, iy0, ix1, iy1 = math.max(x0, a), math.max(y0, b), math.min(x1, c), math.min(y1, e)
        if ix1 - ix0 > 100 and iy1 - iy0 > 100 then x0, y0, x1, y1, known = ix0, iy0, ix1, iy1, true end
    end
    return x0, y0, x1 - x0, y1 - y0, known
end

-- Does this card get the disk icon (its choice is remembered between sessions)?
--  * menu.conf cards: menusave="yes" / "no" on their line (card field "save").
--  * Quick Options and Menu Options cards built in Lua: listed in
--    data/modules/msc_saved_options.lua, passed here as "saved". Exact match on the card id.
local function saved_ids(saved)
    if saved._ids then return saved._ids end
    local ids = {}
    for _, e in ipairs(saved.quick or {}) do
        if type(e) == "table" and type(e.id) == "string" then ids[e.id] = true end
    end
    saved._ids = ids
    return ids
end

local function persisted(q, saved)
    if q.save ~= nil then return q.save end                 -- menu.conf: menusave
    if type(saved) ~= "table" then return false end
    local id = tostring(q.id or "")
    if saved.themes and q.swatch and id:find("^theme:") then return true end
    return q.quick == true and saved_ids(saved)[id] == true
end

return {
    safe_region = safe_region,
    persisted = persisted,
    trim = trim,
    hex_to_ass = hex_to_ass,
    keyof = keyof,
    num = num,
    checked = checked,
    canon = canon,
    hierarchy = hierarchy,
    is_close_after_command = is_close_after_command,
    is_auto_hide_section = is_auto_hide_section,
    rect = rect,
    text_raw = text_raw,
    cross = cross,
    truncate_text = truncate_text,
    wrap_label = wrap_label,
    text_width = text_width,
    text_units = text_units,
    card_lock_key = card_lock_key,
    frame = frame,
}
