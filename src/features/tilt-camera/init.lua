-- Tilt camera: the camera leans back 45 degrees, so the city is seen at an
-- angle instead of straight down, and what stands in it stands up.
--
-- The tilt itself is view.lua's, beside this file (a vertex shader over the whole world
-- draw). This feature decides when it is on: the Video setting "Camera
-- tilt" (on by default; F7 flips it in game), and only on maps made for it
-- (`View.maps`: the city, for now). Everywhere else the camera eases back
-- to straight down.
--
-- While tilted it stands things up, last of everything in the world, far
-- to near so the nearer hides the further: whatever any feature hands it
-- through the `standing` convention (docs/features.md), each a box with
-- walls (rows of windows if it asks) and its roof lifted onto them. A tall
-- box between you and the camera fades so you can still see yourself.
--
-- Purely local: nothing is sent, nothing changes in the world.

local Features = require("src.features")
local Controls = require("src.controls")
local Video = require("src.video")
local View = require("src.features.tilt-camera.view")
local Body = require("src.body")
local Person = require("src.features.tilt-camera.person")

local TiltCamera = {
  priority = 998, -- the world's last drawing: the standing boxes go over what is behind them
  faded = 0.3, -- how much of a box in front of you still shows
  fadeFrom = 50, -- px; a box this tall or taller fades when you are behind it
}

local FLOOR = 30 -- px a storey
local FORMAT = {
  { "VertexPosition", "float", 2 },
  { "VertexHeight", "float", 1 },
  { "VertexColor", "byte", 4 },
}

local meshes = {} -- key -> { south, east, west }, built once per box

local function hash(i)
  local v = math.sin(i * 12.9898 + 78.233) * 43758.5453
  return v - math.floor(v)
end

--- Two triangles for the quad a-b-c-d (each { x, y, z }), in one colour.
local function quad(out, a, b, c, d, r, g, bl)
  for _, p in ipairs({ a, b, c, a, c, d }) do
    out[#out + 1] = { p[1], p[2], p[3], r, g, bl, 1 }
  end
end

--- A wall from (x0, y0) to (x1, y1) on the ground, `height` px up, in
--- `color` darkened by `k`: a darker foot, a lighter band under the
--- parapet and, with `windows`, a grid of them, some lit. A mesh.
local function wall(x0, y0, x1, y1, height, color, k, windows, seed)
  local v = {}
  local r, g, b = math.min(1, color[1] * k), math.min(1, color[2] * k), math.min(1, color[3] * k)
  quad(v, { x0, y0, 0 }, { x1, y1, 0 }, { x1, y1, height }, { x0, y0, height }, r, g, b)
  if height >= 20 then
    quad(v, { x0, y0, 0 }, { x1, y1, 0 }, { x1, y1, 6 }, { x0, y0, 6 }, r * 0.6, g * 0.6, b * 0.6)
    quad(v, { x0, y0, height - 5 }, { x1, y1, height - 5 }, { x1, y1, height }, { x0, y0, height },
      math.min(1, r * 1.3), math.min(1, g * 1.3), math.min(1, b * 1.3))
  end
  local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
  if windows and len > 30 then
    local ux, uy = (x1 - x0) / len, (y1 - y0) / len
    local cols = math.floor((len - 12) / 22)
    local pad = (len - cols * 22) / 2
    local n = 0
    for z = 14, height - FLOOR + 6, FLOOR do
      for i = 0, cols - 1 do
        n = n + 1
        local a, e = pad + i * 22 + 4, pad + i * 22 + 18
        local wr, wg, wb = 0.16, 0.22, 0.3
        if hash(seed * 31 + n) > 0.8 then
          wr, wg, wb = 0.95, 0.85, 0.55
        end
        quad(v, { x0 + ux * a, y0 + uy * a, z }, { x0 + ux * e, y0 + uy * e, z },
          { x0 + ux * e, y0 + uy * e, z + 16 }, { x0 + ux * a, y0 + uy * a, z + 16 }, math.min(1, wr * k * 1.4),
          math.min(1, wg * k * 1.4), math.min(1, wb * k * 1.4))
      end
    end
  end
  return love.graphics.newMesh(FORMAT, v, "triangles", "static")
end

--- The three walls that can face the camera (south, east, west) of box `s`.
local function wallsOf(s)
  local c = s.color or { 0.6, 0.6, 0.6 }
  local key = table.concat({ s.x, s.y, s.w, s.h, s.height, c[1], c[2], c[3], s.windows and 1 or 0 }, ",")
  local m = meshes[key]
  if not m then
    local x0, y0, x1, y1 = s.x, s.y, s.x + s.w, s.y + s.h
    local seed = s.x * 0.37 + s.y * 0.11
    m = {
      south = wall(x0, y1, x1, y1, s.height, c, 0.62, s.windows, seed),
      east = wall(x1, y1, x1, y0, s.height, c, 0.45, s.windows, seed + 0.5),
      west = wall(x0, y0, x0, y1, s.height, c, 0.5, s.windows, seed + 0.25),
    }
    meshes[key] = m
  end
  return m
end

function TiltCamera:load()
  Controls.register("tilt", "Camera tilt on/off", "f7")
  Body.stand = Person.draw -- everyone on foot stands up while tilted
end

function TiltCamera:exitGame()
  View.setTarget(0)
  View.tilt = 0
end

function TiltCamera:update(dt)
  local city = Features.byName["city-map"]
  local here = city and View.maps[city.current]
  View.setTarget((here and Video.get("cameraTilt")) and View.ANGLE or 0)
  View.update(dt)
end

function TiltCamera:keypressed(key)
  if Controls.is("tilt", key) then
    Video.set("cameraTilt", not Video.get("cameraTilt"))
  end
end

--- Is my own spot (mx, my) hidden behind box `s`?
local function behind(s, mx, my)
  return mx and mx > s.x - 16 and mx < s.x + s.w + 16 and my < s.y + s.h + 8 and my > s.y - s.height * 1.6
end

function TiltCamera:drawAboveCars(client, camera)
  if not View.tilted() then
    return
  end
  local w, h = love.graphics.getDimensions()
  local x0, y0, x1, y1 = View.rect(camera, w, h, 300)
  local list = {}
  Features.call("standing", client, function(s)
    if s.x + s.w > x0 and s.x < x1 and s.y + s.h > y0 and s.y < y1 then
      list[#list + 1] = s
    end
  end)
  -- Far to near: the camera is to the south, so the northernmost first.
  table.sort(list, function(a, b)
    return (a.sortY or a.y + a.h) < (b.sortY or b.y + b.h)
  end)
  local mx, my = client:myPose()
  for _, s in ipairs(list) do
    if s.draw then
      love.graphics.setColor(1, 1, 1)
      s.draw()
      View.lift(0)
    else
      self:drawBox(s, camera, mx, my)
    end
  end
  love.graphics.setColor(1, 1, 1)
end

--- A box: the walls that face the camera, then its roof on top of them.
function TiltCamera:drawBox(s, camera, mx, my)
  local m = wallsOf(s)
  local alpha = 1
  if s.height >= self.fadeFrom and behind(s, mx, my) then
    alpha = self.faded
  end
  love.graphics.setColor(1, 1, 1, alpha)
  if camera.x > s.x + s.w then
    love.graphics.draw(m.east)
  elseif camera.x < s.x then
    love.graphics.draw(m.west)
  end
  love.graphics.draw(m.south)
  -- The roof draws in its own colours and can't be faded, so while you
  -- stand behind it it is left off and you see down through the walls.
  if alpha == 1 then
    View.lift(s.height)
    s.roof()
    View.lift(0)
  end
end

return TiltCamera
