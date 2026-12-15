--[[
    settings.lua - reads/writes settings.json in the plugin folder,
    always merging over safe defaults so missing/invalid keys can never break the plugin.
]]

local json       = require("json")
local logger     = require("logger")
local millennium = require("millennium")

local M = {}

M.DEFAULTS = {
    volume             = 0.3,          -- 0.0 .. 1.0
    loop               = true,         -- loop the theme while the game stays selected
    fades              = true,         -- fade in / fade out
    fadeInMs           = 900,          -- fade-in duration in milliseconds
    fadeOutMs          = 1200,         -- fade-out duration in milliseconds
    autoPauseOnLaunch  = true,         -- fade the theme out when you launch the game
    resumeAfterGame    = false,         -- resume the theme where it left off after you quit
    hotkey             = "Ctrl+Alt+M", -- global mute/unmute hotkey
    debug              = false,        -- verbose console logging
    -- Auto-fetch: download a missing theme on the fly
    autoFetch          = true,         -- search for a theme when a game has none
    fetchFromKhinsider = false,         -- source 1: downloads.khinsider.com
    fetchWithYtdlp     = true,         -- source 2: yt-dlp searching YouTube
    ytdlpCommand       = "yt-dlp",     -- yt-dlp binary (or full path)
    -- Bundled tools (tools.lua): a private yt-dlp (+ ffmpeg) in <data>/bin,
    -- because Steam often cannot run a system-wide yt-dlp install
    manageTools        = true,         -- download and update the bundled tools
    ytdlpAutoUpdate    = true,         -- run "yt-dlp -U" at every Steam start
    bundleFfmpeg       = true,         -- also fetch ffmpeg for --ffmpeg-location
}

local function settings_path()
    return millennium.get_install_path() .. "/settings.json"
end

local function clamp(value, lo, hi)
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function coerce_number(value, default, lo, hi)
    if type(value) ~= "number" or value ~= value then
        return default
    end
    return clamp(value, lo, hi)
end

local function coerce_bool(value, default)
    if type(value) == "boolean" then
        return value
    end
    return default
end

local function coerce_string(value, default)
    if type(value) == "string" and value:match("%S") then
        return value
    end
    return default
end

---Merge a (possibly partial / invalid) user settings table over the defaults.
---@param user table|nil
---@return table
function M.merge_defaults(user)
    user = (type(user) == "table") and user or {}
    local t = {}
    t.volume            = coerce_number(user.volume, M.DEFAULTS.volume, 0, 1)
    t.loop              = coerce_bool(user.loop, M.DEFAULTS.loop)
    t.fades             = coerce_bool(user.fades, M.DEFAULTS.fades)
    t.fadeInMs          = coerce_number(user.fadeInMs, M.DEFAULTS.fadeInMs, 0, 10000)
    t.fadeOutMs         = coerce_number(user.fadeOutMs, M.DEFAULTS.fadeOutMs, 0, 10000)
    t.autoPauseOnLaunch = coerce_bool(user.autoPauseOnLaunch, M.DEFAULTS.autoPauseOnLaunch)
    t.resumeAfterGame   = coerce_bool(user.resumeAfterGame, M.DEFAULTS.resumeAfterGame)
    t.hotkey            = coerce_string(user.hotkey, M.DEFAULTS.hotkey)
    t.debug             = coerce_bool(user.debug, M.DEFAULTS.debug)
    t.autoFetch          = coerce_bool(user.autoFetch, M.DEFAULTS.autoFetch)
    t.fetchFromKhinsider = coerce_bool(user.fetchFromKhinsider, M.DEFAULTS.fetchFromKhinsider)
    t.fetchWithYtdlp     = coerce_bool(user.fetchWithYtdlp, M.DEFAULTS.fetchWithYtdlp)
    t.ytdlpCommand       = coerce_string(user.ytdlpCommand, M.DEFAULTS.ytdlpCommand)
    t.manageTools        = coerce_bool(user.manageTools, M.DEFAULTS.manageTools)
    t.ytdlpAutoUpdate    = coerce_bool(user.ytdlpAutoUpdate, M.DEFAULTS.ytdlpAutoUpdate)
    t.bundleFfmpeg       = coerce_bool(user.bundleFfmpeg, M.DEFAULTS.bundleFfmpeg)
    return t
end

---Load settings.json. If the file is missing it is created with the defaults.
---@return table
function M.load()
    local path = settings_path()
    local file = io.open(path, "r")
    if not file then
        local defaults = M.merge_defaults(nil)
        M.save(defaults)
        logger:info("Created default settings.json")
        return defaults
    end

    local content = file:read("*a")
    file:close()

    local parsed = nil
    if type(content) == "string" and content:match("%S") then
        local ok, decoded = pcall(json.decode, content)
        if ok and type(decoded) == "table" then
            parsed = decoded
        else
            logger:info("settings.json is invalid, using defaults")
        end
    end

    return M.merge_defaults(parsed)
end

---Persist a settings table to settings.json.
---@param settings table
---@return boolean
function M.save(settings)
    local path = settings_path()
    local file, err = io.open(path, "w")
    if not file then
        logger:error("Failed to write settings.json: " .. tostring(err or "unknown error"))
        return false
    end
    file:write(json.encode(settings))
    file:close()
    return true
end

return M
