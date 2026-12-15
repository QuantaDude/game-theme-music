--[[
    dbg.lua - tiny always-on diagnostic log for the plugin.

    Writes to  <Millennium config folder>/game-theme-music-debug.log
    (Linux: ~/.config/millennium/game-theme-music-debug.log), so problems can
    be diagnosed without hunting for Millennium's own log. Never throws.
]]

local M = {}

local has_m, millennium = pcall(require, "millennium")

function M.path()
    local base = ""
    if has_m and type(millennium) == "table" and type(millennium.get_install_path) == "function" then
        local ok, p = pcall(millennium.get_install_path)
        if ok and type(p) == "string" then
            base = p
        end
    end
    return base .. "/game-theme-music-debug.log"
end

function M.log(message)
    pcall(function()
        local path = M.path()
        local file = io.open(path, "a")
        if not file then
            return
        end
        local size = file:seek("end") or 0
        if size > 200000 then -- keep it small: start over
            file:close()
            file = io.open(path, "w")
            if not file then
                return
            end
        end
        local line = (tostring(message):gsub("[\r\n]+", " "))
        file:write(os.date("%Y-%m-%d %H:%M:%S"), "  ", line, "\n")
        file:close()
    end)
end

return M
