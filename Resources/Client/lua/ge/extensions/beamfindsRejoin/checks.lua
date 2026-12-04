local checks = {}

local function finite(value, limit)
  return type(value) == "number" and value == value and value > -limit and value < limit
end

local function vector(list, size, limit)
  if type(list) ~= "table" or #list ~= size then
    return false
  end
  for i = 1, size do
    if not finite(list[i], limit) then
      return false
    end
  end
  return true
end

local function copy(list, size)
  local out = {}
  for i = 1, size do
    out[i] = list[i]
  end
  return out
end

local function walk(value, depth, budget)
  local kind = type(value)
  if kind == "string" then
    return #value <= 1024
  elseif kind == "number" then
    return finite(value, 1e12)
  elseif kind == "boolean" then
    return true
  elseif kind ~= "table" or depth > 6 then
    return false
  end
  for key, item in pairs(value) do
    budget.left = budget.left - 1
    if budget.left < 0 then
      return false
    end
    if type(key) == "string" then
      if #key > 256 then
        return false
      end
    elseif type(key) ~= "number" or key ~= math.floor(key) or key < 1 or key > 4096 then
      return false
    end
    if not walk(item, depth + 1, budget) then
      return false
    end
  end
  return true
end

local function node(value)
  if value == nil then
    return true
  end
  return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 65535
end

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

function checks.model(value)
  return type(value) == "string" and #value <= 64 and value:match("^[%w_%-%.]+$") ~= nil and not value:find("..", 1, true)
end

function checks.installed(model)
  return checks.model(model) and FS:directoryExists("/vehicles/" .. model .. "/")
end

function checks.vehicle(value)
  if type(value) ~= "table" or not checks.model(value.model) then
    return nil
  end
  local config, spot = value.config, value.spot
  if type(config) ~= "table" or type(config.parts) ~= "table" or not walk(config, 1, { left = 6000 }) then
    return nil
  end
  if config.paints ~= nil and (type(config.paints) ~= "table" or #config.paints > 3) then
    return nil
  end
  if type(spot) ~= "table" or not vector(spot.pos, 3, 1e5) or not vector(spot.rot, 4, 2) then
    return nil
  end
  local r = spot.rot
  local length = math.sqrt(r[1] * r[1] + r[2] * r[2] + r[3] * r[3] + r[4] * r[4])
  if length < 0.5 or length > 1.5 or not node(value.carNode) or not node(value.trailerNode) then
    return nil
  end
  return {
    model = value.model,
    config = config,
    spot = { pos = copy(spot.pos, 3), rot = copy(spot.rot, 4) },
    carNode = value.carNode,
    trailerNode = value.trailerNode
  }
end

function checks.offer(value)
  if type(value) ~= "table" or type(value.id) ~= "string" or #value.id ~= 16 or not value.id:match("^%x+$") then
    return nil
  end
  local car = checks.vehicle(value.car)
  if not car then
    return nil
  end
  local trailer = nil
  if value.trailer ~= nil then
    trailer = checks.vehicle(value.trailer)
    if not trailer then
      return nil
    end
  end
  local limit = value.maxCars
  if type(limit) ~= "number" or limit ~= math.floor(limit) or limit < 1 or limit > 1000 then
    limit = nil
  end
  return { id = value.id, car = car, trailer = trailer, maxCars = limit }
end

function checks.plate(text)
  if type(text) ~= "string" or text == "" or #text > 128 or text:find("%c") then
    return nil
  end
  local _, characters = text:gsub("[^\128-\191]", "")
  if characters > 32 then
    return nil
  end
  return text
end

return checks
