-- Portable menu state: one small text file per setting in user/menu/.
-- Loaded through msc_paths.settings(), which hands this chunk the paths module.
local paths = ...
local mp = require "mp"
local M = {}

local function root()
    return paths.root
end

local function read_path(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local value = f:read("*a")
    f:close()
    return value
end

function M.path(name)
    return root() .. "/user/menu/" .. name
end

-- Creates the directory that contains `file_path` using cmd.exe's built-in
-- mkdir, which creates intermediate directories in one call. Lua has no
-- filesystem API beyond io.open (which does not create folders), so this
-- has to go through a subprocess. cmd.exe is far cheaper than PowerShell:
-- a few milliseconds and a couple of MB versus ~200 ms and ~30 MB, and it
-- removes the dependency on user/menu_settings.ps1.
local function ensure_parent_dir(file_path)
    local dir = file_path:match("^(.*)[/\\][^/\\]+$")
    if not dir or dir == "" then return end

    -- gsub returns two values (string and substitution count). Assigning to
    -- a local first keeps only the string when building the args array.
    local dir_win = dir:gsub("/", "\\")

    mp.command_native({
        name = "subprocess",
        playback_only = false,
        args = { "cmd.exe", "/c", "mkdir", dir_win }
    })
end

function M.write(name, value)
    local path = M.path(name)
    local f, err = io.open(path, "w")
    if not f then
        -- The menu directory is normally present. If it is missing (fresh
        -- install, partial upgrade, restored backup, read-only installation
        -- that gained write permission), create it and retry.
        ensure_parent_dir(path)
        f, err = io.open(path, "w")
    end
    if not f then return false, err end
    local written, write_err = f:write(value)
    local closed, close_err = f:close()
    return written ~= nil and closed ~= nil, write_err or close_err
end

-- Deletes a setting (a missing file counts as success).
function M.remove(name)
    local path = M.path(name)
    local ok, err = os.remove(path)
    if not ok then
        local f = io.open(path, "r")
        if f then
            -- Still there after a failed remove: report it instead of pretending.
            f:close()
            return false, err
        end
    end
    return true
end

-- Returns the stored text, or nil when the setting has never been saved.
function M.read(name)
    return read_path(M.path(name))
end

return M