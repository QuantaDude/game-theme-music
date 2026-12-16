--[[
    ytdlp.lua - fetches a game's menu theme from YouTube with yt-dlp.

    IMPORTANT (Millennium Lua host internals): utils.exec / io.popen BLOCK
    the whole single-threaded backend event loop while a command runs. A
    yt-dlp download takes minutes, so it may never run through utils.exec.
    Instead this module:

      1. writes a small wrapper script next to the plugin's music folder
         ( <appid>.fetch.sh on Unix, <appid>.fetch.bat on Windows ) that
         runs yt-dlp TWICE if needed (mp3 extract first, then the raw
         bestaudio stream when ffmpeg is missing) and finally writes the
         exit status to <appid>.exit,
      2. launches it DETACHED (a trailing "&" on Unix, "start /b" on
         Windows) so the backend returns immediately,
      3. lets the caller poll <appid>.exit / the downloaded file to see
         when the job is done (see fetcher.lua).

    yt-dlp availability itself is still checked through utils.exec (a
    --version call is fast), falling back to io.popen on older hosts.

    yt-dlp itself comes from tools.lua: the standalone binary the plugin
    downloads into <Millennium data>/bin is probed right after a custom
    "yt-dlp command" and ahead of whatever is on PATH, because Steam often
    cannot run a system-wide install. The ffmpeg bundled in the same folder is
    handed to yt-dlp with --ffmpeg-location (yt-dlp never downloads one).
]]

local logger = require("logger")
local dbg    = require("dbg")
local tools  = require("tools")

local M = {}

local SUPPORTED_EXTS = { "mp3", "ogg", "m4a", "flac", "wav", "opus", "aac", "webm" }

local has_utils, utils = pcall(require, "utils")

local function is_unix()
    return package.config:sub(1, 1) == "/"
end

-- Steam's own process runs with LD_PRELOAD (gameoverlayrenderer.so, 32- and
-- 64-bit) and a bundled LD_LIBRARY_PATH. Every program the plugin starts
-- inherits them: the dynamic loader then prints "ERROR: ld.so: object ...
-- cannot be preloaded ... ignored" to stderr BEFORE the program's own output,
-- and the bundled libraries can break python/ffmpeg outright. Child
-- processes therefore always run with both variables removed.
local function env_prefix()
    if is_unix() then
        return "env -u LD_PRELOAD -u LD_LIBRARY_PATH "
    end
    return ""
end

---True when any line of the output is a yt-dlp version (2026.12.12,
---2026.12.01.232815, "latest"). Not anchored to the first line, so stray
---loader/warning lines in front of the version cannot cause a false negative.
local function looks_like_version(output)
    if type(output) ~= "string" then
        return false
    end
    for line in output:gmatch("[^\r\n]+") do
        if line:match("^%s*%d%d%d%d%.%d+%.%d+") or line:match("^%s*latest%s*$") then
            return true
        end
    end
    return false
end

-- Test seam: detached launcher. Production uses os.execute (see below);
-- tests replace M._launch to inspect the command without running anything.
M._launch = function(command_line)
    os.execute(command_line)
end

---Run a shell command, return its stdout (or nil).
local function run(command_line)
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

---Keep only shell-safe characters so game names can never inject commands.
local function sanitize_query(query)
    local cleaned = tostring(query or "")
        :gsub("&%a+;", " ")
        :gsub("[^%w%s%.%+%-:,']", " ")
        :gsub("%s+", " ")
    cleaned = cleaned:match("^%s*(.-)%s*$") or ""
    return cleaned:sub(1, 200)
end

---True for invocations like "python3 -m yt_dlp" that must never be quoted
---as a whole (they are multiple words, not one path).
local function is_module_invocation(cmd)
    return cmd:find("%s+%-m%s+yt_dlp", 1) ~= nil
        or cmd:find("%s+%-m%s+yt_dlp%.exe", 1) ~= nil
end

