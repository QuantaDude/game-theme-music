--[[
    base64.lua - pure Lua base64 encoder (no dependencies, Lua 5.1 / LuaJIT safe)
]]

local M = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- CHAR[0..63] -> single character string
local CHAR = {}
for i = 1, 64 do
    CHAR[i - 1] = ALPHABET:sub(i, i)
end

local floor = math.floor

---Encode a binary (byte) string into a base64 string.
---@param data string
---@return string
function M.encode(data)
    if type(data) ~= "string" then
        return ""
    end

    local n = #data
    if n == 0 then
        return ""
    end

    local out = {}
    local i = 1

    while i <= n do
        local remaining = n - i + 1
        local b1 = data:byte(i)
        local b2 = remaining >= 2 and data:byte(i + 1) or 0
        local b3 = remaining >= 3 and data:byte(i + 2) or 0

        local v = b1 * 65536 + b2 * 256 + b3
        local s1 = floor(v / 262144)
        local s2 = floor((v % 262144) / 4096)
        local s3 = floor((v % 4096) / 64)
        local s4 = v % 64

        if remaining >= 3 then
            out[#out + 1] = CHAR[s1] .. CHAR[s2] .. CHAR[s3] .. CHAR[s4]
        elseif remaining == 2 then
            out[#out + 1] = CHAR[s1] .. CHAR[s2] .. CHAR[s3] .. "="
        else
            out[#out + 1] = CHAR[s1] .. CHAR[s2] .. "=="
        end

        i = i + 3
    end

    return table.concat(out)
end

-- ASCII code of each base64 alphabet character -> 6-bit value
local VALUE = {}
for i = 0, 63 do
    VALUE[ALPHABET:sub(i + 1, i + 1)] = i
end
VALUE["="] = 0

---Decode a base64 string back into a binary byte string. Ignores whitespace
---but refuses anything that is not clean base64 (returns "" instead, so a
---corrupted upload can never land in the music folder).
---@param text string
---@return string
function M.decode(text)
    if type(text) ~= "string" then
        return ""
    end
    local clean = text:gsub("[%s\r\n]+", "")
    local n = #clean
    if n == 0 or n % 4 ~= 0 or clean:match("[^A-Za-z0-9+/=]") then
        return ""
    end

    local out = {}
    local i = 1
    while i + 3 <= n do
        local a = VALUE[clean:sub(i, i)]
        local b = VALUE[clean:sub(i + 1, i + 1)]
        local c = VALUE[clean:sub(i + 2, i + 2)]
        local d = VALUE[clean:sub(i + 3, i + 3)]
        if a and b and c and d then
            -- how many padding bytes this quantum carries
            local pad = 0
            if clean:sub(i + 3, i + 3) == "=" then pad = 1 end
            if clean:sub(i + 2, i + 2) == "=" then pad = 2 end

            local v = a * 262144 + b * 4096 + c * 64 + d
            if pad == 0 then
                out[#out + 1] = string.char(floor(v / 65536),
                    floor((v % 65536) / 256), v % 256)
            elseif pad == 1 then
                out[#out + 1] = string.char(floor(v / 65536), floor((v % 65536) / 256))
                i = n + 1 -- nothing may follow a padded quantum
                break
            else
                out[#out + 1] = string.char(floor(v / 65536))
                i = n + 1
                break
            end
        end
        i = i + 4
    end

    return table.concat(out)
end

return M
