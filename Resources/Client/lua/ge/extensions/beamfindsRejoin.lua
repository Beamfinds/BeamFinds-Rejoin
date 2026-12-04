local M = {}

local checks = require("extensions/beamfindsRejoin/checks")
local names = require("extensions/beamfindsRejoin/names")
local spot = require("extensions/beamfindsRejoin/spot")

local text = {
  en = {
    title = "Resume in your %s?",
    same = "Same parts, paint and tune",
    resume = "Resume",
    fresh = "Start fresh",
    retry = "Try again",
    working = "One moment, bringing your car back",
    workingMeta = "Finding a safe spot nearby",
    refused = "The server did not allow it",
    refusedMeta = "If you are at the car limit, remove one of your cars, then try again.",
    full = "You are at the car limit (%d)",
    fullMeta = "Remove one of your cars, then try again.",
    missing = "This vehicle is not installed (%s)",
    missingMeta = "Start fresh to drive something else.",
    back = "Your %s is back",
    trailerLeft = "The trailer could not come, the server is at its car limit."
  },
  de = {
    title = "Weiterfahren im %s?",
    same = "Gleiche Teile, Lackierung und Abstimmung",
    resume = "Weiterfahren",
    fresh = "Neu starten",
    retry = "Erneut versuchen",
    working = "Einen Moment, dein Fahrzeug kommt zurück",
    workingMeta = "Suche einen sicheren Platz in der Nähe",
    refused = "Der Server hat es nicht erlaubt",
    refusedMeta = "Wenn du am Fahrzeuglimit bist, entferne eines deiner Fahrzeuge und versuche es erneut.",
    full = "Du bist am Fahrzeuglimit (%d)",
    fullMeta = "Entferne eines deiner Fahrzeuge und versuche es erneut.",
    missing = "Dieses Fahrzeug ist nicht installiert (%s)",
    missingMeta = "Starte neu, um etwas anderes zu fahren.",
    back = "Dein %s ist zurück",
    trailerLeft = "Der Anhänger passt nicht mehr, der Server ist am Fahrzeuglimit."
  },
  fr = {
    colourAfter = true,
    title = "Reprendre ta %s\194\160?",
    same = "Mêmes pièces, peinture et réglages",
    resume = "Reprendre",
    fresh = "Repartir de zéro",
    retry = "Réessayer",
    working = "Un instant, ton véhicule revient",
    workingMeta = "Recherche d'un endroit sûr à proximité",
    refused = "Le serveur ne l'a pas autorisé",
    refusedMeta = "Si tu as atteint la limite, retire l'un de tes véhicules, puis réessaie.",
    full = "Tu as atteint la limite de véhicules (%d)",
    fullMeta = "Retire l'un de tes véhicules, puis réessaie.",
    missing = "Ce véhicule n'est pas installé (%s)",
    missingMeta = "Repars de zéro pour conduire autre chose.",
    back = "Ta %s est de retour",
    trailerLeft = "La remorque n'a pas pu revenir, le serveur a atteint sa limite de véhicules."
  },
  nl = {
    title = "Verder rijden in je %s?",
    same = "Dezelfde onderdelen, lak en afstelling",
    resume = "Verder rijden",
    fresh = "Opnieuw beginnen",
    retry = "Opnieuw proberen",
    working = "Even geduld, je voertuig komt terug",
    workingMeta = "Veilige plek in de buurt zoeken",
    refused = "De server stond het niet toe",
    refusedMeta = "Zit je aan de voertuiglimiet, haal dan een van je voertuigen weg en probeer het opnieuw.",
    full = "Je zit aan de voertuiglimiet (%d)",
    fullMeta = "Haal een van je voertuigen weg en probeer het opnieuw.",
    missing = "Dit voertuig is niet geïnstalleerd (%s)",
    missingMeta = "Begin opnieuw om met iets anders te rijden.",
    back = "Je %s is terug",
    trailerLeft = "De aanhanger kon niet mee, de server zit aan de voertuiglimiet."
  }
}

local couplerTags = { "tow_hitch", "fifthwheel", "gooseneck_hitch", "pintle" }

local clock = 0
local live = false
local handlers = false
local readyAt = nil
local asks = 0
local askedAt = nil
local answered = false
local offer = nil
local phase = nil
local task = nil
local noticeUntil = nil
local uiState = nil
local uiSeen = false
local barLoads = 0
local barLoadedAt = nil
local dirty = true
local lastView = nil
local reportAt = 0
local sent = { known = false, plates = {} }