---True for a per-game override link: yt-dlp downloads it directly instead
---of searching. The charset is deliberately narrow: everything the wrapper
---scripts quote must be free of shell metacharacters ($, ", \, backtick,
---spaces), on both sh and cmd.exe.
function M.is_url(text)
    if type(text) ~= "string" or #text > 500 then
        return false
    end
    return text:match("^https?://[%w%.%-%_%~%:/%?%#%[%]%@%!%&%'%(%)%*%+%,%;%=]+$") ~= nil
end

---Make a candidate shell-ready:
---  * already quoted                -> keep as is
---  * "python -m yt_dlp" style     -> keep as is (multi-word on purpose)
---  * a plain path containing spaces -> wrap in double quotes
local function quote_command(cmd)
    if cmd:sub(1, 1) == '"' then
        return cmd
    end
    if is_module_invocation(cmd) then
        return cmd
    end
    if cmd:find(" ", 1, true) then
        return '"' .. cmd .. '"'
    end
    return cmd
end

local function escape_inner_quotes(path)
    return (path:gsub('"', ''))
end

---Common yt-dlp flags shared by both download attempts.
---query is expected to be sanitized already; paths are quoted by the caller.
---@param ffmpeg_dir string|nil folder with the ffmpeg bundled by tools.lua
local function base_args(ffmpeg_dir)
    local args = {
        "--no-playlist",
        "--no-warnings",
        "--no-progress",
        "--socket-timeout",
        "20",
        "--max-filesize",
        "120M",
    }
    if ffmpeg_dir then
        args[#args + 1] = "--ffmpeg-location"
        args[#args + 1] = '"' .. escape_inner_quotes(ffmpeg_dir) .. '"'
    end
    return args
end

---True when the configured yt-dlp binary answers --version.
function M.available(cmd)
    cmd = cmd or "yt-dlp"
    local output = run(env_prefix() .. quote_command(cmd) .. " --version 2>" .. (is_unix() and "&1" or "nul"))
    return looks_like_version(output)
end

------------------------------------------------------------------ discovery --

-- Steam on Linux often starts without ~/.local/bin (where
-- `pip install --user yt-dlp` puts it) on PATH, and Windows pip user
-- installs land in similarly hidden Scripts folders. So "yt-dlp is not
-- on PATH" must never mean "yt-dlp is not installed": probe the usual
-- suspects explicitly, including python -m yt_dlp.
local probe_notes = {}

local function probe(cmd)
    local output = run(env_prefix() .. cmd .. " --version 2>" .. (is_unix() and "&1" or "nul"))
    if looks_like_version(output) then
        return true
    end
    local shown = "<no output>"
    if type(output) == "string" then
        shown = (output:gsub("%s+", " ")):sub(1, 160)
        if shown == "" or shown == " " then
            shown = "<empty output>"
        end
    end
    logger:info("ytdlp: probe failed for [" .. cmd .. "]: " .. shown)
    dbg.log("probe FAILED for [" .. cmd .. "] printed: " .. shown)
    probe_notes[#probe_notes + 1] = cmd .. " printed: " .. shown
    return false
end

local resolved_cache = {}

---All the ways yt-dlp might be reachable, in priority order. Every entry
---is already a shell-ready command line prefix (quoted when needed).
local function candidate_commands(user_cmd)
    local list = {}
    local function add(cmd)
        if type(cmd) == "string" and cmd:match("%S") then
            list[#list + 1] = quote_command(escape_inner_quotes(cmd))
        end
    end

    -- A user-configured command always wins.
    if user_cmd and user_cmd:match("%S") and user_cmd ~= "yt-dlp" then
        add(user_cmd)
    end

    -- Then the standalone binary tools.lua keeps in the plugin's data folder.
    add(tools.ytdlp_candidate())

    add("yt-dlp")

    local home = os.getenv("HOME") or os.getenv("USERPROFILE")
    if is_unix() then
        if home then add(home .. "/.local/bin/yt-dlp") end
        add("/usr/local/bin/yt-dlp")
        add("/usr/bin/yt-dlp")
        add("/opt/yt-dlp/yt-dlp")
        add("python3 -m yt_dlp")
        add("python -m yt_dlp")
    else
        add("yt-dlp.exe")
        if home then add(home .. "\\.local\\bin\\yt-dlp.exe") end
        local appdata = os.getenv("APPDATA")
        if appdata then add(appdata .. "\\Python\\Scripts\\yt-dlp.exe") end
        add("python -m yt_dlp")
        add("py -3 -m yt_dlp")
    end
    return list
end

---Find a working yt-dlp invocation. Memoized per user command.
---@return string|nil shell-ready command line, e.g. "/home/x/.local/bin/yt-dlp"
function M.find_command(user_cmd)
    local key = tostring(user_cmd or "yt-dlp")
    if resolved_cache[key] then
        return resolved_cache[key]
    end

    probe_notes = {}
    for _, candidate in ipairs(candidate_commands(key)) do
        if probe(candidate) then
            resolved_cache[key] = candidate
            logger:info("ytdlp: using " .. candidate)
            dbg.log("using yt-dlp command: " .. candidate)
            return candidate
        end
    end

    -- Nothing worked: record what THIS process (Steam's) can actually see, so
    -- "not installed" can be told apart from "Steam is sandboxed / has a
    -- different PATH than your terminal".
    if is_unix() then
        local info = run("echo \"PATH=$PATH\"; echo \"HOME=$HOME USER=$(id -un)\"; "
            .. "echo \"container=$container FLATPAK_ID=$FLATPAK_ID SNAP=$SNAP\"; "
            .. "ls -ld /usr/bin/yt-dlp /usr/bin/python3 /usr/local/bin/yt-dlp /run/host /.flatpak-info 2>&1; "
            .. "command -v python3 yt-dlp ffmpeg 2>&1; echo \"shell-ok\"")
        dbg.log("environment seen by Steam: " .. ((tostring(info or "<no output>")):gsub("%s+", " ")))
    end
    return nil
end

---Test seam: forget the probed commands (tests swap the exec mock).
function M._reset_resolution()
    resolved_cache = {}
end

-------------------------------------------------------------------- scripts --

---Build the Unix wrapper script content. Exposed for tests.
---@param use_timeout boolean prefix each attempt with "timeout 240" when
---       available (GNU coreutils; absent on stock macOS)
---@param ffmpeg_dir string|nil passed as --ffmpeg-location (tools.lua)
---"query" is the final source handed to yt-dlp: either "ytsearch1:<term>"
---or a validated override link (see M.is_url).
function M.build_script_unix(app_id, query, music_dir, cmd, use_timeout, ffmpeg_dir)
    local lines = {
        "#!/bin/sh",
        "# Game Theme Music auto-fetch - managed by the plugin, safe to delete.",
        'unset LD_PRELOAD LD_LIBRARY_PATH',
        'PATH="$PATH:$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin"',
        'dir="' .. music_dir .. '"',
        'id="' .. string.format("%d", app_id) .. '"',
        'rm -f "$dir/$id.exit"',
        'rm -f "$dir/$id.fetch.log"',
        'rc=1',
    }

    local guard = use_timeout and "timeout 240 " or ""

    -- Attempt 1: extract to .mp3 (needs ffmpeg: the bundled one or PATH's).
    local mp3_args = {}
    for _, flag in ipairs(base_args(ffmpeg_dir)) do mp3_args[#mp3_args + 1] = flag end
    mp3_args[#mp3_args + 1] = "-x"
    mp3_args[#mp3_args + 1] = "--audio-format"
    mp3_args[#mp3_args + 1] = "mp3"
    mp3_args[#mp3_args + 1] = "--audio-quality"
    mp3_args[#mp3_args + 1] = "4"
    mp3_args[#mp3_args + 1] = "-o"
    mp3_args[#mp3_args + 1] = '"$dir/$id.%(ext)s"'

    lines[#lines + 1] = guard .. quote_command(cmd) .. " " .. table.concat(mp3_args, " ")
        .. ' -- "' .. query .. '" >>"$dir/$id.fetch.log" 2>&1 && rc=0'

    -- Attempt 2: keep the raw bestaudio stream (no ffmpeg needed).
    local raw_args = {}
    for _, flag in ipairs(base_args(ffmpeg_dir)) do raw_args[#raw_args + 1] = flag end
    raw_args[#raw_args + 1] = "-f"
    raw_args[#raw_args + 1] = "bestaudio/best"
    raw_args[#raw_args + 1] = "-o"
    raw_args[#raw_args + 1] = '"$dir/$id.%(ext)s"'

    lines[#lines + 1] = 'if [ "$rc" -ne 0 ]; then'
    lines[#lines + 1] = "  " .. guard .. quote_command(cmd) .. " " .. table.concat(raw_args, " ")
        .. ' -- "' .. query .. '" >>"$dir/$id.fetch.log" 2>&1 && rc=0'
    lines[#lines + 1] = "fi"
    lines[#lines + 1] = 'echo "$rc" > "$dir/$id.exit"'

    return table.concat(lines, "\n") .. "\n"
end

---Build the Windows wrapper batch content. Exposed for tests.
---@param ffmpeg_dir string|nil passed as --ffmpeg-location (tools.lua)
---"query" is the final source handed to yt-dlp (search or override link).
function M.build_script_windows(app_id, query, music_dir, cmd, ffmpeg_dir)
    local quoted_cmd = quote_command(cmd)
    local id = string.format("%d", app_id)
    -- % must be doubled inside batch files (also inside the search query).
    local batch_query = query:gsub("%%", "%%%%")
    local lines = {
        "@echo off",
        "rem Game Theme Music auto-fetch - managed by the plugin, safe to delete.",
        'cd /d "' .. music_dir .. '"',
        'if exist "' .. id .. '.exit" del "' .. id .. '.exit" >nul 2>&1',
        "set rc=1",
    }

    local function args_to_string(args)
        -- % must be doubled inside batch files.
        local out = {}
        for _, arg in ipairs(args) do
            out[#out + 1] = arg:gsub("%%", "%%%%")
        end
        return table.concat(out, " ")
    end

    local mp3_args = {}
    for _, flag in ipairs(base_args(ffmpeg_dir)) do mp3_args[#mp3_args + 1] = flag end
    mp3_args[#mp3_args + 1] = "-x"
    mp3_args[#mp3_args + 1] = "--audio-format"
    mp3_args[#mp3_args + 1] = "mp3"
    mp3_args[#mp3_args + 1] = "--audio-quality"
    mp3_args[#mp3_args + 1] = "4"
    mp3_args[#mp3_args + 1] = "-o"
    mp3_args[#mp3_args + 1] = '"' .. id .. '.%(ext)s"'

    lines[#lines + 1] = quoted_cmd .. " " .. args_to_string(mp3_args)
        .. ' -- "' .. batch_query .. '" >nul 2>&1 && set rc=0'

    local raw_args = {}
    for _, flag in ipairs(base_args(ffmpeg_dir)) do raw_args[#raw_args + 1] = flag end
    raw_args[#raw_args + 1] = "-f"
    raw_args[#raw_args + 1] = "bestaudio/best"
    raw_args[#raw_args + 1] = "-o"
    raw_args[#raw_args + 1] = '"' .. id .. '.%(ext)s"'

    lines[#lines + 1] = "if not \"%rc%\"==\"0\" ("
    lines[#lines + 1] = "  " .. quoted_cmd .. " " .. args_to_string(raw_args)
        .. ' -- "' .. batch_query .. '" >nul 2>&1 && set rc=0'
    lines[#lines + 1] = ")"
    -- "echo 0 > file" (space before >) so cmd does not read it as a handle
    -- redirect; the trailing space is trimmed by the Lua reader.
    lines[#lines + 1] = 'echo %rc% > "' .. id .. '.exit"'

    return table.concat(lines, "\r\n") .. "\r\n"
end

-- ----------------------------------------------------------------- status --

---Read the exit marker written by the wrapper script. nil = still running.
function M.exit_code(app_id, music_dir)
    local id = string.format("%d", app_id)
    local file = io.open(music_dir .. "/" .. id .. ".exit", "r")
    if not file then
        return nil
    end
    local content = file:read("*a") or ""
    file:close()
    local code = tonumber(content:match("(-?%d+)"))
    if code == nil then
        return -1 -- marker exists but is unreadable - treat as failure
    end
    return code
end

---First supported audio file that exists for the app id.
function M.downloaded_ext(app_id, music_dir)
    for _, ext in ipairs(SUPPORTED_EXTS) do
        local path = music_dir .. "/" .. string.format("%d", app_id) .. "." .. ext
        local file = io.open(path, "rb")
        if file then
            local size = file:seek("end")
            file:close()
            if size and size > 4096 then
                return ext
            end
        end
    end
    return nil
end

-- ------------------------------------------------------------------ spawn --

---Write the wrapper script and launch it DETACHED.
---@param app_id number validated app id
---@param query string search term (will be sanitized again)
---@param music_dir string target folder
---@param cmd string|nil yt-dlp command, defaults to "yt-dlp"
---@return table {ok, reason?, pending?}
function M.spawn(app_id, query, music_dir, cmd)
    -- Resolve once per session: PATH first, then the usual install paths,
    -- then python -m yt_dlp. Steam's environment often misses ~/.local/bin.
    local resolved = M.find_command(cmd)
    if not resolved then
        -- Nothing to run yet: if the bundled yt-dlp is still downloading (or
        -- a failed download is retried now), the caller waits for it.
        tools.kick()
        if tools.waiting_for_ytdlp() then
            return { ok = false, pending = true,
                reason = "the bundled yt-dlp is still being downloaded in the background" }
        end
        local reason = "yt-dlp could not be run - " .. (probe_notes[1] or "no candidate answered")
            .. " (tried " .. tostring(#probe_notes) .. " locations; details: game-theme-music-debug.log)"
        local problem = tools.last_problem()
        if problem then
            reason = reason .. "; bundled yt-dlp: " .. problem
        end
        return { ok = false, reason = reason }
    end
    cmd = resolved

    -- The final source handed to yt-dlp: an override link is used as-is
    -- (validated by M.is_url), a plain search term becomes a ytsearch query.
    local source
    if M.is_url(query) then
        source = query
    else
        local search = sanitize_query(query)
        if not search:match("%S") then
            return { ok = false, reason = "the search query is empty" }
        end
        source = "ytsearch1:" .. search
    end

    -- ffmpeg bundled by tools.lua, for the mp3 extraction (nil = PATH only).
    local ffmpeg_dir = tools.ffmpeg_dir()

    local script_path, content, launch
    if is_unix() then
        -- "timeout" (GNU coreutils) guards against a hung yt-dlp; stock macOS
        -- does not have it, so detect instead of assume.
        local has_timeout = false
        local probe_cmd = run("command -v timeout >/dev/null 2>&1 && echo yes")
        if type(probe_cmd) == "string" and probe_cmd:match("yes") then
            has_timeout = true
        end

        script_path = music_dir .. "/" .. string.format("%d", app_id) .. ".fetch.sh"
        content = M.build_script_unix(app_id, source, music_dir, cmd, has_timeout, ffmpeg_dir)
        -- nohup: the download survives a Steam restart and finishes the cache
        -- for the next session (bounded by the timeout guard / --socket-timeout).
        launch = 'nohup sh "' .. script_path .. '" >/dev/null 2>&1 &'
    else
        script_path = music_dir .. "/" .. string.format("%d", app_id) .. ".fetch.bat"
        content = M.build_script_windows(app_id, source, music_dir, cmd, ffmpeg_dir)
        launch = 'start "" /b cmd /c "' .. script_path .. '"'
    end

    local file, err = io.open(script_path, "w")
    if not file then
        return { ok = false, reason = "could not write the download script: " .. tostring(err or "?") }
    end
    file:write(content)
    file:close()

    -- Remove a stale exit marker so a previous run cannot fake completion.
    pcall(os.remove, music_dir .. "/" .. string.format("%d", app_id) .. ".exit")

    logger:info("ytdlp: background download of " .. source .. " via " .. cmd)
    local ok_launch = pcall(M._launch, launch)
    if not ok_launch then
        return { ok = false, reason = "could not start the download (os.execute unavailable)" }
    end

    return { ok = true, script = script_path }
end

return M
