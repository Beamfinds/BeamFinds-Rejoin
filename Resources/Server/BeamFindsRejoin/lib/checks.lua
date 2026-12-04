local checks = {}

checks.messageLimit = 2048
checks.configLimit = 65536
checks.depthLimit = 32

function checks.shallow(text, limit)
    local depth, at, quoted = 0, 1, false
    while true do
        at = text:find(quoted and '["\\]' or '[%[%]{}"]', at)
        if not at then
            return true
        end
        local byte = text:byte(at)
        if quoted then
            if byte == 92 then
                at = at + 1
            else
                quoted = false
            end
        elseif byte == 34 then
            quoted = true
        elseif byte == 123 or byte == 91 then
            depth = depth + 1
            if depth > limit then
                return false
            end
        else
            depth = depth - 1
        end
        at = at + 1
    end
end

function checks.decode(text, limit)
    if type(text) ~= "string" or #text < 2 or #text > (limit or checks.messageLimit) then
        return nil
    end
    if text:sub(1, 1) ~= "{" or text:sub(-1) ~= "}" or text:find("%c") then
        return nil
    end
    if text:find("beamfinds-rejoin:", 1, true) or text:find("beamfinds-roster:", 1, true) then
        return nil
    end
    if not checks.shallow(text, checks.depthLimit) then
        return nil
    end
    local ok, value = pcall(Util.JsonDecode, text)
    if ok and type(value) == "table" then
        return value
    end
    return nil
end

function checks.int(value, low, high)
    return type(value) == "number" and value == math.floor(value) and value >= low and value <= high
end

function checks.finite(value, limit)
    return type(value) == "number" and value == value and value > -limit and value < limit
end

function checks.vector(list, size, limit)
    if type(list) ~= "table" or #list ~= size then
        return false
    end
    for i = 1, size do
        if not checks.finite(list[i], limit) then
            return false
        end
    end
    return true
end

function checks.copy(list, size)
    local out = {}
    for i = 1, size do
        out[i] = list[i]
    end
    return out
end

function checks.account(value)
    return type(value) == "string" and #value <= 20 and value:match("^%d+$") ~= nil
end

function checks.model(value)
    return type(value) == "string" and #value <= 64 and value:match("^[%w_%-%.]+$") ~= nil and not value:find("..", 1, true)
end

function checks.map(value)
    return type(value) == "string" and #value > 0 and #value <= 256 and not value:find("%c")
end

function checks.offerId(value)
    return type(value) == "string" and #value == 16 and value:match("^%x+$") ~= nil
end

function checks.name(value)
    return type(value) == "string" and #value > 0 and #value <= 64 and not value:find("%c")
end

function checks.plate(value)
    if type(value) ~= "string" or #value > 128 or value:find("%c") then
        return nil
    end
    local length = utf8.len(value)
    if not length or length > 32 then
        return nil
    end
    return value
end

function checks.config(value)
    if type(value) ~= "table" then
        return false
    end
    local ok, text = pcall(Util.JsonEncode, value)
    return ok and type(text) == "string" and #text <= checks.configLimit
end

function checks.spot(spot)
    return type(spot) == "table" and checks.vector(spot.pos, 3, 1e6) and checks.vector(spot.rot, 4, 2)
end

return checks
