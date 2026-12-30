--!nonstrict
-- Shows a theme-colored copy of each monitor's wallpaper instead of the original.
--
-- Noctalia has no "wallpaper changed" event for plugins, so update() checks regularly.
-- A newly picked wallpaper is put on hold: the previous one is set again at once, before
-- Noctalia finishes loading the new one, so the original does not appear before its copy.
--
-- Each check moves a monitor one step closer to the right wallpaper:
--   1. no copy with the current colors yet: make one
--   2. the copy exists but is not on screen: show it
--   3. the copy is on screen: done, until the wallpaper, theme or settings change

local Copies = require("./lib/copies.luau")
local Magick = require("./lib/magick.luau")
local Remap = require("./lib/remap.luau")

local CHECK_MS = 50 -- short, to catch a new wallpaper while Noctalia still loads it
local STABLE_MS = 250
local CACHE_MARGIN_MS = 1500
local COLOR_ROLES = { "primary", "secondary", "tertiary", "error", "surface", "on_surface", "on_surface_variant" }

if not noctalia.commandExists("magick") then
  noctalia.notifyError(noctalia.tr("title"), noctalia.tr("error.no_magick"))
  return
end

-- What is known about each monitor, by name:
--   shown       wallpaper on screen
--   picked      original on hold until its recolored copy is ready, if any
--   replacedAt  when each earlier wallpaper was replaced, in ms, by path
--   seen        situation at the last check (see situationOf)
--   seenAt      when that situation began, in ms
--   done        situation that needs no more work
--   screen      size its wallpaper must cover (see screenOf)
--   busy        true while ImageMagick runs
local monitors = {}

-- The last color table and what it was built from. Monitors share it: building one for each
-- in the same update would exceed the 25 ms Noctalia allows.
local colorTable, colorTableKey

local function colorTableOf(theme)
  local key = `{table.concat(theme.colors, " ")} {theme.saturation}`
  if key ~= colorTableKey then
    colorTable, colorTableKey = Remap.build(theme.colors, theme.saturation), key
  end
  return colorTable
end

local function readTheme()
  local colors = {}
  for _, role in COLOR_ROLES do
    table.insert(colors, noctalia.getColor(role))
  end
  return {
    -- A theme generated from the wallpaper already matches it, and recoloring would loop.
    isFromWallpaper = noctalia.getSetting("theme.source") == "wallpaper",
    colors = colors,
    saturation = noctalia.getConfig("saturation"),
    fillMode = noctalia.getSetting("wallpaper.fill_mode"),
  }
end

-- The size in pixels a wallpaper must cover. The other fill modes draw it at its own size
-- or across all monitors, so they need all of it.
local function screenOf(output, fillMode)
  if fillMode == "crop" or fillMode == "fit" or fillMode == "stretch" then
    return `{output.pixelWidth}x{output.pixelHeight}`
  end
  return "full"
end

-- Everything the result depends on, as one string that is cheap to compare.
local function situationOf(wallpaper, theme, screen)
  local colors = table.concat(theme.colors, " ")
  return `{wallpaper} {colors} {theme.saturation} {theme.isFromWallpaper} {screen}`
end

-- Recoloring a GIF would freeze it for plugins that animate them.
local function isGif(path)
  return path:lower():match("%.gif$") ~= nil
end

-- Noctalia keeps an image in memory until its transition ends. Overwriting its file
-- before that would show the old image again.
local function canOverwrite(monitor, copy)
  local duration = noctalia.getSetting("wallpaper.transition_duration") or 1500
  local replacedAt = monitor.replacedAt[copy]
  return replacedAt == nil or noctalia.nowMs() - replacedAt > duration + CACHE_MARGIN_MS
end

local function setShown(monitor, wallpaper)
  if monitor.shown and monitor.shown ~= wallpaper then
    monitor.replacedAt[monitor.shown] = noctalia.nowMs()
  end
  monitor.shown = wallpaper
  monitor.picked = nil
end

local function show(name, monitor, wallpaper)
  setShown(monitor, wallpaper)
  noctalia.setWallpaper(name, wallpaper)
end

local function shouldHold(monitor, wallpaper, theme)
  return monitor.shown ~= nil
    and not theme.isFromWallpaper
    and Copies.originalOf(wallpaper) == wallpaper
    and not isGif(wallpaper)
    and noctalia.fileInfo(wallpaper) ~= nil
