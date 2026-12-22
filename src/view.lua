-- View: how the world is looked at. PROTOTYPE for the tilted camera.
--
-- The game is simulated flat (x, y on the ground) and everything is drawn
-- through one 2D transform (game.lua's drawWorld: centre, scale, -camera).
-- The view keeps all of that and, while the camera is tilted, sets a vertex
-- shader that takes every point the 2D transform has placed on the screen
-- and lays it on a ground plane seen by a camera leaning back by `tilt`
-- degrees, in perspective. No feature changes how it draws for this.
--
-- Things that stand up (a building's walls, its roof) are drawn with a
-- height: per vertex in a mesh with a `VertexHeight` attribute, or for a
-- whole draw with `View.lift(z)`. Heights are world px, like x and y.
--
-- The camera sits `DISTANCE` window heights from what it looks at, and what
-- it looks at (the player) sits `PIVOT` window heights below the middle of
-- the screen so more of the road ahead shows.
--
--   View.begin(w, h, camera)   before drawing the world into a w x h view
--   View.finish()              after
--   View.lift(z)               what is drawn next stands z px off the ground
--   View.toWorld(sx, sy, w, h, camera)    screen px -> ground point
--   View.toScreen(x, y, z, w, h, camera)  world point -> screen px
--   View.rect(camera, w, h, pad)          the ground in view, as a box
--   View.cycle()               flat -> 30 -> 45 -> 60 degrees -> flat

local View = {
  tilt = 0, -- degrees from straight down
  steps = { 0, 30, 45, 60 },
  DISTANCE = 1.6,
  PIVOT = 0.18,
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
    vec4 p = ProjectionMatrix * vec4(outCentre.x * k + X, outCentre.y * k + Y * tiltCos - Z * tiltSin, 0.0, k);
    // Nearer is smaller depth: kept in 0..1 for a depth buffer later.
    p.z = clamp(depth / (dist * 4.0), 0.0, 1.0) * p.w;
    return p;
  }
]]

local shader = nil
local active = nil -- the shader while a tilted world is being drawn

function View.tilted()
  return View.tilt > 0.5
end

function View.cycle()
  local i = 1
  for n, t in ipairs(View.steps) do
    if math.abs(t - View.tilt) < 0.5 then
      i = n
    end
  end
  View.tilt = View.steps[i % #View.steps + 1]
  return View.tilt
end

--- The camera for a w x h view: sin, cos, distance (screen px), the screen
--- point the camera looks at (sx, sy) and the focus offset below centre.
local function params(w, h)
  local a = math.rad(View.tilt)
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  return math.sin(a), math.cos(a), h * View.DISTANCE, cx, cy, h * View.PIVOT
end

function View.begin(w, h, camera)
  if not View.tilted() then
    return
  end
  if not shader then
    shader = love.graphics.newShader(SHADER)
  end
  local sn, cs, d, cx, cy, pivot = params(w, h)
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
end

function View.lift(z)
  if active then
    active:send("lift", z or 0)
  end
end

--- The ground point under screen point (sx, sy) of a w x h view.
function View.toWorld(sx, sy, w, h, camera)
  local s = camera.scale or 1
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  if not View.tilted() then
    return camera.x + (sx - cx) / s, camera.y + (sy - cy) / s
  end
  local sn, cs, d, _, _, pivot = params(w, h)
  -- The shader draws screen y = cy + pivot + (Y cos) / k, with
  -- k = (d - Y sin) / d; solve for Y, then X.
  local u, v = sx - cx, sy - cy - pivot
  -- Above the horizon the ray never meets the ground: stop short of it.
  local Y = v * d / math.max(d * cs + v * sn, d * 0.05)
  local X = u * (d - Y * sn) / d
  return camera.x + X / s, camera.y + Y / s
end

--- Where world point (x, y), z px up, lands on a w x h view.
function View.toScreen(x, y, z, w, h, camera)
  local s = camera.scale or 1
  local cx, cy = math.floor(w / 2), math.floor(h / 2)
  local X, Yt = (x - camera.x) * s, (y - camera.y) * s
  if not View.tilted() then
    return cx + X, cy + Yt
  end
  local sn, cs, d, _, _, pivot = params(w, h)
  local Z = (z or 0) * s
  local k = (d - Yt * sn - Z * cs) / d
  return cx + X / k, cy + pivot + (Yt * cs - Z * sn) / k
end

--- The box of ground that can be seen, padded by `pad` world px: what a
--- feature should cull against instead of the window's size.
function View.rect(camera, w, h, pad)
  pad = pad or 0
  local x0, y0 = math.huge, math.huge
  local x1, y1 = -math.huge, -math.huge
  for _, c in ipairs({ { 0, 0 }, { w, 0 }, { 0, h }, { w, h } }) do
    local x, y = View.toWorld(c[1], c[2], w, h, camera)
    x0, y0 = math.min(x0, x), math.min(y0, y)
    x1, y1 = math.max(x1, x), math.max(y1, y)
  end
  return x0 - pad, y0 - pad, x1 + pad, y1 + pad
end

return View
