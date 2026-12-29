-- Runs service.luau against a simulated Noctalia. Started by tests/run.sh: the luau CLI
-- cannot read files, so the sources come in as arguments.
local serviceSource, copiesSource, gradientSource, magickSource = ...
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
    config = { accent = "primary", strength = 50 },
    colors = { surface = "#232A2E", on_surface = "#859289", on_surface_variant = "#D3C6AA", primary = "#A7C080" },
    themeSource = "community",
    broken = {},
    jobs = {},
    tints = 0,
    reads = 0,
    interval = 500,
    overwroteVisible = false,
  }
  local current, screen, transition = nil, nil, nil

  -- Like Noctalia: a transition target replaces the queue, and the images on screen
  -- are cached by path.
  local function show(path)
    path = normalize(path)
    current = path
    if screen == nil then
      screen = path
    elseif transition then
      transition.queued = path
    elseif screen ~= path then
      transition = { to = path, ends = host.now + TRANSITION }
    end
  end

  local function data(path)
    return host.files[path] and host.files[path].data
  end

  local noctalia = {
    pluginDataDir = function() return dataDir or "/data" end,
    fileExists = function(path) host.reads += 1 return host.files[normalize(path)] ~= nil end,
    readFile = function(path) host.reads += 1 return data(normalize(path)) end,
    fileInfo = function(path) host.reads += 1 return host.files[path] end,
    writeFile = function(path, text)
      host.files[normalize(path)] = { data = text, mtime = host.now }
      return true
    end,
    mkdirAll = function() return true end,
    nowMs = function() return host.now end,
    getSetting = function(key) return if key == "theme.source" then host.themeSource else TRANSITION end,
    getConfig = function(key) return host.config[key] end,
    getColor = function(role) return host.colors[role] end,
    outputs = function() return { { name = "DP-1" } } end,
    wallpaperPath = function() return current end,
    setWallpaper = function(_, path) show(path) end,
    setUpdateInterval = function(ms) host.interval = ms end,
    commandExists = function() return true end,
    log = function() end,
  }
  function noctalia.runAsync(args, onDone)
    if args[1] == "noctalia" then
      show(args[5])
      return true
    end
    host.tints += 1
    local source
    for _, arg in args do
      source = source or arg:match("^(/.*)%[0%]$")
    end
    source = source:gsub("%%%%", "%%")
    local dest = normalize((args[#args]:gsub("%%%%", "%%")))
    local script = host.script -- a restarted script never gets its old results
    local result = `tinted({data(source)}, {host.colors.primary}, {host.config.strength})`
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
    ["./lib/gradient.luau"] = load(gradientSource)(),
    ["./lib/magick.luau"] = load(magickSource)(),
  }
  env.require = function(path) return modules[path] end
  function host.start()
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
      if transition and host.now >= transition.ends then
        screen = transition.to
        local queued = transition.queued
        transition = if queued and queued ~= screen then { to = queued, ends = host.now + TRANSITION } else nil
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
expect("tints the wallpaper", h.shown(), "tinted(A, #A7C080, 50)")
h.reads = 0
h.run(60000)
expect("reads nothing while idle", h.reads, 0)
expect("slows down while idle", h.interval, 1000)

h.colors.primary = "#FF0000"
h.run(8000)
expect("follows the theme", h.shown(), "tinted(A, #FF0000, 50)")
h.colors.primary = "#A7C080"
h.run(8000)
expect("theme back", h.shown(), "tinted(A, #A7C080, 50)")
expect("reuses the earlier copy", h.tints, 2)
for strength = 5, 100, 5 do
  h.configure("strength", strength)
  h.run(100)
end
h.run(8000)
expect("settings dragged", h.shown(), "tinted(A, #A7C080, 100)")
h.image("/w/a.jpg", "A2", 2)
h.pick("/w/a.jpg")
h.run(8000)
expect("image replaced under the same name", h.shown(), "tinted(A2, #A7C080, 100)")
expect("never overwrites a visible copy", h.overwroteVisible, false)

h.themeSource = "wallpaper"
h.run(4000)
expect("generated theme restores the original", h.path(), "/w/a.jpg")
h.themeSource = "community"
h.run(8000)
h.exit("disable")
expect("disabling restores the original", h.path(), "/w/a.jpg")

-- Changing a setting again while the previous change is still fading in.
for wait = 50, 3000, 50 do
  h = started()
  h.configure("strength", 100)
  while h.shown() ~= "tinted(A, #A7C080, 100)" do
    h.run(50)
  end
  h.run(wait)
  h.configure("strength", 10)
  h.run(15000)
  expect(`setting changed again after {wait} ms`, h.shown(), "tinted(A, #A7C080, 10)")
  expect(`setting changed again after {wait} ms, overwrote a visible copy`, h.overwroteVisible, false)
end

-- XDG_STATE_HOME may be written in unusual ways.
for _, dataDir in { "/state//data", "/state/./data", "/state/old/../data" } do
  h = boot(400, dataDir)
  h.image("/w/a.jpg", "A")
  h.pick("/w/a.jpg")
  h.run(30000)
  expect(`data folder {dataDir}`, h.shown(), "tinted(A, #A7C080, 50)")
  expect(`data folder {dataDir}, tints once`, h.tints, 1)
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
  expect(`themes {wait} ms apart`, h.shown(), "tinted(A, #FFFF00, 50)")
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
    expect(name, h.shown(), "tinted(Y, #A7C080, 50)")
    expect(name .. ", overwrote a visible copy", h.overwroteVisible, false)
  end
end

-- Going back to an image whose tint finished while another one was picked.
for wait = 50, 3000, 50 do
  h = started(2100) -- not a multiple of the tick, so the tint ends between two
  h.pick("/w/b.jpg")
  h.run(1500)
  h.pick("/w/a.jpg")
  h.run(wait)
  h.pick("/w/b.jpg")
  h.run(15000)
  expect(`back after {wait} ms`, h.shown(), "tinted(B, #A7C080, 50)")
end

-- Picking the same image again just after its tint appeared. The first round makes the
-- copy, the second one reuses it.
for _, wait in { 50, 100, 200, 400, 900 } do
  h = started()
  for _, round in { "new copy", "reused copy" } do
    h.pick("/w/b.jpg")
    while h.path() == "/w/b.jpg" do
      h.run(50)
    end
    h.run(wait)
    h.pick("/w/b.jpg")
    h.run(15000)
    expect(`{round}, picked again after {wait} ms`, h.shown(), "tinted(B, #A7C080, 50)")
    h.pick("/w/a.jpg")
    h.run(8000)
  end
end

h = started()
h.image("/w/bad.jpg", "?")
h.broken["/w/bad.jpg"] = true
h.pick("/w/bad.jpg")
h.run(30000)
expect("broken image is kept", h.path(), "/w/bad.jpg")
expect("broken image is tried once", h.tints, 2)
h.image("/w/50%.gif", "G")
h.image("/w/50%d.jpg", "P")
h.pick("/w/50%.gif")
h.run(5000)
expect("GIF is left alone", h.path(), "/w/50%.gif")
h.pick("/w/50%d.jpg")
h.run(8000)
expect("percent sign in a name", h.shown(), "tinted(P, #A7C080, 50)")
print("ok")
