local checks = require("lib.checks")

local record = {}

local players = {}
local clock = MP.CreateTimer()
local ringSize = 30
local burst = 10
local perSecond = 4
local rawLimit = 131072

local function fresh(pid)
    local ids = MP.GetPlayerIdentifiers(pid) or {}
    local account = ids.beammp
    if MP.IsPlayerGuest(pid) or not checks.account(account) then
        account = nil
    end
    return {
        name = MP.GetPlayerName(pid),
        account = account,
        driving = nil,
        hitches = {},
        plates = {},
        rings = {},
        asked = false,
        offer = nil,
        resuming = nil,
        tokens = burst,
        refilled = clock:GetCurrent()
    }
end

function record.player(pid)
    local name = MP.GetPlayerName(pid)
    if not checks.name(name) then
        return nil
    end
    local player = players[pid]
    if not player or player.name ~= name then
        player = fresh(pid)
        players[pid] = player
    end
    return player
end

function record.reset(pid)
    players[pid] = nil
    return record.player(pid)
end

function record.forget(pid)
    players[pid] = nil
end

function record.allow(player)
    local now = clock:GetCurrent()
    player.tokens = math.min(burst, player.tokens + (now - player.refilled) * perSecond)
    player.refilled = now
    if player.tokens < 1 then
        return false
    end
    player.tokens = player.tokens - 1
    return true
end

function record.owns(pid, vid)
    if not checks.int(vid, 0, 1000000) then
        return false
    end
    local list = MP.GetPlayerVehicles(pid)
    return type(list) == "table" and list[math.floor(vid)] ~= nil
end

local function sample(pid, vid)
    local raw = MP.GetPositionRaw(pid, vid)
    if type(raw) ~= "table" then
        return nil
    end
    if not checks.vector(raw.pos, 3, 1e6) or not checks.vector(raw.rot, 4, 2) or not checks.vector(raw.vel, 3, 1e4) then
        return nil
    end
    return { pos = checks.copy(raw.pos, 3), rot = checks.copy(raw.rot, 4), vel = checks.copy(raw.vel, 3) }
end

local function push(player, vid, value)
    local ring = player.rings[vid]
    if not ring then
        ring = {}
        player.rings[vid] = ring
    end
    table.insert(ring, value)
    if #ring > ringSize then
        table.remove(ring, 1)
    end
end

local function only(list)
    local found, count = nil, 0
    for vid in pairs(list) do
        found = vid
        count = count + 1
    end
    if count == 1 then
        return found
    end
    return nil
end

local function carOf(player, list)
    if player.driving ~= nil and list[player.driving] ~= nil then
        return player.driving
    end
    return only(list)
end

local function prune(player, list)
    for _, field in ipairs({ "hitches", "plates", "rings" }) do
        for vid in pairs(player[field]) do
            if list[vid] == nil then
                player[field][vid] = nil
            end
        end
    end
    for vid, hitch in pairs(player.hitches) do
        if list[hitch.trailer] == nil then
            player.hitches[vid] = nil
        end
    end
    if player.driving ~= nil and list[player.driving] == nil then
        player.driving = nil
    end
end

function record.sample()
    for pid in pairs(MP.GetPlayers() or {}) do
        local player = record.player(pid)
        if player and player.account then
            local list = MP.GetPlayerVehicles(pid) or {}
            prune(player, list)
            local car = carOf(player, list)
            if car ~= nil then
                local value = sample(pid, car)
                if value then
                    push(player, car, value)
                end
                local hitch = player.hitches[car]
                if hitch then
                    value = sample(pid, hitch.trailer)
                    if value then
                        push(player, hitch.trailer, value)
                    end
                end
            end
        end
    end
end

local function upZ(rot)
    return 1 - 2 * (rot[1] * rot[1] + rot[2] * rot[2])
end

function record.spot(ring)
    local newest, upright = nil, nil
    for i = #ring, 1, -1 do
        local value = ring[i]
        newest = newest or value
        if upZ(value.rot) > 0.9 then
            upright = upright or value
            if math.abs(value.vel[3]) < 3 then
                return { pos = value.pos, rot = value.rot }
            end
        end
    end
    local chosen = upright or newest
    if chosen then
        return { pos = chosen.pos, rot = chosen.rot }
    end
    return nil
end

local function parse(pid, vid, raw)
    if type(raw) ~= "string" or #raw > rawLimit then
        return nil
    end
    local brace = raw:find("{", 1, true)
    if not brace then
        return nil
    end
    local marker = ":" .. pid .. "-" .. vid .. ":"
    local head = raw:sub(1, brace - 1)
    if head:sub(-#marker) ~= marker then
        return nil
    end
    local car = checks.decode(raw:sub(brace), rawLimit)
    if not car or not checks.model(car.jbm) or not checks.config(car.vcf) then
        return nil
    end
    return car.jbm, car.vcf
end

local function vehicle(pid, player, vid, raw)
    local model, config = parse(pid, vid, raw)
    if not model then
        return nil
    end
    if player.plates[vid] then
        config.licenseName = player.plates[vid]
    end
    local ring = player.rings[vid] or {}
    local last = sample(pid, vid)
    if last then
        table.insert(ring, last)
    end
    local spot = record.spot(ring)
    if not spot then
        return nil
    end
    return { model = model, config = config, spot = spot }
end

local function offerId(now)
    local noise = Util.RandomIntRange(0, 0xffffffff) ~ math.floor(clock:GetCurrent() * 1000000)
    return string.format("%08x%08x", now & 0xffffffff, noise & 0xffffffff)
end

function record.build(pid, now, minutes, map)
    local player = players[pid]
    if not player or not player.account then
        return nil
    end
    local list = MP.GetPlayerVehicles(pid) or {}
    local vid = carOf(player, list)
    if vid == nil then
        return nil
    end
    local car = vehicle(pid, player, vid, list[vid])
    if not car then
        return nil
    end
    local held = { id = offerId(now), name = player.name, map = map, at = now, expires = now + minutes * 60, car = car }
    local hitch = player.hitches[vid]
    if hitch and list[hitch.trailer] ~= nil then
        local trailer = vehicle(pid, player, hitch.trailer, list[hitch.trailer])
        if trailer then
            trailer.carNode = hitch.carNode
            trailer.trailerNode = hitch.trailerNode
            held.trailer = trailer
        end
    end
    return player.account, held
end

function record.find(pid)
    return players[pid]
end

return record
