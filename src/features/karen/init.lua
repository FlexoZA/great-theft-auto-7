-- Crazy Karen: the first boss. She stands in the turning circle of her
-- cul-de-sac screaming about nothing, and when anyone comes near she charges
-- them and slaps whatever she reaches, car or walker. She is big, she is
-- slow, and she takes a great many bullets; ram her with a car and she gets
-- hurt, but so does the car, and it bounces off (her street is a walking
-- map, so that takes a car that got there some other way). When she finally
-- goes down she spills a pile of koins, far more than anything else drops,
-- and the quest is done.
--
-- What she does is her brain's (brain.lua): rant, charge and slap,
-- scream, stomp back to her turning circle when nobody is about, and when
-- badly hurt march off to a medkit (the bosses' standard, bosses/heal.lua).
--
-- She has stamina like every boss (bosses/stamina.lua): charging spends it
-- and standing, walking or slapping lets it come back. Run her dry and she
-- is winded: she can only walk, slower than anyone sprinting, and has no
-- breath for a scream until a good part of it is back. Sprint away while
-- she puffs.
--
-- She also screams. Every so often she plants her feet and draws breath at
-- whoever is nearest: a ring on the ground shows where the scream will
-- land, and a moment later it does. Anyone caught inside is hurt and their
-- screen swims for a few seconds (the `worldBlur` hook), so a scream is
-- something to step out of, not stand in.
--
-- She is not alone: while she stands, her simps turn up (simps.lua), up to
-- five at a time for one player and five more for each other human (like
-- her health: bosses/init.lua), each with a name that starts "Simpin". They run at the
-- nearest player and punch; two pistol rounds drop one. Once she is down
-- no more arrive, and the ones left keep swinging until they are dealt with.
--
-- She remembers. Every time the job is finished in this world (quests'
-- clears) she comes back angrier, like every boss (`Bosses.rage`): more
-- health, harder slaps and screams, and a bigger gang. Down, she drops an
-- uzi (a won gun: picking it up unlocks it in the shop) and a freeze for
-- every player. The first time they are always common ones; the more often
-- she has been beaten, the better the odds of an uncommon, rare or legendary
-- one (`Bosses.dropTier`).
--
-- The quests feature brings everyone to her street and raises
-- `serverQuestStarted` / `questStarted` for the quest whose `boss` is
-- "karen": the host spawns her then, and every client puts up the title
-- screen (her face, the quest's name, whatever she is complaining about)
-- and starts her theme. Both go away when the group leaves.
--
-- The host owns her: where she is, what she is doing, how much is left of
-- her. Clients hear about it at 15 Hz and draw her, her rants and the boss
-- bar. Bullets reach her through the `serverShotAt` convention.
--
-- Messages
--   server -> all  KRN_SPAWN <x> <y> <hp> <max>                    she is here (also to anyone joining)
--   server -> all  KRN_STATE <tick> <x> <y> <facing> <hp> <charging> <stamina> <winded>  (unreliable, 15 Hz)
--   server -> all  KRN_SAY   <lineIndex>                          a rant, for the speech bubble
--   server -> all  KRN_DOWN  <x> <y> <angle> <playerId>            she went down (0 = nobody's kill)
--   server -> all  KRN_GONE                                       she left with the map
--   server -> all  KRN_SCREAM_AIM <x> <y> <radius> <delay>          she is drawing breath: it lands here
--   server -> all  KRN_SCREAM <x> <y> <radius> [<playerId>]...      it landed; these were caught in it
--   server -> all  KRN_SIMP  <id> <name>                           a simp arrived (also to anyone joining)
--   server -> all  KRN_SIMPS <tick> [<id> <x> <y> <facing> <hp> <swing>]...  (unreliable, 15 Hz; empty = all gone)
--   server -> all  KRN_SIMP_DOWN <id> <x> <y> <angle> <playerId> <cause>   one went down (0 = nobody's kill;
--                  cause: the damage type)

local Protocol = require("src.net.protocol")
local Drawn = require("src.features.drawn")
local Body = require("src.body")
local Features = require("src.features")
local Corpses = require("src.features.corpses")
local Audio = require("src.audio")
local Video = require("src.video")
local UI = require("src.ui")
local Car = require("src.car")
local KarenFace = require("src.features.karen.face")
local Theme = require("src.features.karen.theme")
local Simps = require("src.features.karen.simps")
local Sounds = require("src.features.karen.sounds")
local Brain = require("src.features.karen.brain")
local Nav = require("src.features.d-day.nav")
local Bosses = require("src.features.bosses")
local Stamina = require("src.features.bosses.stamina")
local BossBar = require("src.features.bosses.bar")
local Tiers = require("src.features.tiers")

local Karen = {
  name = "karen",
  priority = 970, -- the title screen goes over every other HUD (upgrades is 960)
}

-- Tuning ------------------------------------------------------------------
Karen.maxHealth = 1500 -- seventy-five pistol rounds, for one player (more humans, more: bosses/init.lua)
Karen.radius = 24 -- px; three pedestrians wide
Karen.chargeSpeed = 165 -- px/s once she has seen you, while she has the breath
Karen.walkSpeed = 55 -- px/s winded: a stroll, and anyone sprinting (170) leaves her behind
Karen.breath = { -- her stamina (bosses/stamina.lua has the rule and the defaults)
  drain = 16, -- per second charging (~6 s flat out; more puff than a player's 4.5 s)
  regen = 14, -- per second otherwise (a player's is 9)
  recovered = 50, -- back before a winded Karen charges again (~4.5 s of walking it off)
  breath = 50, -- in her before she draws a scream: none while winded or nearly so
}
Karen.screamStamina = 20 -- what a scream costs her
Karen.aggroRange = 650 -- px; she notices anyone inside this
Karen.slapReach = 24 -- px past her body a slap lands
Karen.slapDamage = 15
Karen.slapInterval = 1.3 -- seconds between slaps
Karen.bulletDamage = 20 -- what one round takes off her (matches the pistol)
Karen.ramScale = 0.14 -- hp she loses per px/s of a car that hits her
Karen.ramMinSpeed = 60 -- px/s; slower than this a car just nudges her
Karen.ramDamageToCar = 12 -- hp the car loses hitting her
Karen.drops = 30 -- koins she spills when she goes down (a pedestrian drops one, an officer three)
Karen.introTime = 9 -- seconds the title screen stays up unless a key is pressed
Karen.sayTime = 3.2 -- seconds a rant hangs over her head
Karen.screamEvery = 8 -- seconds between screams
Karen.screamRange = 520 -- px; she screams at anyone this close
Karen.screamDelay = 1.2 -- seconds the ring shows before the scream lands
Karen.screamRadius = 120 -- px; the area it lands on
Karen.screamDamage = 20
Karen.screamBlur = 3 -- seconds the screen swims for anyone caught

-- Her drop: one uzi and one freeze for every player, their tiers better the
-- more often she has been beaten (Bosses.dropTier).
Karen.uzi = "gun-uzi"
Karen.freeze = "ability-freeze"
Karen.dropGap = 24 -- px either side of the middle the uzi and the freeze lie

-- What she is on about. None of it makes any sense; that is the point.
Karen.lines = {
  "The moon was FAR too bright last night and NOBODY warned me!",
  "I ordered a Tuesday and this is CLEARLY a Wednesday. I want a refund.",
  "Your clouds keep looking at me. Make them stop.",
  "I have been waiting for the number 7 bus since 1998. Unacceptable.",
  "Why does the grass have a smell? Who approved that?",
  "My sandwich had TWO corners. TWO. Get me your manager.",
  "This road has entirely too much road in it.",
  "The number 4 is far too close to 5 and I will not be quiet about it.",
  "Somebody put Wednesday in my Tuesday AGAIN.",
  "I demand to speak to whoever is in charge of the wind.",
}
Karen.TALK = #Karen.lines -- the rants; the ones after them are for a medkit
for _, line in ipairs({
  "This bandage is the WRONG shade of beige.",
  "I'll be leaving a one-star review for this medkit.",
  "Where's the manager of this first aid kit?!",
  "I'm not hurt. I'm OFFENDED. There's a difference.",
}) do
  Karen.lines[#Karen.lines + 1] = line
end

local SYNC_EVERY = 2 -- server ticks between KRN_STATE and KRN_SIMPS packets
local SIMP_COLOR = { 0.45, 0.50, 0.62 } -- the hoodie
local SIMP_SKIN = { 0.90, 0.76, 0.62 }
local SMOOTHING = 10 -- per second, the crowd's easing
local SNAP = 150 -- px; a jump this big is a spawn, not a step
local BODY_COLOR = { 0.93, 0.35, 0.60 } -- the top
local SPOT_COLOR = { 0.35, 0.18, 0.10 } -- leopard print
local HAIR_COLOR = { 0.95, 0.82, 0.45 }
local SKIN_COLOR = { 0.95, 0.80, 0.68 }
local BAG_COLOR = { 0.55, 0.12, 0.30 }
-- Karen as the core's person (src/body.lua), drawn her size; the spots,
-- her bob, sunglasses and handbag go over it.
local KAREN_LOOK = { shirt = BODY_COLOR, pants = { 0.2, 0.18, 0.26 }, skin = SKIN_COLOR, hair = HAIR_COLOR }
local SPOTS = { -- leopard print, in the person's units: across the shoulders, away from her head
  { 1.5, -6.5 }, { -1.5, -5.2 }, { 2.3, 5.8 }, { -1.2, 6.8 }, { 0.2, -7.8 }, { -2.4, 4.6 }, { 2.8, -4.8 }, { 0.5, 7.9 },
}

local function fmt(v)
  return ("%.1f"):format(v)
end

local function cityMap()
  local city = Features.byName["city-map"]
  return city, city and city.map
end

-- Server --------------------------------------------------------------------

local sv = nil -- { boss = { x, y, facing, hp, max, ... } or nil, syncIn }

function Karen:serverStart()
  sv = { boss = nil, syncIn = 0, simps = Simps.new(), simpsOut = 0 }
end

--- Send the gang home: nothing left to draw on any screen.
function Karen:clearSimps(server)
  sv.simps:clear()
  sv.simps.spawnIn = Simps.FIRST_AFTER
  server:broadcast(Protocol.encode("KRN_SIMPS", server.tick))
  sv.simpsOut = 0
end

--- The Colosseum's waves (colosseum/waves.lua): `count` simps turn up
--- round (x, y), Karen or no Karen, and go for whoever is nearest however
--- far off (`kind` "simp"); or Karen herself stands there (`kind` "karen"),
--- the fight as on her street, her gang turning up while she stands.
--- Returns how many came (a spot may be walled in).
function Karen:serverArenaSend(server, kind, count, x, y)
  if sv and kind == "karen" then
    self:spawnBoss(server, x, y)
    return 1
  end
  if not (sv and kind == "simp") then
    return 0
  end
  local came = 0
  for _ = 1, count do
    local sx, sy = Simps.spawnSpot(x, y)
    if sx then
      local s = sv.simps:spawn(sx, sy)
      s.sight = math.huge
      server:broadcast(Protocol.encode("KRN_SIMP", s.id, s.name))
      came = came + 1
    end
  end
  return came
end

--- How many are still up (the waves' other call): the simps out, and
--- Karen with them while she stands.
function Karen:serverArenaLeft(_server, kind)
  if not sv then
    return 0
  end
  if kind == "karen" then
    return (sv.boss and 1 or 0) + sv.simps.n
  end
  return kind == "simp" and sv.simps.n or 0
end

--- One simp down: his body on every screen (gibs under a car or in a
--- blast; the corpses feature), sometimes something to pick up, and the
--- other features price it (money drops a koin, the same as a pedestrian).
--- `kill.cause` is the damage type, a car's "impact" when not given.
function Karen:simpDown(server, kill)
  server:broadcast(Protocol.encode("KRN_SIMP_DOWN", kill.id, fmt(kill.x), fmt(kill.y), ("%.3f"):format(kill.angle),
    kill.by or 0, kill.cause or "impact"))
  local pickups = Features.byName.pickups
  if pickups and pickups.serverDropEnemy then
    pickups:serverDropEnemy(server, kill.x, kill.y) -- maybe something to pick up (the odds are pickups')
  end
  Features.call("serverKill", server, { kind = "pedestrian", x = kill.x, y = kill.y, by = kill.by })
end

function Karen:spawnBoss(server, x, y)
  local hp = Bosses.health(self.maxHealth, server)
  local _, map = cityMap()
  sv.boss = {
    x = x,
    y = y,
    facing = math.pi / 2,
    hp = hp,
    max = hp,
    charging = false,
    breath = Stamina.new(self.breath), -- winded, she walks and cannot scream
    slapTimer = 1,
    sayTimer = 1.5,
    stuck = 0, -- seconds her walk has got nowhere (bosses/walk.lua)
    frozen = 0, -- seconds left rooted to the spot
    screamTimer = self.screamEvery * 0.6, -- the first comes a little sooner
    scream = nil, -- { x, y, t } while she is drawing breath
    rammed = {}, -- player id -> seconds before that car can hurt her again
    homeX = x, -- her turning circle, where she goes back to
    homeY = y,
    nav = map and Nav.build({ x = map.left, y = map.top, w = map.w, h = map.h }), -- round the houses
    mode = "idle", -- what her brain is doing (brain.lua)
    power = Bosses.power(), -- her slaps and screams, times this
  }
  self:clearSimps(server) -- a fresh gang for a fresh fight
  sv.simps.max = Bosses.count(Simps.MAX, server) -- a bigger gang for a bigger group
  server:broadcast(Protocol.encode("KRN_SPAWN", fmt(x), fmt(y), hp, hp))
end

function Karen:removeBoss(server)
  if sv and sv.boss then
    sv.boss = nil
    server:broadcast(Protocol.encode("KRN_GONE"))
  end
  if sv and sv.simps.n > 0 then
    self:clearSimps(server) -- they leave with her
  end
end

--- The quests feature took everyone to her street: she is in the turning
--- circle (the map says where), or the middle of whatever map it is.
function Karen:serverQuestStarted(server, quest)
  if not (sv and quest.boss == "karen") then
    return
  end
  local _, map = cityMap()
  local x = map and (map.circleX or map.cx) or 0
  local y = map and (map.circleY or map.cy) or 0
  self:spawnBoss(server, x, y)
end

function Karen:serverQuestEnded(server)
  self:removeBoss(server)
end

--- A map change of any kind takes her with it; the quest respawns her.
function Karen:mapChanged(_map, server)
  if server then
    self:removeBoss(server)
  end
end

--- Something froze the world around (x, y) (the `serverFreezeArea` event):
--- caught inside it, she stands there for `seconds`.
function Karen:serverFreezeArea(_server, x, y, radius, seconds)
  local b = sv and sv.boss
  if b and (b.x - x) ^ 2 + (b.y - y) ^ 2 <= (radius + self.radius) ^ 2 then
    b.frozen = math.max(b.frozen or 0, seconds)
  end
end

--- Something stinks at (x, y) (the `serverPanicArea` event, raised every
--- tick a cloud hangs): Karen and any simp inside it run from it for a
--- moment.
function Karen:serverPanicArea(_server, x, y, radius)
  local b = sv and sv.boss
  if b and (b.x - x) ^ 2 + (b.y - y) ^ 2 <= (radius + self.radius) ^ 2 then
    b.panic = { x = x, y = y, left = 0.5 }
  end
  if sv and sv.simps then
    sv.simps:scare(x, y, radius, 0.5)
  end
end

function Karen:serverPlayerJoined(server, player)
  if not (sv and server.started) or player.bot then
    return -- a lobby join: `sv` may be the last game's
  end
  local b = sv.boss
  if b then
    server:send(player, Protocol.encode("KRN_SPAWN", fmt(b.x), fmt(b.y), math.max(0, b.hp), b.max))
  end
  for i = 1, sv.simps.n do
    local s = sv.simps.list[i]
    server:send(player, Protocol.encode("KRN_SIMP", s.id, s.name))
  end
end

--- Take `amount` off her. `by` is the player who did it (nil for nobody).
--- Returns true if that finished her.
function Karen:hurt(server, amount, by, angle)
  local b = sv and sv.boss
  if not b then
    return false
  end
  b.hp = b.hp - amount
  if by then -- her simps go for whoever it was (simp_brain.lua)
    b.lastHitBy, b.lastHitT = by, sv.simps.time
  end
  if b.hp > 0 then
    return false
  end
  local x, y = b.x, b.y
  sv.boss = nil
  server:broadcast(Protocol.encode("KRN_DOWN", fmt(x), fmt(y), ("%.3f"):format(angle or 0), by or 0))
  local money = Features.byName.money
  if money and money.drop then
    money:drop(server, x, y, self.drops)
  end
  local pickups = Features.byName.pickups
  if pickups and pickups.serverDrop then
    local dy = y + self.radius + 16
    for i, kind in ipairs({ self.uzi, self.freeze }) do -- one of each for every player
      local dx = x + (i * 2 - 3) * self.dropGap
      pickups:serverDrop(server, Tiers.join(kind, Bosses.dropTier()), dx, dy, nil, { perPlayer = true })
    end
  end
  Features.call("serverKill", server, { kind = "boss", x = x, y = y, by = by, angle = angle })
  local quests = Features.byName.quests
  if quests and quests.serverComplete then
    quests:serverComplete(server, "karen", x, y) -- an EXIT star home where she fell
  end
  return true
end

--- A bullet passing through (x, y): the `serverShotAt` convention. She is
--- fat enough that it is hard to miss; failing her, a simp standing there
--- takes it.
function Karen:serverShotAt(server, x, y, radius, by, angle, _damage, dtype)
  if not sv then
    return false
  end
  local b = sv.boss
  if b and (b.x - x) ^ 2 + (b.y - y) ^ 2 < (radius + self.radius) ^ 2 then
    self:hurt(server, self.bulletDamage, by ~= 0 and by or nil, angle)
    return true
  end
  local s, i = sv.simps:at(x, y, radius)
  if not s then
    return false
  end
  local kill = sv.simps:hurt(s, Simps.SHOT_DAMAGE, by ~= 0 and by or nil, angle)
  if kill then
    kill.cause = dtype or "bullet"
    sv.simps:removeAt(i)
    self:simpDown(server, kill)
  end
  return true
end

--- Every enemy of hers in the world right now, for the audit (tools/audit):
--- her while she stands, and each simp.
function Karen:serverEnemies(_server, add)
  if not sv then
    return
  end
  local b = sv.boss
  if b then
    add({ id = b, kind = "karen/boss", x = b.x, y = b.y, hp = b.hp, radius = self.radius })
  end
  for i = 1, sv.simps.n do
    local s = sv.simps.list[i]
    add({ id = s, kind = "karen/simp", x = s.x, y = s.y, hp = s.hp, radius = Simps.RADIUS })
  end
end

--- The wiki's soundtracks (tools/wiki, docs/wiki.md): her theme.
function Karen:wikiMusic(add)
  add({
    id = "karen",
    name = "Crazy Karen",
    quest = "karen",
    about = "A stomping boss track in D minor, a bass and guitar chug underneath and, once it gets going, a shrill "
      .. "two-note nag on top that never lets up.",
    render = Theme.render,
    duration = Theme.duration(),
  })
end

--- The wiki's page on them (tools/wiki, docs/wiki.md).
function Karen:wikiEnemies(add)
  local SimpBrain = require("src.features.karen.simp_brain")
  local Heal = require("src.features.bosses.heal")
  local br = self.breath
  add({
    kind = "karen/boss",
    name = "Crazy Karen",
    quests = { "karen", "colosseum" },
    boss = true,
    where = "Karen's Cul-de-sac, in the turning circle at the end of her street; and the Colosseum's fourth wave",
    about = "The first boss. She stands in her turning circle ranting about nothing, and the moment anyone "
      .. "comes near she charges them and slaps whatever she reaches, car or walker.",
    stats = {
      { "Health", self.maxHealth },
      { "Hits", ("%g a hit, whatever the gun: %g hits"):format(self.bulletDamage,
        math.ceil(self.maxHealth / self.bulletDamage)) },
      { "Speed", ("%g px/s charging, %g winded"):format(self.chargeSpeed, self.walkSpeed) },
      { "Sight", self.aggroRange, "px" },
    },
    weapons = {
      { "Slap", ("%g melee damage, one every %g s, to whatever she reaches, car or walker"):format(self.slapDamage,
        self.slapInterval) },
      { "Scream", ("%g impact damage to everyone within %g px of where she aimed it, and your screen swims for %g s")
        :format(self.screamDamage, self.screamRadius, self.screamBlur) },
    },
    abilities = {
      ("Every %g s she plants her feet and screams at whoever is within %g px: a ring on the ground shows where, "
        .. "and it lands %g s later."):format(self.screamEvery, self.screamRange, self.screamDelay),
      ("Charging costs her breath: about %d s flat out and she is winded, down to a %g px/s walk with no breath "
        .. "to scream."):format(math.floor(Stamina.defaults.max / br.drain + 0.5), self.walkSpeed),
      ("Her simps turn up while she stands, up to %g at a time."):format(Simps.MAX),
      ("Under %g%% health she marches off to the nearest medkit within %g px and gets %g health back from it.")
        :format(Heal.below * 100, Heal.range, Heal.amount),
      "Stomps back to her turning circle when nobody is about.",
    },
    tips = {
      "Step out of the ring before the scream lands.",
      "Run her dry: winded, she can't keep up with anyone sprinting.",
      ("Ramming her at %g px/s or more hurts her (more the faster you go), but the car loses %g health and "
        .. "bounces off."):format(self.ramMinSpeed, self.ramDamageToCar),
      "A freeze roots her to the spot, and a stink sends her running.",
      "Grab the medkits before she does.",
    },
    dropsItems = { self.uzi, self.freeze }, -- its items' wiki pages link back here (tools/wiki/items.lua)
    drops = ("%g koins, and an uzi and a freeze for every player"):format(self.drops),
  })
  add({
    kind = "karen/simp",
    name = "Simp",
    quests = { "karen", "colosseum" },
    scaling = "none", -- their health and punches stay put; only the gang grows (Bosses.count)
    where = "Karen's Cul-de-sac, turning up round her while she stands; and the Colosseum's first three waves",
    about = ("Karen's hangers-on, in grey hoodies, each with a name that starts \"%s\". They run at you from all "
      .. "sides and punch."):format(Simps.PREFIX),
    stats = {
      { "Health", Simps.HEALTH },
      { "Hits", ("%g a hit, whatever the gun: %g hits"):format(Simps.SHOT_DAMAGE,
        math.ceil(Simps.HEALTH / Simps.SHOT_DAMAGE)) },
      { "Speed", ("%g px/s milling about, %g chasing"):format(Simps.WALK_SPEED, Simps.CHASE_SPEED) },
      { "Sight", Simps.SIGHT, "px" },
      { "Numbers", ("%g at a time for one player (more for more players, and each time the job has been finished), "
        .. "one every %g s while Karen stands"):format(Simps.MAX, Simps.SPAWN_EVERY) },
    },
    weapons = {
      { "Punch", ("%g melee damage, one every %g s"):format(Simps.PUNCH_DAMAGE,
        Simps.PUNCH_INTERVAL) },
    },
    abilities = {
      ("Go for whoever shot Karen in the last %g s."):format(SimpBrain.DEFEND_TIME),
      "Spread round you and close in from all sides rather than queueing up.",
      "No more come once Karen is down, but the ones already out keep swinging.",
    },
    tips = {
      ("A car at %g px/s or more flattens one."):format(Simps.SPLAT_SPEED),
      "A stink sends them running.",
    },
    drops = "A koin like a pedestrian, and sometimes something to pick up",
  })
end

--- Cars driving into her: at speed they hurt her, get hurt and bounce off;
--- slower they only shove her a little.
function Karen:rams(server, b, dt)
  for id, t in pairs(b.rammed) do
    b.rammed[id] = t - dt
  end
  for id, p in pairs(server.players) do
    local car = p.vehicle
    if car and Features.present(p) then
      if Car.hitTest(car, b.x, b.y, self.radius) then
        local speed = math.abs(car.speed)
        local away = math.atan2(b.y - car.y, b.x - car.x)
        b.x, b.y = b.x + math.cos(away) * 40 * dt, b.y + math.sin(away) * 40 * dt
        if speed >= self.ramMinSpeed and (b.rammed[id] or 0) <= 0 then
          b.rammed[id] = 0.6
          local weapons = Features.byName.weapons
          if weapons and weapons.serverDamage then
            weapons:serverDamage(server, p, nil, self.ramDamageToCar, away + math.pi, "impact")
          end
          car.speed = -car.speed * 0.35 -- the car re-derives its velocity from this
          if self:hurt(server, speed * self.ramScale, id, car.angle) then
            return
          end
        end
      end
    end
  end
end

--- The gang's tick: arrivals while she stands, the hunt, and their sync.
function Karen:stepSimps(server, dt)
  local simps = sv.simps
  if simps.n == 0 and not sv.boss and sv.simpsOut == 0 then
    return
  end
  local kills, arrived = simps:update(server, dt, sv.boss)
  if arrived then
    server:broadcast(Protocol.encode("KRN_SIMP", arrived.id, arrived.name))
  end
  for _, kill in ipairs(kills) do
    self:simpDown(server, kill)
  end
  if sv.syncIn <= 0 and (simps.n > 0 or sv.simpsOut > 0) then
    local parts = { server.tick }
    for i = 1, simps.n do
      local s = simps.list[i]
      parts[#parts + 1] = s.id
      parts[#parts + 1] = ("%.0f"):format(s.x)
      parts[#parts + 1] = ("%.0f"):format(s.y)
      parts[#parts + 1] = ("%.2f"):format(s.facing)
      parts[#parts + 1] = ("%.0f"):format(math.max(0, s.hp))
      parts[#parts + 1] = s.swing > 0 and 1 or 0
    end
    local msg = Protocol.encode("KRN_SIMPS", unpack(parts))
    for _, player in pairs(server.players) do
      server:send(player, msg, true)
    end
    sv.simpsOut = simps.n
  end
end

function Karen:serverStep(server, dt)
  if not sv then
    return
  end
  sv.syncIn = sv.syncIn - 1
  if sv.syncIn < 0 then
    sv.syncIn = SYNC_EVERY - 1
  end
  self:stepSimps(server, dt)
  local b = sv.boss
  if not b then
    return
  end
  local running, events = Brain.think(self, b, server, dt)
  for _, e in ipairs(events) do
    if e[1] == "say" then
      server:broadcast(Protocol.encode("KRN_SAY", e[2]))
    elseif e[1] == "aim" then
      server:broadcast(Protocol.encode("KRN_SCREAM_AIM", fmt(e[2]), fmt(e[3]), self.screamRadius,
        ("%.2f"):format(self.screamDelay)))
    elseif e[1] == "scream" then
      self:scream(server, b)
    end
  end
  self:finishStep(server, b, dt, running)
end

--- The scream lands: everyone inside the area is hurt and told so.
function Karen:scream(server, b)
  local sc = b.scream
  b.scream = nil
  local caught = {}
  local weapons = Features.byName.weapons
  for id, p in pairs(server.players) do
    if Features.present(p) then
      local x, y, onFoot = Features.bodyPose(server, p)
      local pad = onFoot and 7 or Car.WIDTH / 2
      if (x - sc.x) ^ 2 + (y - sc.y) ^ 2 <= (self.screamRadius + pad) ^ 2 then
        caught[#caught + 1] = id
        if weapons and weapons.serverDamage then
          weapons:serverDamage(server, p, nil, self.screamDamage * b.power, math.atan2(y - sc.y, x - sc.x),
            "impact")
        end
      end
    end
  end
  server:broadcast(Protocol.encode("KRN_SCREAM", fmt(sc.x), fmt(sc.y), self.screamRadius, unpack(caught)))
end

--- The rest of her tick: her breath, cars hitting her, and her state to
--- everyone. `running` says whether she spent this tick at full tilt.
function Karen:finishStep(server, b, dt, running)
  b.breath:step(running, dt or 0)
  self:rams(server, b, dt or 0)
  b = sv.boss
  if not b then
    return -- a ram finished her
  end

  if sv.syncIn <= 0 then
    local msg = Protocol.encode("KRN_STATE", server.tick, fmt(b.x), fmt(b.y), ("%.2f"):format(b.facing),
      math.max(0, math.floor(b.hp)), b.charging and 1 or 0, b.breath:wire())
    for _, player in pairs(server.players) do
      server:send(player, msg, true)
    end
  end
end

--- For tests.
function Karen.server()
  return sv
end

-- Client --------------------------------------------------------------------

Karen.boss = nil -- { x, y, dx, dy, angle, hp, max, charging, stamina, winded, say, sayTimer, bob }
Karen.intro = nil -- { t, line } while the title screen is up
Karen.stain = nil -- { x, y, angle } where she went down
Karen.simps = {} -- id -> { name, x, y, dx, dy, angle, hp, swing, bob }
Karen.simpNames = {} -- id -> name, from KRN_SIMP (it lands before the first KRN_SIMPS)
Karen.screamAim = nil -- { x, y, r, t, total } while a scream is coming
Karen.screams = {} -- { x, y, r, t }: screams that just landed, for the rings
Karen.screamed = 0 -- seconds my screen still swims
local face, music = nil, nil
local time, lastTick, lastSimpTick = 0, 0, 0

local function startMusic()
  if not music then
    local started = love.timer.getTime()
    local sd = Theme.render()
    music = love.audio.newSource(sd, "static")
    music:setLooping(true)
    music:setRelative(true)
    print(("karen theme: %.1fs of audio rendered in %.2fs"):format(Theme.duration(), love.timer.getTime() - started))
  end
  music:setVolume(Audio.muted and 0 or Audio.volume("music"))
  music:play()
end

local function stopMusic()
  if music then
    music:stop()
  end
end

function Karen:load()
  Sounds.load()
end

function Karen:exitGame()
  self.boss, self.intro, self.stain = nil, nil, nil
  self.simps, self.simpNames = {}, {}
  self.screamAim, self.screams, self.screamed = nil, {}, 0
  lastTick, lastSimpTick = 0, 0
  stopMusic()
end

--- The quest brought everyone to her street: the title screen and the theme.
function Karen:questStarted(_client, quest)
  if quest.boss ~= "karen" then
    return
  end
  face = face or KarenFace.new()
  self.intro = { t = self.introTime, line = self.lines[love.math.random(self.TALK)] }
  self.stain = nil
  startMusic()
end

function Karen:questEnded(_client, quest)
  if quest.boss == "karen" then
    self.intro, self.boss, self.stain = nil, nil, nil
    self.simps, self.simpNames = {}, {}
    self.screamAim, self.screams, self.screamed = nil, {}, 0
    stopMusic()
  end
end

function Karen:update(dt)
  time = time + dt
  if self.intro then
    self.intro.t = self.intro.t - dt
    face:update(dt)
    if self.intro.t <= 0 then
      self.intro = nil
    end
  end
  if music and music:isPlaying() then
    music:setVolume(Audio.muted and 0 or Audio.volume("music"))
  end
  local b = self.boss
  if b then
    Drawn.step(b, dt, SMOOTHING, SNAP)
    b.sayTimer = math.max(0, b.sayTimer - dt)
  end
  if self.screamAim then
    self.screamAim.t = self.screamAim.t - dt
    if self.screamAim.t <= -0.5 then
      self.screamAim = nil -- the landing never came (she went down first)
    end
  end
  for i = #self.screams, 1, -1 do
    local sc = self.screams[i]
    sc.t = sc.t + dt
    if sc.t > 0.7 then
      table.remove(self.screams, i)
    end
  end
  self.screamed = math.max(0, self.screamed - dt)
  for _, s in pairs(self.simps) do
    Drawn.step(s, dt, SMOOTHING, SNAP)
  end
end

--- Any key takes the title screen down.
function Karen:keypressed()
  if self.intro then
    self.intro = nil
  end
end

--- The title screen is soft; so is the world while a scream rings in my
--- ears, easing back as it fades.
function Karen:worldBlur()
  if self.intro then
    return 1
  end
  return math.min(1, self.screamed / self.screamBlur * 1.5)
end

Karen.clientMessages = {
  KRN_SPAWN = function(_client, args)
    local x, y, hp, max = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
    if x and y and hp and max then
      Karen.boss = {
        x = x, y = y, dx = x, dy = y, angle = math.pi / 2, hp = hp, max = max, charging = false,
        stamina = Stamina.defaults.max, winded = false, say = nil, sayTimer = 0, bob = love.math.random() * 6,
      }
      Karen.stain = nil
    end
  end,
  KRN_STATE = function(_client, args)
    local tick = tonumber(args[1])
    local b = Karen.boss
    if not (b and tick) or tick <= lastTick then
      return
    end
    lastTick = tick
    Drawn.heard(b, tonumber(args[2]) or b.x, tonumber(args[3]) or b.y, tick)
    b.angle = tonumber(args[4]) or b.angle
    b.hp = tonumber(args[5]) or b.hp
    b.charging = args[6] == "1"
    local stamina, winded = Stamina.read(args, 7)
    b.stamina, b.winded = stamina or b.stamina, winded
  end,
  KRN_SAY = function(_client, args)
    local b = Karen.boss
    local line = Karen.lines[tonumber(args[1]) or 0]
    if b and line then
      b.say, b.sayTimer = line, Karen.sayTime
    end
  end,
  KRN_DOWN = function(_client, args)
    local x, y, angle = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]) or 0
    Karen.boss = nil
    if x and y then
      Karen.stain = { x = x, y = y, angle = angle }
    end
  end,
  KRN_GONE = function()
    Karen.boss = nil
    Karen.screamAim = nil
  end,
  KRN_SCREAM_AIM = function(_client, args)
    local x, y, r, delay = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
    if x and y and r and delay then
      Karen.screamAim = { x = x, y = y, r = r, t = delay, total = delay }
    end
  end,
  KRN_SCREAM = function(client, args)
    local x, y, r = tonumber(args[1]), tonumber(args[2]), tonumber(args[3])
    if not (x and y and r) then
      return
    end
    Karen.screamAim = nil
    Karen.screams[#Karen.screams + 1] = { x = x, y = y, r = r, t = 0 }
    local b = Karen.boss
    Sounds.play("scream", b and b.dx or x, b and b.dy or y, 0.95 + love.math.random() * 0.1)
    for i = 4, #args do
      if tonumber(args[i]) == client.myId then
        Karen.screamed = Karen.screamBlur
      end
    end
  end,
  KRN_SIMP = function(_client, args)
    local id, name = tonumber(args[1]), args[2]
    if id and name then
      Karen.simpNames[id] = name
      local s = Karen.simps[id]
      if s then
        s.name = name
      end
    end
  end,
  KRN_SIMPS = function(_client, args)
    local tick = tonumber(args[1])
    if not tick or tick <= lastSimpTick then
      return
    end
    lastSimpTick = tick
    local seen = {}
    for i = 2, #args - 5, 6 do
      local id, x, y = tonumber(args[i]), tonumber(args[i + 1]), tonumber(args[i + 2])
      if id and x and y then
        local s = Karen.simps[id]
        if not s then
          s = { name = Karen.simpNames[id] or Simps.PREFIX, dx = x, dy = y, bob = love.math.random() * 6 }
          Karen.simps[id] = s
        end
        Drawn.heard(s, x, y, tick)
        s.angle = tonumber(args[i + 3]) or s.angle or 0
        s.hp = tonumber(args[i + 4]) or Simps.HEALTH
        s.swing = args[i + 5] == "1"
        seen[id] = true
      end
    end
    for id in pairs(Karen.simps) do
      if not seen[id] then
        Karen.simps[id] = nil
        Karen.simpNames[id] = nil
      end
    end
  end,
  KRN_SIMP_DOWN = function(_client, args)
    local id = tonumber(args[1])
    local x, y, angle = tonumber(args[2]), tonumber(args[3]), tonumber(args[4]) or 0
    local s = id and Karen.simps[id]
    if id then
      Karen.simps[id] = nil
      Karen.simpNames[id] = nil
    end
    if x and y then
      -- His body where he was drawn, or gibs under a car or in a blast.
      Corpses.down(s and s.dx or x, s and s.dy or y, angle, Karen.simpLook, args[6])
    end
  end,
}

-- Drawing ---------------------------------------------------------------------

--- The ring on the ground where a scream is about to land: it fills as
--- she draws breath, so there is time to step out.
local function drawScreamAim(aim)
  local k = 1 - math.max(0, aim.t) / aim.total
  local pulse = 0.5 + 0.5 * math.sin(time * 14)
  love.graphics.setColor(0.95, 0.35, 0.6, 0.12 + 0.08 * pulse)
  love.graphics.circle("fill", aim.x, aim.y, aim.r, 48)
  love.graphics.setColor(0.95, 0.35, 0.6, 0.35)
  love.graphics.circle("fill", aim.x, aim.y, aim.r * k, 48)
  love.graphics.setLineWidth(2)
  love.graphics.setColor(1, 0.55, 0.75, 0.6 + 0.4 * pulse)
  love.graphics.circle("line", aim.x, aim.y, aim.r, 48)
  love.graphics.setLineWidth(1)
end

--- Where she went down: a wide stain and what is left of the outfit.
function Karen:drawBelowCars()
  if self.screamAim then
    drawScreamAim(self.screamAim)
  end
  local s = self.stain
  if not s then
    love.graphics.setColor(1, 1, 1)
    return
  end
  love.graphics.setColor(0.55, 0.08, 0.10, 0.85)
  love.graphics.ellipse("fill", s.x, s.y, 34, 26)
  for k = 0, 6 do
    local a = s.angle + (k - 3) * 0.5
    local d = 30 + (k * 17) % 22
    love.graphics.circle("fill", s.x + math.cos(a) * d, s.y + math.sin(a) * d, 5 + (k % 3) * 2)
  end
  love.graphics.setColor(BODY_COLOR)
  love.graphics.ellipse("fill", s.x + 8, s.y - 6, 12, 8)
  love.graphics.setColor(HAIR_COLOR)
  love.graphics.circle("fill", s.x - 14, s.y + 4, 7)
  love.graphics.setColor(1, 1, 1)
end

--- A speech bubble over her head, the tail pointing down at her.
local function drawBubble(x, y, text, alpha)
  local font = UI.fonts.small
  local maxW = 220
  local w, lines = font:getWrap(text, maxW)
  w = math.min(maxW, w) + 16
  local h = #lines * font:getHeight() + 12
  local bx, by = x - w / 2, y - h - 14
  love.graphics.setColor(0, 0, 0, 0.5 * alpha)
  love.graphics.rectangle("fill", bx + 2, by + 3, w, h, 6)
  love.graphics.setColor(1, 1, 1, 0.95 * alpha)
  love.graphics.rectangle("fill", bx, by, w, h, 6)
  love.graphics.polygon("fill", x - 6, by + h - 1, x + 6, by + h - 1, x, by + h + 8)
  love.graphics.setFont(font)
  love.graphics.setColor(0.15, 0.05, 0.1, alpha)
  love.graphics.printf(text, bx + 8, by + 6, w - 16, "center")
end

--- A simp from above: the core's person (src/body.lua) in his hoodie, hood
--- up, a fist out front while the punch lands. His name hangs over him, and
--- a bar once he is hurt.
local SIMP_LOOK = {
  shirt = SIMP_COLOR, hood = { SIMP_COLOR[1] * 0.85, SIMP_COLOR[2] * 0.85, SIMP_COLOR[3] * 0.85 },
  pants = { 0.2, 0.2, 0.24 }, skin = SIMP_SKIN,
}
Karen.simpLook = SIMP_LOOK -- for his body (KRN_SIMP_DOWN, above)

local function drawSimp(s)
  local x, y, r = s.dx, s.dy, Body.SHOULDERS
  local swing = math.sin(time * 12 + s.bob) * 1.2
  SIMP_LOOK.punch = s.swing
  Body.person(x, y, s.angle, swing, SIMP_LOOK)
  love.graphics.setFont(UI.fonts.small)
  love.graphics.setColor(0, 0, 0, 0.6)
  love.graphics.printf(s.name, x - 59, y - r - 19, 120, "center")
  love.graphics.setColor(0.85, 0.85, 0.95)
  love.graphics.printf(s.name, x - 60, y - r - 20, 120, "center")
  if s.hp < Simps.HEALTH then
    local bw, f = 20, math.max(0, s.hp / Simps.HEALTH)
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x - bw / 2 - 1, y + r + 3, bw + 2, 4)
    love.graphics.setColor(1 - f, f, 0.2)
    love.graphics.rectangle("fill", x - bw / 2, y + r + 4, bw * f, 2)
  end
end

--- Karen from above: the core's person drawn her size, in a leopard-print
--- top, a blonde bob with sunglasses pushed up on it, a handbag on her left
--- hand. She waddles; charging, she waddles fast. Her simps are drawn first, so she is never under one.
--- A scream that just landed: rings spreading out over the area.
local function drawScream(sc)
  local k = sc.t / 0.7
  love.graphics.setLineWidth(3)
  for i = 0, 2 do
    local kk = k - i * 0.15
    if kk > 0 and kk < 1 then
      love.graphics.setColor(1, 0.55, 0.75, (1 - kk) * 0.9)
      love.graphics.circle("line", sc.x, sc.y, sc.r * (0.2 + 0.9 * kk), 48)
    end
  end
  love.graphics.setLineWidth(1)
end

function Karen:drawAboveCars()
  for _, s in pairs(self.simps) do
    drawSimp(s)
  end
  for _, sc in ipairs(self.screams) do
    drawScream(sc)
  end
  local b = self.boss
  if not b then
    love.graphics.setColor(1, 1, 1)
    return
  end
  local x, y, r = b.dx, b.dy, self.radius
  local swing = math.sin(time * (b.charging and 13 or 5) + b.bob) * (b.charging and 1.6 or 0.9)
  -- The core's person (src/body.lua) drawn her size, then what makes her Karen.
  local k = r / Body.SHOULDERS
  love.graphics.push()
  love.graphics.translate(x, y)
  love.graphics.scale(k)
  local hx, hy = Body.person(0, 0, b.angle, swing, KAREN_LOOK)
  love.graphics.rotate(b.angle)
  -- Leopard print across the shoulders, clear of her head.
  love.graphics.setColor(SPOT_COLOR)
  for _, spot in ipairs(SPOTS) do
    love.graphics.ellipse("fill", spot[1], spot[2], 0.9, 0.7, 6)
  end
  -- The blonde bob, sticking out either side of her head.
  love.graphics.setColor(HAIR_COLOR)
  love.graphics.ellipse("fill", -0.2, -3.9, 2.2, 1.6, 8)
  love.graphics.ellipse("fill", -0.2, 3.9, 2.2, 1.6, 8)
  -- Sunglasses pushed up on top of her head: two lenses and a bridge.
  love.graphics.setColor(0.1, 0.08, 0.12)
  love.graphics.ellipse("fill", -0.4, -1.3, 0.8, 1, 8)
  love.graphics.ellipse("fill", -0.4, 1.3, 0.8, 1, 8)
  love.graphics.setLineWidth(0.35)
  love.graphics.line(-0.4, -0.4, -0.4, 0.4)
  love.graphics.setColor(0.6, 0.7, 0.85, 0.8)
  love.graphics.circle("fill", -0.1, -1.6, 0.25, 6) -- a glint
  love.graphics.setLineWidth(1)
  love.graphics.pop()
  -- The handbag, hanging off her left hand (where the person said it was,
  -- in her scaled drawing).
  hx, hy = x + hx * k, y + hy * k
  love.graphics.setColor(BAG_COLOR)
  love.graphics.rectangle("fill", hx - 5, hy - 3, 10, 8, 2)
  love.graphics.setColor(BAG_COLOR[1] * 0.6, BAG_COLOR[2] * 0.6, BAG_COLOR[3] * 0.6)
  love.graphics.rectangle("line", hx - 5, hy - 3, 10, 8, 2)
  love.graphics.setColor(0.85, 0.75, 0.3)
  love.graphics.rectangle("fill", hx - 1.2, hy - 1, 2.4, 2) -- its clasp

  -- Health, always shown: she is the boss.
  local bw = 56
  love.graphics.setColor(0, 0, 0, 0.6)
  love.graphics.rectangle("fill", x - bw / 2 - 1, y - r - 16, bw + 2, 6)
  local f = math.max(0, b.hp / b.max)
  love.graphics.setColor(1 - f, f, 0.2)
  love.graphics.rectangle("fill", x - bw / 2, y - r - 15, bw * f, 4)

  if b.say and b.sayTimer > 0 then
    drawBubble(x, y - r - 18, b.say, math.min(1, b.sayTimer * 2))
  end
  love.graphics.setColor(1, 1, 1)
end

--- The boss bar along the bottom of the screen.
local function drawBossBar(b)
  BossBar.draw({
    title = "CRAZY KAREN", harder = "ANGRIER",
    titleColor = { 1, 0.55, 0.75 }, fill = { 0.9, 0.2, 0.45 },
    hp = b.hp, max = b.max, stamina = b.stamina, staminaMax = Stamina.defaults.max, winded = b.winded,
  })
end

--- The title screen: her face over rays, the quest's name, and what she is
--- complaining about this time. Laid out like the main menu.
local function drawIntro(intro)
  local w, h = love.graphics.getDimensions()
  local faceX, faceY = math.floor(w * 0.70), math.floor(h * 0.52)
  local faceScale = math.floor(math.min(h / 76, (w * 0.5) / 64))
  local radius = math.sqrt(w * w + h * h)

  love.graphics.setColor(0.12, 0.03, 0.07)
  love.graphics.rectangle("fill", 0, 0, w, h)
  local a0 = time * 0.15
  for i = 0, 17 do
    if i % 2 == 0 then
      local a1 = a0 + i / 18 * 2 * math.pi
      local a2 = a0 + (i + 1) / 18 * 2 * math.pi
      love.graphics.setColor(0.30, 0.08, 0.18)
      love.graphics.polygon("fill", faceX, faceY,
        faceX + math.cos(a1) * radius, faceY + math.sin(a1) * radius,
        faceX + math.cos(a2) * radius, faceY + math.sin(a2) * radius)
    end
  end
  love.graphics.setColor(0, 0, 0, 0.35)
  love.graphics.circle("fill", faceX, faceY, faceScale * 40)
  face:draw(faceX, faceY, faceScale)

  -- The left column: darkened, the quest's name and her complaint.
  local colX, colW = math.floor(math.max(40, w * 0.07)), math.floor(w * 0.42)
  love.graphics.setColor(0, 0, 0, 0.5)
  love.graphics.rectangle("fill", 0, 0, colX + colW + 30, h)
  local y = math.floor(h * 0.12)
  love.graphics.setFont(UI.fonts.small)
  love.graphics.setColor(1, 0.85, 0.3)
  love.graphics.print("QUEST", colX, y)
  y = y + 26
  love.graphics.setFont(UI.fonts.title)
  love.graphics.setColor(0, 0, 0, 0.6)
  love.graphics.printf("CRAZY KAREN IS AT IT AGAIN", colX + 3, y + 3, colW, "left")
  love.graphics.setColor(1, 0.55, 0.75)
  love.graphics.printf("CRAZY KAREN IS AT IT AGAIN", colX, y, colW, "left")
  local _, lines = UI.fonts.title:getWrap("CRAZY KAREN IS AT IT AGAIN", colW)
  y = y + #lines * UI.fonts.title:getHeight() + 6
  love.graphics.setFont(UI.fonts.heading)
  love.graphics.setColor(1, 1, 1)
  love.graphics.print("let's end this.", colX, y)
  y = y + UI.fonts.heading:getHeight() + 36

  -- Her complaint, in a bubble that points at her.
  local font = UI.fonts.body
  local text = '"' .. intro.line .. '"'
  local _, tl = font:getWrap(text, colW - 32)
  local bh = #tl * font:getHeight() + 28
  love.graphics.setColor(0, 0, 0, 0.5)
  love.graphics.rectangle("fill", colX + 3, y + 4, colW, bh, 8)
  love.graphics.setColor(0.97, 0.95, 0.92)
  love.graphics.rectangle("fill", colX, y, colW, bh, 8)
  love.graphics.polygon("fill", colX + colW - 1, y + bh / 2 - 10, colX + colW - 1, y + bh / 2 + 10,
    colX + colW + 18, y + bh / 2)
  love.graphics.setFont(font)
  love.graphics.setColor(0.35, 0.05, 0.15)
  love.graphics.printf(text, colX + 16, y + 14, colW - 32, "left")

  love.graphics.setFont(UI.fonts.small)
  love.graphics.setColor(0.7, 0.7, 0.75)
  love.graphics.printf("press any key", 0, h - 40, w, "center")

  if Video.get("scanlines") then
    love.graphics.setColor(0, 0, 0, 0.18)
    for sy = 0, h, 4 do
      love.graphics.rectangle("fill", 0, sy, w, 1)
    end
  end
  love.graphics.setColor(1, 1, 1)
end

function Karen:drawHUD()
  if self.boss then
    drawBossBar(self.boss)
  end
  if self.intro then
    drawIntro(self.intro)
  end
  love.graphics.setColor(1, 1, 1)
end

--- The footsteps feature's hook: who of mine is walking about, and where.
function Karen:footstepWalkers()
  local list = {}
  for id, s in pairs(self.simps or {}) do
    list[#list + 1] = { key = id, x = s.dx, y = s.dy, size = "person" }
  end
  if self.boss then
    list[#list + 1] = { key = "boss", x = self.boss.dx, y = self.boss.dy, size = "heavy" }
  end
  return list
end

return Karen
