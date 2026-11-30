-- Borderline: the long walk to Maximum Maximilian Max's bunker on Pandoria
-- (docs/borderline.md). Its quests (quests' "borderline" and the seven
-- after it) take everyone over eight maps, city-map's `wreck`, `landing`,
-- `pit`, `prosperity`, `refinery`, `assembly`, `cuts` and `bunker`, all on
-- foot.
--
-- The first player to walk up to the map's way on (`map.exitX`,
-- `map.exitY`) finishes a level, and its EXIT star leads on to the next
-- level (quests' `next`), or home from the Bunker. Hyperbole's robots hold
-- the way (army.lua, from the map's `army`). Maximum Maximilian Max and YAP-TP tell
-- the story as it goes (tale.lua: Max's intro screen, the banners, their
-- lines over the comms, the objective line). The maps' moving parts (the
-- cranes, the beacons) are works.lua's, their themes music.lua's; a chevron
-- hangs over what the objective line is after (marker.lua). The bosses come
-- later.
--
-- A level with terminals (the Frozen Wreck's) keeps its way on shut until
-- they are hacked (the terminals feature); hacking one sets off an alarm
-- the army near it hears, and shuts down the hauler dock it runs, and
-- Max or Yappy may have something to say about it (a beat named after its
-- lock). The Refinery's lower its bridges, one run after the next
-- (bridges.lua draws them coming down). The Assembly Line's Fabricators
-- (fabricators.lua) build haulers until both are shot down, which opens
-- the stairs; its belts carry whoever stands on them (belts.lua). On
-- Thousand Papercuts the army comes up the road behind you and Max's
-- barrage creeps after you (pursuit.lua), until the hold at the door. On
-- the Bunker the way on waits for every one of its rim cannons (the
-- army's CAN, can_brain.lua) to be shot down. A level
-- with a hold (Liar's Landing's ferry lift) keeps it shut until players
-- have stood on the spot long enough for Yappy's hack, waves coming in as
-- it goes (hold.lua). A level with a boss (boss_list.lua: the Frozen Wreck's
-- Knuckle Scrapper, scrapper.lua; the Bragium Pit's Wilbur, wilbur.lua; the
-- Refinery's Smelter, smelter.lua) keeps it shut until the boss is down.

local Features = require("src.features")
local UI = require("src.ui")
local Army = require("src.features.borderline.army")
local Tale = require("src.features.borderline.tale")
local Works = require("src.features.borderline.works")
local Music = require("src.features.borderline.music")
local Marker = require("src.features.borderline.marker")
local Hold = require("src.features.borderline.hold")
local BossList = require("src.features.borderline.boss_list")
local Screens = require("src.features.borderline.screens")
local Bridges = require("src.features.borderline.bridges")
local Belts = require("src.features.borderline.belts")
local Fabricators = require("src.features.borderline.fabricators")
local Pursuit = require("src.features.borderline.pursuit")
local Wiki = require("src.features.borderline.wiki")
local Terminals = require("src.features.terminals")

local Borderline = {
  name = "borderline",
  questId = "borderline", -- quests' `boss` on every level of the line
}

-- Tuning ------------------------------------------------------------------
Borderline.reach = 160 -- px from the way on that finishes a level

local level = nil -- on the host: { quest = id, done = bool } while a level is being played

local function cityMap()
  local city = Features.byName["city-map"]
  return city and city.map
end

--- What the objective line is after on this screen, while it is up: none
--- under Max's screen or off the line's levels (marker.lua).
local function objectives()
  local map = cityMap()
  if not Tale.onLevel(map) or Tale.blurring(map) then
    return {}
  end
  local quests = Features.byName.quests
  local boss, bx, by = Tale.bossObjective(map)
  if boss == "fight" then
    return {} -- his bar says where he is
  elseif boss == "card" or (boss == "pad" and #Terminals.waiting() == 0) then -- (the terminals before the pad)
    return { { x = bx, y = by } }
  end
  local screens = Screens.remaining(map)
  if #screens > 0 then -- Max's screens before the north gate
    return screens
  end
  local fabricators = Fabricators.remaining(map)
  if #fabricators > 0 then -- the Fabricators before the Foreman's floor
    return fabricators
  end
  local cannons = Army.shownWhere("CAN")
  if #cannons > 0 then -- the Bunker's rim cannons before the eye's hatch
    return cannons
  end
  return Marker.objectives(map, quests ~= nil and quests.done ~= nil and quests.done == quests.active)
end

function Borderline:load()
  Army.load()
  BossList.call("load")
  Screens.load()
  Fabricators.load()
end

function Borderline:serverStart()
  level = nil
end

function Borderline:serverQuestStarted(server, quest)
  if quest.boss == self.questId then
    level = { quest = quest.id, done = false }
    Army.serverStart(server, cityMap())
    Terminals.serverOpen(cityMap(), Army.nav(), Army.serverAlarm)
    Hold.serverStart(cityMap())
    BossList.call("serverStart", cityMap())
    Screens.serverStart(server, cityMap())
    Fabricators.serverStart(server, cityMap())
    Pursuit.serverStart(cityMap())
    Tale.serverStart(cityMap())
  end
end

--- The army on a map that isn't one of the line's (the test range): `map.army`, without the story.
function Borderline:serverStartArmy(server, map)
  Army.serverStart(server, map)
end

function Borderline:serverQuestEnded(server, quest)
  if quest.boss == self.questId then
    level = nil
    Army.serverStop(server)
    Terminals.serverClose()
    Hold.serverStop()
    BossList.call("serverStop")
    Screens.serverStop()
    Fabricators.serverStop()
    Pursuit.serverStop()
    Tale.serverStop()
  end
end

--- Leaving the map ends the level whatever the reason; the next quest
--- (if there is one) starts its own.
function Borderline:mapChanged(_map, server)
  if server then
    level = nil
    Army.serverStop(server)
    Hold.serverStop()
    BossList.call("serverStop")
    Screens.serverStop()
    Fabricators.serverStop()
    Pursuit.serverStop()
    Tale.serverStop()
  end
  Army.clear()
  Hold.clear()
  BossList.call("clear")
  Screens.clear()
  Fabricators.clear()
end

function Borderline:serverPlayerJoined(server, player)
  Hold.serverPlayerJoined(server, player)
  BossList.call("serverPlayerJoined", server, player)
  Screens.serverPlayerJoined(server, player)
  Fabricators.serverPlayerJoined(server, player)
end

--- The launch's --boss (src/launch.lua): straight to the level's boss coming
--- in (each boss's `serverSkipTo`: the Knuckle Scrapper building itself,
--- Wilbur coming down, the Smelter climbing out).
function Borderline:serverSkipToBoss(server, quest, player)
  if not (level and quest.boss == self.questId) then
    return false
  end
  local function beat(what)
    Tale.serverBeat(server, what)
  end
  return BossList.first("serverSkipTo", server, player, beat) or false
end

--- A terminal hacked (the terminals feature): the dock it runs shuts down,
--- and the story's beat named after its lock, if it has one, plays (the
--- Refinery's bridges: one terminal each, so done is open).
function Borderline:serverTerminalDone(server, terminal, player)
  if level and terminal.dock then
    Army.serverShutDock(server, terminal.dock, player and player.id)
  end
  if level then
    Tale.serverBeat(server, terminal.lock)
  end
end

function Borderline:serverShotAt(server, x, y, radius, by, angle, damage, dtype)
  local function beat(what)
    Tale.serverBeat(server, what)
  end
  local hit = Screens.serverShotAt(server, x, y, radius, by, damage, beat)
    or Fabricators.serverShotAt(server, x, y, radius, by, damage, beat)
  if hit then
    return hit
  end
  return Army.serverShotAt(server, x, y, radius, by, angle, damage, dtype)
end

--- The wiki's soundtracks (tools/wiki, docs/wiki.md): each map's theme (music.lua plays them), its intro once,
--- then the loop.
function Borderline:wikiMusic(add)
  local function theme(map, quest, name, about)
    local Theme = require("src.features.borderline.theme_" .. map)
    add({
      id = map,
      name = name,
      quest = quest,
      about = about,
      render = Theme.render,
      intro = Theme.renderIntro,
      duration = Theme.duration(),
    })
  end
  theme("wreck", "borderline", "The Frozen Wreck", "Freight-yard thrash, a train at full tilt: a galloping riff, a "
    .. "twangy slide lead and anvils on the backbeat. The intro is the rails, faster and faster, and a horn.")
  theme("landing", "borderline-landing", "Liar's Landing", "Shanty metal at dusk: a sailors' song swaying in 6/8 on "
    .. "chugging guitars and a squeezebox. The intro is the harbour: ice, a bell buoy, the foghorn.")
  theme("pit", "borderline-pit", "The Bragium Pit", "Slow, drop-tuned groove metal with the Bragium ringing like glass "
    .. "over it. The intro is a blast: the siren, three beeps and the charge going off.")
  theme("prosperity", "borderline-prosperity", "Prosperity", "Max's own anthem: big, bright, cheesy arena rock, brass "
    .. "fanfares and a crowd roaring. The intro is the PA's chime and jingle.")
  theme("refinery", "borderline-refinery", "The Refinery", "Mechanical industrial metal, every riff locked to the "
    .. "machines and forge hammers on the beat. The intro is a steam whistle and the furnace catching.")
  theme("assembly", "borderline-assembly", "The Assembly Line", "The fastest of them all: frantic thrash with the "
    .. "line's machines in the beat. The intro is the klaxon, a robot voice counting in and a rivet gun.")
  theme("cuts", "borderline-cuts", "Thousand Papercuts", "Speed metal that never lets up, climbing a key every "
    .. "section the way you climb the road. The intro is an air-raid siren, a clock and a heartbeat.")
  theme("bunker", "borderline-bunker", "The Bunker", "The final-boss epic: a choir and a church organ under heavy "
    .. "riffs, war drums, a hero's tune and a last-stand solo. The intro is a bell tolling as the organ swells.")
end

--- The wiki's pages on the line's enemies (tools/wiki, docs/wiki.md): the army's, the bosses', Max's screens',
--- the Fabricators'.
function Borderline:wikiEnemies(add)
  Wiki.wikiEnemies(add)
  BossList.call("wikiEnemies", add)
  Screens.wikiEnemies(add)
  Fabricators.wikiEnemies(add)
end

--- Every enemy of the level in the world right now, for the audit (tools/audit).
function Borderline:serverEnemies(server, add)
  Army.serverEnemies(server, add)
  Screens.serverEnemies(add)
  Fabricators.serverEnemies(add)
end

function Borderline:serverFreezeArea(_server, x, y, radius, seconds)
  Army.serverFreezeArea(x, y, radius, seconds)
end

--- The `floorDrift` convention (on-foot's step): the Assembly Line's belts carry walkers.
function Borderline:floorDrift(drift, x, y)
  return drift or Belts.drift(cityMap(), x, y)
end

--- The Bunker's rim cannons (the army's CANs): Max has something to say
--- when the first goes down ("cannon") and at half ("cannons"); the last
--- one down opens the eye's hatch (the lock "rim"), and "open" follows.
local function rimCannons(server)
  local left = Army.serverCount("CAN")
  if not level.cannons then
    level.cannons, level.cannonsAt = left, left -- (none on most maps: nothing to do)
    return
  end
  if left >= level.cannons or level.cannonsAt == 0 then
    return
  end
  if level.cannons == level.cannonsAt then
    Tale.serverBeat(server, "cannon")
  end
  if left <= level.cannonsAt / 2 and level.cannons > level.cannonsAt / 2 then
    Tale.serverBeat(server, "cannons")
  end
  level.cannons = left
  if left == 0 then
    Terminals.serverUnlock(server, "rim")
  end
end

function Borderline:serverStep(server, dt)
  Army.serverStep(server, dt)
  Belts.serverCarry(cityMap(), Army.serverWalkers(), dt) -- the belts carry the robots on them too
  Fabricators.serverStep(server, dt)
  if not level or level.done then
    return
  end
  local map = cityMap()
  Tale.serverStep(server, map, Army.alerted(), dt)
  Hold.serverStep(server, dt, function(what)
    Tale.serverBeat(server, what)
  end, function(who, category)
    Tale.serverChat(server, who, category)
  end, function(codes, x, y, toX, toY)
    Army.serverWave(server, codes, x, y, toX, toY)
  end)
  BossList.call("serverStep", server, dt, function(what)
    Tale.serverBeat(server, what)
  end)
  Pursuit.serverStep(server, dt, function(what)
    Tale.serverBeat(server, what)
  end)
  rimCannons(server)
  local locked = Terminals.serverLocked()
  if level.locked and not locked then -- the last terminal hacked: the way on's lock is open
    Tale.serverBeat(server, "open")
  end
  level.locked = locked
  local quests = Features.byName.quests
  if not (quests and map and map.exitX) or locked or Hold.serverLocked() or BossList.first("serverLocked")
    or not quests:serverArrivedAt(server, map.exitX, map.exitY, self.reach) then
    return
  end
  level.done = true
  Tale.serverBeat(server, "end")
  quests:serverComplete(server, level.quest, map.exitX, map.exitY)
end

function Borderline:serverKill(server, kill)
  Tale.serverKill(server, kill)
end

function Borderline:questStarted(_client, quest)
  if quest.boss == self.questId then
    Tale.questStarted(quest)
    Hold.clear()
    BossList.call("clear")
  end
end

function Borderline:questEnded(_client, quest)
  if quest.boss == self.questId then
    Tale.clear()
    Hold.clear()
    BossList.call("clear")
    Music.stop()
  end
end

function Borderline:exitGame()
  Tale.clear()
  Hold.clear()
  BossList.call("clear")
  Screens.clear()
  Fabricators.clear()
  Army.clear()
  Music.stop()
end

function Borderline:update(dt, client)
  Army.update(dt, client)
  Works.update(dt)
  Bridges.update(dt)
  local y = nil
  if client then
    y = select(2, client:myPose())
  end
  local map = cityMap()
  Tale.update(dt, map, y)
  Music.update(map, Tale.onLevel(map), Tale.blurring(map))
  Marker.update(dt)
  Hold.update(dt)
  BossList.call("update", dt)
  Screens.update(dt)
  Fabricators.update(dt)
end

--- Any key takes Max's intro screen down.
function Borderline:keypressed()
  Tale.keypressed()
end

--- Max's intro screen softens the world behind it.
function Borderline:worldBlur()
  return Tale.blurring(cityMap()) and 1 or 0
end

--- Max's intro screen goes over every HUD piece.
function Borderline:drawScreen()
  Tale.drawScreen(cityMap())
end

function Borderline:drawHUD(client)
  local quests = Features.byName.quests
  local done = quests ~= nil and quests.done ~= nil and quests.done == quests.active
  local x, y = client:myPose()
  Tale.drawHUD(cityMap(), done, x, y)
end

function Borderline:drawBelowCars()
  local map = cityMap()
  if map then
    Works.drawBelowCars(map)
    Bridges.drawBelowCars(map)
  end
  if Tale.onLevel(map) then
    Hold.drawBelowCars(map)
    BossList.call("drawBelowCars")
  end
  Army.drawBelowCars()
end

function Borderline:drawAboveCars()
  Army.drawAboveCars()
  local map = cityMap()
  if map then
    Works.drawAboveCars(map)
  end
  BossList.call("drawAboveCars")
  Screens.drawAboveCars(map)
  Fabricators.drawAboveCars(map)
  Marker.draw(objectives())
end

--- Tower cranes on another feature's building site (the Colosseum's),
--- drawn and swung by works.lua the same as the Bragium Pit's: `cranes` is
--- a list like `map.cranes`. Their shadows when `below` (under the cars),
--- else the cranes themselves (over everyone).
function Borderline:drawSiteCranes(cranes, below)
  local site = { cranes = cranes }
  if below then
    Works.drawBelowCars(site)
  else
    Works.drawAboveCars(site)
  end
end

function Borderline:drawNightLights(_client, _camera, glow)
  local map = cityMap()
  if map then
    Works.drawNightLights(map, glow)
    Bridges.drawNightLights(map, glow)
    Screens.drawNightLights(map, glow)
    Fabricators.drawNightLights(map, glow)
  end
  Marker.drawNightLights(objectives(), glow)
end

--- The map's areas on the minimap and the big map (`w` px wide): a dashed
--- line where one meets the next, each one's name in it, the one I am in
--- tinted gold.
local function drawAreas(client, map, toMap, w)
  local _, myY = client:myPose()
  local font = w > 300 and UI.fonts.body or UI.fonts.small
  love.graphics.setFont(font)
  for _, z in ipairs(map.zones or {}) do
    local x0, y0 = toMap(z.x0, z.y0)
    local x1, y1 = toMap(z.x1, z.y1)
    local mine = myY and myY >= z.y0 and myY < z.y1
    if mine then
      love.graphics.setColor(1, 0.84, 0.32, 0.12)
      love.graphics.rectangle("fill", x0, y0, x1 - x0, y1 - y0)
    end
    if z.y0 > map.top then
      love.graphics.setColor(1, 1, 1, 0.6)
      for x = x0, x1, 10 do
        love.graphics.rectangle("fill", x, y0 - 0.5, 6, 1.5)
      end
    end
    local name = z.name:upper()
    love.graphics.setColor(0, 0, 0, 0.75)
    love.graphics.print(name, x0 + 5, y0 + 4)
    if mine then
      love.graphics.setColor(1, 0.84, 0.32)
    else
      love.graphics.setColor(1, 1, 1, 0.85)
    end
    love.graphics.print(name, x0 + 4, y0 + 3)
  end
  love.graphics.setColor(1, 1, 1)
end

--- On the minimap and the big map: the map's areas, and the marker's ring
--- round each objective.
function Borderline:drawOnMinimap(client, toMap, w)
  local map = cityMap()
  if Tale.onLevel(map) then
    drawAreas(client, map, toMap, w)
  end
  Bridges.drawOnMinimap(map, toMap)
  Marker.drawOnMinimap(objectives(), toMap)
end

function Borderline:footstepWalkers()
  return Army.walkers()
end

Borderline.clientMessages = {}
for _, part in ipairs({ Army, Tale, Hold, Screens, Fabricators, unpack(BossList) }) do
  for kind, handler in pairs(part.clientMessages) do
    Borderline.clientMessages[kind] = handler
  end
end

--- For tests: the level under way on the host.
function Borderline.server()
  return level
end

return Borderline
