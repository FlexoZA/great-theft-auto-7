-- What the minimap and the big map draw over a job's map (Borderline's
-- areas and objective rings first, now every job's): the minimap's own,
-- not for other features (they mark through `drawOnMinimap`).
--
--   Marks.areas(client, map, toMap, w)   the map's named parts (`map.zones`):
--     a dashed line where each band starts, its name in its top-left corner,
--     and the one you are in tinted gold. A zone is { name, y0, y1 } (a band
--     across the map: City 17, the Coast, Cyber Feud) or { name, x0, y0, x1,
--     y1 } (a room: Borderline, Eternal Mood).
--   Marks.ping(list, toMap)              a gold ring pinging round each { x, y }
--     of `list`: where the objective is.
--
-- The minimap draws both on every map but the city, the objectives the
-- quests feature lists (`minimapObjectives`, docs/features.md).

local UI = require("src.ui")

local Marks = {}

Marks.GOLD = { 1.00, 0.84, 0.32 }

--- `map`'s named parts, on the minimap (`w` px wide) or the big map.
function Marks.areas(client, map, toMap, w)
  if not (map and map.zones and #map.zones > 0) then
    return
  end
  local mx, my = client:myPose()
  local font = w > 300 and UI.fonts.body or UI.fonts.small
  love.graphics.setFont(font)
  local G = Marks.GOLD
  for _, z in ipairs(map.zones) do
    if z.name then
      local zx0, zx1 = z.x0 or map.left, z.x1 or map.left + map.w
      local band = zx0 <= map.left + 1 and zx1 >= map.left + map.w - 1 -- right across the map
      local x0, y0 = toMap(zx0, z.y0)
      local x1, y1 = toMap(zx1, z.y1)
      local mine = my and my >= z.y0 and my < z.y1 and (band or (mx >= zx0 and mx < zx1))
      if mine then
        love.graphics.setColor(G[1], G[2], G[3], 0.12)
        love.graphics.rectangle("fill", x0, y0, x1 - x0, y1 - y0)
      end
      if band and z.y0 > map.top then
        love.graphics.setColor(1, 1, 1, 0.6)
        for x = x0, x1, 10 do
          love.graphics.rectangle("fill", x, y0 - 0.5, 6, 1.5)
        end
      end
      -- A name only where it fits (or it's where you are), or the small map is all labels.
      local fits = font:getWidth(z.name) + 8 < x1 - x0 and font:getHeight() + 4 < y1 - y0
      if mine or fits then
        local name = z.name:upper()
        love.graphics.setColor(0, 0, 0, 0.75)
        love.graphics.print(name, x0 + 5, y0 + 4)
        if mine then
          love.graphics.setColor(G)
        else
          love.graphics.setColor(1, 1, 1, 0.85)
        end
        love.graphics.print(name, x0 + 4, y0 + 3)
      end
    end
  end
  love.graphics.setColor(1, 1, 1)
end

--- A ring pinging round each of `list` ({ x, y }s, world px).
function Marks.ping(list, toMap)
  local clock = love.timer.getTime()
  local G = Marks.GOLD
  for i, o in ipairs(list) do
    local x, y = toMap(o.x, o.y)
    local r = (clock * 0.9 + i * 0.29) % 1
    love.graphics.setLineWidth(1.5)
    love.graphics.setColor(G[1], G[2], G[3], 1 - r)
    love.graphics.circle("line", x, y, 4 + 9 * r, 20)
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.circle("line", x, y, 6, 16)
    love.graphics.setColor(G)
    love.graphics.circle("line", x, y, 5, 16)
  end
  love.graphics.setLineWidth(1)
  love.graphics.setColor(1, 1, 1)
end

return Marks
