-- View: how the world is looked at, straight down or with the camera tilted
-- back so the player sees it at an angle.
--
-- The game is simulated flat (x, y on the ground) and every client draws it
-- through one 2D transform (game.lua's drawWorld: centre, scale, -camera).
-- Tilting keeps all of that. While the camera is tilted, a vertex shader
-- takes every point the 2D transform has put on the screen and lays it on
-- a ground plane seen by a camera leaning back `View.ANGLE` degrees, in
-- perspective. Nothing on the server changes, and a feature that draws flat
-- things on the ground needs no change at all.
--
-- What stands up is drawn with a height in world px: per vertex in a mesh
-- with a `VertexHeight` attribute, or for a whole draw with `View.lift(z)`.
-- What should face the screen (a name, a number) is drawn through
-- `View.upright`, so it is not squashed onto the ground.
--
-- Whether the camera tilts: the Video setting "Camera tilt", and only on
-- the maps that have been made for it (`View.maps`; the city, for now).
-- The tilt-camera feature works that out every frame and calls
-- `View.setTarget`; the angle eases there so it never snaps.
--
-- Anything that turns a screen point into a world point, or asks what part
-- of the world is on screen, must come here instead of using the window's
-- size:
--
--   View.toWorld(sx, sy, w, h, camera)    screen px -> point on the ground
--   View.toScreen(x, y, z, w, h, camera)  world point, z px up -> screen px
--   View.rect(camera, w, h, pad)          box round the ground in view
--   View.onScreen(camera, x, y, pad)      is (x, y) in it (the window's size)
--   View.corners(camera, w, h)            the four ground corners of the view
--
-- And for drawing, inside drawWorld:
--
--   View.begin(w, h, camera) / View.finish()   game.lua (and night) round the world
--   View.lift(z)                    what is drawn next stands z px off the ground
--   View.upright(x, y, fn, z)       fn(x, y) drawn facing the screen at (x, y), z px up
--   View.drawVehicle(client, c, fn) car `c` standing up, fn() its picture on top
--   View.heightOf(c)                how high car `c`'s roof is (0 straight down)
--   View.eye()                      the eye and the view, while tilted (person.lua)

local View = {
  ANGLE = 45, -- degrees from straight down, when tilted
  DISTANCE = 1.6, -- the camera's distance from what it looks at, in window heights
  PIVOT = 0.18, -- what it looks at (the player) sits this many window heights below the middle
  RATE = 4, -- per second, how fast the tilt eases in and out
  -- Map names (city-map's `CityMap.current`) drawn tilted when the setting is on.
  maps = { city = true },
  tilt = 0, -- degrees now
  target = 0, -- degrees wanted
}

local SHADER = [[
  uniform float tiltSin;
  uniform float tiltCos;
  uniform float dist;
  uniform vec2 centre;
  uniform vec2 outCentre;
  uniform float lift;
  uniform float scale;
  attribute float VertexHeight;

  vec4 position(mat4 transform_projection, vec4 vertex_position) {
    vec4 s = TransformMatrix * vertex_position;
    float X = s.x - centre.x;
    float Y = s.y - centre.y;
    float Z = (VertexHeight + lift) * scale;
    float depth = dist - Y * tiltSin - Z * tiltCos;
    float k = depth / dist;
    // Divided by k on the way to the screen: perspective, and textures stay
    // straight across a big quad (the map's canvas).
    return ProjectionMatrix * vec4(outCentre.x * k + X, outCentre.y * k + Y * tiltCos - Z * tiltSin, 0.0, k);
  }
]]

local shader = nil
local active = nil -- the shader while a tilted world is being drawn
local current = nil -- { w, h, camera } of the view being drawn

function View.tilted()
  return View.tilt > 0.5
end

--- Ask for `degrees` of tilt (0 is straight down); `update` eases toward it.
function View.setTarget(degrees)
  View.target = degrees
end

function View.update(dt)
  local k = math.min(1, View.RATE * dt)
  View.tilt = View.tilt + (View.target - View.tilt) * k
  if math.abs(View.target - View.tilt) < 0.05 then
    View.tilt = View.target
  end
end

--- The camera for a view `h` px tall: sin, cos, its distance and how far
--- below the middle the point it looks at lands, all in screen px.
local function params(h)
  local a = math.rad(View.tilt)
  -- The pivot comes in with the tilt, so easing in and out stays smooth.
  local pivot = h * View.PIVOT * math.min(1, View.tilt / View.ANGLE)
  return math.sin(a), math.cos(a), h * View.DISTANCE, pivot
end

function View.begin(w, h, camera)
  current = { w = w, h = h, camera = camera }
  if not View.tilted() then
    return
  end
  if not shader then
    local ok, made = pcall(love.graphics.newShader, SHADER)
    if not ok then
      View.maps = {} -- a machine that can't compile it plays flat
      View.tilt, View.target = 0, 0
      return
    end
    shader = made
  end
  local sn, cs, d, pivot = params(h)
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  shader:send("tiltSin", sn)
  shader:send("tiltCos", cs)
  shader:send("dist", d)
  -- The 2D transform puts the camera at (cx, cy); the shader projects round
  -- it and lands it `pivot` px lower.
  shader:send("centre", { cx, cy })
  shader:send("outCentre", { cx, cy + pivot })
  shader:send("scale", camera and camera.scale or 1)
  shader:send("lift", 0)
  love.graphics.setShader(shader)
  active = shader
end

function View.finish()
  if active then
    love.graphics.setShader()
    active = nil
  end
  current = nil
end

function View.lift(z)
  if active then
    active:send("lift", z or 0)
  end
end

--- Draw `fn(x, y)` (in world coordinates, as it always drew) facing the
--- screen at ground point (x, y): straight down that is just a call; tilted,
--- it is drawn flat on the screen where (x, y) lands, the same size as it
--- would be straight down. With `z` it is held that high off the ground
--- (a name over someone's head).
function View.upright(x, y, fn, z)
  if not (active and current) then
    fn(x, y)
    return
  end
  local cam = current.camera
  local sx, sy = View.toScreen(x, y, z or 0, current.w, current.h, cam)
  local s = cam.scale or 1
  love.graphics.push()
  love.graphics.origin()
  love.graphics.setShader()
  love.graphics.translate(sx, sy)
  love.graphics.scale(s)
  love.graphics.translate(-x, -y)
  fn(x, y)
  love.graphics.pop()
  love.graphics.setShader(active)
end

-- Vehicles ----------------------------------------------------------------

View.PERSON_HEIGHT = 25 -- px someone on foot stands, tilted (person.lua)
View.CAR_HEIGHT = 14 -- px a plain car's roof stands, tilted
View.heights = {} -- vehicle id -> how high its roof was drawn this frame (police lights ride on it)

local FORMAT = {
  { "VertexPosition", "float", 2 },
  { "VertexHeight", "float", 1 },
  { "VertexColor", "byte", 4 },
}
local carMesh = nil -- one mesh, refilled for every car
local carMeshSize = 0 -- how many vertices it holds

-- Vertex list `v` drawn through the one car mesh, grown when it is too small.
local function drawCarMesh(v)
  if #v == 0 then
    return
  end
  if #v > carMeshSize then
    carMeshSize = math.max(#v, 600)
    carMesh = love.graphics.newMesh(FORMAT, carMeshSize, "triangles", "stream")
  end
  carMesh:setVertices(v)
  carMesh:setDrawRange(1, #v)
  love.graphics.setColor(1, 1, 1)
  love.graphics.draw(carMesh)
end
local TYRES = 4 -- px of dark band along the bottom of a car's sides

--- What car `c` is like standing up: { length, width, height, color }, from
--- the first feature answering `vehicleBody(client, c)` (vehicles, for its
--- models), else a plain car's box in its palette colour.
function View.bodyOf(client, c)
  local Features = require("src.features")
  for _, f in ipairs(Features.list) do
    local body = f.vehicleBody and f:vehicleBody(client, c)
    if body then
      return body
    end
  end
  local Car = require("src.car")
  return {
    length = Car.WIDTH,
    width = Car.HEIGHT,
    height = View.CAR_HEIGHT,
    color = Car.paletteColor(c.color),
    shape = "car",
  }
end

local Model = require("src.features.tilt-camera.model")
local LIGHT = { -0.35, -0.45, 0.82 } -- toward the sun: up, a little north-west, as the shadows fall
local modelCache = {} -- "shape:length:width:height:r:g:b" -> parts, in the car's own px

local function sub(a, b)
  return a[1] - b[1], a[2] - b[2], a[3] - b[3]
end

local function centroid(points)
  local x, y, z = 0, 0, 0
  for _, p in ipairs(points) do
    x, y, z = x + p[1], y + p[2], z + p[3]
  end
  local n = #points
  return { x / n, y / n, z / n }
end

-- The parts of `body`'s shape, each face given its outward normal (the
-- parts are convex, so outward is away from the part's middle).
local function partsOf(body)
  local col = body.color
  local key = table.concat({ body.shape, body.length, body.width, body.height or "-", col[1], col[2], col[3] }, ":")
  local parts = modelCache[key]
  if parts then
    return parts
  end
  parts = Model.parts(Model.shapes[body.shape], body)
  for _, part in ipairs(parts) do
    local all = {}
    for _, f in ipairs(part.faces) do
      for _, p in ipairs(f.points) do
        all[#all + 1] = p
      end
    end
    local mid = centroid(all)
    part.mid = mid
    for _, f in ipairs(part.faces) do
      local a, b, c = f.points[1], f.points[2], f.points[3]
      local ux, uy, uz = sub(b, a)
      local vx, vy, vz = sub(c, a)
      local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
      local fc = centroid(f.points)
      if nx * (fc[1] - mid[1]) + ny * (fc[2] - mid[2]) + nz * (fc[3] - mid[3]) < 0 then
        nx, ny, nz = -nx, -ny, -nz
      end
      local len = math.sqrt(nx * nx + ny * ny + nz * nz)
      if len > 0 then
        f.normal = { nx / len, ny / len, nz / len }
      end
      f.centre = fc
    end
  end
  modelCache[key] = parts
  return parts
end

-- Car `c` as its 3D model, into vertex list `v`. Faces turned away from
-- the eye are left out; within a part none overlap (they are convex), and
-- the parts go wheels first, then the rest, each lot far to near.
local function modelVertices(c, body, v)
  local fx, fy = math.cos(c.dangle), math.sin(c.dangle)
  local x0, y0 = c.dx, c.dy
  local cam = current.camera
  local s = cam.scale or 1
  local sn, cs, d = params(current.h)
  local ex, ey, ez = cam.x, cam.y + d * sn / s, d * cs / s -- the eye, in world px
  local function world(p)
    return x0 + fx * p[1] - fy * p[2], y0 + fy * p[1] + fx * p[2], p[3]
  end
  local parts = {}
  for i, part in ipairs(partsOf(body)) do
    local _, wy, wz = world(part.mid)
    -- Wheels go first (they tuck under the body), then the rest far to near.
    parts[i] = { part = part, depth = (wy * sn + wz * cs) + (part.wheel and 0 or 1e6) }
  end
  table.sort(parts, function(a, b)
    return a.depth < b.depth
  end)
  for _, entry in ipairs(parts) do
    for _, f in ipairs(entry.part.faces) do
      local n = f.normal
      if n then
        local wnx, wny = fx * n[1] - fy * n[2], fy * n[1] + fx * n[2]
        local cx, cy, cz = world(f.centre)
        if wnx * (ex - cx) + wny * (ey - cy) + n[3] * (ez - cz) > 0 then
          local k = 0.45 + 0.55 * math.max(0, wnx * LIGHT[1] + wny * LIGHT[2] + n[3] * LIGHT[3])
          local r, g, b = f.color[1] * k, f.color[2] * k, f.color[3] * k
          local pts = f.points
          local ax, ay, az = world(pts[1])
          for j = 2, #pts - 1 do
            local bx, by, bz = world(pts[j])
            local qx, qy, qz = world(pts[j + 1])
            v[#v + 1] = { ax, ay, az, r, g, b, 1 }
            v[#v + 1] = { bx, by, bz, r, g, b, 1 }
            v[#v + 1] = { qx, qy, qz, r, g, b, 1 }
          end
        end
      end
    end
  end
end

--- While a tilted world is being drawn: the eye in world px (x, y, z), the
--- tilt's sin and cos, and the view ({ w, h, camera }); nil otherwise. For
--- what draws its own 3D (person.lua's people).
function View.eye()
  if not (active and current and current.camera) then
    return nil
  end
  local cam = current.camera
  local s = cam.scale or 1
  local sn, cs, d = params(current.h)
  return cam.x, cam.y + d * sn / s, d * cs / s, sn, cs, current
end

--- Car `c` standing up while tilted: a shadow on the road, its sides as a
--- box (tyres dark along the bottom), then `drawTop()` (the picture the car
--- always had, from above) lifted onto them. Straight down it is just
--- `drawTop()`.
function View.drawVehicle(client, c, drawTop)
  if not active then
    drawTop()
    return
  end
  local body = View.bodyOf(client, c)
  local shape = body.shape and Model.shapes[body.shape]
  local L, W, col = body.length / 2, body.width / 2, body.color
  local H = body.height or (shape and Model.height(shape)) or View.CAR_HEIGHT
  local fx, fy = math.cos(c.dangle), math.sin(c.dangle)
  local sx, sy = -fy, fx
  local x, y = c.dx, c.dy
  local corners = {
    { x + fx * L - sx * W, y + fy * L - sy * W },
    { x + fx * L + sx * W, y + fy * L + sy * W },
    { x - fx * L + sx * W, y - fy * L + sy * W },
    { x - fx * L - sx * W, y - fy * L - sy * W },
  }
  -- The shadow, down and to the right like every other, longer the taller it is.
  local o = math.min(12, 2 + H * 0.25)
  love.graphics.setColor(0, 0, 0, 0.3)
  love.graphics.polygon("fill", corners[1][1] + o, corners[1][2] + o, corners[2][1] + o, corners[2][2] + o,
    corners[3][1] + o, corners[3][2] + o, corners[4][1] + o, corners[4][2] + o)
  View.heights[c.id or c] = H
  if shape and current then
    local v = {}
    modelVertices(c, body, v)
    drawCarMesh(v)
    return
  end
  -- The four sides, the far ones first so the near ones cover them.
  local sides = {}
  for i = 1, 4 do
    local a, b = corners[i], corners[i % 4 + 1]
    local nx, ny = (b[2] - a[2]), (a[1] - b[1]) -- outward, for these corners' winding
    local len = math.sqrt(nx * nx + ny * ny)
    sides[i] = { a = a, b = b, mid = (a[2] + b[2]) / 2, light = 0.55 + 0.3 * (-(nx + ny) / (len * 1.414)) }
  end
  table.sort(sides, function(p, q)
    return p.mid < q.mid
  end)
  local v = {}
  for _, side in ipairs(sides) do
    local a, b, k = side.a, side.b, side.light
    for _, band in ipairs({ { 0, TYRES, 0.12, 0.12, 0.13 }, { TYRES, H, col[1] * k, col[2] * k, col[3] * k } }) do
      for _, p in ipairs({ { a, band[1] }, { b, band[1] }, { b, band[2] }, { a, band[1] }, { b, band[2] },
        { a, band[2] } }) do
        v[#v + 1] = { p[1][1], p[1][2], p[2], band[3], band[4], band[5], 1 }
      end
    end
  end
  drawCarMesh(v)
  View.lift(H)
  drawTop()
  View.lift(0)
end

--- How high car `c`'s roof stands right now: 0 straight down.
function View.heightOf(c)
  return active and (View.heights[c.id or c] or View.CAR_HEIGHT) or 0
end

--- The ground point under screen point (sx, sy) of a w x h view.
function View.toWorld(sx, sy, w, h, camera)
  local s = camera.scale or 1
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  if not View.tilted() then
    return camera.x + (sx - cx) / s, camera.y + (sy - cy) / s
  end
  local sn, cs, d, pivot = params(h)
  -- The shader draws screen y = cy + pivot + (Y cos) / k, with
  -- k = (d - Y sin) / d; solve for Y, then X. Above the horizon the ray
  -- never meets the ground: stop short of it.
  local u, v = sx - cx, sy - cy - pivot
  local Y = v * d / math.max(d * cs + v * sn, d * 0.05)
  local X = u * (d - Y * sn) / d
  return camera.x + X / s, camera.y + Y / s
end

--- Where world point (x, y), z px up, lands on a w x h view.
function View.toScreen(x, y, z, w, h, camera)
  local s = camera.scale or 1
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  local X, Y = (x - camera.x) * s, (y - camera.y) * s
  if not View.tilted() then
    return cx + X, cy + Y
  end
  local sn, cs, d, pivot = params(h)
  local Z = (z or 0) * s
  local k = math.max((d - Y * sn - Z * cs) / d, 0.05)
  return cx + X / k, cy + pivot + (Y * cs - Z * sn) / k
end

--- The ground under the view's four corners, clockwise from the top left:
--- x1, y1, x2, y2, x3, y3, x4, y4.
function View.corners(camera, w, h)
  local ax, ay = View.toWorld(0, 0, w, h, camera)
  local bx, by = View.toWorld(w, 0, w, h, camera)
  local cx, cy = View.toWorld(w, h, w, h, camera)
  local dx, dy = View.toWorld(0, h, w, h, camera)
  return ax, ay, bx, by, cx, cy, dx, dy
end

--- The box of ground that can be seen, padded by `pad` world px: what a
--- feature culls against. Tilted, it reaches much further up the screen.
function View.rect(camera, w, h, pad)
  pad = pad or 0
  local ax, ay, bx, by, cx, cy, dx, dy = View.corners(camera, w, h)
  return math.min(ax, dx) - pad, math.min(ay, by) - pad, math.max(bx, cx) + pad, math.max(cy, dy) + pad
end

--- Is world point (x, y) within `pad` px of the window's view? True with no camera.
function View.onScreen(camera, x, y, pad)
  if not camera then
    return true
  end
  local w, h = love.graphics.getDimensions()
  local x0, y0, x1, y1 = View.rect(camera, w, h, pad)
  return x >= x0 and x <= x1 and y >= y0 and y <= y1
end

return View
