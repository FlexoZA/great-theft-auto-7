-- City map: an urban grid of roads, buildings, parks and parking lots,
-- generated from a fixed seed so every machine has the same city. The
-- server keeps cars and pedestrians out of buildings and trees; clients
-- draw the city from a canvas built once.
--
-- The game knows several maps (`CityMap.maps`, all built by the same
-- generator from their own seed and size) and plays on one at a time,
-- `CityMap.current`. Every game starts on the default one; a feature may
-- move everyone to another mid-game with `city:switchTo(name, server)`
-- (quests does). The map table is replaced, so read `city.map` when you
-- need it rather than keeping it.
--
-- Conventions other features use:
--   server.spawnPoints  list of { x, y, angle } on the road (set in serverStart)
--   feature:blocksPoint(x, y)  true inside a solid; weapons stops bullets with it
--   feature:grow(bi, bj) / feature:growthSites()  add a block past the city
--     limits; real-estate sells them. `map.version` changes whenever the city
--     does, so anything drawn from it knows to redraw.
--   feature:switchTo(name, server)  play on another map. On the host pass the
--     server: every player is put on the new map's spawn points in their own
--     car. Raises the `mapChanged(map, server)` event for every feature
--     (docs/features.md).
--   serverWorldSaveHeld  true away from the default map: a saved world is
--     the city, so it is not written while everyone is somewhere else.
--   A map with a `loaner` (a vehicle model key: the Winding Road's scout
--     car) is driven: anyone who arrives without a car of their own (it is
--     in their garage, say) is lent one of that model at their spawn point,
--     behind its wheel. It stands in as their own car while they are there
--     (`player.car`: respawns and wrecks bring them back in it) and is gone,
--     their own back in its place, on the next switch. With `issued` too
--     (the Overpass's armed Courier) everyone is lent one, car or no car:
--     their own waits out of the world (hidden) until the next switch.
--   A map with `night` is played in the dark: the night feature darkens
--     the world and lights it from `map.lights`, cars and players. A
--     colour { r, g, b } instead of true is that map's own dark.
--
-- A map's `fires` (City 17's, the Outer City's) burn for good: fires.lua draws them over
-- everything on the ground, and on the host sets anyone on foot who walks
-- into one on the ground alight (damage's `ignite`).
--
-- No network messages: the map is code, so nothing needs sending. A feature
-- that grows the city, or switches it, tells every machine to do the same in
-- the same order; the city goes back to its default map and size between
-- games. A trip to another map keeps the default city aside as it was, grown
-- blocks and all, and switching back puts that very map back.

local Features = require("src.features")
local Layout = require("src.features.city-map.layout")
local Collision = require("src.features.city-map.collision")
local Render = require("src.features.city-map.render")
local Fires = require("src.features.city-map.fires")
local View = require("src.features.tilt-camera.view")

local CityMap = {
  name = "city-map",
  priority = 20, -- draws over the grid (10), under pedestrians (60); collides before bots/weapons
}

-- Maps ------------------------------------------------------------------
-- Every map the game can play on, by name. Each is a spec for
-- Layout.generate plus a title for the HUD. Add one here and a quest (or
-- anything else) can send everyone there by name.
CityMap.maps = {
  city = {
    title = "The City", seed = Layout.SEED, cols = Layout.COLS, rows = Layout.ROWS, plots = Layout.PLOTS,
    colosseum = Layout.COLOSSEUM,
  },
  -- Open ground out past the city: nothing built, nothing for sale, nobody
  -- about and no traffic, walls around it. Quests go here and come back.
  outskirts = {
    title = "The Outskirts", seed = 23, cols = 32, rows = 22, empty = true, crowd = false, traffic = false,
  },
  -- A suburban dead end where Crazy Karen lives: one street, a turning
  -- circle, houses on lawns. Nobody about but her, and you face her on
  -- foot: the cars stay parked on the verge by the entrance.
  culdesac = {
    title = "Karen's Cul-de-sac", kind = "culdesac", seed = 41, cols = 26, rows = 30,
    crowd = false, traffic = false, vehicles = false,
  },
  -- Deep woods where the wild man goes looking for aliens: a dirt trail
  -- through five clearings, trees and shrubs everywhere else. Walked, like
  -- Karen's street; nobody about.
  forest = {
    title = "Whispering Pines", kind = "forest", seed = 57, cols = 40, rows = 40,
    crowd = false, traffic = false, vehicles = false,
  },
  -- A landing beach under a defended hill (the d-day quest): surf, sand
  -- with tank stoppers and sandbags, bunkers, barracks, a flag on top.
  -- Walked; nobody about but the defenders.
  beach = {
    title = "Looz'er Beach", kind = "beach", seed = 44, cols = 36, rows = 60,
    crowd = false, traffic = false, vehicles = false,
  },
  -- Meadow under a long cliff with a sniper on top (the shotgun quest):
  -- clumps of walls, boulders and trees with open grass between, and one
  -- way up at the far left. Walked; nobody about but Shotgun.
  cliff = {
    title = "Shotgun's Bluff", kind = "cliff", seed = 73, cols = 44, rows = 58,
    crowd = false, traffic = false, vehicles = false,
  },
  -- City 17, the first stop on A-Man's trail: off the train, through the
  -- station and the plaza, up the avenue through the old town, through
  -- the gate in the wall and over the canal to the Citadel. Walked; its
  -- citizens about, but no police.
  city17 = {
    title = "City 17", kind = "city17", seed = 17, cols = 48, rows = 76,
    police = false, traffic = false, vehicles = false,
    crowdScale = 0.5, -- half the usual citizens: the Combine are the crowd here
  },
  -- The Outer City, on A-Man's trail before the Citadel: a concrete jungle
  -- with canals, bridges and parks round a big open square on an island,
  -- where the boss fight is (outer_city.lua). Walked; no traffic or crowd,
  -- only the Combine (a-man/city17.lua) and the Hunter-Chopper.
  outercity = {
    title = "The Outer City", kind = "outercity", seed = 31, cols = 72, rows = 56,
    crowd = false, traffic = false, vehicles = false,
  },
  -- The Coast, on A-Man's trail: one beach winding north between the sea
  -- and green mountains, narrow most of the way, opening into coves to
  -- fight in (coast.lua). Walked; no traffic or crowd, only the Combine,
  -- the antlions and the Antlion Guard.
  coast = {
    title = "The Coast", kind = "coast", seed = 62, cols = 64, rows = 120,
    crowd = false, traffic = false, vehicles = false,
  },
  -- The Winding Road, the last stop on A-Man's trail before the Citadel:
  -- one long road up through the mountains, over the river again and
  -- again on its bridges, to the pass (road.lua). Driven: everyone arrives
  -- in their car; nobody about.
  road = {
    title = "The Winding Road", kind = "road", seed = 88, cols = 76, rows = 224,
    crowd = false, traffic = false, loaner = "scout-car-rust",
  },
  -- Inside the Citadel, a stop on A-Man's trail: one narrow catwalk up through
  -- a vast shaft, widening into platforms the Combine hold, the drop all
  -- round it (citadel.lua). Walked; nobody about but them.
  citadel = {
    title = "The Citadel", kind = "citadel", seed = 18, cols = 84, rows = 112,
    crowd = false, traffic = false, vehicles = false,
  },
  -- Grey City, the Cyber Feud quest line's five maps (cyber_feud.lua), all at
  -- night (the night feature reads `night`). The Overpass is driven; everyone
  -- is lent an armed Courier, their own car or not. The Drop, the Market,
  -- Halcyon Tower and its Roof are walked. Nobody about but the factions,
  -- and on the Drop a thin crowd out late in the rain (no police: Halcyon
  -- is the law here).
  drop = {
    title = "The Drop", kind = "drop", seed = 101, cols = 64, rows = 96,
    crowdScale = 0.6, police = false, traffic = false, vehicles = false, night = true,
  },
  market = {
    title = "The Market", kind = "market", seed = 102, cols = 56, rows = 56,
    crowd = false, traffic = false, vehicles = false, night = true,
  },
  overpass = {
    title = "The Overpass", kind = "overpass", seed = 103, cols = 32, rows = 200,
    crowd = false, traffic = false, loaner = "courier-black", issued = true, night = true,
  },
  tower = {
    title = "Halcyon Tower", kind = "tower", seed = 104, cols = 48, rows = 112,
    crowd = false, traffic = false, vehicles = false, night = true,
  },
  roof = {
    title = "The Roof", kind = "roof", seed = 105, cols = 36, rows = 36,
    crowd = false, traffic = false, vehicles = false, night = true,
    noHome = true, -- no HOME star by the stairs: the only way home is the one once VEX is gone
  },
  -- The Eternal Mood quest line's maps (eternal_mood.lua), all in the dark
  -- (the night feature), a red dark: everything in that universe is evil.
  -- So far Fobos Base, the UAC's moon base, Heck on Earth, the road
  -- through a burning city to the starport, the Foundry, the UAC's factory
  -- half turned to Heck, and Heck itself, all walked: no driving on this
  -- line.
  fobos = {
    title = "Fobos Base", kind = "fobos", seed = 201, cols = 56, rows = 80,
    crowd = false, traffic = false, vehicles = false, night = { 0.50, 0.22, 0.20 },
  },
  earth = {
    title = "Heck on Earth", kind = "earth", seed = 202, cols = 40, rows = 160,
    crowd = false, traffic = false, vehicles = false, night = { 0.55, 0.22, 0.17 },
  },
  foundry = {
    title = "The Foundry", kind = "foundry", seed = 203, cols = 56, rows = 64,
    crowd = false, traffic = false, vehicles = false, night = { 0.52, 0.22, 0.16 },
  },
  heck = {
    title = "Heck", kind = "heck", seed = 204, cols = 60, rows = 96,
    crowd = false, traffic = false, vehicles = false, night = { 0.60, 0.20, 0.14 },
  },
  -- The Borderline quest line's eight maps on the planet Pandoria
  -- (borderline.lua), all walked: a freight yard with a wrecked train at
  -- dusk, a frozen harbour, a Bragium mine, Max's city under its dome,
  -- the refinery, the robot factory, the road up the cliff and the
  -- bunker's roof. Nobody about but the robots.
  wreck = { -- at dusk, under the floodlights
    title = "The Frozen Wreck", kind = "wreck", seed = 301, cols = 48, rows = 72,
    crowd = false, traffic = false, vehicles = false, night = { 0.58, 0.62, 0.78 },
  },
  landing = { -- at dusk too
    title = "Liar's Landing", kind = "landing", seed = 302, cols = 56, rows = 64,
    crowd = false, traffic = false, vehicles = false, night = { 0.56, 0.62, 0.80 },
  },
  pit = { -- at dusk, the Bragium glowing
    title = "The Bragium Pit", kind = "pit", seed = 303, cols = 60, rows = 60,
    crowd = false, traffic = false, vehicles = false, night = { 0.58, 0.58, 0.76 },
  },
  prosperity = { -- at dusk under the dome, the street lamps on
    title = "Prosperity", kind = "prosperity", seed = 304, cols = 56, rows = 88,
    crowd = false, traffic = false, vehicles = false, night = { 0.62, 0.58, 0.70 },
  },
  refinery = { -- indoors and dark: the molten Bragium lights it
    title = "The Refinery", kind = "refinery", seed = 305, cols = 48, rows = 80,
    crowd = false, traffic = false, vehicles = false, night = { 0.42, 0.38, 0.52 },
  },
  assembly = { -- indoors under strip lights
    title = "The Assembly Line", kind = "assembly", seed = 306, cols = 56, rows = 72,
    crowd = false, traffic = false, vehicles = false, night = { 0.52, 0.52, 0.60 },
  },
  cuts = { -- at dusk, up the lamps
    title = "Thousand Papercuts", kind = "cuts", seed = 307, cols = 28, rows = 140,
    crowd = false, traffic = false, vehicles = false, night = { 0.58, 0.62, 0.78 },
  },
  bunker = { -- at dusk, high up
    title = "The Bunker", kind = "bunker", seed = 308, cols = 40, rows = 40,
    crowd = false, traffic = false, vehicles = false, night = { 0.55, 0.58, 0.76 },
  },  -- Inside the Colosseum (the colosseum feature): one big oval of open
  -- sand walled round, the stands past the wall (arena.lua). Walked, in
  -- through the gate from the city once every job is done; nobody about.
  colosseum = {
    title = "The Colosseum", kind = "arena", seed = 401, cols = 60, rows = 42,
    crowd = false, traffic = false, vehicles = false,
  },
  -- Shoeman's school of survival (the tutorial feature, docs/tutorial.md):
  -- the road (level 1), the park (2), the scrap yard (3) and the town
  -- centre (4 and 5). All walked, nobody about. The road, the park and the
  -- scrap yard are built (tutorial_maps.lua): four two-way streets between
  -- a school yard and a lawn, the tutorial's own traffic on them; a hedged
  -- park with Shoeman in the middle of an open lawn; a fenced yard of
  -- wrecks to shoot from behind. The town is a small copy of the city
  -- centre, a grid of three by three blocks (`blocks`, layout.lua): the
  -- four corners are the plots level 5 builds on, the middle row and the
  -- top middle are buildings (the seed puts the hospital in the middle
  -- one, the Jobs building and the shop above it), a park at the bottom.
  -- Everyone arrives on the road under the hospital (map.cx, cy: 0, 320).
  -- `services`: the town's shop, hospital and Handsy Men work as the
  -- city's do (`CityMap:servicesHere`).
  ["tutorial-road"] = {
    title = "Shoeman's Road", kind = "tutorial-road", seed = 401, cols = 24, rows = 44,
    crowd = false, traffic = false, vehicles = false,
  },
  ["tutorial-park"] = {
    title = "Shoeman's Park", kind = "tutorial-park", seed = 402, cols = 44, rows = 44,
    crowd = false, traffic = false, vehicles = false,
  },
  ["tutorial-yard"] = {
    title = "Shoeman's Scrap Yard", kind = "tutorial-yard", seed = 403, cols = 40, rows = 40,
    crowd = false, traffic = false, vehicles = false,
  },
  ["tutorial-city"] = {
    title = "Shoeman's Town", seed = 8, cols = 32, rows = 32, blocks = { "pbp", "bbb", "pgp" },
    crowd = false, traffic = false, vehicles = false, services = true,
  },
  -- The test range (the test-range feature): an open walled field to try
  -- enemies out on, walked, nobody about but what stands on it.
  testrange = {
    title = "The Test Range", seed = 901, cols = 40, rows = 40, empty = true,
    crowd = false, traffic = false, vehicles = false,
  },
}
CityMap.DEFAULT = "city" -- every game starts here
-- The Cyber Feud maps' builder (cyber_feud.lua), for its numbers (the garrisons' sizes on the wiki's pages).
CityMap.cyberFeud = require("src.features.city-map.cyber_feud")

CityMap.map = nil
CityMap.current = nil -- name of the map in `map`
CityMap.home = nil -- the default city, kept as it was while everyone is on another map
CityMap.loaners = {} -- { car, player id, own }: cars lent on a driven map, and what each player had before
CityMap.canvas = nil
local drawnMap, drawnVersion = nil, nil -- the map and map.version the canvas shows

local function generate(name)
  local spec = CityMap.maps[name]
  local map = Layout.generate(spec)
  map.name, map.title, map.loaner, map.issued, map.night = name, spec.title, spec.loaner, spec.issued, spec.night
  return map
end

function CityMap:load()
  self.map = generate(self.DEFAULT)
  self.current = self.DEFAULT
end

--- Back to the default city as generated, once it has grown or been
--- switched. The map table is replaced, so other features read `city.map`
--- when they need it rather than keeping it. No event: this runs between
--- games, when every feature resets itself anyway.
function CityMap:reset()
  self.home, self.loaners = nil, {}
  if self.current ~= self.DEFAULT or #self.map.grown > 0 then
    self.map = generate(self.DEFAULT)
    self.current = self.DEFAULT
  end
end

--- Do the city's services work on the map in play: the shop (and its
--- sales and hires), the hospital, Handsy Men? Always in the default city;
--- on another map only when its spec says `services = true`. What the city
--- keeps (garages, the impound lot, the Jobs board, saved buildings) stays
--- the default city's alone: ask `current == DEFAULT` for those.
function CityMap:servicesHere()
  local spec = self.maps[self.current]
  return self.current == self.DEFAULT or (spec ~= nil and spec.services == true)
end

--- Saved worlds hold off writing the world while we are off the city
--- (docs/persistence.md); players are still saved.
function CityMap:serverWorldSaveHeld()
  return self.current ~= self.DEFAULT
end

--- Take back every car lent on the last map: gone from the world, each
--- player's own car their own again.
local function returnLoaners(self, server)
  for _, l in ipairs(self.loaners) do
    local p = server.players[l.player]
    if p and p.car == l.car then
      p.car = l.own or nil
    end
    if l.own and l.hidOwn then
      l.own.hidden = false -- back in the world, for placePlayers to seat them in
    end
    server:removeVehicle(l.car)
  end
  self.loaners = {}
end

--- Lend `p` a car of the map's `loaner` model at spawn point `s` ({ x, y,
--- angle }): theirs while they are here. Returns it, or nil without one.
local function lend(self, server, p, s)
  local vehicles = Features.byName.vehicles
  local model = vehicles and vehicles.catalog.byKey[self.map.loaner or ""]
  if not model then
    return nil
  end
  local car = vehicles:serverSpawn(server, model, s.x, s.y, s.angle, p.id)
  car.loaner = true
  self.loaners[#self.loaners + 1] = { car = car, player = p.id, own = p.car or false }
  p.car = car
  return car
end

--- A car of the map's `loaner` model for `p` at `spot` ({ x, y, angle }),
--- for car-stations: the one already lent them here if they have one (left
--- where it is, for the caller to bring), else a new one lent there now.
--- Returns it and whether it is new, or nil on a map with no loaner.
function CityMap:serverLend(server, p, spot)
  if not self.map.loaner then
    return nil
  elseif p.car and p.car.loaner and server.vehicles[p.car.id] == p.car then
    return p.car, false
  end
  local car = lend(self, server, p, spot)
  return car, car ~= nil
end

--- Put every player on the map's spawn points, humans first and then in
--- player order, each behind the wheel of their own car, and publish the
--- list for anything else that spawns cars. A car they had borrowed stays
--- where it was.
function CityMap:placePlayers(server)
  returnLoaners(self, server)
  server.spawnPoints = self.map.spawns
  local ids = {}
  for id, p in pairs(server.players) do
    if p.body then
      ids[#ids + 1] = id
    end
  end
  -- Humans first, so a crowd of bots and police can't put two of them on
  -- the same spot when there are more players than spawns.
  table.sort(ids, function(a, b)
    local ba, bb = server.players[a].bot and 1 or 0, server.players[b].bot and 1 or 0
    if ba ~= bb then
      return ba < bb
    end
    return a < b
  end)
  for i, id in ipairs(ids) do
    local s = self.map.spawns[(i - 1) % #self.map.spawns + 1]
    local p = server.players[id]
    server:unseat(p)
    p.body.x, p.body.y, p.body.facing = s.x, s.y, s.angle
    local own = p.car
    if own and not own.kept then -- one in a garage or the impound lot stays there (garage)
      own.x, own.y, own.angle = s.x, s.y, s.angle
      own:stop()
      server:seat(p, own) -- a hidden one too: a parked NPC or a wreck stays out of the world in it
    end
    if self.map.loaner and p.vehicle and self.map.issued and not p.bot then
      -- Everyone drives the map's car here: theirs waits out of the world.
      local mine = p.vehicle
      server:unseat(p)
      local hid = not mine.hidden
      mine.hidden = true
      server:seat(p, lend(self, server, p, s))
      self.loaners[#self.loaners].hidOwn = hid
    elseif self.map.loaner and not p.vehicle and not p.bot then
      server:seat(p, lend(self, server, p, s)) -- a driven map, and theirs is in the garage: one to drive while here
    end
  end
  -- A car whose owner has left the game stays in the world: park it on the
  -- next spawn point so it is not left standing inside something on the new
  -- map, stowed like everyone else's on a map nobody drives on.
  local vids = {}
  for vid, car in pairs(server.vehicles) do
    if car.owner and not server.players[car.owner] and not car.driver then
      vids[#vids + 1] = vid
    end
  end
  table.sort(vids)
  for i, vid in ipairs(vids) do
    local s = self.map.spawns[(#ids + i - 1) % #self.map.spawns + 1]
    local car = server.vehicles[vid]
    car.x, car.y, car.angle = s.x, s.y, s.angle
    car:stop()
    car.stowed = not self.map.vehicles
  end
end

--- Play on map `name` from now on. Returns true if the map changed, false
--- for an unknown name or the map already in play (so a host's own client,
--- which shares this table with its server, can hear the message and do
--- nothing). With `server` (the host), every car is moved to the new map's
--- spawn points before the `mapChanged` event goes out, so features that
--- remember where a car is (weapons' respawn slots) see the new spots.
function CityMap:switchTo(name, server)
  if not self.maps[name] or name == self.current then
    return false
  end
  if self.current == self.DEFAULT then
    self.home = self.map
  end
  if name == self.DEFAULT and self.home then
    self.map, self.home = self.home, nil
  else
    self.map = generate(name)
  end
  self.current = name
  if server then
    self:placePlayers(server)
  end
  Features.call("mapChanged", self.map, server)
  return true
end

--- Add block (bi, bj) to the city as an empty plot ringed by streets.
--- Returns the new block, or nil if it can't go there. Calling it again for
--- a block that is already there is harmless, which matters on the host,
--- where the server and its own client share this map.
function CityMap:grow(bi, bj)
  return Layout.grow(self.map, bi, bj)
end

--- Blocks the city could grow into right now: { bi, bj, from } where
--- `from` is the neighbouring block it would grow from.
function CityMap:growthSites()
  return Layout.growthSites(self.map)
end

function CityMap:blocksPoint(x, y)
  return Collision.blocked(self.map, x, y)
end

--- Where a round or a look stops: every wall, but not water (docs/features.md).
function CityMap:blocksShot(x, y)
  return Collision.blocked(self.map, x, y, true)
end

-- Client ----------------------------------------------------------------

--- Draw the city into its canvas, again whenever it has changed.
function CityMap:redraw()
  if not love.graphics or (drawnMap == self.map and drawnVersion == self.map.version) then
    return
  end
  local started = love.timer.getTime()
  if self.canvas then
    self.canvas:release()
  end
  if self.ground then
    self.ground:release()
    self.ground = nil
  end
  self.canvas = Render.build(self.map)
  -- A map the camera tilts over gets a second canvas without what stands
  -- up (tilt-camera draws that), and the first keeps the roofs it lifts.
  if View.maps[self.current] then
    self.ground = Render.build(self.map, true)
  end
  drawnMap, drawnVersion = self.map, self.map.version
  print(("city-map: %d buildings, %d trees, %d blocks; canvas built in %.2fs"):format(
    #self.map.buildings, #self.map.trees, #self.map.blocks, love.timer.getTime() - started))
end

function CityMap:enterGame()
  self:redraw()
end

function CityMap:exitGame()
  self:reset()
end

-- Not in drawBelowCars: the camera transform is applied there.
function CityMap:update()
  self:redraw()
end

function CityMap:drawBelowCars(_client, camera)
  if self.canvas then
    Render.draw(self.map, View.tilted() and self.ground or self.canvas)
    Render.drawFountains(self.map, love.timer.getTime(), camera)
  end
end

local TRUNK = { 0.36, 0.26, 0.17 }
local TREE_HEIGHT = 30 -- px from the ground to the crown, tilted
local LOW, HIGH = 70, 230 -- px, the lowest and the tallest building, tilted
local roofQuads = setmetatable({}, { __mode = "k" }) -- building -> { canvas, quad }

--- The same number in 0..1 for `i` every time.
local function hash(i)
  local v = math.sin(i * 12.9898 + 78.233) * 43758.5453
  return v - math.floor(v)
end

--- The roof another feature puts on building `b` (the hospital, the Jobs
--- building, the shop, the gym: the `dressBuilding` convention), or nil.
local function dressing(client, b)
  for _, f in ipairs(Features.list) do
    local fn = f.dressBuilding and f:dressBuilding(client, b)
    if fn then
      return fn
    end
  end
  return nil
end

--- What stands up on this map, for a tilted camera (tilt-camera's
--- `standing` convention): every building, as tall as its number says,
--- wearing the roof the canvas already has for it (or the one a feature
--- dresses it in), and every tree on its trunk. Only on a map the view
--- tilts over.
function CityMap:standing(client, add)
  local map, canvas = self.map, self.canvas
  if not (canvas and self.ground and View.maps[self.current]) then
    return
  end
  for i, b in ipairs(map.buildings) do
    local q = roofQuads[b]
    if not q or q.canvas ~= canvas then
      q = { canvas = canvas, quad = love.graphics.newQuad((b.x - map.left) / 2, (b.y - map.top) / 2, b.w / 2,
        b.h / 2, canvas:getDimensions()) }
      roofQuads[b] = q
    end
    add({
      x = b.x, y = b.y, w = b.w, h = b.h,
      height = math.floor(LOW + (HIGH - LOW) * hash(i) ^ 1.5),
      color = b.color,
      windows = true,
      roof = dressing(client, b) or function()
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(canvas, q.quad, b.x, b.y, 0, 2, 2)
      end,
    })
  end
  for _, t in ipairs(map.trees) do
    add({
      x = t.x - 3, y = t.y - 3, w = 6, h = 6,
      height = TREE_HEIGHT,
      color = TRUNK,
      sortY = t.y + (t.r or 24),
      roof = function()
        Render.treeTop(t)
      end,
    })
  end
end

--- What lies past the map's edges inside (left, top, right, bottom), world
--- px, on a map that draws that itself (the Borderline maps); the
--- surroundings feature asks, under the canvas.
function CityMap:drawPastEdges(left, top, right, bottom)
  if self.map and self.map.tiles then
    Render.drawPastEdges(self.map, left, top, right, bottom)
  end
end

--- The map's fires (City 17's), flames and smoke over everything on the
--- ground; whatever else it draws over the cars (Shoeman's Road's tunnel roofs).
function CityMap:drawAboveCars(_client, camera)
  if self.map and self.map.fires then
    Fires.draw(self.map, camera, love.timer.getTime())
  end
  if self.map then
    Render.drawAbove(self.map)
  end
end

-- Server ----------------------------------------------------------------

--- Every game starts on the default map with every car on its central road.
function CityMap:serverStart(server)
  self:reset()
  self:placePlayers(server)
end

--- Keep pedestrians out of solids; bounce their heading off the wall.
local function collidePedestrians(map)
  local peds = Features.byName.pedestrians
  local crowd = peds and peds.crowd
  if not crowd then
    return
  end
  local r = 6
  for i = 1, crowd.n do
    local p = crowd.peds[i]
    local x, y, nx, ny = Collision.resolveCircle(map, p.x, p.y, r)
    if nx then
      p.x, p.y = x, y
      local len = math.sqrt(nx * nx + ny * ny)
      if len > 0 then
        nx, ny = nx / len, ny / len
        local dot = p.hx * nx + p.hy * ny
        if dot < 0 then
          p.hx, p.hy = p.hx - 2 * dot * nx, p.hy - 2 * dot * ny
          p.heading = math.atan2(p.hy, p.hx)
        end
      end
    end
  end
end

--- My own car, driven ahead of the server (src/net/predict.lua): the same
--- walls stop it here as they do there.
function CityMap:predictCar(_client, car, dt)
  if self.map and dt > 0 then
    Collision.resolveCar(self.map, car, dt)
  end
end

function CityMap:serverStep(server, dt)
  for _, car in pairs(server.vehicles) do
    if not car.hidden then
      local hit, impact, slide = Collision.resolveCar(self.map, car, dt)
      if impact > 0 then
        Features.call("serverCarImpact", server, car, impact, car.x, car.y, "wall")
      end
      if hit then
        Features.call("serverCarScrape", server, car, slide, car.x, car.y)
      end
    end
  end
  collidePedestrians(self.map)
  self.fireCheck = self.fireCheck or {}
  Fires.step(self.map, server, dt, self.fireCheck)
end

--- Is (x, y) somewhere nobody can get to: inside something solid, in the
--- lava (`map.lows`: Eternal Mood's, which you can walk into but nothing
--- should turn up in), or in one of the map's `offLimits` ({ x, y, w, h }:
--- City 17's track, behind the train)? Pedestrians ask it
--- (`CityMap:outOfReach`) before spawning one.
local function outOfReach(map, x, y)
  if Collision.blocked(map, x, y) then
    return true
  end
  for _, o in ipairs(map.lows or {}) do
    if x >= o.x and x <= o.x + o.w and y >= o.y and y <= o.y + o.h then
      return true
    end
  end
  for _, o in ipairs(map.offLimits or {}) do
    if x >= o.x and x < o.x + o.w and y >= o.y and y < o.y + o.h then
      return true
    end
  end
  return false
end

function CityMap:outOfReach(x, y)
  return self.map ~= nil and outOfReach(self.map, x, y)
end

--- Centre of a random road tile (or any tile of an open field) somebody
--- can get to, optionally within `maxDist` of (nearX, nearY). A map with
--- little road (City 17) needs a good few tries; one with none at all names
--- the tiles that count instead (`map.openKinds`: the Citadel's catwalks).
--- `kinds`, when given, are the only tiles that count (pickups pass
--- `map.pickupKinds`: Shoeman's Road keeps them off its traffic).
--- Other features reach this via Features.byName["city-map"].
function CityMap:randomRoadPoint(nearX, nearY, maxDist, kinds)
  local map = self.map
  for _ = 1, 300 do
    local c = love.math.random(map.c0, map.c1)
    local r = love.math.random(map.r0, map.r1)
    local kind = map.tiles[c] and map.tiles[c][r]
    local counts
    if kinds then
      counts = kind and kinds[kind]
    else
      counts = kind == "road" or kind == "ground" or (kind and map.openKinds and map.openKinds[kind])
    end
    if counts then
      local x, y = map.x0 + (c + 0.5) * Layout.TILE, map.y0 + (r + 0.5) * Layout.TILE
      local near = not nearX or (x - nearX) ^ 2 + (y - nearY) ^ 2 <= maxDist * maxDist
      if near and not outOfReach(map, x, y) then
        return x, y
      end
    end
  end
  return nil
end

--- For tests and other features.
function CityMap.layout()
  return CityMap.map
end

return CityMap
