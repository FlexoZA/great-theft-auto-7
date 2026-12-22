-- Tilt camera: PROTOTYPE. F7 leans the camera back (flat, 30, 45, 60
-- degrees, then flat again) so the world is seen at an angle instead of
-- straight down. The tilt itself is src/view.lua's; this feature only
-- gives the key and stands the city's buildings up while tilted: walls with
-- rows of windows, and the roof the map already draws, lifted to the top of
-- them. A building between you and the camera fades so you can see past it.
--
-- Purely local: nothing is sent, nothing changes in the world.

local Features = require("src.features")
local View = require("src.view")

local TiltCamera = {
  priority = 998, -- over every other world drawing, so the buildings stand over what is behind them
}

local MIN_HEIGHT, MAX_HEIGHT = 70, 230
local FLOOR = 30 -- px a storey
local FADED = 0.3

local FORMAT = {
  { "VertexPosition", "float", 2 },
  { "VertexHeight", "float", 1 },
  { "VertexColor", "byte", 4 },
}

local cache = setmetatable({}, { __mode = "k" }) -- building -> { height, faces, quad }

local function hash(i)
  local v = math.sin(i * 12.9898 + 78.233) * 43758.5453
  return v - math.floor(v)
end

local function shade(c, k)
  return math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k)
end

--- Two triangles for the quad a-b-c-d (each { x, y, z }), in one colour.
local function quad(out, a, b, c, d, r, g, bl, al)
  for _, p in ipairs({ a, b, c, a, c, d }) do
    out[#out + 1] = { p[1], p[2], p[3], r, g, bl, al or 1 }
  end
end

--- A wall from (x0, y0) to (x1, y1) on the ground, `height` up, in `color`
--- darkened by `k`, with a grid of windows; a mesh.
local function wall(x0, y0, x1, y1, height, color, k, seed)
  local v = {}
  local r, g, b = shade(color, k)
  quad(v, { x0, y0, 0 }, { x1, y1, 0 }, { x1, y1, height }, { x0, y0, height }, r, g, b)
  -- A darker band along the foot, a lighter one under the parapet.
  quad(v, { x0, y0, 0 }, { x1, y1, 0 }, { x1, y1, 6 }, { x0, y0, 6 }, r * 0.6, g * 0.6, b * 0.6)
  quad(v, { x0, y0, height - 5 }, { x1, y1, height - 5 }, { x1, y1, height }, { x0, y0, height },
    math.min(1, r * 1.3), math.min(1, g * 1.3), math.min(1, b * 1.3))
  local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
  local ux, uy = (x1 - x0) / len, (y1 - y0) / len
  local cols = math.floor((len - 12) / 22)
  local pad = (len - cols * 22) / 2
  local n = 0
  for z = 14, height - FLOOR + 6, FLOOR do
    for i = 0, cols - 1 do
      n = n + 1
      local a, e = pad + i * 22 + 4, pad + i * 22 + 18
      local lit = hash(seed * 31 + n) > 0.8
      local wr, wg, wb = 0.16, 0.22, 0.3
      if lit then
        wr, wg, wb = 0.95, 0.85, 0.55
      end
      quad(v, { x0 + ux * a, y0 + uy * a, z }, { x0 + ux * e, y0 + uy * e, z },
        { x0 + ux * e, y0 + uy * e, z + 16 }, { x0 + ux * a, y0 + uy * a, z + 16 }, wr * k * 1.4, wg * k * 1.4,
        wb * k * 1.4)
    end
  end
  return love.graphics.newMesh(FORMAT, v, "triangles", "static")
end

local function built(b, i, canvas, map)
  local c = cache[b]
  if c and c.canvas == canvas then
    return c
  end
  local house = map.kind == "culdesac"
  local height = house and 45 or math.floor(MIN_HEIGHT + (MAX_HEIGHT - MIN_HEIGHT) * hash(i) ^ 1.5)
  local color = b.color or { 0.6, 0.6, 0.6 }
  local x0, y0, x1, y1 = b.x, b.y, b.x + b.w, b.y + b.h
  c = {
    canvas = canvas,
    height = height,
    south = wall(x0, y1, x1, y1, height, color, 0.62, i),
    east = wall(x1, y1, x1, y0, height, color, 0.45, i + 0.5),
    west = wall(x0, y0, x0, y1, height, color, 0.5, i + 0.25),
    quad = love.graphics.newQuad((b.x - map.left) / 2, (b.y - map.top) / 2, b.w / 2, b.h / 2, canvas:getDimensions()),
  }
  cache[b] = c
  return c
end

function TiltCamera:keypressed(key)
  if key == "f7" then
    View.cycle()
  end
end

function TiltCamera:drawAboveCars(client, camera)
  if not View.tilted() then
    return
  end
  local city = Features.byName["city-map"]
  local map, canvas = city and city.map, city and city.canvas
  if not (map and canvas and map.buildings) then
    return
  end
  local w, h = love.graphics.getDimensions()
  local x0, y0, x1, y1 = View.rect(camera, w, h, MAX_HEIGHT * 2)
  local list = {}
  for i, b in ipairs(map.buildings) do
    if b.x + b.w > x0 and b.x < x1 and b.y + b.h > y0 and b.y < y1 then
      list[#list + 1] = { b = b, i = i }
    end
  end
  -- Far to near: the camera is to the south, so the northernmost first.
  table.sort(list, function(a, b)
    return a.b.y + a.b.h < b.b.y + b.b.h
  end)
  local mx, my = client:myPose()
  for _, e in ipairs(list) do
    local b = e.b
    local c = built(b, e.i, canvas, map)
    local alpha = 1
    if mx and mx > b.x - 16 and mx < b.x + b.w + 16 and my < b.y + b.h + 8 and my > b.y - c.height * 1.6 then
      alpha = FADED
    end
    love.graphics.setColor(1, 1, 1, alpha)
    if camera.x > b.x + b.w then
      love.graphics.draw(c.east)
    elseif camera.x < b.x then
      love.graphics.draw(c.west)
    end
    love.graphics.draw(c.south)
    View.lift(c.height)
    love.graphics.draw(canvas, c.quad, b.x, b.y, 0, 2, 2)
    View.lift(0)
  end
  love.graphics.setColor(1, 1, 1)
end

return TiltCamera