local function send(name, body)
  if TriggerServerEvent then
    TriggerServerEvent(name, body and jsonEncode(body) or "{}")
  end
end

local function ownMap()
  if not MPVehicleGE or not MPVehicleGE.getOwnMap then
    return {}
  end
  local ok, mine = pcall(MPVehicleGE.getOwnMap)
  return ok and type(mine) == "table" and mine or {}
end

local function serverVid(mine, id)
  local vehicle = id and mine[id]
  local full = type(vehicle) == "table" and vehicle.serverVehicleString
  return type(full) == "string" and tonumber(full:match("^%d+%-(%d+)$")) or nil
end

local function count(list)
  local total = 0
  for _ in pairs(list) do
    total = total + 1
  end
  return total
end

local function route()
  local ok, entry = pcall(function() return extensions.ui_router.getCurrent() end)
  local name = ok and type(entry) == "table" and type(entry.request) == "table" and entry.request.name
  return type(name) == "string" and name or "play"
end

local function loadBar()
  if uiSeen or barLoads >= 5 or (barLoadedAt and clock - barLoadedAt < 5) then
    return
  end
  barLoads = barLoads + 1
  barLoadedAt = clock
  log("I", "beamfindsRejoin", "loading the bar, try " .. barLoads)
  local ok, problem = pcall(function()
    be:executeJS('import(new URL("/ui/modModules/beamfindsRejoin/beamfindsRejoin.js", document.baseURI).href).then(function (bar) { bar.ready() }).catch(function (problem) { console.error("BeamFinds Rejoin bar did not load: " + problem) })')
  end)
  if not ok then
    log("E", "beamfindsRejoin", "could not load the bar: " .. tostring(problem))
  end
end

local function setPhase(value)
  phase = value
  dirty = true
end

local function reset()
  readyAt, asks, askedAt, answered = nil, 0, nil, false
  offer, task, noticeUntil = nil, nil, nil
  sent = { known = false, plates = {} }
  setPhase(nil)
end

local function describe(language)
  local words = text[language]
  local car = offer.car
  local model = names.model(car.model)
  local colour, dot = names.colour(car.config.paints, language)
  local named = model
  if colour then
    named = words.colourAfter and (model .. " " .. colour) or (colour .. " " .. model)
  end
  local view = {
    title = string.format(words.title, named),
    meta = words.same,
    dot = dot,
    primary = words.resume,
    secondary = words.fresh
  }
  local config = names.config(car.model, car.config)
  if config then
    view.meta = config .. " · " .. words.same
  end
  if offer.trailer then
    view.chip = "+ " .. names.model(offer.trailer.model)
  end
  return view
end

local function view()
  if not phase or not offer or uiState ~= "play" then
    return { visible = false }
  end
  local language = names.language()
  local words = text[language]
  local shown
  if phase == "missing" then
    shown = { title = string.format(words.missing, offer.car.model), meta = words.missingMeta, secondary = words.fresh }
  elseif phase == "working" then
    shown = { title = words.working, meta = words.workingMeta, primary = words.resume, secondary = words.fresh, busy = true }
  elseif phase == "refused" then
    shown = describe(language)
    shown.title, shown.meta, shown.primary = words.refused, words.refusedMeta, words.retry
  elseif phase == "full" then
    shown = describe(language)
    shown.title = string.format(words.full, offer.maxCars or 0)
    shown.meta, shown.primary = words.fullMeta, words.retry
  elseif phase == "notice" then
    shown = { title = string.format(words.back, names.model(offer.car.model)), meta = words.trailerLeft }
  else
    shown = describe(language)
  end
  shown.visible = true
  shown.lang = language
  return shown
end

local function push()
  if not dirty then
    return
  end
  dirty = false
  local current = view()
  local encoded = jsonEncode(current)
  if encoded ~= lastView then
    lastView = encoded
    guihooks.trigger("BeamFindsRejoinBar", current)
  end
end

local function finish(notice)
  task = nil
  if notice then
    noticeUntil = clock + 8
    setPhase("notice")
  else
    offer = nil
    setPhase(nil)
  end
end

local function spawnVehicle(vehicle, place, enter)
  local ok, veh = pcall(spawn.spawnVehicle, vehicle.model, serialize(vehicle.config), place.pos, quat(0, 0, 1, 0) * place.rot, {
    autoEnterVehicle = enter,
    cling = true,
    centeredPosition = true,
    removeWhenNoPositionFound = false
  })
  if ok and veh then
    return veh:getID()
  end
  return nil
end