end

-- Leaves the monitor alone until something changes. An original on hold is shown as is.
local function giveUp(name, monitor, original, situation)
  monitor.done = situation
  if monitor.picked == original then
    show(name, monitor, original)
  end
end

-- The next check finds the finished copy and shows it.
local function makeCopy(name, monitor, copy, original, recipe, theme, situation)
  local tablePath = Copies.tablePath(name)
  local isReady = Copies.start(copy, original)
    and noctalia.writeFile(tablePath, colorTableOf(theme))
  if not isReady then
    giveUp(name, monitor, original, situation)
    return
  end
  monitor.busy = true
  Magick.recolor(original, copy, tablePath, monitor.screen, function(ok)
    monitor.busy = false
    local finished = ok and Copies.finish(copy, original, recipe)
    if not finished then
      giveUp(name, monitor, original, situation)
    end
  end)
end

local function takeNextStep(name, monitor, wallpaper, theme, situation)
  local original = Copies.originalOf(wallpaper)
  local file = original and noctalia.fileInfo(original)
  if file == nil or isGif(original) then
    monitor.picked = nil
    monitor.done = situation
    return
  end

  if theme.isFromWallpaper then
    if monitor.shown == original then
      monitor.done = situation
    else
      show(name, monitor, original)
    end
    return
  end

  -- The file date is included in case the image is replaced under the same name.
  -- Rounded: Noctalia's date for an untouched file varies slightly between calls.
  local recipe = `{Remap.VERSION} {table.concat(theme.colors, " ")} {theme.saturation} {math.round(file.mtime)} {monitor.screen}`
  local copy = Copies.find(name, original, recipe)
  if copy == nil then
    local slot = Copies.freeSlot(name, original, monitor.shown)
    if canOverwrite(monitor, slot) then
      makeCopy(name, monitor, slot, original, recipe, theme, situation)
    end
  elseif copy ~= wallpaper then
    show(name, monitor, copy)
  else
    monitor.done = situation
  end
end

function update()
  local theme = readTheme()

  for _, output in noctalia.outputs() do
    local name = output.name
    local monitor = monitors[name] or { replacedAt = {} }
    monitors[name] = monitor
    monitor.screen = screenOf(output, theme.fillMode)

    local wallpaper = noctalia.wallpaperPath(name)
    if wallpaper and wallpaper ~= monitor.shown then
      if shouldHold(monitor, wallpaper, theme) then
        monitor.picked = wallpaper
        noctalia.setWallpaper(name, monitor.shown)
      else
        setShown(monitor, wallpaper)
      end
    end

    local target = monitor.picked or wallpaper
    local situation = situationOf(target, theme, monitor.screen)
    if situation ~= monitor.seen then
      monitor.seen = situation
      monitor.seenAt = noctalia.nowMs()
    end
    -- Act only once nothing has changed for a moment, so a slider being dragged or a
    -- theme still changing does not start useless work.
    local isStable = noctalia.nowMs() - monitor.seenAt >= STABLE_MS
    if target and situation ~= monitor.done and isStable and not monitor.busy then
      takeNextStep(name, monitor, target, theme, situation)
    end
  end
end

-- Empty on purpose: update() reads the settings itself. Without this function, Noctalia
-- would restart the plugin on every settings change, and `monitors` would be lost.
function onConfigChanged() end

-- Brings the originals back when the plugin is turned off. On a reload, only sets the
-- wallpapers on hold again, for the restarted plugin to find.
function onExit(_signal, reason)
  if reason == "shutdown" then
    return -- Noctalia is closing and would not get the command
  end
  for _, output in noctalia.outputs() do
    local wallpaper = noctalia.wallpaperPath(output.name)
    local monitor = monitors[output.name]
    local original = monitor and monitor.picked
    if not original and wallpaper and reason ~= "reload" then
      original = Copies.originalOf(wallpaper)
    end
    if original and original ~= wallpaper and noctalia.fileExists(original) then
      -- Noctalia ignores setWallpaper during onExit, so its command line is used.
      noctalia.runAsync({ "noctalia", "msg", "wallpaper-set", output.name, original })
    end
  end
end

noctalia.setUpdateInterval(CHECK_MS)
