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

return M
