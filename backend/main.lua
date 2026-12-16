--[[
    Game Theme Music - Millennium plugin backend

    HOW MILLENNIUM CALLS A LUA BACKEND (v3.7.0, verified in the Millennium
    source, src/lua_host/main.cc):

      * The table returned by main.lua is stored as the global
        MILLENNIUM_PLUGIN_DEFINITION. Only the lifecycle hooks (on_load,
        on_frontend_loaded, on_unload) and "patches" are read from it.
      * RPC methods from the frontend are dispatched with
        lua_getglobal(L, methodName): every callable function MUST be a
        GLOBAL function in this Lua state. Keeping them only in the returned
        table silently makes them uncallable ("function not found")!

      * The frontend's callable(...)({key = value, ...}) object is expanded
        into POSITIONAL arguments in alphabetical key order. All signatures
        below keep their parameter names in alphabetical order to match.

    RPC methods exposed to the frontend (all return JSON strings):
        GetSettings()                              -> {success, data}
        SaveSettings(settings_json)                -> {success, data}
        ListTracks()                               -> {success, data}
        GetTrackInfo(app_id)                       -> {success, data} (+enabled/url/title)
        ReadTrackChunk(app_id, offset)             -> {success, data}
        WriteTrackChunk(app_id, data_b64, done,    -> {success, data}
                        ext, offset)                  (panel file upload, base64)
        OpenMusicFolder()                          -> {success}
        AutoFetchTrack(app_id, game_name)          -> {success, data} (returns fast)
        GetFetchStatus(app_id)                     -> {success, data}
        SetTrackSource(app_id, source)             -> {success, data} (link or local path)
        RemoveTrack(app_id)                        -> {success, data}
        ListGames()                                -> {success, data} (per-game rows)
        SetGameEnabled(app_id, enabled)            -> {success, data}
        GetToolStatus(probe)                       -> {success, data} (probe=true: also ask the
                                                     binaries their version, blocks ~1 s)
        UpdateTools(tool)                          -> {success, data} ("ytdlp", "ffmpeg" or "all";
                                                     starts a detached job and returns at once)

    AutoFetchTrack never blocks: the download runs in a background job
    (millennium.start_coroutine) and the frontend polls GetFetchStatus.
    Same for the tools: on_load only starts a detached helper script that
    downloads / updates the bundled yt-dlp and ffmpeg (tools.lua).
]]

local logger     = require("logger")
local millennium = require("millennium")
local json       = require("json")
local settings   = require("settings")
local tracks     = require("tracks")
local games      = require("games")
local fetcher    = require("fetcher")
local tools      = require("tools")

-- ---------------------------------------------------------------- helpers --

local function ok(data)
    return json.encode({ success = true, data = data })
end

local function fail(message)
    return json.encode({ success = false, error = tostring(message or "unknown error") })
end

local function is_windows()
    return (jit and jit.os == "Windows") or package.config:sub(1, 1) == "\\"
end

-- --------------------------------------------------------------- lifecycle --

local function on_load()
    settings.load()          -- creates settings.json with defaults on first run
    tracks.ensure_music_dir()
    logger:info("Game Theme Music loaded (Millennium " .. tostring(millennium.version())
        .. ") - music folder: " .. tracks.music_dir())
    millennium.ready()
    -- Download a standalone yt-dlp (+ ffmpeg) when missing and run
    -- "yt-dlp -U". Only starts a detached helper script, never blocks.
    tools.startup()
end

local function on_frontend_loaded()
    logger:info("Game Theme Music: frontend connected")
end

local function on_unload()
    logger:info("Game Theme Music unloaded")
end

-- -------------------------------------------------- RPC: settings + tracks --

