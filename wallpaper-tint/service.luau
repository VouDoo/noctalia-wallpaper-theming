--!nonstrict
-- Shows a theme-colored copy of each monitor's wallpaper instead of the original.
--
-- Noctalia has no "wallpaper changed" event for plugins, so update() checks regularly.
-- Each check moves a monitor one step closer to the right wallpaper:
--   1. no copy with the current colors yet: make one
--   2. the copy exists but is not on screen: show it
--   3. the copy is on screen: done, until the wallpaper, theme or settings change

local Copies = require("./lib/copies.luau")
local Gradient = require("./lib/gradient.luau")
local Magick = require("./lib/magick.luau")

local IDLE_CHECK_MS = 1000
local ACTIVE_CHECK_MS = 250 -- while a monitor is not done
local CACHE_MARGIN_MS = 1500

if not noctalia.commandExists("magick") then
  noctalia.notifyError(noctalia.tr("title"), noctalia.tr("error.no_magick"))
  return
end

-- What is known about each monitor, by name:
--   seen       situation at the last check (see situationOf)
--   done       situation that needs no more work
--   busy       true while ImageMagick runs
--   lastShown  tinted copy last on screen
--   shownAt    when it was shown, in ms
local monitors = {}

local function readTheme()
  return {
    -- A theme generated from the wallpaper already matches it, and tinting would loop.
    isFromWallpaper = noctalia.getSetting("theme.source") == "wallpaper",
    accent = noctalia.getColor(noctalia.getConfig("accent")),
    strength = noctalia.getConfig("strength"),
    neutrals = {
      noctalia.getColor("surface"),
      noctalia.getColor("on_surface"),
      noctalia.getColor("on_surface_variant"),
    },
  }
end

-- Everything the result depends on, as one string that is cheap to compare.
local function situationOf(wallpaper, theme)
  local neutrals = table.concat(theme.neutrals, " ")
  return `{wallpaper} {neutrals} {theme.accent} {theme.strength} {theme.isFromWallpaper}`
end

-- Tinting a GIF would freeze it for plugins that animate them.
local function isGif(path)
  return path:lower():match("%.gif$") ~= nil
end

-- Noctalia keeps an image in memory until its transition ends. Overwriting its file
-- before that would show the old image again.
local function lastTransitionIsOver(monitor)
  local duration = noctalia.getSetting("wallpaper.transition_duration") or 1500
  return monitor.shownAt == nil or noctalia.nowMs() - monitor.shownAt > duration + CACHE_MARGIN_MS
end

local function show(name, monitor, copy)
  monitor.lastShown = copy
  monitor.shownAt = noctalia.nowMs()
  noctalia.setWallpaper(name, copy)
end

-- The next check finds the finished copy and shows it.
local function makeCopy(name, monitor, original, recipe, theme, situation)
  local copy = Copies.start(name, original, monitor.lastShown)
  if copy == nil then
    monitor.done = situation -- give up until something changes
    return
  end
  monitor.busy = true
  local gradient = Gradient.build(theme.neutrals, theme.accent)
  Magick.tint(original, copy, gradient, theme.strength, function(ok)
    monitor.busy = false
    local finished = ok and Copies.finish(copy, original, recipe)
    if not finished then
      monitor.done = situation -- give up until something changes
    end
  end)
end

local function takeNextStep(name, monitor, wallpaper, theme, situation)
  local original = Copies.originalOf(wallpaper)
  local file = original and noctalia.fileInfo(original)
  if file == nil or isGif(original) then
    monitor.done = situation
    return
  end

  if theme.isFromWallpaper then
    if wallpaper == original then
      monitor.done = situation
    else
      noctalia.setWallpaper(name, original)
    end
    return
  end

  if wallpaper ~= original then
    monitor.lastShown = wallpaper -- also right after the plugin starts
  end

  -- The file date is included in case the image is replaced under the same name.
  local recipe = `{table.concat(theme.neutrals, " ")} {theme.accent} {theme.strength} {file.mtime}`
  local copy = Copies.find(name, original, recipe)
  if copy == nil then
    if lastTransitionIsOver(monitor) then
      makeCopy(name, monitor, original, recipe, theme, situation)
    end
  elseif copy ~= wallpaper then
    show(name, monitor, copy)
  else
    monitor.done = situation
  end
end

function update()
  local theme = readTheme()
  local allDone = true

  for _, output in noctalia.outputs() do
    local name = output.name
    local monitor = monitors[name] or {}
    monitors[name] = monitor

    local wallpaper = noctalia.wallpaperPath(name)
    local situation = situationOf(wallpaper, theme)
    if wallpaper and situation ~= monitor.done then
      allDone = false
      -- Act only once two checks in a row agree, so a slider being dragged or a theme
      -- still changing does not start useless work.
      local isStable = situation == monitor.seen
      monitor.seen = situation
      if isStable and not monitor.busy then
        takeNextStep(name, monitor, wallpaper, theme, situation)
      end
    end
  end

  noctalia.setUpdateInterval(if allDone then IDLE_CHECK_MS else ACTIVE_CHECK_MS)
end

-- Empty on purpose: update() reads the settings itself. Without this function, Noctalia
-- would restart the plugin on every settings change, and `monitors` would be lost.
function onConfigChanged() end

-- Brings the originals back when the plugin is turned off.
function onExit(_signal, reason)
  if reason ~= "disable" and reason ~= "uninstall" then
    return
  end
  for _, output in noctalia.outputs() do
    local wallpaper = noctalia.wallpaperPath(output.name)
    local original = wallpaper and Copies.originalOf(wallpaper)
    if original and original ~= wallpaper and noctalia.fileExists(original) then
      -- Noctalia ignores setWallpaper during onExit, so its command line is used.
      noctalia.runAsync({ "noctalia", "msg", "wallpaper-set", output.name, original })
    end
  end
end

noctalia.setUpdateInterval(ACTIVE_CHECK_MS)
