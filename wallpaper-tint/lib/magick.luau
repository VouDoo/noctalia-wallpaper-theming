--!nonstrict
-- Runs ImageMagick. Arguments are passed as a list, never through a shell.

local TIMEOUT_MS = 60000

local Magick = {}

-- ImageMagick reads %d and similar in file names as a format, so % is doubled.
local function escape(path)
  local escaped = path:gsub("%%", "%%%%")
  return escaped
end

-- Replaces each brightness level of the image with the matching gradient color, then
-- blends the result with the image. strength is the share of the result, in percent.
local function tintArguments(source, dest, gradient, strength)
  local args = {}
  local function add(...)
    for _, arg in { ... } do
      table.insert(args, arg)
    end
  end

  -- Two threads take slightly longer than all of them, for about half the CPU time.
  add("magick", "-limit", "thread", "2")

  -- Read the image: first frame only, upright, opaque, in color even if it is grayscale.
  add(escape(source) .. "[0]", "-auto-orient", "-colorspace", "sRGB")
  add("-background", "black", "-alpha", "remove", "-type", "TrueColor")

  -- Make a grayscale copy, draw the gradient as a row of pixels, and use that row as a
  -- color lookup table (-clut) for the copy.
  add("(", "+clone", "-colorspace", "gray", "-colorspace", "sRGB")
  add("(", "-size", "1x1")
  for _, color in gradient do
    add("xc:" .. color)
  end
  add("+append", ")", "-clut", ")")

  -- Blend the recolored copy over the image.
  add("-define", `compose:args={strength}`, "-compose", "blend", "-composite")

  add("-quality", "95", escape(dest))
  return args
end

-- Calls onDone(true) once dest is complete, or onDone(false) on failure.
function Magick.tint(source, dest, gradient, strength, onDone)
  local args = tintArguments(source, dest, gradient, strength)
  local started = noctalia.runAsync(args, function(result)
    local ok = result.exitCode == 0 and noctalia.fileExists(dest)
    if not ok then
      noctalia.log(`magick failed ({result.exitCode}): {result.stderr}`)
    end
    onDone(ok)
  end, TIMEOUT_MS)
  if not started then
    onDone(false)
  end
end

return Magick