function GetSettings()
    local success, result = pcall(function()
        return ok(settings.load())
    end)
    if not success then
        logger:error("GetSettings error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function SaveSettings(settings_json)
    local success, result = pcall(function()
        local decoded = nil
        if type(settings_json) == "string" and settings_json:match("%S") then
            local ok_decode, parsed = pcall(json.decode, settings_json)
            if ok_decode and type(parsed) == "table" then
                decoded = parsed
            end
        end

        local merged = settings.merge_defaults(decoded)
        if not settings.save(merged) then
            return fail("could not write settings.json (check folder permissions)")
        end
        return ok(merged)
    end)
    if not success then
        logger:error("SaveSettings error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function ListTracks()
    local success, result = pcall(function()
        return ok({
            music_folder = tracks.music_dir(),
            chunk_size    = tracks.CHUNK_SIZE,
            tracks        = tracks.list_tracks(),
        })
    end)
    if not success then
        logger:error("ListTracks error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function GetTrackInfo(app_id)
    local success, result = pcall(function()
        local game = games.get(app_id)
        local track = tracks.find_track(app_id)
        if not track then
            local none = { found = false, app_id = tonumber(app_id) or 0, enabled = game.enabled ~= false }
            if game.url then
                none.url = game.url
            end
            return ok(none)
        end
        local meta = tracks.read_meta(app_id) or {}
        local info = {
            found      = true,
            app_id     = track.app_id,
            file       = track.file,
            mime       = track.mime,
            size       = track.size,
            chunk_size = tracks.CHUNK_SIZE,
            enabled    = game.enabled ~= false,
        }
        if game.url then
            info.url = game.url
        end
        if type(meta.title) == "string" and meta.title:match("%S") then
            info.title = meta.title
        end
        if type(meta.source) == "string" and meta.source:match("%S") then
            info.source = meta.source
        end
        return ok(info)
    end)
    if not success then
        logger:error("GetTrackInfo error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function ReadTrackChunk(app_id, offset)
    local success, result = pcall(function()
        local chunk, err = tracks.read_chunk(app_id, offset)
        if not chunk then
            return fail(err)
        end
        return ok(chunk)
    end)
    if not success then
        logger:error("ReadTrackChunk error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function OpenMusicFolder()
    local success, result = pcall(function()
        tracks.ensure_music_dir()
        local dir = tracks.music_dir()

        local command
        if is_windows() then
            command = 'start "" "' .. dir .. '"'
        else
            -- xdg-open is the standard; gio covers GNOME systems without
            -- xdg-utils (e.g. minimal Artix/Arch installs).
            command = 'if command -v xdg-open >/dev/null 2>&1; then '
                .. 'xdg-open "' .. dir .. '" ; else gio open "' .. dir .. '" ; fi'
        end

        local ok_exec = pcall(os.execute, command)
        if not ok_exec then
            return fail("could not open the music folder (os.execute unavailable)")
        end
        return ok({ opened = true })
    end)
    if not success then
        logger:error("OpenMusicFolder error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- ------------------------------------------------ RPC: per-game management --

-- One chunk of a track the panel uploads (a file chosen with the browser
-- picker; the settings window cannot see its path, only its bytes). Chunks
-- are base64 and land in <appid>.<ext>.part until done=true promotes them.
-- Parameters arrive in alphabetical order (Millennium expands the object).
function WriteTrackChunk(app_id, data_b64, done, ext, offset)
    local success, result = pcall(function()
        local written, err = tracks.write_chunk(app_id, data_b64, done, ext, offset)
        if not written then
            return fail(err or "the chunk could not be written")
        end
        return ok({ written = true, done = done == true })
    end)
    if not success then
        logger:error("WriteTrackChunk error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- A per-game theme from a link (YouTube, any audio URL - fetched with
-- yt-dlp) or a local file path (copied into the music folder at once).
function SetTrackSource(app_id, source)
    local success, result = pcall(function()
        return ok(fetcher.set_source(app_id, source))
    end)
    if not success then
        logger:error("SetTrackSource error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- Remove a game's theme entirely: the audio file, its metadata and the
-- per-game override link.
function RemoveTrack(app_id)
    local success, result = pcall(function()
        local id = tonumber(app_id)
        local removed = tracks.remove_track(app_id)
        games.clear(app_id)
        if id then
            fetcher.reset_failure(id)
        end
        return ok({ removed = removed })
    end)
    if not success then
        logger:error("RemoveTrack error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- Every game the panel can manage: those with a track and those with
-- per-game settings (override link / toggled off), sorted by app id.
function ListGames()
    local success, result = pcall(function()
        local merged = {}
        for _, track in ipairs(tracks.list_tracks()) do
            local game = games.get(track.app_id)
            local row = {
                app_id  = track.app_id,
                file    = track.file,
                size    = track.size,
                mime    = track.mime,
                enabled = game.enabled ~= false,
            }
            if game.url then
                row.url = game.url
            end
            local meta = tracks.read_meta(track.app_id) or {}
            if type(meta.title) == "string" and meta.title:match("%S") then
                row.title = meta.title
            end
            if type(meta.source) == "string" and meta.source:match("%S") then
                row.source = meta.source
            end
            merged[track.app_id] = row
        end
        for _, game in ipairs(games.list()) do
            local row = merged[game.app_id]
            if row then
                row.enabled = game.enabled
                if game.url then
                    row.url = game.url
                end
            else
                row = { app_id = game.app_id, enabled = game.enabled }
                if game.url then
                    row.url = game.url
                end
                merged[game.app_id] = row
            end
        end
        local rows = {}
        for _, row in pairs(merged) do
            rows[#rows + 1] = row
        end
        table.sort(rows, function(a, b) return a.app_id < b.app_id end)
        return ok({ games = rows, music_folder = tracks.music_dir() })
    end)
    if not success then
        logger:error("ListGames error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- Turn one game's theme music on/off (the pill on its library page and the
-- panel's per-game toggle both call this).
function SetGameEnabled(app_id, enabled)
    local success, result = pcall(function()
        local entry = games.update(app_id, { enabled = enabled == true })
        if not entry then
            return fail("could not write games.json (check folder permissions)")
        end
        return ok({ app_id = tonumber(app_id) or 0, enabled = entry.enabled })
    end)
    if not success then
        logger:error("SetGameEnabled error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- -------------------------------------------------- RPC: auto-fetch (async) --

-- Starts a background download job and returns IMMEDIATELY. The actual
-- result is observed by polling GetFetchStatus. This matters because the
-- engine gives up on a backend call after 30 seconds (PluginProcess::call
-- default timeout in Millennium), so no RPC may ever take minutes.
function AutoFetchTrack(app_id, game_name)
    local success, result = pcall(function()
        return ok(fetcher.start(app_id, game_name))
    end)
    if not success then
        logger:error("AutoFetchTrack error: " .. tostring(result))
        return fail(result)
    end
    return result
end

function GetFetchStatus(app_id)
    local success, result = pcall(function()
        return ok(fetcher.status(app_id))
    end)
    if not success then
        logger:error("GetFetchStatus error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- ---------------------------------------------------------------- RPC: tools --

-- State of the bundled yt-dlp / ffmpeg for the settings panel. probe=true
-- runs "<binary> --version" (about a second); the panel does that once when it
-- opens and polls without it afterwards.
function GetToolStatus(probe)
    local success, result = pcall(function()
        return ok(tools.status(probe == true or probe == "true"))
    end)
    if not success then
        logger:error("GetToolStatus error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- "Update" buttons. Returns at once; the panel polls GetToolStatus.
function UpdateTools(tool)
    local success, result = pcall(function()
        return ok(tools.update(tool))
    end)
    if not success then
        logger:error("UpdateTools error: " .. tostring(result))
        return fail(result)
    end
    return result
end

-- Also keep the functions on the returned table: it is what our offline
-- test harness calls, and it documents the RPC surface in one place.
-- Millennium itself ignores these fields (it looks the functions up as
-- globals - see the note at the top of this file).
return {
    on_load            = on_load,
    on_frontend_loaded = on_frontend_loaded,
    on_unload          = on_unload,

    GetSettings     = GetSettings,
    SaveSettings    = SaveSettings,
    ListTracks      = ListTracks,
    GetTrackInfo    = GetTrackInfo,
    ReadTrackChunk  = ReadTrackChunk,
    WriteTrackChunk = WriteTrackChunk,
    OpenMusicFolder = OpenMusicFolder,
    AutoFetchTrack  = AutoFetchTrack,
    GetFetchStatus  = GetFetchStatus,
    SetTrackSource  = SetTrackSource,
    RemoveTrack     = RemoveTrack,
    ListGames       = ListGames,
    SetGameEnabled  = SetGameEnabled,
    GetToolStatus   = GetToolStatus,
    UpdateTools     = UpdateTools,
}
