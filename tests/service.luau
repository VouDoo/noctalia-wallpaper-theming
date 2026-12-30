-- Runs service.luau against a simulated Noctalia. Started by tests/run.sh: the luau CLI
-- cannot read files, so the sources come in as arguments.
local serviceSource, copiesSource, magickSource, remapSource = ...
local TRANSITION = 1500

-- Like Noctalia, which resolves //, /./ and /../ in wallpaper paths.
local function normalize(path)
  path = path:gsub("/%./", "/"):gsub("//+", "/")
  return (path:gsub("/[^/]+/%.%./", "/"))
end

local function boot(magickMs, dataDir)
  local host = {
    now = 0,
    files = {}, -- path -> { data, mtime }
    config = { saturation = 50 },
    colors = { surface = "#232A2E", on_surface = "#859289", on_surface_variant = "#D3C6AA", primary = "#A7C080",
      secondary = "#D3C6AA", tertiary = "#9DA9A0", error = "#E67E80" },
    themeSource = "community",
    fillMode = "crop",
    output = { name = "DP-1", width = 2752, height = 1152, scale = 2, pixelWidth = 3440, pixelHeight = 1440 }, -- at 125%
    info = "1920 1080 Undefined", -- what identify prints
    hint = nil, -- the last jpeg:size used
    broken = {},
    jobs = {},
    recolors = 0,
    builds = 0, -- color tables
    second = nil, -- wallpaper of DP-2, when it is in outputs; shown without transitions
    reads = 0,
    interval = 500,
    overwroteVisible = false,
    originalSeenMs = 0, -- how far the transition to an original image went
  }
  host.outputs = { host.output }
  local current, screen, transition = nil, nil, nil

  -- Like Noctalia: during a transition, picking the old image plays it backwards, picking
  -- the new one plays it forwards, and anything else waits for the end. The images on
  -- screen are cached by path.
  local function show(path)
    path = normalize(path)
    current = path
    if screen == nil then
      screen = path
    elseif transition then
      local isEnd = path == screen or path == transition.to
      transition.queued = if isEnd then nil else path
      if isEnd then
        transition.step = if path == screen then -1 else 1
      end
    elseif screen ~= path then
      transition = { to = path, time = 0, step = 1 }
    end
  end

  local function data(path)
    return host.files[path] and host.files[path].data
  end

  local noctalia = {
    pluginDataDir = function() return dataDir or "/data" end,
    fileExists = function(path) host.reads += 1 return host.files[normalize(path)] ~= nil end,
    readFile = function(path) host.reads += 1 return data(normalize(path)) end,
    -- Like Noctalia, whose date for an untouched file varies slightly between calls.
    fileInfo = function(path)
      host.reads += 1
      local file = host.files[path]
      return file and { mtime = file.mtime + (host.reads % 7 - 3) * 1e-6 }
    end,
    writeFile = function(path, text)
      host.files[normalize(path)] = { data = text, mtime = host.now }
      return true
    end,
    mkdirAll = function() return true end,
    nowMs = function() return host.now end,
    getSetting = function(key)
      return if key == "theme.source" then host.themeSource
        elseif key == "wallpaper.fill_mode" then host.fillMode
        else TRANSITION
    end,
    getConfig = function(key) return host.config[key] end,
    getColor = function(role) return host.colors[role] end,
    outputs = function() return host.outputs end,
    wallpaperPath = function(name) return if name == "DP-2" then host.second else current end,
    setWallpaper = function(name, path)
      if name == "DP-2" then
        host.second = path
      else
        show(path)
      end
    end,
    setUpdateInterval = function(ms) host.interval = ms end,
    commandExists = function() return true end,
    log = function() end,
  }
  function noctalia.runAsync(args, onDone)
    if args[1] == "noctalia" then
      show(args[5])
      return true
    end
    if args[2] == "identify" then
      local script = host.script
      table.insert(host.jobs, { at = host.now, run = function()
        if script == host.script then
          onDone({ exitCode = 0, stdout = host.info, stderr = "" })
        end
      end })
      return true
    end
    local colorTable = args[table.find(args, "-hald-clut") - 1]
    assert(data(colorTable), "the color table must exist before ImageMagick runs")
    host.recolors += 1
    host.hint = nil
    for _, arg in args do
      host.hint = arg:match("^jpeg:size=(.*)") or host.hint
    end
    local source
    for _, arg in args do
      source = source or arg:match("^(/.*)%[0%]$")
    end
    source = source:gsub("%%%%", "%%")
    local dest = normalize((args[#args]:gsub("%%%%", "%%")))
    local script = host.script -- a restarted script never gets its old results
    local result = `recolored({data(source)}, {host.colors.primary}, {host.config.saturation})`
    table.insert(host.jobs, { at = host.now + magickMs, run = function()
      if host.broken[source] then
        if script == host.script then
          onDone({ exitCode = 1, stderr = "broken" })
        end
        return
      end
      if dest == screen or (transition and dest == transition.to) then
        host.overwroteVisible = true
      end
      host.files[dest] = { data = result, mtime = host.now }
      if script == host.script then
        onDone({ exitCode = 0, stderr = "" })
      end
    end })
    return true
  end

  local env = setmetatable({ noctalia = noctalia }, { __index = getfenv(0) })
  local function load(source)
    return setfenv(assert(loadstring(source)), env)
  end
  local modules = {
    ["./lib/copies.luau"] = load(copiesSource)(),
    ["./lib/magick.luau"] = load(magickSource)(),
    ["./lib/remap.luau"] = load(remapSource)(),
  }
  local build = modules["./lib/remap.luau"].build
  modules["./lib/remap.luau"].build = function(...)
    host.builds += 1
    return build(...)
  end
  env.require = function(path) return modules[path] end
  function host.start()
    if env.onExit then
      env.onExit(0, "reload")
    end
    host.script = {}
    env.onConfigChanged = nil
    load(serviceSource)()
  end
  host.start()

  -- Like Noctalia: a service without onConfigChanged is restarted and forgets everything.
  function host.configure(key, value)
    host.config[key] = value
    if env.onConfigChanged then
      env.onConfigChanged()
    else
      host.start()
    end
  end

  function host.run(ms)
    for _ = 1, ms / 50 do
      host.now += 50
      if transition then
        transition.time += 50 * transition.step
        if transition.to:sub(1, 3) == "/w/" then
          host.originalSeenMs = math.max(host.originalSeenMs, transition.time)
        end
        if transition.time <= 0 or transition.time >= TRANSITION then
          if transition.step == 1 then
            screen = transition.to
          end
          local queued = transition.queued
          transition = if queued and queued ~= screen then { to = queued, time = 0, step = 1 } else nil
        end
      end
      for i = #host.jobs, 1, -1 do
        if host.now >= host.jobs[i].at then
          table.remove(host.jobs, i).run()
        end
      end
      if host.now % host.interval == 0 then
        env.update()
      end
    end
  end
  function host.image(path, text, mtime) host.files[path] = { data = text, mtime = mtime or 1 } end
  function host.shown() return data(current) end
  function host.path() return current end
  function host.exit(reason) env.onExit(0, reason) end
  host.pick = show
  return host
end

local function expect(name, actual, wanted)
  assert(actual == wanted, `{name}: expected {wanted}, got {actual}`)
end

local function started(magickMs)
  local host = boot(magickMs or 400)
  host.image("/w/a.jpg", "A")
  host.image("/w/b.jpg", "B")
  host.pick("/w/a.jpg")
  host.run(8000)
  return host
end

local h = started()
expect("recolors the wallpaper", h.shown(), "recolored(A, #A7C080, 50)")
h.reads = 0
h.run(60000)
expect("reads nothing while idle", h.reads, 0)

h.colors.primary = "#FF0000"
h.run(8000)
expect("follows the theme", h.shown(), "recolored(A, #FF0000, 50)")
h.colors.primary = "#A7C080"
h.run(8000)
expect("theme back", h.shown(), "recolored(A, #A7C080, 50)")
expect("reuses the earlier copy", h.recolors, 2)
for saturation = 5, 100, 5 do
  h.configure("saturation", saturation)
  h.run(100)
end
h.run(8000)
expect("settings dragged", h.shown(), "recolored(A, #A7C080, 100)")
h.image("/w/a.jpg", "A2", 2)
h.pick("/w/a.jpg")
h.run(8000)
expect("image replaced under the same name", h.shown(), "recolored(A2, #A7C080, 100)")
expect("never overwrites a visible copy", h.overwroteVisible, false)

h.themeSource = "wallpaper"
h.run(4000)
expect("generated theme restores the original", h.path(), "/w/a.jpg")
h.themeSource = "community"
h.run(8000)
h.exit("disable")
expect("disabling restores the original", h.path(), "/w/a.jpg")

-- A picked wallpaper stays on hold until its copy is ready, whether new or reused.
h = started()
for _, path in { "/w/b.jpg", "/w/a.jpg", "/w/b.jpg" } do
  h.pick(path)
  h.run(100)
  expect("previous wallpaper stays while recoloring", h.shown() ~= h.files[path].data, true)
  h.run(8000)
  expect("then the copy appears", h.shown(), `recolored({h.files[path].data}, #A7C080, 50)`)
end
expect("original is caught at once", h.originalSeenMs <= 50, true)
h.pick("/w/a.jpg")
h.run(100)
h.exit("disable")
expect("disabling during the hold shows the pick", h.path(), "/w/a.jpg")
h = started()
h.pick("/w/b.jpg")
h.run(100)
h.themeSource = "wallpaper"
h.run(4000)
expect("generated theme during the hold shows the pick", h.path(), "/w/b.jpg")

-- Noctalia also reloads the plugin when its files change.
h = started()
h.pick("/w/b.jpg")
h.run(300)
expect("on hold before the reload", h.shown(), "recolored(A, #A7C080, 50)")
h.start()
h.run(8000)
expect("reloading during the hold keeps the pick", h.shown(), "recolored(B, #A7C080, 50)")
expect("reloading during the hold, overwrote a visible copy", h.overwroteVisible, false)
h.start()
expect("reloading otherwise changes nothing", h.shown(), "recolored(B, #A7C080, 50)")

-- Building a color table takes a good part of the time Noctalia allows per update.
h = started()
h.second = "/w/b.jpg"
h.outputs = { h.output, table.clone(h.output) }
h.outputs[2].name = "DP-2"
h.run(8000)
h.builds = 0
h.colors.primary = "#FF0000"
h.run(8000)
expect("two monitors, first", h.shown(), "recolored(A, #FF0000, 50)")
expect("two monitors, second", h.files[h.second].data, "recolored(B, #FF0000, 50)")
expect("two monitors, one color table", h.builds, 1)

-- Changing a setting again while the previous change is still fading in.
for wait = 50, 3000, 50 do
  h = started()
  h.configure("saturation", 100)
  while h.shown() ~= "recolored(A, #A7C080, 100)" do
    h.run(50)
  end
  h.run(wait)
  h.configure("saturation", 10)
  h.run(15000)
  expect(`setting changed again after {wait} ms`, h.shown(), "recolored(A, #A7C080, 10)")
  expect(`setting changed again after {wait} ms, overwrote a visible copy`, h.overwroteVisible, false)
end

-- XDG_STATE_HOME may be written in unusual ways.
for _, dataDir in { "/state//data", "/state/./data", "/state/old/../data" } do
  h = boot(400, dataDir)
  h.image("/w/a.jpg", "A")
  h.pick("/w/a.jpg")
  h.run(30000)
  expect(`data folder {dataDir}`, h.shown(), "recolored(A, #A7C080, 50)")
  expect(`data folder {dataDir}, recolors once`, h.recolors, 1)
  h.exit("disable")
  expect(`data folder {dataDir}, disabled`, h.path(), "/w/a.jpg")
end

-- Stepping through themes faster than the transitions.
for wait = 500, 3500, 250 do
  h = started()
  for _, color in { "#FF0000", "#00FF00", "#0000FF", "#FFFF00" } do
    h.colors.primary = color
    h.run(wait)
  end
  h.run(15000)
  expect(`themes {wait} ms apart`, h.shown(), "recolored(A, #FFFF00, 50)")
  expect(`themes {wait} ms apart, overwrote a visible copy`, h.overwroteVisible, false)
end

-- Images with the same name in different folders share their slots.
for _, magickMs in { 100, 400, 900, 1700, 4000 } do
  for _, wait in { 100, 700, 2000, 15000 } do
    h = boot(magickMs)
    h.image("/x/1.jpg", "X")
    h.image("/y/1.jpg", "Y")
    h.pick("/x/1.jpg")
    h.run(15000)
    for _, path in { "/y/1.jpg", "/x/1.jpg", "/y/1.jpg" } do
      h.pick(path)
      h.run(wait)
    end
    h.run(15000)
    local name = `same name, magick {magickMs} ms, picks {wait} ms apart`
    expect(name, h.shown(), "recolored(Y, #A7C080, 50)")
    expect(name .. ", overwrote a visible copy", h.overwroteVisible, false)
  end
end

-- Going back to an image whose copy finished while another one was picked.
for wait = 50, 3000, 50 do
  h = started(2100) -- not a multiple of the tick, so the work ends between two
  h.pick("/w/b.jpg")
  h.run(1500)
  h.pick("/w/a.jpg")
  h.run(wait)
  h.pick("/w/b.jpg")
  h.run(15000)
  expect(`back after {wait} ms`, h.shown(), "recolored(B, #A7C080, 50)")
end

-- Picking the same image again just after its copy appeared. The first round makes the
-- copy, the second one reuses it.
for _, wait in { 50, 100, 200, 400, 900 } do
  h = started()
  for _, round in { "new copy", "reused copy" } do
    h.pick("/w/b.jpg")
    while h.shown() ~= "recolored(B, #A7C080, 50)" do
      h.run(50)
    end
    h.run(wait)
    h.pick("/w/b.jpg")
    h.run(15000)
    expect(`{round}, picked again after {wait} ms`, h.shown(), "recolored(B, #A7C080, 50)")
    h.pick("/w/a.jpg")
    h.run(8000)
  end
end

-- Large JPEGs are loaded at a reduced size, but never below the screen's.
h = started()
for _, case in {
  { "larger", "7952 5304 TopLeft", "crop", "3440x1440" },
  { "on its side", "7952 5304 RightTop", "crop", "1440x3440" },
  { "on its side, too narrow", "5659 3000 LeftBottom", "crop", nil },
  { "smaller", "1920 1080 Undefined", "crop", nil },
  { "only taller", "3000 4000 Undefined", "crop", nil },
  { "unreadable", "", "crop", nil },
  { "drawn at its own size", "7952 5304 TopLeft", "center", nil },
} do
  local name, info, fillMode, hint = case[1], case[2], case[3], case[4]
  h.info, h.fillMode = info, fillMode
  h.configure("saturation", h.config.saturation + 1)
  h.run(8000)
  expect(`{name}, recolored`, h.shown(), `recolored(A, #A7C080, {h.config.saturation})`)
  expect(`{name}, size hint`, h.hint, hint)
end
local recolors = h.recolors
h.fillMode = "crop"
h.run(8000)
expect("fill mode changed", h.recolors, recolors + 1)
h.output.pixelWidth = 3840
h.run(8000)
expect("resolution changed", h.recolors, recolors + 2)
expect("resolution changed, overwrote a visible copy", h.overwroteVisible, false)

h = started()
h.image("/w/bad.jpg", "?")
h.broken["/w/bad.jpg"] = true
h.pick("/w/bad.jpg")
h.run(30000)
expect("broken image is kept", h.path(), "/w/bad.jpg")
expect("broken image is tried once", h.recolors, 2)
h.image("/w/50%.gif", "G")
h.image("/w/50%d.jpg", "P")
h.pick("/w/50%.gif")
h.run(5000)
expect("GIF is left alone", h.path(), "/w/50%.gif")
h.pick("/w/50%d.jpg")
h.run(8000)
expect("percent sign in a name", h.shown(), "recolored(P, #A7C080, 50)")
print("ok")
