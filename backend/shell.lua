--[[
    shell.lua - tiny helpers for running commands from the Lua backend.

    Millennium's backend is single threaded: utils.exec / io.popen block the
    whole event loop while a command runs. The helpers here are only for
    commands that return in well under a second (probes, chmod, uname) and
    for LAUNCHING detached scripts, which return immediately. Anything that
    can take longer must run detached, like the download wrapper in
    ytdlp.lua and the tool manager in tools.lua.
]]

local has_utils, utils = pcall(require, "utils")

local M = {}

function M.is_unix()
    return package.config:sub(1, 1) == "/"
end

-- Steam's own process runs with LD_PRELOAD (gameoverlayrenderer.so, 32- and
-- 64-bit) and a bundled LD_LIBRARY_PATH. Every program the plugin starts
-- inherits them: the dynamic loader then prints "ERROR: ld.so: object ...
-- cannot be preloaded ... ignored" to stderr BEFORE the program's own output,
-- and the bundled libraries can break python/ffmpeg outright. Child
-- processes therefore always run with both variables removed.
function M.env_prefix()
    if M.is_unix() then
        return "env -u LD_PRELOAD -u LD_LIBRARY_PATH "
    end
    return ""
end

---Run a shell command and return its stdout (or nil). Fast commands only!
function M.run(command_line)
    if has_utils and type(utils) == "table" and type(utils.exec) == "function" then
        local ok, output = pcall(utils.exec, command_line)
        if ok and type(output) == "string" then
            return output
        end
        return nil
    end
    if io and io.popen then
        local ok, handle = pcall(io.popen, command_line, "r")
        if not ok or not handle then
            return nil
        end
        local output = handle:read("*a")
        pcall(function() handle:close() end)
        return output
    end
    return nil
end

---True when the command printed the given token somewhere ("... && echo ok").
function M.run_ok(command_line)
    local output = M.run(command_line)
    return type(output) == "string" and output:find("ok", 1, true) ~= nil
end

---Quote a value for use inside a POSIX sh script.
function M.sh_quote(value)
    return "'" .. (tostring(value):gsub("'", "'\\''")) .. "'"
end

---Write a script and start it detached, so the backend returns immediately
---and the script even survives a Steam restart. Returns true when launched.
---@param script_path string
---@param args string   already shell-safe arguments, e.g. "1 0 1"
M._launch = os.execute

function M.launch_detached(script_path, args)
    local command
    if M.is_unix() then
        command = "nohup sh " .. M.sh_quote(script_path) .. " " .. args .. " >/dev/null 2>&1 &"
    else
        -- the extra quote pair keeps a path with spaces in one piece
        command = 'start "" /b cmd /c ""' .. script_path .. '" ' .. args .. '"'
    end
    local ok = pcall(M._launch, command)
    return ok == true
end

return M
