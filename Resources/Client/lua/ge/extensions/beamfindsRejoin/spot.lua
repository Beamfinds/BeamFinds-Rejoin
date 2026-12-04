local spot = {}

local up = vec3(0, 0, 1)
local roadReach = 40

local function heading(rot)
  local forward = vec3(0, -1, 0):rotated(quat(rot[1], rot[2], rot[3], rot[4]))
  local flat = vec3(forward.x, forward.y, 0)
  if flat:length() < 0.1 then
    return vec3(0, 1, 0)
  end
  return flat:normalized()
end

local function level(direction)
  return quatFromDir(-direction, up)
end

local function ground(pos)
  local from = vec3(pos.x, pos.y, pos.z + 4)
  local hit = castRayStatic(from, vec3(0, 0, -1), 60)
  if type(hit) == "number" and hit < 60 then
    return from.z - hit
  end
  return nil
end

local function road(pos, direction)
  if not map or not map.findClosestRoad or not map.getMap then
    return nil
  end
  local first, second, distance = map.findClosestRoad(pos, roadReach)
  if not first or not second or not distance or distance > roadReach then
    return nil
  end
  local nodes = map.getMap().nodes or {}
  local a, b = nodes[first], nodes[second]
  if not a or not b then
    return nil
  end
  local along = b.pos - a.pos
  local lengthSq = along:squaredLength()
  if lengthSq < 0.01 then
    return nil
  end
  local t = clamp((pos - a.pos):dot(along) / lengthSq, 0, 1)
  local centre = a.pos + along * t
  if math.abs(centre.z - pos.z) > 5 then
    return nil
  end
  local flat = vec3(along.x, along.y, 0)
  if flat:length() < 0.1 then
    return nil
  end
  flat = flat:normalized()
  if flat:dot(direction) < 0 then
    flat = -flat
  end
  local side = vec3(flat.y, -flat.x, 0)
  local rules = map.getRoadRules and map.getRoadRules()
  if type(rules) == "table" and rules.rightHandDrive then
    side = -side
  end
  local radius = (a.radius or 3) + ((b.radius or 3) - (a.radius or 3)) * t
  return centre + side * math.max(0, radius - 1.8), flat
end

function spot.car(held)
  local pos = vec3(held.pos[1], held.pos[2], held.pos[3])
  local direction = heading(held.rot)
  local place, along = road(pos, direction)
  if place then
    local z = ground(place)
    if z then
      return { pos = vec3(place.x, place.y, z + 0.8), rot = level(along), road = true }
    end
  end
  if ground(pos) then
    return { pos = pos, rot = level(direction) }
  end
  return nil
end

function spot.trailer(held)
  return { pos = vec3(held.pos[1], held.pos[2], held.pos[3]), rot = level(heading(held.rot)) }
end

function spot.camera()
  if not core_camera then
    return nil
  end
  local ok, pos = pcall(core_camera.getPosition)
  if not ok or not pos then
    return nil
  end
  local okForward, forward = pcall(core_camera.getForward)
  local direction = vec3(0, 1, 0)
  if okForward and forward then
    local flat = vec3(forward.x, forward.y, 0)
    if flat:length() > 0.1 then
      direction = flat:normalized()
    end
  end
  local target = vec3(pos.x, pos.y, pos.z) + direction * 8
  local z = ground(vec3(target.x, target.y, target.z + 20))
  if not z then
    return nil
  end
  return { pos = vec3(target.x, target.y, z + 0.8), rot = level(direction) }
end

return spot
