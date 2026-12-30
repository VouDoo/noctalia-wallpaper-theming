--!nonstrict
-- The recolored copies on disk. Nothing here, or anywhere in this plugin, deletes a file.
--
-- Each wallpaper has two slots per monitor: recolored/<monitor>/1/<name>.jpg and
-- recolored/<monitor>/2/<name>.jpg. A new copy goes to the slot that is not on screen.
--
-- Next to each copy, <name>.jpg.source holds two lines: the path of the original, and the
-- recipe the copy was made with (version, colors, saturation, file date and screen size).

local Copies = {}

-- Noctalia resolves //, /./ and /../ in wallpaper paths. Ours must match, or a copy
-- would be taken for an original and recolored again.
local function normalize(path)
  local parts = {}
  for _, part in path:split("/") do
    if part == ".." then
      table.remove(parts)
    elseif part ~= "" and part ~= "." then
      table.insert(parts, part)
    end
  end
  return "/" .. table.concat(parts, "/")
end

local recoloredDir = normalize(`{noctalia.pluginDataDir()}/recolored`)

local function readSource(copy)
  local sourceFile = copy .. ".source"
  local text = noctalia.fileExists(sourceFile) and noctalia.readFile(sourceFile)
  if not text then
    return nil, nil
  end
  local lines = text:split("\n")
  return lines[1], lines[2]
end

local function slots(monitorName, original)
  local name = original:match("([^/]+)%.[^./]+$") or "wallpaper" -- without folder and extension
  return `{recoloredDir}/{monitorName}/1/{name}.jpg`, `{recoloredDir}/{monitorName}/2/{name}.jpg`
end

-- The original of a recolored copy; any other wallpaper is its own original.
function Copies.originalOf(wallpaper)
  local isCopy = wallpaper:sub(1, #recoloredDir + 1) == recoloredDir .. "/"
  if not isCopy then
    return wallpaper
  end
  local original = readSource(wallpaper)
  return original
end

-- A finished copy made from this original with this recipe, or nil.
function Copies.find(monitorName, original, recipe)
  for _, copy in { slots(monitorName, original) } do
    local copyOriginal, copyRecipe = readSource(copy)
    if copyOriginal == original and copyRecipe == recipe and noctalia.fileExists(copy) then
      return copy
    end
  end
  return nil
end

-- The slot to write the next copy to: never the one on screen.
function Copies.freeSlot(monitorName, original, shown)
  local first, second = slots(monitorName, original)
  return if shown == first then second else first
end

-- The color table of the copy being made. One per monitor, as each makes one at a time.
function Copies.tablePath(monitorName)
  return `{recoloredDir}/{monitorName}/colors.ppm`
end

-- Marks the copy unfinished: without a recipe, Copies.find ignores it. Returns false if
-- it cannot be written.
function Copies.start(copy, original)
  local folder = copy:match("^(.*)/")
  noctalia.mkdirAll(folder)
  return noctalia.writeFile(copy .. ".source", original)
end

function Copies.finish(copy, original, recipe)
  return noctalia.writeFile(copy .. ".source", `{original}\n{recipe}`)
end

return Copies
