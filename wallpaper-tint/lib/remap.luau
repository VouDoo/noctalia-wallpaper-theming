--!nonstrict
-- Builds a table that moves every color toward the closest theme colors and keeps its
-- lightness. ImageMagick applies it (-hald-clut) and interpolates between the entries.
-- Colors are compared in OKLab, where distances match what the eye sees: L is lightness,
-- a and b are color, both 0 for grays. Matrices: https://bottosson.github.io/posts/oklab/

local LEVEL = 3 -- 9 steps per channel; 4 looks the same and takes half of the 25 ms Noctalia allows
local STEPS = LEVEL ^ 2
local SOFTNESS = 0.05 -- how far theme colors blend into each other; too low makes bands
local LIGHTNESS_WEIGHT = 0.2 -- higher turns dark colors gray, lower ignores the theme's shadows
local ADDED_CHROMA = 0.02 -- limits how much a dull color can gain, or vivid themes make blotches

local function toLinear(channel)
  local c = channel / 255
  return if c <= 0.04045 then c / 12.92 else ((c + 0.055) / 1.055) ^ 2.4
end

local function toChannel(linear)
  local c = math.clamp(linear, 0, 1)
  return math.round(255 * (if c <= 0.0031308 then 12.92 * c else 1.055 * c ^ (1 / 2.4) - 0.055))
end

local function toLab(red, green, blue)
  local r, g, b = toLinear(red), toLinear(green), toLinear(blue)
  local l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ^ (1 / 3)
  local m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ^ (1 / 3)
  local s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ^ (1 / 3)
  return {
    L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  }
end

local function toRgb(L, a, b)
  local l = (L + 0.3963377774 * a + 0.2158037573 * b) ^ 3
  local m = (L - 0.1055613458 * a - 0.0638541728 * b) ^ 3
  local s = (L - 0.0894841775 * a - 1.2914855480 * b) ^ 3
  return toChannel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    toChannel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    toChannel(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
end

local function hexToLab(hex)
  return toLab(tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16))
end

local function moveToward(palette, color, saturation)
  local distances, closest = {}, math.huge
  for i, target in palette do
    local L, a, b = LIGHTNESS_WEIGHT * (color.L - target.L), color.a - target.a, color.b - target.b
    distances[i] = L * L + a * a + b * b
    closest = math.min(closest, distances[i])
  end

  local a, b, total = 0, 0, 0
  for i, target in palette do
    local weight = math.exp((closest - distances[i]) / (2 * SOFTNESS ^ 2))
    a += weight * target.a
    b += weight * target.b
    total += weight
  end
  a /= total
  b /= total

  local chroma = math.sqrt(a * a + b * b)
  local limit = math.sqrt(color.a ^ 2 + color.b ^ 2) + ADDED_CHROMA
  local scale = saturation / 100 * (if chroma > limit then limit / chroma else 1)
  return toRgb(color.L, a * scale, b * scale)
end

local Remap = {}

Remap.VERSION = 1 -- raise it when the result changes, so existing copies are made again

-- Returns the table as the text of a PPM image. saturation is in percent.
function Remap.build(colors: { string }, saturation: number): string
  local palette = {}
  for _, hex in colors do
    table.insert(palette, hexToLab(hex))
  end

  local lines = { `P3 {LEVEL ^ 3} {LEVEL ^ 3} 255` }
  local step = 255 / (STEPS - 1)
  for blue = 0, STEPS - 1 do
    for green = 0, STEPS - 1 do
      for red = 0, STEPS - 1 do
        local color = toLab(red * step, green * step, blue * step)
        table.insert(lines, string.format("%d %d %d", moveToward(palette, color, saturation)))
      end
    end
  end
  return table.concat(lines, "\n")
end

return Remap
