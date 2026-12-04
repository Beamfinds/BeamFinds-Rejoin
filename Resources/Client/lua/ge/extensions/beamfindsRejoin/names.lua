local names = {}

local colours = {
  en = {
    black = "black", white = "white", grey = "grey", silver = "silver", red = "red", orange = "orange",
    yellow = "yellow", green = "green", blue = "blue", purple = "purple", pink = "pink", brown = "brown"
  },
  de = {
    black = "schwarzen", white = "weißen", grey = "grauen", silver = "silbernen", red = "roten", orange = "orangen",
    yellow = "gelben", green = "grünen", blue = "blauen", purple = "lila", pink = "rosa", brown = "braunen"
  },
  fr = {
    black = "noire", white = "blanche", grey = "grise", silver = "argentée", red = "rouge", orange = "orange",
    yellow = "jaune", green = "verte", blue = "bleue", purple = "violette", pink = "rose", brown = "marron"
  },
  nl = {
    black = "zwarte", white = "witte", grey = "grijze", silver = "zilveren", red = "rode", orange = "oranje",
    yellow = "gele", green = "groene", blue = "blauwe", purple = "paarse", pink = "roze", brown = "bruine"
  }
}

local function clamp01(value)
  if type(value) ~= "number" or value ~= value then
    return 0
  end
  return math.max(0, math.min(1, value))
end

local function clean(text, limit)
  if type(text) ~= "string" then
    return nil
  end
  text = text:gsub("%c", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
  if text == "" then
    return nil
  end
  if #text > limit then
    text = text:sub(1, limit):gsub("[\192-\255][\128-\191]*$", "") .. "..."
  end
  return text
end

local function modelInfo(model)
  local ok, info = pcall(core_vehicles.getModel, model)
  if ok and type(info) == "table" then
    return info
  end
  return {}
end

function names.language()
  local ok, selected = pcall(function() return Lua:getSelectedLanguage() end)
  local code = ok and type(selected) == "string" and selected:sub(1, 2):lower()
  if colours[code] then
    return code
  end
  return "en"
end

function names.model(model)
  local info = modelInfo(model).model
  return clean(type(info) == "table" and info.Name, 40) or model
end

function names.config(model, config)
  local file = type(config) == "table" and config.partConfigFilename
  local key = type(file) == "string" and file:match("([^/\\]+)%.pc$")
  if not key then
    return nil
  end
  local configs = modelInfo(model).configs
  local entry = type(configs) == "table" and configs[key]
  return clean(type(entry) == "table" and entry.Configuration, 60) or clean(key:gsub("_", " "), 60)
end

function names.colour(paints, language)
  local paint = type(paints) == "table" and paints[1]
  local base = type(paint) == "table" and paint.baseColor
  if type(base) ~= "table" then
    return nil, nil
  end
  local r, g, b = clamp01(base[1]), clamp01(base[2]), clamp01(base[3])
  local high, low = math.max(r, g, b), math.min(r, g, b)
  local light = (high + low) / 2
  local delta = high - low
  local saturation = 0
  if delta > 0 then
    saturation = delta / (1 - math.abs(2 * light - 1))
  end
  local hue = 0
  if delta > 0 then
    if high == r then
      hue = 60 * (((g - b) / delta) % 6)
    elseif high == g then
      hue = 60 * ((b - r) / delta + 2)
    else
      hue = 60 * ((r - g) / delta + 4)
    end
  end
  local word
  if light < 0.12 then
    word = "black"
  elseif saturation < 0.18 then
    if light > 0.82 then
      word = "white"
    elseif light > 0.55 and clamp01(paint.metallic) > 0.4 then
      word = "silver"
    elseif light < 0.22 then
      word = "black"
    else
      word = "grey"
    end
  elseif hue < 15 or hue >= 335 then
    word = "red"
  elseif hue < 45 then
    word = light < 0.38 and "brown" or "orange"
  elseif hue < 70 then
    word = "yellow"
  elseif hue < 165 then
    word = "green"
  elseif hue < 255 then
    word = "blue"
  elseif hue < 290 then
    word = "purple"
  else
    word = "pink"
  end
  local dot = { math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5) }
  return colours[language][word], dot
end

return names
