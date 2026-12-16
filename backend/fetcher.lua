--[[
    fetcher.lua - orchestrates automatic theme downloads as BACKGROUND jobs.

    AutoFetchTrack must return quickly (Millennium kills a backend call after
    30 seconds), so fetching is a two-phase job system:

      * start(app_id, game_name) validates everything, registers a job and
        schedules the worker. It NEVER downloads anything itself.
      * The worker runs in a coroutine via millennium.start_coroutine()
        (present in Millennium v3.7.0+). While it is parked inside
        http.get/http.download, the Lua host keeps dispatching other RPCs,
        so the plugin stays responsive.
      * yt-dlp is the ONLY source: it runs as a DETACHED OS process
        (utils.exec would block the whole event loop for minutes, which is
        not allowed). Completion is detected by polling the <appid>.exit
        marker the wrapper script writes.
      * A per-game override link (games.lua, set from the settings panel) is
        downloaded by that same yt-dlp job instead of a YouTube search.
      * If the game's name is unknown, it is looked up from the public Steam
        store API before searching (cached for the session).

    The downloaded file IS the cache (delete it to re-fetch). Failed lookups
    are remembered for a few minutes so the 1-second selection poller can
    never hammer the source.

    Statuses reported to the frontend:
        { state = "none" | "fetching" | "done" | "failed", reason?, file?,
          source?, title? }
    Internally there is also "waiting": the standalone yt-dlp (and ffmpeg)
    the plugin downloads itself (tools.lua) is not ready yet, so the job waits
    for it and starts the download as soon as it appears (WAIT_TIMEOUT at the most).
]]

local tracks       = require("tracks")
local settings_mod = require("settings")
local games        = require("games")
local ytdlp        = require("ytdlp")
local tools        = require("tools")
local web          = require("web")
local logger       = require("logger")
local dbg          = require("dbg")
local json         = require("json")

local M = {}

M.NEGATIVE_TTL = 600          -- seconds a failed lookup stays suppressed
M.YTDLP_TIMEOUT = 330         -- seconds after which a yt-dlp job is failed
M.WAIT_TIMEOUT = 900          -- seconds to wait for the bundled tools to arrive
M.MAX_FINISHED_JOBS = 24      -- completed job records kept in memory

local millennium = require("millennium")

local negative_cache = {}
local name_cache     = {}    -- app_id -> game name resolved from the Steam API
local jobs = {}               -- app_id -> job record
local finished_order = {}     -- ring of finished app ids for pruning

local function now()
    return os.time()
end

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

---Optional per-game override: first line of <music>/<appid>.txt
local function override_query(app_id, music_dir)
    local ok, result = pcall(function()
        local file = io.open(music_dir .. "/" .. string.format("%d", app_id) .. ".txt", "r")
        if not file then
            return nil
        end
        local line = file:read("*l")
        file:close()
        if type(line) == "string" and line:match("%S") then
            return line:match("^%s*(.-)%s*$")
        end
        return nil
    end)
    if ok then
        return result
    end
    return nil
end

---Look up a game's display name from the public Steam store API. Done by
---the backend (no CORS concerns, unlike a frontend fetch) and cached per
---session. Returns nil when unresolvable.
local function resolve_game_name(app_id)
    local id = valid_app_id(app_id)
    if not id then
        return nil
    end
    if name_cache[id] ~= nil then
        return name_cache[id]
    end

    local url = "https://store.steampowered.com/api/appdetails?appids="
        .. string.format("%d", id) .. "&filters=basic"
    local ok_call, body = pcall(web.get, url, 12)
    if not ok_call or not body or type(body) ~= "string" then
        return nil
    end

    local name = nil
    local ok_decode, decoded = pcall(json.decode, body)
    if ok_decode and type(decoded) == "table" then
        local entry = decoded[tostring(id)]
        if type(entry) == "table" and type(entry.data) == "table"
            and type(entry.data.name) == "string" then
            name = entry.data.name
        end
    end
    if not name then
        -- lenient fallback: grab the first "name":"..." without decoding
        name = body:match('"name"%s*:%s*"([^"]+)"')
    end

    if type(name) == "string" and name:match("%S") then
        name_cache[id] = name
        logger:info(string.format("auto-fetch: resolved app %d to %q", id, name))
        return name
    end
    return nil
