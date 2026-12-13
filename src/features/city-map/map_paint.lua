-- What the older jobs' maps paint for the minimap and the big map
-- (layout.lua's culdesac, forest, beach and cliff call these as they finish
-- building): `map.mapMarks` the minimap alone draws (docs/features.md,
-- "mapMarks"), a `mapColor` on the cover that stands in the way, and
-- `map.objectives`, the gold ring's spot (the quests feature's
-- `minimapObjectiveList`). Data only: nothing here draws.

local MapPaint = {}

--- Karen's street: the trees on the lawns, and the turning circle (ccx, ccy).
function MapPaint.culdesac(map, ccx, ccy)
  -- The minimap: the trees on the lawns, and a gold ring in the turning circle, where she stands.
  map.mapMarks = {}
  for _, t in ipairs(map.trees) do
    map.mapMarks[#map.mapMarks + 1] = { color = { 0.18, 0.33, 0.17 }, x = t.x, y = t.y, r = 34 }
  end
  map.objectives = { { x = ccx, y = ccy } } -- quests' minimapObjectiveList
end

--- The forest (half-size hw, hh): woods, the car park, the clearings, the trail, the lair.
function MapPaint.forest(map, hw, hh)
  -- The minimap: the woods dark, the car park, clearings and the lair lighter, the trail through them in dirt.
  local woods, meadow, dirt = { 0.13, 0.25, 0.14 }, { 0.32, 0.47, 0.26 }, { 0.50, 0.40, 0.25 }
  local line = {}
  for _, n in ipairs(map.trail) do
    line[#line + 1], line[#line + 2] = n.x, n.y
  end
  map.mapMarks = {
    { color = woods, x = -hw, y = -hh, w = 2 * hw, h = 2 * hh },
    { color = meadow, x = map.cx - 320, y = map.cy - 330, w = 640, h = hh - map.cy + 330 },
  }
  for _, w in ipairs(map.waypoints) do
    local r = w == map.lair and map.lairRadius or map.clearing
    map.mapMarks[#map.mapMarks + 1] = { color = meadow, x = w.x, y = w.y, r = r }
  end
  map.mapMarks[#map.mapMarks + 1] = { color = dirt, line = line, width = 60 }
  map.objectives = { { x = map.lair.x, y = map.lair.y } } -- the minimap's gold ring (quests' minimapObjectiveList)
end

--- The landing beach, `left` to `right`: its bands, the trenches, the sandbags and hedgehogs, the flag.
function MapPaint.beach(map, left, right)
  -- The minimap: each band in the colour it is on the ground (render.lua's BEACH, a shade darker), the hill
  -- rising round the flag, the trenches across it; the sandbags and hedgehogs over them, and the flag's ring.
  local function band(b, color)
    return { color = color, x = left, y = b.y0, w = right - left, h = b.y1 - b.y0 }
  end
  local B = map.bands
  map.mapMarks = {
    band(B.hill, { 0.28, 0.40, 0.21 }),
    band(B.barracks, { 0.34, 0.36, 0.24 }),
    band(B.bunkers, { 0.36, 0.31, 0.22 }),
    band(B.beach, { 0.74, 0.66, 0.47 }),
    band(B.surf, { 0.17, 0.36, 0.45 }),
    { color = { 0.55, 0.51, 0.38 }, x = left, y = B.surf.y0 - 60, w = right - left, h = 60 },
    { color = { 0.32, 0.44, 0.23 }, x = map.flagX, y = map.flagY, r = 340 },
  }
  for _, t in ipairs(map.trenches) do
    map.mapMarks[#map.mapMarks + 1] = { color = { 0.20, 0.16, 0.11 }, x = left, y = t.y, w = right - left, h = t.h }
  end
  local mapColor = { sandbag = { 0.62, 0.55, 0.38 }, hedgehog = { 0.24, 0.24, 0.26 } }
  for _, o in ipairs(map.cover) do
    o.mapColor = mapColor[o.kind]
  end
  map.objectives = { { x = map.flagX, y = map.flagY } } -- the minimap's gold ring (quests' minimapObjectiveList)
end

--- The bluff, `left` to `right` from `top`, the cliff's lip at `cliffY`.
function MapPaint.cliff(map, left, right, top, cliffY)
  -- The minimap: the plateau drier than the meadow, the ramp up in dirt, the trees as dark dots; over them the
  -- cliff's rock, the walls and the rocks; and a gold ring at the top of the ramp, the way up to him.
  local R = map.ramp
  map.mapMarks = {
    { color = { 0.36, 0.42, 0.24 }, x = left, y = top, w = right - left, h = cliffY - top },
    { color = { 0.48, 0.40, 0.27 }, x = R.x0, y = R.y0, w = R.x1 - R.x0, h = R.y1 - R.y0 },
  }
  for _, t in ipairs(map.trees) do
    map.mapMarks[#map.mapMarks + 1] = { color = { 0.16, 0.30, 0.16 }, x = t.x, y = t.y, r = t.r }
  end
  local mapColor = { cliff = { 0.30, 0.27, 0.24 }, wall = { 0.58, 0.56, 0.52 }, rock = { 0.47, 0.46, 0.44 } }
  for _, o in ipairs(map.cover) do
    o.mapColor = mapColor[o.kind]
  end
  map.objectives = { { x = math.floor((R.x0 + R.x1) / 2), y = R.y0 } } -- quests' minimapObjectiveList
end

return MapPaint
