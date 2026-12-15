--[[
    web.lua - small wrapper around Millennium's "http" module.

    Adds a browser user agent, sane timeouts, Cloudflare detection and a
    URL-encoder (via Millennium's "utils" module when present, otherwise a
    built-in fallback so the plugin also runs on older Millennium builds).
]]

local logger = require("logger")

local has_http, httpmod = pcall(require, "http")
local has_utils, utils = pcall(require, "utils")

local M = {}

M.USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    .. "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

function M.available()
    return has_http and type(httpmod) == "table" and type(httpmod.get) == "function"
end

---Percent-encode a string for use inside a URL query.
function M.url_encode(value)
    local text = tostring(value or "")
    if has_utils and type(utils) == "table" and type(utils.url_encode) == "function" then
        local ok, encoded = pcall(utils.url_encode, text)
        if ok and type(encoded) == "string" then
            return encoded
        end
    end
    return (text:gsub("[^%w%.%-_~]", function(char)
        return string.format("%%%02X", string.byte(char))
    end))
end

---True when the body looks like a Cloudflare challenge page.
local function is_challenge(status, body)
    if status ~= 403 and status ~= 503 then
        return false
    end
    if not body then
        return false
    end
    return body:find("Just a moment", 1, true) ~= nil
        or body:find("challenges.cloudflare.com", 1, true) ~= nil
        or body:find("_cf_chl", 1, true) ~= nil
end

---GET a URL. Returns (body, nil) on success or (nil, reason) on failure.
---@param url string
---@param timeout number|nil seconds
---@return string|nil body
---@return string|nil reason
function M.get(url, timeout)
    if not M.available() then
        return nil, "the Millennium http module is unavailable"
    end

    local ok, response, err = pcall(httpmod.get, url, {
        user_agent       = M.USER_AGENT,
        timeout          = tonumber(timeout) or 25,
        follow_redirects = true,
        headers          = {
            ["Accept"]          = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            ["Accept-Language"] = "en-US,en;q=0.9",
        },
    })

    if not ok then
        return nil, "http request failed: " .. tostring(response)
    end
    if type(response) ~= "table" then
        return nil, "http request failed: " .. tostring(err or "no response")
    end

    local status = tonumber(response.status) or 0
    local body = response.body
    if type(body) ~= "string" then
        body = ""
    end

    if is_challenge(status, body) then
        logger:info("web: Cloudflare blocked " .. url)
        return nil, "the site blocked the request (Cloudflare challenge)"
    end
    if status ~= 200 then
        return nil, "HTTP " .. tostring(status)
    end
    return body, nil
end

local function download_options(timeout)
    return {
        user_agent       = M.USER_AGENT,
        timeout          = tonumber(timeout) or 120,
        follow_redirects = true,
        headers          = {
            ["Accept"]          = "*/*",
            ["Accept-Language"] = "en-US,en;q=0.9",
        },
    }
end

---Download a URL straight to a file path.
---Uses the host's http.download (Millennium v3.7.0+, streams to disk in the
---engine, no IPC frame size limit) and falls back to a body download via
---http.get on older builds (small files only, the IPC frame limit is 16 MB).
---@param url string
---@param path string destination file (written atomically-ish: .part then rename)
---@param timeout number|nil seconds
---@return boolean success
---@return string|nil reason
function M.download(url, path, timeout)
    if not M.available() then
        return false, "the Millennium http module is unavailable"
    end

    if type(httpmod.download) == "function" then
        local part = path .. ".part"
        local ok, response, err = pcall(httpmod.download, url, part, download_options(timeout))
        if not ok then
            return false, "http download failed: " .. tostring(response)
        end
        if type(response) ~= "table" then
            return false, "http download failed: " .. tostring(err or "no response")
        end

        local status = tonumber(response.status) or 200
        if not response.success or (status ~= 200 and status ~= 0) then
            pcall(os.remove, part)
            if status ~= 200 and status ~= 0 then
                return false, "HTTP " .. tostring(status)
            end
            return false, "the download did not complete"
        end

        local rename_ok = os.rename(part, path)
        if not rename_ok then
            pcall(os.remove, part)
            return false, "could not move the download into place"
        end
        return true, nil
    end

    -- Fallback: fetch into memory, then write to disk.
    local body, reason = M.get(url, timeout)
    if not body then
        return false, reason
    end
    if #body > 12 * 1024 * 1024 then
        -- Larger bodies do not fit through the engine's 16 MB IPC frame.
        return false, "the file is too large for this Millennium version (update Millennium)"
    end

    local file, werr = io.open(path, "wb")
    if not file then
        return false, "could not write to the music folder: " .. tostring(werr or "?")
    end
    file:write(body)
    file:close()
    return true, nil
end

return M
