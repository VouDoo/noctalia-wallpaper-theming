--!nonstrict
-- Builds a shadow-to-highlight gradient from theme colors.
-- Colors are mixed in OKLab so lightness rises evenly whatever the hue.
-- Matrices: https://bottosson.github.io/posts/oklab/

local STOPS = 17 -- ImageMagick interpolates between them
local ACCENT_WEIGHT = 0.7 -- accent share at the middle of the gradient

local function toLinear(channel)
  local c = channel / 255
  return if c <= 0.04045 then c / 12.92 else ((c + 0.055) / 1.055) ^ 2.4
end

local function toChannel(linear)
  local c = math.clamp(linear, 0, 1)
  return math.round(255 * (if c <= 0.0031308 then 12.92 * c else 1.055 * c ^ (1 / 2.4) - 0.055))
end

-- L is lightness; a and b are color, both 0 for grays.
local function hexToLab(hex)
  local r = toLinear(tonumber(hex:sub(2, 3), 16))
  local g = toLinear(tonumber(hex:sub(4, 5), 16))
  local b = toLinear(tonumber(hex:sub(6, 7), 16))
  local l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ^ (1 / 3)
  local m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ^ (1 / 3)
  local s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ^ (1 / 3)
  return {
    L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  }
end

local function labToHex(L, a, b)
  local l = (L + 0.3963377774 * a + 0.2158037573 * b) ^ 3
  local m = (L - 0.1055613458 * a - 0.0638541728 * b) ^ 3
  local s = (L - 0.0894841775 * a - 1.2914855480 * b) ^ 3
  return string.format(
    "#%02x%02x%02x",
    toChannel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    toChannel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    toChannel(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
  )
end

local function mix(from, to, amount)
  return from + (to - from) * amount
end

local Gradient = {}

-- neutrals: background and text colors, in any order; the darkest becomes the
-- shadows and the lightest the highlights, so light themes work too.
function Gradient.build(neutrals: { string }, accent: string): { string }
  local labs = {}
  for _, hex in neutrals do
    table.insert(labs, hexToLab(hex))
  end
  table.sort(labs, function(x, y)
    return x.L < y.L
  end)
  local shadow, highlight, tint = labs[1], labs[#labs], hexToLab(accent)

  local colors = {}
  for i = 0, STOPS - 1 do
    local t = i / (STOPS - 1)
    local weight = ACCENT_WEIGHT * 4 * t * (1 - t) -- strongest in midtones, none at the ends
    table.insert(colors, labToHex(
      mix(shadow.L, highlight.L, t),
      mix(mix(shadow.a, highlight.a, t), tint.a, weight),
      mix(mix(shadow.b, highlight.b, t), tint.b, weight)
    ))
  end
  return colors
end

return Gradient