end

local function write_meta(app_id, music_dir, meta)
    pcall(function()
        local file = io.open(music_dir .. "/" .. string.format("%d", app_id) .. ".meta.json", "w")
        if not file then
            return
        end
        meta.fetched_at = os.time()
        file:write(json.encode(meta))
        file:close()
    end)
end

local function prune_finished()
    while #finished_order > M.MAX_FINISHED_JOBS do
        local old = table.remove(finished_order, 1)
        local job = jobs[old]
        if job and (job.state == "done" or job.state == "failed") then
            jobs[old] = nil
        end
    end
end

local function finish(job, state, fields)
    job.co = nil          -- let the coroutine be garbage collected
    job.state = state
    if fields then
        for key, value in pairs(fields) do
            job[key] = value
        end
    end
    if state == "done" or state == "failed" then
        finished_order[#finished_order + 1] = job.app_id
        prune_finished()
    end
end

-- The actual download work. Runs INSIDE a coroutine (or inline as a
-- fallback on hosts without millennium.start_coroutine).
local function run_worker(job)
    local id = job.app_id
    local music_dir = tracks.music_dir()
    local settings = settings_mod.load()

    -- yt-dlp is the only source: either a per-game override link or a
    -- YouTube search. It runs as a DETACHED process, so this worker returns
    -- immediately and completion is polled via <appid>.exit.
    if not settings.fetchWithYtdlp and not job.url then
        negative_cache[id] = now()
        finish(job, "failed", { reason = "yt-dlp fetching is disabled in the plugin settings" })
        return
    end

    local query = job.url or job.override or (job.search_term .. " main menu theme")
    local ok_call, spawn = pcall(ytdlp.spawn, id, query, music_dir, settings.ytdlpCommand)
    if ok_call and spawn and spawn.ok then
        job.state = "ytdlp"
        job.started_at = now()
        job.query = query
        logger:info("auto-fetch: yt-dlp launched in the background for " .. id)
        dbg.log("yt-dlp launched for app " .. tostring(id) .. ": " .. tostring(query))
        return
    end
    local reason = ok_call and (spawn and spawn.reason) or tostring(spawn)
    if ok_call and spawn and spawn.pending then
        -- No yt-dlp to run YET: the bundled one is being downloaded by
        -- tools.lua. status() keeps the job waiting and starts the
        -- download as soon as the binary appears.
        job.state = "waiting"
        job.started_at = now()
        job.query = query
        logger:info("auto-fetch: waiting for the bundled yt-dlp (" .. tostring(reason) .. ")")
        return
    end
    logger:info("auto-fetch: yt-dlp could not start: " .. tostring(reason))
    negative_cache[id] = now()
    dbg.log("fetch FAILED for app " .. tostring(id) .. " (" .. tostring(query) .. "): " .. tostring(reason))
    finish(job, "failed", { reason = tostring(reason or "unknown yt-dlp error") })
end

---Run the worker in a coroutine when the host supports it (keeps the
---backend responsive while HTTP calls are in flight), otherwise inline.
local function start_worker(job)
    local can_coroutine = false
    if type(millennium) == "table" and type(millennium.start_coroutine) == "function" then
        can_coroutine = true
    end

    if can_coroutine then
        local co = coroutine.create(function()
            local ok, err = pcall(run_worker, job)
            if not ok then
                logger:error("auto-fetch worker crashed: " .. tostring(err))
                negative_cache[job.app_id] = now()
                finish(job, "failed", { reason = tostring(err) })
            end
        end)
        -- Anchor the thread so the Lua GC cannot collect it while the C++
        -- side only holds a raw lua_State* (which it resumes later).
        job.co = co
        local ok_start = pcall(millennium.start_coroutine, co)
        if ok_start then
            return
        end
        -- Could not schedule (should not happen): run inline as a fallback.
        job.co = nil
        logger:warn("start_coroutine failed - fetching inline")
    end

    -- Inline fallback (older Millennium): the RPC response may be dropped by
    -- the engine after its 30s timeout, but the work still completes and the
    -- frontend learns the outcome by polling GetFetchStatus.
    run_worker(job)
end

-- ------------------------------------------------------------- public API --

---Start fetching a theme. Returns fast with one of:
---  {ok = true, cached = true, file}
---  {ok = true, started = true, fetching = true}
---  {ok = false, reason}
---opts.force (set by set_source): skip the cache/negative-cache guards -
---the user explicitly asked for THIS theme right now.
function M.start(app_id, game_name, opts)
    opts = opts or {}
    local id = valid_app_id(app_id)
    if not id then
        return { ok = false, reason = "invalid app id" }
    end

    local music_dir = tracks.music_dir()
    local url = games.get(id).url

    if not opts.force then
        local existing = tracks.find_track(id)
        if existing then
            return { ok = true, cached = true, file = existing.file }
        end

        local settings = settings_mod.load()
        if not settings.autoFetch and not url then
            return { ok = false, reason = "auto-fetch is disabled in the plugin settings" }
        end
    end

    local running = jobs[id]
    if running and (running.state == "fetching" or running.state == "ytdlp"
        or running.state == "waiting") then
        return { ok = true, started = true, fetching = true }
    end

    if not opts.force then
        local last_fail = negative_cache[id]
        if last_fail and (now() - last_fail) < M.NEGATIVE_TTL then
            return { ok = false, reason = "recently tried and failed - waiting before retrying" }
        end
    end

    local override = override_query(id, music_dir)
    local name = (tostring(game_name or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    local search_term = override or name
    if not search_term:match("%S") and not url then
        -- The frontend could not tell us the game's name: ask Steam.
        local resolved = resolve_game_name(id)
        if resolved then
            name = resolved
            search_term = resolved
        end
    end
    if not search_term:match("%S") and not url then
        return { ok = false, reason = "the game's name is unknown - set a link for it in the plugin settings, or add <appid>.txt with a search term to the music folder" }
    end

    tracks.ensure_music_dir()

    local job = {
        app_id     = id,
        state      = "fetching",
        started_at = now(),
        search_term = search_term,
        override  = override,
        url       = url,
        game_name  = name,
    }
    jobs[id] = job
    start_worker(job)

    -- The worker may have finished synchronously (inline fallback or an
    -- instant failure) - report whatever it decided.
    if job.state == "done" then
        return { ok = true, started = true, file = job.file, source = job.source, title = job.title }
    end
    if job.state == "failed" then
        return { ok = false, reason = job.reason }
    end
    if job.state == "ytdlp" then
        return { ok = true, started = true, fetching = true, source = "yt-dlp" }
    end
    return { ok = true, started = true, fetching = true }
end

---Current status for an app id. Terminal states are sticky until pruned.
function M.status(app_id)
    local id = valid_app_id(app_id)
    if not id then
        return { state = "none" }
    end

    local job = jobs[id]
    if not job then
        return { state = "none" }
    end

    if job.state == "waiting" then
        -- The bundled tools are being fetched (tools.lua). Poll that job.
        tools.poll()
        local waited = now() - (job.started_at or 0)
        if tools.waiting_for_ytdlp() and waited <= M.WAIT_TIMEOUT then
            return { state = "fetching", source = "yt-dlp", waiting = true }
        end

        if tools.ytdlp_ready() then
            -- the tool job is over (or has nothing more to deliver for a fetch)
            logger:info("auto-fetch: the bundled yt-dlp is ready - searching for " .. id)
            start_worker(job)
            if job.state ~= "ytdlp" then
                -- spawned straight into a terminal state (failure)
                local moved = { state = job.state or "fetching" }
                if job.reason then moved.reason = job.reason end
                return moved
            end
            return { state = "fetching", source = "yt-dlp" }
        end

        -- Giving up: nothing is delivering a yt-dlp, or it takes too long.
        if waited > M.WAIT_TIMEOUT then
            job.ytdlp_error = "the bundled yt-dlp is still downloading after "
                .. math.floor(M.WAIT_TIMEOUT / 60) .. " minutes"
        else
            job.ytdlp_error = "yt-dlp is unavailable: " .. tools.describe_problem()
        end
        logger:info("auto-fetch: " .. job.ytdlp_error .. " (" .. id .. ")")
        negative_cache[id] = now()
        finish(job, "failed", { reason = job.ytdlp_error })
    end

    if job.state == "ytdlp" then
        local exit_code = ytdlp.exit_code(id, tracks.music_dir())
        if exit_code == nil then
            local started = job.started_at or 0
            if (now() - started) > M.YTDLP_TIMEOUT then
                negative_cache[id] = now()
                finish(job, "failed", { reason = "the yt-dlp download timed out" })
            else
                return { state = "fetching", source = "yt-dlp" }
            end
        elseif exit_code == 0 then
            local track = tracks.find_track(id)
            if track then
                write_meta(id, tracks.music_dir(), {
                    source = "yt-dlp",
                    query  = job.query,
                    game   = job.game_name,
                })
                finish(job, "done", { file = track.file, source = "yt-dlp" })
                logger:info("auto-fetch: " .. id .. " ready from yt-dlp (" .. track.file .. ")")
            else
                negative_cache[id] = now()
                finish(job, "failed", { reason = "yt-dlp finished but no audio file was found" })
            end
        else
            negative_cache[id] = now()
            finish(job, "failed", { reason = "the yt-dlp download failed (exit code " .. exit_code .. ")" })
        end
    end

    local state = job.state or "fetching"
    local out = { state = state }
    if job.reason then out.reason = job.reason end
    if job.file then out.file = job.file end
    if job.source then out.source = job.source end
    if job.title then out.title = job.title end
    return out
end

---Set one game's theme by link or local file (the panel's "Per-game themes"
---section). A link is stored as the game's override and downloaded with
---yt-dlp right away (replacing the current track); a local file path is
---copied into the music folder at once.
function M.set_source(app_id, source)
    local id = valid_app_id(app_id)
    if not id then
        return { ok = false, reason = "invalid app id" }
    end
    local text = tostring(source or ""):match("^%s*(.-)%s*$")
    if not text:match("%S") then
        return { ok = false, reason = "no link or file path given" }
    end

    if ytdlp.is_url(text) then
        local game = games.update(id, { url = text })
        if not game then
            return { ok = false, reason = "could not write games.json (check folder permissions)" }
        end
        -- the old track is replaced: fetch fresh from the link
        tracks.remove_track(id)
        M.reset_failure(id)
        local started = M.start(id, "", { force = true })
        if started and started.ok then
            return { ok = true, started = true, fetching = not started.cached, url = text }
        end
        return { ok = false, reason = (started and started.reason) or "the download could not be started" }
    end

    -- Not a URL: treat it as a file path on this machine.
    local copied, err = tracks.copy_file(id, text)
    if not copied then
        return { ok = false, reason = err or "could not copy the file" }
    end
    games.update(id, { url = nil })
    M.reset_failure(id)
    write_meta(id, tracks.music_dir(), {
        source = "panel",
        title  = tostring(text):match("([^/\\]+)$") or text,
    })
    return { ok = true, file = copied.file, source = "panel" }
end

---Forget a remembered failure (used by tests / manual re-tries).
function M.reset_failure(app_id)
    local id = valid_app_id(app_id)
    if id then
        negative_cache[id] = nil
    end
end

---True while any job is still in flight (useful for tests).
function M.any_running()
    for _, job in pairs(jobs) do
        if job.state == "fetching" or job.state == "ytdlp" or job.state == "waiting" then
            return true
        end
    end
    return false
end

return M
