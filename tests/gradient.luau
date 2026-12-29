-- Run from the repository root: luau tests/gradient.luau
local Gradient = require("../wallpaper-tint/lib/gradient")

local function luminance(hex)
  return 0.2126 * tonumber(hex:sub(2, 3), 16) + 0.7152 * tonumber(hex:sub(4, 5), 16) + 0.0722 * tonumber(hex:sub(6, 7), 16)
end

local themes = {
  everforest = { { "#232A2E", "#859289", "#D3C6AA" }, "#A7C080" },
  light = { { "#9DA9A0", "#232A2E", "#333C43" }, "#434F55" },
  vivid = { { "#000000", "#FFFFFF" }, "#33B1FF" },
}

for name, theme in themes do
  local colors = Gradient.build(theme[1], theme[2])
  assert(#colors == 17, name)
  for i, color in colors do
    assert(color:match("^#%x%x%x%x%x%x$"), `{name}: bad color {color}`)
    assert(i == 1 or luminance(color) > luminance(colors[i - 1]), `{name}: stop {i} is not lighter`)
  end
end

-- The ends are the theme's own colors, whatever the order of the neutrals.
local colors = Gradient.build(themes.everforest[1], themes.everforest[2])
assert(colors[1] == "#232a2e" and colors[17] == "#d3c6aa", `{colors[1]} {colors[17]}`)
print("ok")
