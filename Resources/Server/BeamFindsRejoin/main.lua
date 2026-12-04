local checks = require("lib.checks")
local hold = require("lib.hold")
local record = require("lib.record")

local resumeWindow = 60
local map = "unknown"
local maxCars = nil

local function say(event, fields)
    local line = fields or {}
    line.event = event
    local ok, text = pcall(Util.JsonEncode, line)
    if ok and type(text) == "string" then
        print("beamfinds-rejoin:" .. text)
    end
end

local function message(pid, data)
    local player = record.player(pid)
    if not player or not player.account or not record.allow(player) then
        return nil
    end
    local body = checks.decode(data)
    if not body then
        return nil
    end
    return player, body
end

local function modelOf(data)
    if type(data) ~= "string" then
        return nil
    end
    local brace = data:find("{", 1, true)
    local car = brace and checks.decode(data:sub(brace), 131072)
    return car and car.jbm
end

function bfrPlayerJoin(pid)
    record.reset(pid)
end

function bfrPlayerDisconnect(pid)
    local account, held = record.build(pid, os.time(), hold.minutes, map)
    if account then
        hold.put(account, held)
        say("held", { name = held.name, trailer = held.trailer ~= nil })
    end
    record.forget(pid)
end

function bfrSample()
    record.sample()
end

function bfrSweep()
    for _, name in ipairs(hold.sweep(os.time())) do
        say("expired", { name = name })
    end
end

function bfrReady(pid, data)
    local player = record.player(pid)
    if not player or player.asked or not record.allow(player) or not checks.decode(data) then
        return
    end
    player.asked = true
    local held = hold.get(player.account, os.time())
    if not held or held.map ~= map then
        player.asked = MP.TriggerClientEvent(pid, "bfrNone", "{}") == true
        return
    end
    player.offer = held.id
    local sent = MP.TriggerClientEventJson(pid, "bfrOffer", hold.offer(held, maxCars))
    if sent then
        say("offer", { name = held.name })
    else
        player.asked = false
        player.offer = nil
    end
end

function bfrDriving(pid, data)
    local player, body = message(pid, data)
    if not player then
        return
    end
    if body.vid == nil then
        player.driving = nil
    elseif record.owns(pid, body.vid) then
        player.driving = math.floor(body.vid)
    end
end

function bfrHitch(pid, data)
    local player, body = message(pid, data)
    if not player or not record.owns(pid, body.vid) then
        return
    end
    local vid = math.floor(body.vid)
    if body.trailer == nil then
        player.hitches[vid] = nil
        return
    end
    if not record.owns(pid, body.trailer) or math.floor(body.trailer) == vid then
        return
    end
    for _, key in ipairs({ "carNode", "trailerNode" }) do
        if body[key] ~= nil and not checks.int(body[key], 0, 65535) then
            return
        end
    end
    player.hitches[vid] = {
        trailer = math.floor(body.trailer),
        carNode = body.carNode and math.floor(body.carNode),
        trailerNode = body.trailerNode and math.floor(body.trailerNode)
    }
end

function bfrPlate(pid, data)
    local player, body = message(pid, data)
    if not player or not record.owns(pid, body.vid) then
        return
    end
    local plate = checks.plate(body.text)
    if plate then
        player.plates[math.floor(body.vid)] = plate
    end
end

local function answered(pid, data)
    local player, body = message(pid, data)
    if not player or not player.offer or body.id ~= player.offer then
        return nil
    end
    local held = hold.get(player.account, os.time())
    if not held or held.id ~= player.offer then
        player.offer = nil
        return nil
    end
    return player, held
end

function bfrResumed(pid, data)
    local player = answered(pid, data)
    if player then
        player.resuming = os.time()
    end
end

function bfrDiscard(pid, data)
    local player, held = answered(pid, data)
    if player then
        hold.remove(player.account)
        player.offer = nil
        player.resuming = nil
        say("discarded", { name = held.name })
    end
end

function bfrVehicleSpawned(ok, pid, vid, data)
    local player = record.find(pid)
    if not player or not player.resuming or not player.offer then
        return
    end
    if os.time() - player.resuming > resumeWindow then
        player.resuming = nil
        return
    end
    local held = hold.get(player.account, os.time())
    if not held or held.id ~= player.offer then
        player.offer = nil
        player.resuming = nil
        return
    end
    if not ok then
        player.resuming = nil
        MP.TriggerClientEvent(pid, "bfrRefused", "{}")
        say("refused", { name = held.name })
        return
    end
    if modelOf(data) == held.car.model then
        hold.remove(player.account)
        player.offer = nil
        player.resuming = nil
        MP.TriggerClientEvent(pid, "bfrDone", "{}")
        say("resumed", { name = held.name, trailer = held.trailer ~= nil })
    end
end

function onInit()
    local configured = MP.Get(MP.Settings.Map)
    if checks.map(configured) then
        map = configured
    end
    local limit = MP.Get(MP.Settings.MaxCars)
    if checks.int(limit, 1, 1000) then
        maxCars = math.floor(limit)
    end
    hold.loadSettings()
    local loaded = hold.load(os.time())
    if loaded.corrupt then
        say("corrupt")
    end
    if loaded.dropped > 0 then
        say("dropped", { count = loaded.dropped })
    end
    for _, name in ipairs(loaded.expired) do
        say("expired", { name = name })
    end

    MP.RegisterEvent("onPlayerJoin", "bfrPlayerJoin")
    MP.RegisterEvent("onPlayerDisconnect", "bfrPlayerDisconnect")
    MP.RegisterEvent("postVehicleSpawn", "bfrVehicleSpawned")
    MP.RegisterEvent("bfrReady", "bfrReady")
    MP.RegisterEvent("bfrDriving", "bfrDriving")
    MP.RegisterEvent("bfrHitch", "bfrHitch")
    MP.RegisterEvent("bfrPlate", "bfrPlate")
    MP.RegisterEvent("bfrResumed", "bfrResumed")
    MP.RegisterEvent("bfrDiscard", "bfrDiscard")
    MP.RegisterEvent("bfrSample", "bfrSample")
    MP.RegisterEvent("bfrSweep", "bfrSweep")
    MP.CreateEventTimer("bfrSample", 2000)
    MP.CreateEventTimer("bfrSweep", 60000)
    say("ready", { holdMinutes = hold.minutes, held = loaded.kept })
end
