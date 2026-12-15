--[[
    tracks.lua - finds and serves audio files from the plugin's music folder.

    Files are named  <appid>.<ext>  (e.g. 72850.mp3) and are streamed to the
    frontend in base64 chunks so even large tracks never blow up a single IPC call.
]]

local logger     = require("logger")
local millennium = require("millennium")
local base64     = require("base64")

-- Millennium ships an "fs" module; use it when present but never depend on it
local has_fs, fs = pcall(require, "fs")

local M = {}

---Chunk size in BYTES per ReadTrackChunk call.
--Must be a multiple of 3 so base64 chunks concatenate cleanly.
M.CHUNK_SIZE = 768000 -- 750 KiB -> ~1 MiB of base64 per call

-- Ordered by preference: if a game has several formats, the first match wins.
local SUPPORTED = {
    { ext = "mp3",  mime = "audio/mpeg" },
    { ext = "ogg",  mime = "audio/ogg"  },
    { ext = "m4a",  mime = "audio/mp4"  },
    { ext = "flac", mime = "audio/flac" },
    { ext = "wav",  mime = "audio/wav"  },
    { ext = "opus", mime = "audio/ogg"  },
    { ext = "aac",  mime = "audio/aac"  },
    { ext = "webm", mime = "audio/webm" },
}

local MIME_BY_EXT = {}
local EXT_PRIORITY = {}
for index, spec in ipairs(SUPPORTED) do
    MIME_BY_EXT[spec.ext] = spec.mime
    EXT_PRIORITY[spec.ext] = index
end

function M.music_dir()
    return millennium.get_install_path() .. "/music"
end

---Create the music folder if it is missing (best effort).
-- Millennium renamed fs.create_dir_all to fs.create_directories; support
-- both spellings and finally fall back to the OS so the folder always ends
-- up existing, even on builds without the fs module.
function M.ensure_music_dir()
    if has_fs and type(fs) == "table" then
        local creator = fs.create_directories or fs.create_dir_all
        if creator ~= nil then
            local ok, err = pcall(creator, M.music_dir())
            if not ok then
                logger:info("Could not create music folder: " .. tostring(err))
                return false
            end
            return true
        end
    end

    local dir = M.music_dir()
    local is_windows = (jit and jit.os == "Windows") or package.config:sub(1, 1) == "\\"
    local command
    if is_windows then
        command = 'cmd /c "if not exist "' .. dir .. '" mkdir "' .. dir .. '""'
    else
        command = 'mkdir -p "' .. dir .. '"'
    end
    local ok = pcall(os.execute, command)
    if not ok then
        logger:info("Could not create the music folder automatically")
        return false
    end
    return true
end

local function normalize_app_id(app_id)
    local id = tonumber(app_id)
    if not id or id ~= id or math.floor(id) ~= id then
        return nil
    end
    if id <= 0 or id > 4294967295 then
        return nil
    end
    -- Make sure the id is an integer-typed number (string.format("%d") on a
    -- float errors on Lua 5.3+).
    return math.floor(id + 0.0)
end

local function basename(path)
    return tostring(path):match("([^/\\]+)$") or tostring(path)
end

---Find the audio file for an app id. Returns nil when the game has no track.
---@return table|nil {app_id, path, file, ext, mime, size}
function M.find_track(app_id)
    local id = normalize_app_id(app_id)
    if not id then
        return nil
    end

    local dir = M.music_dir()
    for _, spec in ipairs(SUPPORTED) do
        local path = dir .. "/" .. string.format("%d", id) .. "." .. spec.ext
        local file = io.open(path, "rb")
        if file then
            local size = file:seek("end")
            file:close()
            if size and size > 0 then
                return {
                    app_id = id,
                    path   = path,
                    file   = basename(path),
                    ext    = spec.ext,
                    mime   = spec.mime,
                    size   = size,
                }
            end
        end
    end
    return nil
end

---List every valid track in the music folder (for the settings panel).
---@return table array of {app_id, file, size, mime}
function M.list_tracks()
    local dir = M.music_dir()
    local result = {}

    -- Note: fs.list may be a function or a callable userdata wrapper.
    if not has_fs or type(fs) ~= "table" or fs.list == nil then
        return result
    end

    local ok, entries = pcall(fs.list, dir)
    if not ok or type(entries) ~= "table" then
        return result
    end

    -- When a game has several formats, only list the one find_track() picks.
    local by_app_id = {}
    for _, entry in ipairs(entries) do
        if not entry.is_directory then
            local name = tostring(entry.name or basename(tostring(entry.path or "")))
            local id_str, ext = name:match("^(%d+)%.(%w+)$")
            if id_str and ext then
                local clean_ext = ext:lower()
                local mime = MIME_BY_EXT[clean_ext]
                if mime then
                    local app_id = tonumber(id_str) or 0
                    local prio = EXT_PRIORITY[clean_ext] or 99
                    local existing = by_app_id[app_id]
                    if not existing or prio < existing.prio then
                        local size = 0
                        local file = io.open(dir .. "/" .. name, "rb")
                        if file then
                            size = file:seek("end") or 0
                            file:close()
                        end
                        by_app_id[app_id] = {
                            prio = prio,
                            entry = { app_id = app_id, file = name, size = size, mime = mime },
                        }
                    end
                end
            end
        end
    end

    for _, record in pairs(by_app_id) do
        result[#result + 1] = record.entry
    end
    table.sort(result, function(a, b) return a.app_id < b.app_id end)
    return result
end

---Read one base64 chunk of a track.
---@param app_id number|string
---@param offset number byte offset into the file
---@return table|nil chunk, string|nil error
function M.read_chunk(app_id, offset)
    local track = M.find_track(app_id)
    if not track then
        return nil, "no theme track found for app " .. tostring(app_id)
    end

    local off = tonumber(offset)
    if not off or off ~= off or math.floor(off) ~= off or off < 0 then
        return nil, "invalid offset"
    end
    if off >= track.size then
        return nil, "offset beyond end of file"
    end

    local file, err = io.open(track.path, "rb")
    if not file then
        return nil, "could not open track file: " .. tostring(err or "unknown")
    end

    file:seek("set", off)

    local want = M.CHUNK_SIZE
    if off + want > track.size then
        want = track.size - off
    end

    local data = file:read(want)
    file:close()

    if not data or #data == 0 then
        return nil, "read failed at offset " .. off
    end

    return {
        app_id = track.app_id,
        file   = track.file,
        mime   = track.mime,
        size   = track.size,
        offset = off,
        length = #data,
        eof    = (off + #data) >= track.size,
        data   = base64.encode(data),
    }, nil
end

return M
