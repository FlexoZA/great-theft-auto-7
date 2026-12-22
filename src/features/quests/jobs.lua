-- The Jobs building: one of the city's own buildings, where every job is on
-- offer instead of a star in the street. It is picked from the map the same
-- way on every machine, like the hospital (garage/places.lua), so there is
-- nothing to send: the building nearest the middle of town with at least
-- three tiles a side, in a block the hospital is not in, whose door is
-- clear of the hospital's and impound lot's doors and the spawn points (so
-- nobody starts a game on it with the action key taken). The door is on the
-- sidewalk by the side of its block the building is nearest; stand there
-- and the job board opens on the action key.
--
-- The shop (src/features/shop) is a building in the same block: the biggest
-- other one whose door is as clear and far enough from the Jobs door that
-- the two squares never overlap. A block with such a neighbour beats one
-- without, so the city has a shop whenever it can.
--
-- The gym (src/features/upgrades) is picked last, once the other two stand,
-- so it never moves them: the biggest third building in the same block
-- whose door is as clear and APART from both their doors, or failing that
-- the building nearest the Jobs door in another block (not the hospital's)
-- that meets the same rules.
--
-- `Jobs.of(map)` answers for a city grid ({ x, y, w, h, doorX, doorY, nx, ny,
-- shop, gym }; nx, ny: the way out of the door, towards the road) and nil
-- for any other map; `shop` and `gym` are { x, y, w, h, doorX, doorY, nx,
-- ny, block } (block: the block's x, y, w, h) or nil. It is worked out once
-- per map table; a city that grows only adds plots, which are never picked.
--
-- `Jobs.levelName(level)` names a job's level ("HARD"), on the board and
-- the victory screen.
--
-- `Jobs.layout(list, selected)` works out every rectangle of the board for
-- the window as it is now and `Jobs.drawBoard` paints them; init.lua
-- hit-tests the same rectangles.

local Features = require("src.features")
local UI = require("src.ui")
local Layout = require("src.features.city-map.layout")
local Storefront = require("src.features.quests.storefront")
local View = require("src.features.tilt-camera.view")

local Jobs = {}

-- What each level is called: 1 the first time a job is done, one more for
-- every time it was finished in this world, up to bosses' `rage.max` + 1
-- (it gets no harder after that, and the last name stays).
Jobs.LEVEL_NAMES = {
  "EASY", "NORMAL", "HARD", "BRUTAL", "SAVAGE", "MERCILESS", "CARNAGE", "RIP AND TEAR", "BLOODBATH", "NIGHTMARE",
  "HELL ON EARTH",
}

function Jobs.levelName(level)
  local names = Jobs.LEVEL_NAMES
  return names[math.max(1, math.min(#names, math.floor(level or 1)))]
end

local T = Layout.TILE
local BIG = 3 * T -- px a side a building needs to be picked when there is a choice
local CLEAR = 260 -- px the door keeps from other places' doors and markers
local APART = 160 -- px between the Jobs door and the shop's, so their squares never overlap
local cache = setmetatable({}, { __mode = "k" }) -- map -> building, or false for none

local function dist2(ax, ay, bx, by)
  return (ax - bx) ^ 2 + (ay - by) ^ 2
end

--- Points the door must stay clear of: the spawn points, the hospital's
--- door and the impound lot's gate (garage).
local function taken(map)
  local spots = {}
  for _, s in ipairs(map.spawns) do
    spots[#spots + 1] = { s.x, s.y }
  end
  local garage = Features.byName.garage
  local hospital = garage and garage.hospital and garage:hospital()
  if hospital then
    spots[#spots + 1] = { hospital.doorX, hospital.doorY }
  end
  local places = garage and garage.places and garage:places()
  if places and places.impound then
    spots[#spots + 1] = { places.impound.padX, places.impound.padY }
  end
  return spots, hospital
end

--- The door of building `b` in the block at (x, y, w, h): on the sidewalk
--- round the block, on the side the building is nearest (the bottom first
--- when two are as near), facing the building's middle. Also the way out
--- of the block there (nx, ny).
local function door(b, x, y, w, h)
  local mx, my = b.x + b.w / 2, b.y + b.h / 2
  local sides = {
    { y + h - (b.y + b.h), mx, y + h + T / 2, 0, 1 },
    { b.y - y, mx, y - T / 2, 0, -1 },
    { b.x - x, x - T / 2, my, -1, 0 },
    { x + w - (b.x + b.w), x + w + T / 2, my, 1, 0 },
  }
  local best = sides[1]
  for i = 2, #sides do
    if sides[i][1] < best[1] then
      best = sides[i]
    end
  end
  return best[2], best[3], best[4], best[5]
end

local function within(b, x, y, w, h)
  return b.x >= x and b.y >= y and b.x + b.w <= x + w and b.y + b.h <= y + h
end

local function clearOf(spots, x, y)
  for _, s in ipairs(spots) do
    if dist2(x, y, s[1], s[2]) < CLEAR * CLEAR then
      return false
    end
  end
  return true
end

--- May building `b`, with its door at (doorX, doorY), stand beside the
--- places in `others` (the Jobs building, the shop)? Not one of them, and
--- its door APART from each of theirs.
local function apartFrom(others, b, doorX, doorY)
  for _, o in ipairs(others) do
    if (b.x == o.x and b.y == o.y) or dist2(doorX, doorY, o.doorX, o.doorY) < APART * APART then
      return false
    end
  end
  return true
end

--- A building beside the places in `others` in the block at (x, y, w, h):
--- the biggest one there whose door is clear of `spots` and apart from
--- theirs, or nil.
local function neighbour(map, others, spots, x, y, w, h)
  local best
  for _, b in ipairs(map.buildings) do
    local doorX, doorY, nx, ny = door(b, x, y, w, h)
    if within(b, x, y, w, h) and clearOf(spots, doorX, doorY) and apartFrom(others, b, doorX, doorY)
      and (not best or b.w * b.h > best.w * best.h) then
      best = { x = b.x, y = b.y, w = b.w, h = b.h, doorX = doorX, doorY = doorY, nx = nx, ny = ny }
      best.block = { x = x, y = y, w = w, h = h }
    end
  end
  return best
end

--- Every block of buildings as (x, y, w, h) in px, with whether the
--- hospital stands in it.
local function buildingBlocks(map, hospital)
  local out = {}
  for _, block in ipairs(map.blocks) do
    if block.kind == "buildings" then
      local x, y, w, h = map.x0 + block.tx * T, map.y0 + block.ty * T, block.tw * T, block.th * T
      local hasHospital = hospital
        and hospital.x >= x and hospital.y >= y and hospital.x < x + w and hospital.y < y + h
      out[#out + 1] = { x = x, y = y, w = w, h = h, hospital = hasHospital or false }
    end
  end
  return out
end

--- The gym beside the Jobs building `j` (and its shop): a third building
--- in their block if it has one to spare, else the nearest to the Jobs
--- door in another block without the hospital. Nil when there is none.
local function gymFor(map, j, spots, blocks)
  local others = { j, j.shop }
  local k = j.block
  local gym = neighbour(map, others, spots, k.x, k.y, k.w, k.h)
  if gym then
    return gym
  end
  local bestD2
  for _, blk in ipairs(blocks) do
    if not blk.hospital and not (blk.x == k.x and blk.y == k.y) then
      for _, b in ipairs(map.buildings) do
        local doorX, doorY, nx, ny = door(b, blk.x, blk.y, blk.w, blk.h)
        local d2 = dist2(doorX, doorY, j.doorX, j.doorY)
        if within(b, blk.x, blk.y, blk.w, blk.h) and clearOf(spots, doorX, doorY)
          and apartFrom(others, b, doorX, doorY) and (not bestD2 or d2 < bestD2) then
          gym = { x = b.x, y = b.y, w = b.w, h = b.h, doorX = doorX, doorY = doorY, nx = nx, ny = ny }
          gym.block = { x = blk.x, y = blk.y, w = blk.w, h = blk.h }
          bestD2 = d2
        end
      end
    end
  end
  return gym
end

local function find(map)
  local spots, hospital = taken(map)
  local cx, cy = map.cx or 0, map.cy or 0
  local blocks = buildingBlocks(map, hospital)
  local best, bestRank, bestD2
  for _, blk in ipairs(blocks) do
    if not blk.hospital then
      local x, y, w, h = blk.x, blk.y, blk.w, blk.h
      for _, b in ipairs(map.buildings) do
        local doorX, doorY, nx, ny = door(b, x, y, w, h)
        if within(b, x, y, w, h) and clearOf(spots, doorX, doorY) then
          local j = { x = b.x, y = b.y, w = b.w, h = b.h, doorX = doorX, doorY = doorY, nx = nx, ny = ny }
          j.block = { x = x, y = y, w = w, h = h }
          j.shop = neighbour(map, { j }, spots, x, y, w, h)
          -- One with a shop beside it beats one without, a big one any
          -- small one; then the nearest the middle wins.
          local rank = (j.shop and 2 or 0) + ((b.w >= BIG and b.h >= BIG) and 1 or 0)
          local d2 = dist2(b.x + b.w / 2, b.y + b.h / 2, cx, cy)
          if not best or rank > bestRank or (rank == bestRank and d2 < bestD2) then
            best, bestRank, bestD2 = j, rank, d2
          end
        end
      end
    end
  end
  if best then
    best.gym = gymFor(map, best, spots, blocks)
  end
  return best
end

--- The Jobs building of `map`, or nil when it isn't a city grid.
function Jobs.of(map)
  if not map or map.kind ~= "grid" or map.empty then
    return nil
  end
  local j = cache[map]
  if j == nil then
    j = find(map) or false
    cache[map] = j
  end
  return j or nil
end

-- Drawing -------------------------------------------------------------------

local GOLD = { 1, 0.85, 0.3 }
local LOCKED = { 0.45, 0.45, 0.5 } -- a job not open yet, greyed out on the board

--- Pieces of paper pinned on the notice board, as (x, y, colour index).
local NOTES = { { -20, -9, 1 }, { -6, -11, 2 }, { 8, -8, 3 }, { -14, 3, 2 }, { 2, 4, 1 }, { 15, 2, 3 } }
local NOTE_COLORS = { { 0.98, 0.96, 0.85 }, { 1, 0.85, 0.3 }, { 0.75, 0.88, 1 } }

--- The notice board by the door: a cork board on two legs, jobs pinned
--- on it, centred on (x, y) in the storefront's frame.
local function noticeBoard(x, y)
  love.graphics.setColor(0, 0, 0, 0.3)
  love.graphics.rectangle("fill", x - 30 + 3, y - 16 + 3, 60, 32, 3)
  love.graphics.setColor(0.4, 0.27, 0.16)
  love.graphics.rectangle("fill", x - 30, y - 16, 60, 32, 3)
  love.graphics.setColor(0.72, 0.55, 0.35)
  love.graphics.rectangle("fill", x - 26, y - 13, 52, 26, 2)
  for _, n in ipairs(NOTES) do
    love.graphics.setColor(NOTE_COLORS[n[3]])
    love.graphics.rectangle("fill", x + n[1] - 5, y + n[2], 10, 9)
    love.graphics.setColor(0.85, 0.2, 0.2)
    love.graphics.circle("fill", x + n[1], y + n[2] + 1, 1.5)
  end
end

local STYLE = {
  rim = { 0.16, 0.14, 0.2 },
  roof = { 0.32, 0.29, 0.38 },
  awning = { GOLD, { 0.2, 0.18, 0.26 } },
  glass = { 1, 0.9, 0.6 },
}

--- The Jobs building's roof and front: the storefront, the gold star on
--- the roof and its sign.
function Jobs.drawRoof(j, starFn, time)
  Storefront.draw(j, STYLE, time)
  local ex, ey, r = Storefront.emblem(j, 44)
  love.graphics.setColor(0, 0, 0, 0.35)
  starFn(ex + 4, ey + 4, r)
  love.graphics.setColor(GOLD)
  starFn(ex, ey, r)
  love.graphics.setColor(1, 1, 0.8, 0.25 + 0.2 * math.sin(time * 2))
  starFn(ex, ey, r * 0.55)
  Storefront.sign(j, "JOBS", GOLD)
end

--- The building over the one it took: a storefront (storefront.lua) with
--- a gold star on the roof, its sign, a notice board and plants outside,
--- and the glowing square by the door where the board opens.
--- `starFn(cx, cy, r)` fills a star (the quests feature's own). While the
--- camera is tilted only what is on the ground is drawn here; the roof is
--- `Jobs.drawRoof`, lifted onto the building by tilt-camera.
function Jobs.drawBuilding(j, starFn, radius, lit, time)
  if not View.tilted() then
    Jobs.drawRoof(j, starFn, time)
  end
  Storefront.front(j, function(W, D)
    local y = Storefront.outside(D)
    noticeBoard(-W / 2 + 32, y)
    Storefront.plant(W / 2 - 38, y)
    Storefront.plant(W / 2 - 14, y)
  end)
  -- The square by the door.
  local pulse = lit and 0.6 + 0.4 * math.abs(math.sin(time * 4)) or 0.5 + 0.5 * math.sin(time * 2.5)
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 0.10 + 0.08 * pulse)
  love.graphics.circle("fill", j.doorX, j.doorY, radius)
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 0.35 + 0.25 * pulse)
  love.graphics.setLineWidth(2)
  love.graphics.circle("line", j.doorX, j.doorY, radius)
  love.graphics.setLineWidth(1)
  love.graphics.setColor(0, 0, 0, 0.35)
  starFn(j.doorX + 3, j.doorY + 3, 14)
  love.graphics.setColor(GOLD)
  starFn(j.doorX, j.doorY, 14)
  love.graphics.setColor(1, 1, 1)
end

-- The board ------------------------------------------------------------------

Jobs.width = 640 -- px; the panel is centred on the screen
local PAD = 24
local ROW_H = 58 -- a job's row: its title and where it is
local GAP = 8
local TITLE_H = 60
local BUTTON_H = 40

local function inside(r, x, y)
  return x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h
end
Jobs.inside = inside

--- What the board says about the picked job: its own text, or for a job
--- still locked what opens it (`status`, see drawBoard).
local function about(quest, status)
  local s = quest and status and status[quest.id]
  return s and s ~= "done" and s or (quest and quest.text or "")
end

--- Every rectangle of the board for `list` (the jobs on offer) with job
--- number `selected` picked: { panel, rows = { { x, y, w, h, quest } },
--- text = { x, y, w }, accept, close }.
function Jobs.layout(list, selected, status)
  local w, h = love.graphics.getDimensions()
  local pw = math.min(Jobs.width, w - 16)
  local inner = pw - 2 * PAD
  local quest = list[selected]
  local _, lines = UI.fonts.body:getWrap(about(quest, status), inner)
  local textH = #lines * UI.fonts.body:getHeight()
  local ph = TITLE_H + #list * (ROW_H + GAP) + 12 + textH + 20 + UI.fonts.small:getHeight() + 12 + BUTTON_H + PAD
  local px, py = math.floor((w - pw) / 2), math.max(8, math.floor((h - ph) / 2))
  local L = { panel = { x = px, y = py, w = pw, h = ph }, rows = {} }
  local y = py + TITLE_H
  for i, q in ipairs(list) do
    L.rows[i] = { x = px + PAD, y = y, w = inner, h = ROW_H, quest = q }
    y = y + ROW_H + GAP
  end
  L.text = { x = px + PAD, y = y + 12, w = inner }
  y = y + 12 + textH + 20
  L.notice = { x = px, y = y, w = pw }
  y = y + UI.fonts.small:getHeight() + 12
  local bw = (inner - GAP) / 2
  L.accept = { x = px + PAD, y = y, w = bw, h = BUTTON_H }
  L.close = { x = px + PAD + bw + GAP, y = y, w = bw, h = BUTTON_H }
  return L
end

local function button(r, text, hot, color)
  love.graphics.setColor(color[1], color[2], color[3], hot and 0.35 or 0.18)
  love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 6)
  love.graphics.setColor(color[1], color[2], color[3], hot and 1 or 0.7)
  love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 6)
  love.graphics.setFont(UI.fonts.body)
  love.graphics.printf(text, r.x, r.y + (r.h - UI.fonts.body:getHeight()) / 2, r.w, "center")
end

--- The board: a row per job (its star's colour, its title, where it
--- takes you), what the picked one is about, and the buttons. `places`
--- names each job's destination; `keys` is { accept, close } for the hints.
--- `status` (optional) maps a job id to "done" (finished, open to play
--- again) or, for a job still locked, the line saying what opens it.
--- `levels` (optional) maps an open job's id to { level, max, times }: the
--- level it is at (how much harder it comes back) and how many times it
--- was finished, shown at the right of its row.
function Jobs.drawBoard(L, selected, places, notice, keys, status, levels)
  status, levels = status or {}, levels or {}
  local w, h = love.graphics.getDimensions()
  local mx, my = love.mouse.getPosition()
  local p = L.panel
  love.graphics.setColor(0, 0, 0, 0.45)
  love.graphics.rectangle("fill", 0, 0, w, h)
  love.graphics.setColor(0.10, 0.10, 0.13, 0.96)
  love.graphics.rectangle("fill", p.x, p.y, p.w, p.h, 10)
  love.graphics.setColor(GOLD[1], GOLD[2], GOLD[3], 0.8)
  love.graphics.rectangle("line", p.x, p.y, p.w, p.h, 10)

  love.graphics.setFont(UI.fonts.small)
  love.graphics.setColor(GOLD)
  love.graphics.printf("JOBS", p.x, p.y + 12, p.w, "center")
  love.graphics.setFont(UI.fonts.heading)
  love.graphics.setColor(1, 1, 1)
  love.graphics.printf("Pick a job", p.x, p.y + 12 + UI.fonts.small:getHeight() + 2, p.w, "center")

  for i, r in ipairs(L.rows) do
    local q = r.quest
    local locked = status[q.id] and status[q.id] ~= "done"
    local c = locked and LOCKED or (q.color or GOLD)
    local picked, hot = i == selected, inside(r, mx, my)
    love.graphics.setColor(c[1], c[2], c[3], picked and 0.22 or (hot and 0.12 or 0.06))
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 6)
    love.graphics.setColor(c[1], c[2], c[3], picked and 1 or 0.35)
    love.graphics.setLineWidth(picked and 2 or 1)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 6)
    love.graphics.setLineWidth(1)
    love.graphics.setColor(c)
    love.graphics.rectangle("fill", r.x + 10, r.y + 10, 6, r.h - 20, 3)
    love.graphics.setFont(UI.fonts.body)
    love.graphics.setColor(locked and LOCKED or { 1, 1, 1 })
    love.graphics.print(UI.fit(q.title, UI.fonts.body, r.w - 120), r.x + 28, r.y + 8)
    love.graphics.setFont(UI.fonts.small)
    love.graphics.setColor(0.65, 0.65, 0.7)
    local where = locked and "???" or (places[q.id] or q.map)
    love.graphics.print((locked and "LOCKED" or (q.label or "QUEST")) .. "  -  " .. where, r.x + 28, r.y + r.h - 8
      - UI.fonts.small:getHeight())
    local lv = levels[q.id]
    if status[q.id] == "done" then
      love.graphics.setColor(0.5, 1, 0.55)
      local times = lv and lv.times or 1
      love.graphics.printf(times > 1 and ("DONE x" .. times) or "DONE", r.x, r.y + 10, r.w - 14, "right")
    elseif locked then
      love.graphics.printf("LOCKED", r.x, r.y + 10, r.w - 14, "right")
    end
    if lv and not locked then
      love.graphics.setColor(lv.level > 1 and GOLD or { 0.65, 0.65, 0.7 })
      love.graphics.printf("LEVEL " .. lv.level .. "  " .. Jobs.levelName(lv.level) .. (lv.max and " (MAX)" or ""), r.x,
        r.y + r.h - 8
        - UI.fonts.small:getHeight(), r.w - 14, "right")
    end
  end

  local q = L.rows[selected] and L.rows[selected].quest
  local open = q and not (status[q.id] and status[q.id] ~= "done")
  if q then
    love.graphics.setFont(UI.fonts.body)
    love.graphics.setColor(0.85, 0.85, 0.88)
    love.graphics.printf(about(q, status), L.text.x, L.text.y, L.text.w, "center")
  end
  if notice then
    love.graphics.setFont(UI.fonts.small)
    love.graphics.setColor(1, 0.45, 0.4, notice.alpha)
    love.graphics.printf(notice.text, L.notice.x, L.notice.y, L.notice.w, "center")
  end
  button(L.accept, "Take the job (" .. keys[1] .. ")", open and inside(L.accept, mx, my),
    open and { 0.5, 1, 0.55 } or { 0.5, 0.5, 0.5 })
  button(L.close, "Leave (" .. keys[2] .. ")", inside(L.close, mx, my), { 0.85, 0.85, 0.88 })
  love.graphics.setColor(1, 1, 1)
end

return Jobs