local function firstNode(offsets)
  local best = nil
  for key in pairs(offsets) do
    if type(key) == "number" and (not best or key < best) then
      best = key
    end
  end
  return best
end

local function hitch(car, trailer, carNode, trailerNode)
  local found = {}
  for _, tag in ipairs(couplerTags) do
    local a = core_vehicles.getCouplerOffset(car, tag) or {}
    local b = core_vehicles.getCouplerOffset(trailer, tag) or {}
    if carNode and trailerNode and a[carNode] and b[trailerNode] then
      spawn.placeTrailer(car, a[carNode], trailer, b[trailerNode], tag)
      return true
    end
    local na, nb = firstNode(a), firstNode(b)
    if na and nb and not found.tag then
      found = { tag = tag, a = a[na], b = b[nb] }
    end
  end
  if found.tag then
    spawn.placeTrailer(car, found.a, trailer, found.b, found.tag)
    return true
  end
  return false
end

local function setPlate(id, config)
  local plate = checks.plate(config.licenseName)
  if plate then
    pcall(core_vehicles.setPlateText, plate, id)
    return true
  end
  return false
end

local function resume()
  if not offer or (phase ~= "offer" and phase ~= "refused" and phase ~= "full") then
    return
  end
  local mine = ownMap()
  if offer.maxCars and count(mine) >= offer.maxCars then
    setPhase("full")
    return
  end
  local place = spot.car(offer.car.spot) or spot.camera()
  if not place then
    setPhase("refused")
    return
  end
  send("bfrResumed", { id = offer.id })
  local id = spawnVehicle(offer.car, place, true)
  if not id then
    setPhase("refused")
    return
  end
  task = { stage = "car", car = id, since = clock }
  setPhase("working")
end

local function discard()
  if not offer or phase == "working" or phase == "notice" then
    return
  end
  send("bfrDiscard", { id = offer.id })
  offer = nil
  setPhase(nil)
end

local function step()
  if not task then
    return
  end
  local mine = ownMap()
  if task.stage == "car" then
    if not getObjectByID(task.car) then
      task = nil
      setPhase("refused")
    elseif clock - task.since > 20 and serverVid(mine, task.car) then
      task.stage, task.since = "confirmed", clock
    elseif clock - task.since > 45 then
      finish(nil)
    end
  elseif task.stage == "confirmed" then
    if not getObjectByID(task.car) then
      return finish(nil)
    end
    if not serverVid(mine, task.car) and clock - task.since < 5 then
      return
    end
    if setPlate(task.car, offer.car.config) and serverVid(mine, task.car) then
      pcall(MPVehicleGE.sendVehicleEdit, task.car)
    end
    local trailer = offer.trailer
    if not trailer then
      return finish(nil)
    end
    if offer.maxCars and count(mine) >= offer.maxCars then
      return finish(true)
    end
    local id = spawnVehicle(trailer, spot.trailer(trailer.spot), false)
    if not id then
      return finish(true)
    end
    task.trailer, task.stage, task.since = id, "trailer", clock
  elseif task.stage == "trailer" then
    if not getObjectByID(task.trailer) then
      return finish(true)
    end
    local ready = core_vehicle_manager.getVehicleData(task.car) and core_vehicle_manager.getVehicleData(task.trailer)
    if not ready or clock - task.since < 1.5 then
      return
    end
    local trailer = offer.trailer
    hitch(task.car, task.trailer, trailer.carNode, trailer.trailerNode)
    task.stage, task.since = "hitched", clock
  elseif task.stage == "hitched" then
    if not getObjectByID(task.trailer) then
      return finish(true)
    end
    if not serverVid(mine, task.trailer) then
      if clock - task.since > 8 then
        return finish(nil)
      end
      return
    end
    if setPlate(task.trailer, offer.trailer.config) then
      pcall(MPVehicleGE.sendVehicleEdit, task.trailer)
    end
    local car = getObjectByID(task.car)
    if car then
      be:enterVehicle(0, car)
    end
    finish(nil)
  end
end

local function nodes(car, trailer)
  for _, coupler in ipairs(core_vehicles.attachedCouplers or {}) do
    if coupler[1] == car and coupler[2] == trailer then
      return coupler[3], coupler[4]
    elseif coupler[1] == trailer and coupler[2] == car then
      return coupler[4], coupler[3]
    end
  end
  return nil, nil
end

