--[[
    tracks.lua - finds and serves audio files from the plugin's music folder.

    Files are named  <appid>.<ext>  (e.g. 72850.mp3) and are streamed to the
    frontend in base64 chunks so even large tracks never blow up a single IPC call.
]]

local logger     = require("logger")
local millennium = require("millennium")
local base64     = require("base64")
local json       = require("json")

-- Millennium ships an "fs" module; use it when present but never depend on it
local has_fs, fs = pcall(require, "fs")

local M = {}

---Chunk size in BYTES per ReadTrackChunk call.
--Must be a multiple of 3 so base64 chunks concatenate cleanly.
M.CHUNK_SIZE = 768000 -- 750 KiB -> ~1 MiB of base64 per call

---Upper bound for a track placed by the panel (upload or local file copy).
M.MAX_UPLOAD_SIZE = 209715200 -- 200 MiB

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

---Read <appid>.meta.json (written after every fetch/copy/upload).
---@return table|nil
function M.read_meta(app_id)
    local id = normalize_app_id(app_id)
    if not id then
        return nil
    end
    local ok, result = pcall(function()
        local file = io.open(M.music_dir() .. "/" .. string.format("%d", id) .. ".meta.json", "r")
        if not file then
            return nil
        end
        local content = file:read("*a")
        file:close()
        if type(content) == "string" and content:match("%S") then
            local ok_decode, decoded = pcall(json.decode, content)
            if ok_decode and type(decoded) == "table" then
                return decoded
            end
        end
        return nil
    end)
    if ok then
        return result
    end
    return nil
end

