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
--   View.upright(x, y, fn)          fn(x, y) drawn facing the screen at (x, y)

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
--- would be straight down.
function View.upright(x, y, fn)
  if not (active and current) then
    fn(x, y)
    return
  end
  local cam = current.camera
  local sx, sy = View.toScreen(x, y, 0, current.w, current.h, cam)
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
