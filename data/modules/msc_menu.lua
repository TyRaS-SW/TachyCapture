-- msc_menu.lua - Merges user/menu-user.dat (personal bezels and crops) into
-- the text of menu.conf, in memory. Same rules as msc_menu.ps1.
local M = {}

local function root_name(l)
    if not l:match("^%S") then return nil end
    if l:find("BEZELS", 1, true) or l:find("MARCOS", 1, true) then return "BEZELS" end
    if l:find("CROPS", 1, true) or l:find("RECORTES", 1, true) then return "CROPS" end
    return ""
end

local function is_item(l)
    return l:match('toggle%-bezel.+"BID%d+"') or l:match('toggle%-crop.+"CID%d+"')
end

local function find(list, start, test)
    for i = start + 1, #list do
        if list[i]:match("^%S") then break end
        if test(list[i]) then return i end
    end
end

function M.merge(root, text)
    local f = io.open(root .. "/user/menu-user.dat", "rb")
    if not f then return text end
    local user = f:read("*a") or ""
    f:close()

    local list, top = {}, ""
    for l in text:gmatch("[^\r\n]+") do
        top = root_name(l) or top
        if not is_item(l) and not (top ~= "" and l:match("^%s*PERSONAL%s+disabled=true$")) then
            list[#list + 1] = l
        end
    end

    local function header(name)
        for i, l in ipairs(list) do
            if root_name(l) == name then return i end
        end
    end

    local personal = { BEZELS = {}, CROPS = {} }
    for e in user:gmatch("[^\r\n]+") do
        local name, group, line = e:match("^(%u+)|([%u%d]+)|(.+)$")
        local hdr = name and personal[name] and header(name)
        if hdr then
            local sec = group ~= "PERSONAL" and find(list, hdr, function(l)
                return l:match("^\t\t" .. group .. "%f[^%w_]")
            end)
            if sec then
                local last = sec
                for i = sec + 1, #list do
                    local l = list[i]
                    if l:match("^%S") or l:match("^\t%S") or l:match("^\t\t%S")
                        or l:find("Clear Bezels", 1, true) or l:find("Borrar Marcos", 1, true) then break end
                    if l:match("%S") then last = i end
                end
                table.insert(list, last + 1, "\t\t\t" .. line)
            else
                table.insert(personal[name], line)
            end
        end
    end

    for name, clear in pairs({ BEZELS = "clear-bezel silent", CROPS = "clear-crop silent" }) do
        local hdr = header(name)
        local at = hdr and #personal[name] > 0 and find(list, hdr, function(l)
            return l:find(clear, 1, true)
        end)
        if at then
            table.insert(list, at, "\tPERSONAL\t\tdisabled=true")
            for i, line in ipairs(personal[name]) do
                table.insert(list, at + i, "\t\t" .. line)
            end
        end
    end
    return table.concat(list, "\n")
end

return M
