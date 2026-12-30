-- Run from the repository root: luau tests/remap.luau
local Remap = require("../wallpaper-theming/lib/remap")

local everforest = { "#232A2E", "#D3C6AA", "#E67E80", "#A7C080", "#DBBC7F", "#7FBBB3", "#D699B6" }

-- The entry for a color whose channels are steps from 0 to 8.
local function lookUp(colors, saturation, red, green, blue)
  local lines = Remap.build(colors, saturation):split("\n")
  assert(lines[1] == "P3 27 27 255" and #lines == 1 + 729, "bad table")
  local r, g, b = lines[2 + red + 9 * green + 81 * blue]:match("^(%d+) (%d+) (%d+)$")
  return tonumber(r), tonumber(g), tonumber(b)
end

-- Each hue goes to the theme's own.
local r, g, b = lookUp(everforest, 100, 6, 2, 2)
assert(r > g and r > b, `red became {r} {g} {b}`)
r, g, b = lookUp(everforest, 100, 2, 6, 2)
assert(g > r and g > b, `green became {r} {g} {b}`)
r, g, b = lookUp(everforest, 100, 2, 4, 6)
assert(b > r and g > r, `blue became {r} {g} {b}`)

-- Lightness is kept: without color, from the theme or the setting, grays stay the same.
for level = 0, 8 do
  local gray = 255 * level / 8
  for _, case in { { { "#333333", "#999999" }, 100 }, { everforest, 0 } } do
    for _, channel in { lookUp(case[1], case[2], level, level, level) } do
      assert(math.abs(channel - gray) <= 1, `gray {gray} became {channel}`)
    end
  end
end

-- A dull color stays dull in a vivid theme.
r, g, b = lookUp({ "#FFCC00", "#0000FF" }, 100, 5, 4, 4)
assert(math.max(r, g, b) - math.min(r, g, b) < 64, `dull color became {r} {g} {b}`)
print("ok")
