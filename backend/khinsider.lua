--[[
    khinsider.lua - finds and downloads a game's menu theme from
    downloads.khinsider.com.

    Flow:
        1. GET /search?search=<game name>           (may redirect straight to
           the album page when there is exactly one match)
        2. pick the album whose title best matches the game name
        3. GET the album page and collect its track links
           (/game-soundtracks/album/<slug>/<track>)
        4. prefer a track called "menu / title / main theme", otherwise track 1
        5. GET the track page, take the direct .mp3 link
           (https://<cdn>/(soundtracks|ost)/....mp3)
        6. download it into the music folder as <appid>.<ext>

    Site structure mirrors what battle-tested scrapers (e.g. obskyr/khinsider)
    have relied on for years: album links live in <table class="albumList">,
    the album page lists its songs in <table id="songlist">, and the track
    page exposes the direct file URLs. Parsing here is intentionally lenient
    (pure anchor scanning) so markup tweaks do not break it.
]]

local web    = require("web")
local logger = require("logger")

local M = {}

M.BASE      = "https://downloads.khinsider.com"
M.MIN_SCORE = 250 -- 0..1000, see score()
M.MAX_BYTES = 100 * 1024 * 1024

-- ---------------------------------------------------------------- html utils --

local NAMED_ENTITIES = {
    amp = "&", lt = "<", gt = ">", quot = '"', apos = "'",
    nbsp = " ", hellip = "...", mdash = "-", ndash = "-",
    copy = "(c)", reg = "(r)", trade = "(tm)",
}

local function unescape(text)
    return (text:gsub("&(.-);", function(entity)
        if NAMED_ENTITIES[entity] then
            return NAMED_ENTITIES[entity]
        end
        local num = entity:match("^#(%d+)$")
        if num and tonumber(num) < 256 then
            return string.char(tonumber(num))
        end
        return "&" .. entity .. ";"
    end))
end

local function strip_tags(text)
    return (text:gsub("<.->", ""))
end

local function trim(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clean_text(text)
    return trim(unescape(strip_tags(text)))
end

-- Iterate every anchor of a document: yields (href, inner_html).
local function each_anchor(html)
    return html:gmatch("<a%s([^>]*)>(.-)</a>")
end

local function href_of(attrs)
    return attrs:match('href%s*=%s*"([^"]*)"') or attrs:match("href%s*=%s*'([^']*)'")
end

-- --------------------------------------------------------------- scoring ----

local function normalize(text)
    local value = tostring(text or ""):lower()
    value = value:gsub("[^%w]", " ")
    value = value:gsub("%s+", " ")
    return trim(value)
end

local function split_words(text)
    local words = {}
    for word in text:gmatch("%S+") do
        words[#words + 1] = word
    end
    return words
end

---Similarity of an album title to the game name. 0 (no shared word) .. 1000
---(normalized equality). Words matter, order does not.
function M.score(game_name, album_title)
    local game = normalize(game_name)
    local album = normalize(album_title)
    if game == "" or album == "" then
        return 0
    end
    if game == album then
        return 1000
    end

    local game_words = split_words(game)
    local album_set = {}
    for _, word in ipairs(split_words(album)) do
        album_set[word] = true
    end

    local shared = 0
    for _, word in ipairs(game_words) do
        if album_set[word] then
            shared = shared + 1
        end
    end
    if shared == 0 then
        return 0
    end

    local score = 400 * shared / #game_words
    if album:find(game, 1, true) then
        score = score + 200
    end
    local extras = math.max(0, #split_words(album) - shared)
    score = score - 12 * extras
    if score < 0 then
        score = 0
    end
    return score
end

-- ---------------------------------------------------------------- parsing ---

---Album links from a search results page, in document order, deduplicated.
function M.parse_search_results(html)
    local albums, seen = {}, {}
    for attrs, inner in each_anchor(html) do
        local href = href_of(attrs)
        if href then
            local clean = href:gsub("[?#].*$", ""):gsub("/+$", "")
            local slug = clean:match("^/game%-soundtracks/album/([^/]+)$")
                or clean:match("^https?://[^/]+/game%-soundtracks/album/([^/]+)$")
            if slug and slug ~= "album" and not seen[slug] then
                seen[slug] = true
                local title = clean_text(inner)
                albums[#albums + 1] = {
                    slug  = slug,
                    href  = "/game-soundtracks/album/" .. slug,
                    title = (title ~= "" and title or slug),
                }
            end
        end
    end
    return albums
end

---Track links from an album page, in document order, deduplicated.
function M.parse_tracks(html)
    local tracks, seen = {}, {}
    for attrs, inner in each_anchor(html) do
        local href = href_of(attrs)
        if href then
            local clean = href:gsub("[?#].*$", "")
            local rest = clean:match("^/game%-soundtracks/album/[^/]+/(.+)$")
                or clean:match("^https?://[^/]+/game%-soundtracks/album/[^/]+/(.+)$")
            if rest and rest ~= "" and not seen[clean] then
                seen[clean] = true
                tracks[#tracks + 1] = {
                    href = clean,
                    name = clean_text(inner),
                }
            end
        end
    end
    return tracks
end

local PREFERRED_KEYWORDS = {
    "main menu", "menu theme", "title theme", "main theme", "theme song",
    "menu music", "menu", "title screen", "title", "theme",
}

---The track most likely to be the menu theme: the first early track whose
---name contains a high-priority keyword, otherwise track 1.
function M.pick_track(tracks)
    if not tracks or #tracks == 0 then
        return nil
    end
    local limit = math.min(#tracks, 15)
    for _, keyword in ipairs(PREFERRED_KEYWORDS) do
        for index = 1, limit do
            local name = tracks[index].name:lower()
            if name:find(keyword, 1, true) then
                return tracks[index]
            end
        end
    end
    return tracks[1]
end

-- Direct file URL preference (matches the plugin's supported formats).
local FILE_EXT_PRIORITY = { "mp3", "m4a", "ogg", "flac", "opus", "wav", "aac", "webm" }

---Direct download URL from a track page. The links look like
---https://nu.vgmtreasurechest.com/soundtracks/<album>/<hash>/<file>.mp3
function M.pick_file_url(html)
    local candidates = {}
    for attrs in html:gmatch("<a%s([^>]*)>") do
        local href = href_of(attrs)
        if href and href:match("^https?://") then
            if href:find("/soundtracks/", 1, true) or href:find("/ost/", 1, true) then
                candidates[#candidates + 1] = href
            end
        end
    end
    for _, wanted in ipairs(FILE_EXT_PRIORITY) do
        for _, url in ipairs(candidates) do
            if url:match("%.([%w]+)$") == wanted then
                return url
            end
        end
    end
    return candidates[1]
end

---Best matching album for a game (nil when nothing scores high enough).
function M.pick_album(game_name, albums)
    local best, best_score = nil, 0
    for _, album in ipairs(albums) do
        local title = (album.title and album.title ~= "") and album.title or album.slug
        local score = M.score(game_name, title)
        if score > best_score then
            best, best_score = album, score
        end
    end
    if best and best_score >= M.MIN_SCORE then
        return best, best_score
    end
    return nil, best_score
end

-- --------------------------------------------------------------- download ---

local function looks_like_audio_bytes(data, ext)
    if ext == "mp3" then
        return data:sub(1, 3) == "ID3" or data:byte(1) == 0xFF
    elseif ext == "flac" then
        return data:sub(1, 4) == "fLaC"
    elseif ext == "ogg" or ext == "opus" then
        return data:sub(1, 4) == "OggS"
    end
    return true -- m4a/wav/aac/webm: trust the extension
end

---Validate a downloaded file on disk (size + magic bytes).
local function file_looks_like_audio(path, ext)
    local file = io.open(path, "rb")
    if not file then
        return false, "could not read the downloaded file"
    end
    local size = file:seek("end")
    if not size or size < 4096 then
        file:close()
        return false, "the downloaded file is too small"
    end
    if size > M.MAX_BYTES then
        file:close()
        return false, "the downloaded file is too large"
    end
    file:seek("set", 0)
    local head = file:read(16) or ""
    file:close()
    if not looks_like_audio_bytes(head, ext) then
        return false, "the download did not look like an audio file"
    end
    return true, nil
end

local function absolute(url)
    if url:match("^https?://") then
        return url
    end
    return M.BASE .. url
end

---Download the menu theme for a game.
---@param app_id number validated app id
---@param game_name string search term (game name or override)
---@param music_dir string target folder
---@return table {ok, reason?, file?, title?, album?, url?}
function M.fetch(app_id, game_name, music_dir)
    if not web.available() then
        return { ok = false, reason = "the Millennium http module is unavailable" }
    end

    local name = trim(tostring(game_name or ""))
    if name == "" then
        return { ok = false, reason = "no game name to search for" }
    end

    -- 1. search (khinsider redirects straight to the album on a single hit)
    local album_body, err = web.get(M.BASE .. "/search?search=" .. web.url_encode(name), 25)
    if not album_body then
        return { ok = false, reason = "search failed: " .. tostring(err) }
    end

    local album_title = nil
    if not album_body:find('id="songlist"', 1, true) then
        local albums = M.parse_search_results(album_body)
        if #albums == 0 then
            return { ok = false, reason = "no albums found on khinsider" }
        end
        local album = M.pick_album(name, albums)
        if not album then
            return { ok = false, reason = "no album on khinsider matches this game" }
        end
        album_title = album.title
        album_body, err = web.get(M.BASE .. album.href, 25)
        if not album_body then
            return { ok = false, reason = "could not open the album page: " .. tostring(err) }
        end
    end

    if album_body:find("No such album", 1, true) then
        return { ok = false, reason = "album not found on khinsider" }
    end

    -- 2. tracks on the album
    local tracks = M.parse_tracks(album_body)
    if #tracks == 0 then
        return { ok = false, reason = "the album page has no tracks" }
    end
    local track = M.pick_track(tracks)

    -- 3. track page -> direct file url
    local track_body, terr = web.get(absolute(track.href), 25)
    if not track_body then
        return { ok = false, reason = "could not open the track page: " .. tostring(terr) }
    end
    local file_url = M.pick_file_url(track_body)
    if not file_url then
        return { ok = false, reason = "no downloadable audio on the track page" }
    end
    local ext = (file_url:match("%.([%w]+)$") or "mp3"):lower()

    -- 4. download straight to disk (streams in the engine; no IPC size limit)
    local file_name = string.format("%d", app_id) .. "." .. ext
    local path = music_dir .. "/" .. file_name
    local ok_dl, dl_reason = web.download(file_url, path, 240)
    if not ok_dl then
        return { ok = false, reason = "download failed: " .. tostring(dl_reason) }
    end

    local valid, vreason = file_looks_like_audio(path, ext)
    if not valid then
        pcall(os.remove, path)
        return { ok = false, reason = vreason }
    end

    local handle = io.open(path, "rb")
    local size = handle and handle:seek("end") or 0
    if handle then handle:close() end

    logger:info(string.format("khinsider: saved %s (%.1f MB) from %q",
        file_name, (size or 0) / 1048576, track.name))
    return {
        ok    = true,
        file  = file_name,
        title = track.name,
        album = album_title,
        url   = file_url,
    }
end

return M