---Delete every file of one game's track (audio, meta, search-term override).
---@return boolean true when anything was deleted
function M.remove_track(app_id)
    local id = normalize_app_id(app_id)
    if not id then
        return false
    end
    local dir = M.music_dir()
    local removed = false
    local suffixes = {}
    for _, spec in ipairs(SUPPORTED) do
        suffixes[#suffixes + 1] = spec.ext
    end
    suffixes[#suffixes + 1] = "meta.json"
    suffixes[#suffixes + 1] = "txt"
    for _, suffix in ipairs(suffixes) do
        local path = dir .. "/" .. string.format("%d", id) .. "." .. suffix
        local ok, err = pcall(os.remove, path)
        if ok and err == true then
            removed = true
        end
    end
    return removed
end

---Validate an extension against the supported audio formats.
---@return string|nil mime
function M.mime_for_ext(ext)
    if type(ext) ~= "string" then
        return nil
    end
    return MIME_BY_EXT[ext:lower()]
end

---Turn the active per-game settings off while a new track is being placed
---(the panel starts a fetch that replaces whatever this game had).
local function clear_track_files(id)
    local dir = M.music_dir()
    for _, spec in ipairs(SUPPORTED) do
        pcall(os.remove, dir .. "/" .. string.format("%d", id) .. "." .. spec.ext)
    end
    pcall(os.remove, dir .. "/" .. string.format("%d", id) .. ".meta.json")
end

---Write one chunk of an uploaded track (the panel sends a local file in
---base64 pieces because the browser context cannot see file paths).
---Writes go to <appid>.<ext>.part and are moved into place by done=true.
---@param app_id number|string
---@param data_b64 string base64 of this chunk
---@param done boolean finish the upload: promote the .part file
---@param ext string file extension (mp3, ogg, ...)
---@param offset number byte offset into the target file
---@return boolean ok, string|nil error
function M.write_chunk(app_id, data_b64, done, ext, offset)
    local id = normalize_app_id(app_id)
    if not id then
        return false, "invalid app id"
    end
    local mime = M.mime_for_ext(ext)
    if not mime then
        return false, "unsupported audio format (use mp3, ogg, m4a, flac, wav, opus, aac or webm)"
    end
    if type(data_b64) ~= "string" or #data_b64 == 0 then
        return false, "the chunk is empty"
    end
    local off = tonumber(offset)
    if not off or off ~= off or math.floor(off) ~= off or off < 0 then
        return false, "invalid offset"
    end
    if off > M.MAX_UPLOAD_SIZE then
        return false, "the file is larger than the upload limit"
    end

    local dir = M.music_dir()
    M.ensure_music_dir()
    local part = dir .. "/" .. string.format("%d", id) .. "." .. ext:lower() .. ".part"
    local data = base64.decode(data_b64)
    if #data == 0 then
        return false, "the chunk could not be decoded"
    end

    local file, err = io.open(part, off == 0 and "wb" or "r+b")
    if not file and off > 0 then
        -- a resumed upload without an existing part file
        return false, "no upload in progress for this app id"
    end
    if not file then
        return false, "could not write to the music folder: " .. tostring(err or "unknown")
    end
    file:seek("set", off)
    file:write(data)
    file:close()

    if done ~= true then
        return true, nil
    end

    local size = 0
    local check = io.open(part, "rb")
    if check then
        size = check:seek("end") or 0
        check:close()
    end
    if size <= 0 then
        pcall(os.remove, part)
        return false, "the uploaded file is empty"
    end
    if size > M.MAX_UPLOAD_SIZE then
        pcall(os.remove, part)
        return false, "the file is larger than the upload limit"
    end

    clear_track_files(id)
    local final = dir .. "/" .. string.format("%d", id) .. "." .. ext:lower()
    local ok_move, err_move = os.rename(part, final)
    if not ok_move then
        -- rename can fail across filesystems; fall back to a copy
        local ok_copy = pcall(function()
            local input = io.open(part, "rb")
            local output = io.open(final, "wb")
            if not input or not output then
                error("could not move the uploaded file")
            end
            while true do
                local block = input:read(1048576)
                if not block or #block == 0 then
                    break
                end
                output:write(block)
            end
            input:close()
            output:close()
        end)
        pcall(os.remove, part)
        if not ok_copy then
            return false, "could not store the file: " .. tostring(err_move or "unknown")
        end
    end
    pcall(function()
        local file = io.open(dir .. "/" .. string.format("%d", id) .. ".meta.json", "w")
        if file then
            file:write(json.encode({ source = "panel", title = string.format("%d", id) .. "." .. ext:lower(), fetched_at = os.time() }))
            file:close()
        end
    end)
    return true, nil
end

---Copy a local file into the music folder as this game's track.
---@param app_id number|string
---@param source_path string absolute path of an audio file on this machine
---@return table|nil {file}, string|nil error
function M.copy_file(app_id, source_path)
    local id = normalize_app_id(app_id)
    if not id then
        return nil, "invalid app id"
    end
    if type(source_path) ~= "string" or not source_path:match("%S") then
        return nil, "no file path given"
    end
    local name = basename(source_path)
    local ext = name:match("%.(%w+)$")
    local mime = M.mime_for_ext(ext)
    if not mime then
        return nil, "unsupported audio format (use mp3, ogg, m4a, flac, wav, opus, aac or webm)"
    end

    local input, err = io.open(source_path, "rb")
    if not input then
        return nil, "could not open the file: " .. tostring(err or "not found")
    end
    local size = input:seek("end") or 0
    input:seek("set", 0)
    if size <= 0 then
        input:close()
        return nil, "the file is empty"
    end
    if size > M.MAX_UPLOAD_SIZE then
        input:close()
        return nil, "the file is larger than the copy limit"
    end

    M.ensure_music_dir()
    local ext_lower = ext:lower()
    local part = M.music_dir() .. "/" .. string.format("%d", id) .. "." .. ext_lower .. ".part"
    local output, werr = io.open(part, "wb")
    if not output then
        input:close()
        return nil, "could not write to the music folder: " .. tostring(werr or "unknown")
    end
    while true do
        local block = input:read(1048576)
        if not block or #block == 0 then
            break
        end
        output:write(block)
    end
    input:close()
    output:close()

    clear_track_files(id)
    local final = M.music_dir() .. "/" .. string.format("%d", id) .. "." .. ext_lower
    local ok_move, err_move = os.rename(part, final)
    if not ok_move then
        local ok_copy = pcall(function()
            local src = io.open(part, "rb")
            local dst = io.open(final, "wb")
            if not src or not dst then
                error("could not move the file")
            end
            while true do
                local block = src:read(1048576)
                if not block or #block == 0 then
                    break
                end
                dst:write(block)
            end
            src:close()
            dst:close()
        end)
        pcall(os.remove, part)
        if not ok_copy then
            return nil, "could not store the file: " .. tostring(err_move or "unknown")
        end
    end
    return { file = string.format("%d", id) .. "." .. ext_lower }, nil
end

return M