local function report()
  local mine = ownMap()
  local id = be:getPlayerVehicleID(0)
  local current = getObjectByID(id)
  if current and current:getJBeamFilename() == "unicycle" then
    return
  end
  local driving = serverVid(mine, id)
  if mine[id] and not driving then
    return
  end
  if not sent.known or sent.driving ~= driving then
    send("bfrDriving", driving and { vid = driving } or nil)
    sent.known, sent.driving = true, driving
  end
  local hitched, trailerId = nil, nil
  if driving then
    for other, coupled in pairs((core_vehicles.vehsCouplings or {})[id] or {}) do
      local trailerVid = coupled and serverVid(mine, other)
      if trailerVid then
        local carNode, trailerNode = nodes(id, other)
        hitched = { vid = driving, trailer = trailerVid, carNode = carNode, trailerNode = trailerNode }
        trailerId = other
        break
      end
    end
  end
  local key = hitched and table.concat({ hitched.vid, hitched.trailer, tostring(hitched.carNode), tostring(hitched.trailerNode) }, ":") or nil
  if key ~= sent.hitch then
    if hitched then
      send("bfrHitch", hitched)
    elseif sent.hitchVid then
      send("bfrHitch", { vid = sent.hitchVid })
    end
    sent.hitch, sent.hitchVid = key, hitched and driving or nil
  end
  for _, vehicleId in ipairs({ id, trailerId }) do
    local vid = serverVid(mine, vehicleId)
    local veh = vid and getObjectByID(vehicleId)
    local plate = veh and checks.plate(veh:getDynDataFieldbyName("licenseText", 0))
    if plate and sent.plates[vid] ~= plate then
      send("bfrPlate", { vid = vid, text = plate })
      sent.plates[vid] = plate
    end
  end
end

local function onOffer(data)
  if type(data) ~= "string" or #data > 262144 or not checks.shallow(data, 16) then
    return
  end
  local ok, decoded = pcall(jsonDecode, data)
  answered = true
  offer = ok and checks.offer(decoded) or nil
  if not offer then
    return
  end
  if offer.trailer and not checks.installed(offer.trailer.model) then
    offer.trailer = nil
  end
  setPhase(checks.installed(offer.car.model) and "offer" or "missing")
end

local function onNone()
  answered = true
end

local function onRefused()
  if task and task.stage == "car" then
    task = nil
    setPhase("refused")
  end
end

local function onDone()
  if task and task.stage == "car" then
    task.stage, task.since = "confirmed", clock
  end
end

local function addHandlers()
  if handlers or not AddEventHandler then
    return
  end
  handlers = true
  AddEventHandler("bfrOffer", onOffer, "beamfindsRejoin")
  AddEventHandler("bfrNone", onNone, "beamfindsRejoin")
  AddEventHandler("bfrRefused", onRefused, "beamfindsRejoin")
  AddEventHandler("bfrDone", onDone, "beamfindsRejoin")
end

local function inSession()
  if not MPCoreNetwork or not MPCoreNetwork.isMPSession then
    return false
  end
  local ok, value = pcall(MPCoreNetwork.isMPSession)
  return ok and value == true
end

local function worldLoaded()
  return getMissionFilename() ~= "" and scenetree.MissionGroup ~= nil
end

local function onUpdate(dtReal)
  clock = clock + (dtReal or 0)
  if not inSession() then
    if live then
      live = false
      uiSeen, barLoads, barLoadedAt = false, 0, nil
      reset()
      push()
    end
    return
  end
  live = true
  addHandlers()
  if not uiState then
    uiState = route()
    dirty = true
  end
  if not readyAt then
    if worldLoaded() then
      readyAt = clock + 2
    end
    return
  end
  if clock < readyAt then
    return
  end
  loadBar()
  if not answered and asks < 5 and (not askedAt or clock - askedAt > 5) then
    asks = asks + 1
    askedAt = clock
    send("bfrReady", nil)
  end
  step()
  if noticeUntil and clock > noticeUntil then
    noticeUntil = nil
    finish(nil)
  end
  if answered and clock - reportAt >= 1 then
    reportAt = clock
    report()
  end
  push()
end

local function onUiChangedState(toState)
  uiState = type(toState) == "string" and toState or "play"
  dirty = true
end

M.answer = function(choice)
  if choice == "resume" then
    resume()
  elseif choice == "fresh" then
    discard()
  end
  push()
end

M.uiReady = function()
  if not uiSeen then
    log("I", "beamfindsRejoin", "bar is ready")
  end
  uiSeen = true
  lastView = nil
  dirty = true
  push()
end

M.onUpdate = onUpdate
M.onUiChangedState = onUiChangedState

return M
