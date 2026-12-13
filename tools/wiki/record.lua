-- The wiki's soundtrack recordings (docs/wiki/music, docs/wiki.md): plays
-- every theme the way the game renders it, headless, and writes the ones
-- that changed as Ogg Vorbis. `make wiki-music` runs it, then the pages.
--
--   luajit tools/wiki/record.lua         write the recordings that changed or are missing
--   luajit tools/wiki/record.lua --all   write them all again

package.path = "./?.lua;./?/init.lua;" .. package.path

local Music = require("tools.wiki.music")

local all = false
for _, a in ipairs(arg) do
  if a == "--all" then
    all = true
  else
    io.stderr:write("wiki: unknown option " .. a .. "\n")
    os.exit(2)
  end
end

-- The game prints as it loads (and as it renders a theme); only ours matters here.
local print_ = print
print = function() end -- luacheck: ignore 121

local function fail(msg)
  print = print_ -- luacheck: ignore 121
  io.stderr:write("wiki: " .. tostring(msg) .. "\n")
  os.exit(2)
end

local Harness = require("tools.audit.harness")
local ok, game, err = pcall(Harness.boot)
if not ok or not game then
  fail(ok and err or game)
end

local entries, problems = Music.collect(game.Features)
if #problems > 0 then
  print = print_ -- luacheck: ignore 121
  for _, p in ipairs(problems) do
    io.stderr:write("wiki: " .. p .. "\n")
  end
  os.exit(1)
end

local done, wrote = pcall(Music.record, entries, all, print_)
if not done then
  fail(wrote)
end
print = print_ -- luacheck: ignore 121
print(("wiki: %d tracks, %d recordings written"):format(#entries, #wrote))
