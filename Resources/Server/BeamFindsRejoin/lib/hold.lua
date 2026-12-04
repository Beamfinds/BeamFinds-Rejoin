local checks = require("lib.checks")

local hold = {}

local heldPath = "beamfinds-rejoin.json"
local tempPath = heldPath .. ".tmp"
local badPath = heldPath .. ".bad"
local settingsPath = "beamfinds-rejoin-settings.json"
local fileLimit = 16 * 1024 * 1024
local recordLimit = 64
local latest = 4102444800
local allowedMinutes = { [5] = true, [15] = true, [30] = true, [60] = true, [120] = true }

hold.minutes = 30
hold.records = {}

local function read(path, limit)
    local file = io.open(path, "rb")
    if not file then
        return nil, false
    end
    local text = file:read(limit + 1) or ""
    file:close()
    if #text > limit then
        return nil, true
    end
    return text, false
end

local function validVehicle(vehicle)
    return type(vehicle) == "table"
        and checks.model(vehicle.model)
        and checks.config(vehicle.config)
        and checks.spot(vehicle.spot)
end

function hold.valid(account, record)
    if not checks.account(account) or type(record) ~= "table" then
        return false
    end
    if not checks.offerId(record.id) or not checks.name(record.name) or not checks.map(record.map) then
        return false
    end
    if not checks.int(record.at, 0, latest) or not checks.int(record.expires, record.at, latest) then
        return false
    end
    if record.expires - record.at > 120 * 60 or not validVehicle(record.car) then
        return false
    end
    local trailer = record.trailer
    if trailer == nil then
        return true
    end
    return validVehicle(trailer)
        and (trailer.carNode == nil or checks.int(trailer.carNode, 0, 65535))
        and (trailer.trailerNode == nil or checks.int(trailer.trailerNode, 0, 65535))
end

local function trim()
    local list = {}
    for account, record in pairs(hold.records) do
        table.insert(list, { account = account, at = record.at })
    end
    if #list <= recordLimit then
        return 0
    end
    table.sort(list, function(a, b) return a.at < b.at end)
    for i = 1, #list - recordLimit do
        hold.records[list[i].account] = nil
    end
    return #list - recordLimit
end

function hold.save()
    if next(hold.records) == nil then
        FS.Remove(tempPath)
        FS.Remove(heldPath)
        return true
    end
    local ok, text = pcall(Util.JsonEncode, { version = 1, records = hold.records })
    if not ok or type(text) ~= "string" or #text > fileLimit then
        return false
    end
    local file = io.open(tempPath, "wb")
    if not file then
        return false
    end
    local written = file:write(text)
    file:close()
    if not written then
        FS.Remove(tempPath)
        return false
    end
    local renamed = FS.Rename(tempPath, heldPath)
    if not renamed then
        FS.Remove(heldPath)
        renamed = FS.Rename(tempPath, heldPath)
    end
    return renamed
end

function hold.loadSettings()
    local text = read(settingsPath, 4096)
    local value = text and checks.decode(text, 4096)
    if value and allowedMinutes[value.holdMinutes] then
        hold.minutes = math.floor(value.holdMinutes)
    end
end

function hold.load(now)
    FS.Remove(badPath)
    local source = heldPath
    local text, tooBig = read(heldPath, fileLimit)
    if text == nil and not tooBig then
        source = tempPath
        text, tooBig = read(tempPath, fileLimit)
    end
    if text == nil and not tooBig then
        return { expired = {}, dropped = 0, kept = 0, corrupt = false }
    end
    local data = text and checks.decode(text, fileLimit)
    if type(data) ~= "table" or data.version ~= 1 or type(data.records) ~= "table" then
        FS.Rename(source, badPath)
        return { expired = {}, dropped = 0, kept = 0, corrupt = true }
    end
    local result = { expired = {}, dropped = 0, kept = 0, corrupt = false }
    for account, record in pairs(data.records) do
        if not hold.valid(account, record) then
            result.dropped = result.dropped + 1
        elseif record.expires <= now then
            table.insert(result.expired, record.name)
        else
            hold.records[account] = record
        end
    end
    local trimmed = trim()
    for _ in pairs(hold.records) do
        result.kept = result.kept + 1
    end
    if source ~= heldPath or trimmed > 0 or result.dropped > 0 or #result.expired > 0 then
        hold.save()
    end
    FS.Remove(tempPath)
    return result
end

function hold.get(account, now)
    local record = account and hold.records[account]
    if record and record.expires > now then
        return record
    end
    return nil
end

function hold.put(account, record)
    hold.records[account] = record
    trim()
    hold.save()
end

function hold.remove(account)
    if hold.records[account] then
        hold.records[account] = nil
        hold.save()
    end
end

function hold.sweep(now)
    local expired = {}
    for account, record in pairs(hold.records) do
        if record.expires <= now then
            table.insert(expired, record.name)
            hold.records[account] = nil
        end
    end
    if #expired > 0 then
        hold.save()
    end
    return expired
end

function hold.offer(record, maxCars)
    return { id = record.id, car = record.car, trailer = record.trailer, maxCars = maxCars }
end

return hold
