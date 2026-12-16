--[[
    games.lua - per-game settings, kept in their own games.json in the plugin
    folder so the panel's generic "save settings" can never clobber them.

    Layout:  { ["470"] = { enabled = true, url = "https://..." }, ... }

      * enabled (default true) - the frontend mutes the game's theme when false
      * url                     - a per-game override link the theme is fetched
                                 from (yt-dlp source, not a search term)
]]

local json       = require("json")
local logger     = require("logger")
local millennium = require("millennium")

local M = {}

local function valid_app_id(app_id)
    local id = tonumber(app_id)
    if not id or id ~= id or math.floor(id) ~= id then
        return nil
    end
    if id <= 0 or id > 4294967295 then
        return nil
    end
    return math.floor(id + 0.0)
end

local function games_path()
    return millennium.get_install_path() .. "/games.json"
end

---Coerce one loaded entry into shape.
local function coerce_entry(raw)
    if type(raw) ~= "table" then
        return nil
    end
    local entry = {}
    if type(raw.enabled) == "boolean" then
        entry.enabled = raw.enabled
    else
        entry.enabled = true
    end
    if type(raw.url) == "string" and raw.url:match("%S") then
        entry.url = raw.url
    end
    return entry
end

---Load games.json. Missing/corrupt file -> an empty table, never an error.
---@return table map app_id (number) -> {enabled, url?}
function M.load()
    local file = io.open(games_path(), "r")
    if not file then
        return {}
    end
    local content = file:read("*a")
    file:close()

    local out = {}
    if type(content) == "string" and content:match("%S") then
        local ok, decoded = pcall(json.decode, content)
        if ok and type(decoded) == "table" then
            for key, raw in pairs(decoded) do
                local id = valid_app_id(key)
                local entry = coerce_entry(raw)
                if id and entry then
                    out[id] = entry
                end
            end
        else
            logger:info("games.json is invalid, ignoring it")
        end
    end
    return out
end

---Persist the games table.
---@return boolean
function M.save(games)
    local serializable = {}
    for id, entry in pairs(games) do
        serializable[tostring(id)] = entry
    end
    local file, err = io.open(games_path(), "w")
    if not file then
        logger:error("Failed to write games.json: " .. tostring(err or "unknown"))
        return false
    end
    file:write(json.encode(serializable))
    file:close()
    return true
end

---The settings of one game (defaults when nothing was stored).
---@return table {enabled, url?}
function M.get(app_id)
    local id = valid_app_id(app_id)
    if not id then
        return { enabled = true }
    end
    local entry = M.load()[id]
    if entry then
        return entry
    end
    return { enabled = true }
end

---Change one field of one game's entry, then save. Returns the new entry.
---@param app_id number|string
---@param fields table e.g. { enabled = false } or { url = nil }
---@return table|nil entry (nil when the app id is invalid or saving failed)
function M.update(app_id, fields)
    local id = valid_app_id(app_id)
    if not id then
        return nil
    end
    local games = M.load()
    local entry = games[id] or { enabled = true }
    for key, value in pairs(fields) do
        if key == "enabled" and type(value) == "boolean" then
            entry.enabled = value
        elseif key == "url" then
            if type(value) == "string" and value:match("%S") then
                entry.url = value
            else
                entry.url = nil
            end
        end
    end
    games[id] = entry
    if not M.save(games) then
        return nil
    end
    return entry
end

---Forget a game entirely (back to defaults: enabled, no override link).
function M.clear(app_id)
    local id = valid_app_id(app_id)
    if not id then
        return false
    end
    local games = M.load()
    if games[id] == nil then
        return true
    end
    games[id] = nil
    return M.save(games)
end

---Every game that has an entry, sorted by app id (for the settings panel).
---@return table array of {app_id, enabled, url?}
function M.list()
    local games = M.load()
    local result = {}
    for id, entry in pairs(games) do
        local record = { app_id = id, enabled = entry.enabled ~= false }
        if entry.url then
            record.url = entry.url
        end
        result[#result + 1] = record
    end
    table.sort(result, function(a, b) return a.app_id < b.app_id end)
    return result
end

return M
