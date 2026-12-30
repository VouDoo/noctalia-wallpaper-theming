--!nonstrict
-- Runs ImageMagick. Arguments are passed as a list, never through a shell.

local TIMEOUT_MS = 60000

local Magick = {}

-- ImageMagick reads %d and similar in file names as a format, so % is doubled.
local function escape(path)
  local escaped = path:gsub("%%", "%%%%")
  return escaped
end

-- The option that makes ImageMagick load a large JPEG at a reduced size, or nil when the
-- image does not cover the screen: the option would then enlarge it.
-- info is "width height orientation", as stored in the file, before any rotation.
local function sizeHint(info, screen)
  local width, height, orientation = info:match("^(%d+) (%d+) (%a+)")
  local screenWidth, screenHeight = screen:match("^(%d+)x(%d+)$")
  if not width or not screenWidth then
    return nil
  end
  if orientation:match("^[LR]") then -- LeftTop, RightTop...: stored on its side
    screenWidth, screenHeight = screenHeight, screenWidth
  end
  if tonumber(width) < tonumber(screenWidth) or tonumber(height) < tonumber(screenHeight) then
    return nil
  end
  return `jpeg:size={screenWidth}x{screenHeight}`
end

-- Replaces the colors of the image using the table from remap.luau. Reads its first frame
-- only, upright, opaque, and in color even if it is grayscale.
local function runRecolor(source, dest, colorTable, hint, onDone)
  local args = {
    "magick", "-limit", "thread", "4", -- more is a little faster, but slows the desktop
    escape(source) .. "[0]", "-auto-orient", "-colorspace", "sRGB",
    "-background", "black", "-alpha", "remove", "-type", "TrueColor",
    escape(colorTable), "-hald-clut",
    "-quality", "95", escape(dest),
  }
  if hint then
    table.insert(args, 2, "-define")
    table.insert(args, 3, hint)
  end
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

-- screen is the size to cover, like "3440x1440"; anything else keeps the full size.
-- Calls onDone(true) once dest is complete, or onDone(false) on failure.
function Magick.recolor(source, dest, colorTable, screen, onDone)
  local args = { "magick", "identify", "-ping", "-format", "%w %h %[orientation]", escape(source) .. "[0]" }
  local started = noctalia.runAsync(args, function(result)
    local hint = result.exitCode == 0 and sizeHint(result.stdout, screen) or nil
    runRecolor(source, dest, colorTable, hint, onDone)
  end, TIMEOUT_MS)
  if not started then
    onDone(false)
  end
end

return Magick
