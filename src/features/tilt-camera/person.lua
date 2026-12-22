-- Person: someone on foot as a low-poly figure for the tilted camera, in
-- the same style as the cars (model.lua): boxes and octagonal drums, each
-- face shaded by the sun and the ones turned away left out.
--
-- It draws whatever `Body.person` draws (players, the crowd, police, every
-- enemy built on the core's person), from the same `look`: shirt, pants,
-- skin, hair, shoes, hat (and brim), hood, vest, pack, gun, punch, panic
-- and alpha. The legs and arms swing with the stride; a gun is held out in
-- both hands, a punch thrown with the right, a panic flings both arms up.
--
-- The figure is drawn in its own px, x forward, y to its right, z up, at
-- the flat person's size (17 across the shoulders, Body.SHOULDERS), 25 tall
-- (View.PERSON_HEIGHT).
-- Whatever transform the caller drew under (a boss scaled up, a rider on a
-- truck) carries over: it is read off the 2D transform, so a figure scaled
-- up stands that much taller too.

local Body = require("src.body")
local View = require("src.features.tilt-camera.view")

local Person = {}

local LIGHT = { -0.35, -0.45, 0.82 } -- toward the sun, as view.lua's cars
local EYES = { 0.12, 0.1, 0.1 }
local GUN = { 0.1, 0.1, 0.12 }
local HIP, SHOULDER = 10.5, 18.5 -- px up: where the legs and the arms hang from
local LEG_Y, ARM_Y = 2.2, 6.7 -- px out from the middle

local FORMAT = {
  { "VertexPosition", "float", 2 },
  { "VertexHeight", "float", 1 },
  { "VertexColor", "byte", 4 },
}
local mesh, meshSize = nil, 0
local verts, used = {}, 0 -- reused vertex tables, and how many this figure took

local function shade(c, k)
  return { math.min(1, c[1] * k), math.min(1, c[2] * k), math.min(1, c[3] * k) }
end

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

--- A convex part from its faces (point lists), each face given its outward
--- normal and centre; `decals` (faces lying on it) are drawn after it.
local function part(faces, joint, bias)
  local all = {}
  for _, f in ipairs(faces) do
    for _, p in ipairs(f.points) do
      all[#all + 1] = p
    end
  end
  local mid = centroid(all)
  for _, f in ipairs(faces) do
    local a, b, c = f.points[1], f.points[2], f.points[3]
    local ux, uy, uz = sub(b, a)
    local vx, vy, vz = sub(c, a)
    local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
    local fc = centroid(f.points)
    if not f.decal and nx * (fc[1] - mid[1]) + ny * (fc[2] - mid[2]) + nz * (fc[3] - mid[3]) < 0 then
      nx, ny, nz = -nx, -ny, -nz
    end
    local len = math.sqrt(nx * nx + ny * ny + nz * nz)
    f.normal = len > 0 and { nx / len, ny / len, nz / len } or { 0, 0, 1 }
    f.centre = fc
  end
  return { faces = faces, mid = mid, joint = joint, bias = bias or 0 }
end

--- A box that may narrow toward its top: x0..x1, y0..y1 at z0, the top's
--- x and y pulled in by `tx`, `ty` (negative widens it), up to z1.
local function box(color, x0, x1, y0, y1, z0, z1, tx, ty)
  tx, ty = tx or 0, ty or 0
  local b = { { x0, y0, z0 }, { x1, y0, z0 }, { x1, y1, z0 }, { x0, y1, z0 } }
  local t = {
    { x0 + tx, y0 + ty, z1 },
    { x1 - tx, y0 + ty, z1 },
    { x1 - tx, y1 - ty, z1 },
    { x0 + tx, y1 - ty, z1 },
  }
  local faces = {
    { color = color, points = { t[1], t[2], t[3], t[4] } },
    { color = color, points = { b[4], b[3], b[2], b[1] } },
  }
  for i = 1, 4 do
    local j = i % 4 + 1
    faces[#faces + 1] = { color = color, points = { b[i], b[j], t[j], t[i] } }
  end
  return faces
end

--- An octagonal drum standing on end round (cx, cy), radius `r` at z0 and
--- `rt` at z1: a head, a cap, a hood.
local function drum(color, cx, cy, r, rt, z0, z1)
  local lo, hi = {}, {}
  for i = 1, 8 do
    local a = (i - 0.5) * math.pi / 4
    local c, s = math.cos(a), math.sin(a)
    lo[i] = { cx + c * r, cy + s * r, z0 }
    hi[i] = { cx + c * rt, cy + s * rt, z1 }
  end
  local faces = {}
  for i = 1, 8 do
    local j = i % 8 + 1
    faces[#faces + 1] = { color = color, points = { lo[i], lo[j], hi[j], hi[i] } }
  end
  local top, bottom = {}, {}
  for i = 1, 8 do
    top[i], bottom[i] = hi[i], lo[9 - i]
  end
  faces[#faces + 1] = { color = color, points = top }
  faces[#faces + 1] = { color = color, points = bottom }
  return faces
end

--- A flat quad facing forward at x, from y0..y1 and z0..z1: an eye.
local function decal(color, x, y0, y1, z0, z1)
  return { color = color, decal = true, points = { { x, y0, z0 }, { x, y1, z0 }, { x, y1, z1 }, { x, y0, z1 } } }
end

local function append(list, more)
  for _, f in ipairs(more) do
    list[#list + 1] = f
  end
  return list
end

-- One leg hanging from the hip at `y`: the trouser leg, a shoe that pokes
-- forward.
local function leg(y, pants, shoes)
  return {
    part(box(pants, -1.5, 1.5, y - 1.6, y + 1.6, 1.6, HIP + 0.5), { 0, y, HIP }),
    part(box(shoes, -1.4, 3, y - 1.5, y + 1.5, 0, 1.8), { 0, y, HIP }),
  }
end

-- One arm hanging from the shoulder at `y`: a sleeve, then bare skin and a
-- hand at the end.
local function arm(y, shirt, skin)
  local x0, x1, y0, y1 = -1.1, 1.1, y - 1.1, y + 1.1
  return {
    part(box(shirt, x0, x1, y0, y1, SHOULDER - 3.8, SHOULDER + 0.4), { 0, y, SHOULDER }),
    part(box(skin, x0 + 0.1, x1 - 0.1, y0 + 0.1, y1 - 0.1, SHOULDER - 8.6, SHOULDER - 3.8), { 0, y, SHOULDER }),
  }
end

local cache = setmetatable({}, { __mode = "k" }) -- look -> { key, parts }

local function keyOf(look)
  local out = {}
  for _, k in ipairs({ "shirt", "pants", "skin", "hair", "shoes", "hat", "hood", "vest", "pack" }) do
    local c = look[k]
    out[#out + 1] = c and (c[1] .. "," .. c[2] .. "," .. c[3]) or "-"
  end
  out[#out + 1] = look.brim and "b" or ""
  out[#out + 1] = look.gun and (look.gunLength or Body.GUN) or ""
  return table.concat(out, ";")
end

--- The figure for `look` at rest: a list of parts, each tagged with the
--- limb it belongs to ("legL", "armR", ...) or none.
local function build(look)
  local shirt = look.shirt or { 0.6, 0.6, 0.65 }
  local pants = look.pants or Body.PANTS
  local skin = look.skin or Body.SKIN
  local shoes = look.shoes or Body.SHOES
  local list = {}
  local function add(parts, limb)
    for _, p in ipairs(parts) do
      p.limb = limb
      list[#list + 1] = p
    end
  end
  add(leg(-LEG_Y, pants, shoes), "legL")
  add(leg(LEG_Y, pants, shoes), "legR")
  add({ part(box(pants, -2, 2, -4.1, 4.1, HIP - 1, HIP + 1.6)) })
  -- The chest widens to the shoulders, lit like the cars.
  add({ part(box(shirt, -2.2, 2.2, -4.3, 4.3, HIP + 1.2, SHOULDER, -0.4, -1.3)) })
  if look.vest then
    add({ part(box(look.vest, -2.75, 2.75, -3.8, 3.8, HIP + 1.8, SHOULDER - 0.5, -0.1, -0.6), nil, 0.05) })
  end
  if look.pack then
    add({ part(box(look.pack, -5.2, -2.3, -3.2, 3.2, HIP + 2, SHOULDER - 0.8, 0, 0.2)) })
  end
  add(arm(-ARM_Y, shirt, skin), "armL")
  add(arm(ARM_Y, shirt, skin), "armR")
  -- The head, with eyes looking forward.
  local hx, r = 0.3, 2.9
  local face = r * math.cos(math.pi / 8) + hx + 0.02
  add({
    part(append(drum(skin, hx, 0, r, r, SHOULDER + 0.4, SHOULDER + 6.2), {
      decal(EYES, face, -1.5, -0.6, SHOULDER + 3, SHOULDER + 3.9),
      decal(EYES, face, 0.6, 1.5, SHOULDER + 3, SHOULDER + 3.9),
    })),
  })
  -- What covers the head sits on top of it, so it is drawn after it
  -- (the bias); what hangs down the back stays behind the face.
  if look.hood then
    add({ part(drum(look.hood, -0.4, 0, 3.5, 3, SHOULDER + 4.2, SHOULDER + 7.2), nil, 2) })
    add({ part(box(look.hood, -3.8, -0.4, -3.2, 3.2, SHOULDER - 0.2, SHOULDER + 5), nil, 0.04) })
  elseif look.hat then
    add({ part(drum(look.hat, hx, 0, 3.2, 2.7, SHOULDER + 4.6, SHOULDER + 7.2), nil, 2) })
    if look.brim then
      add({ part(box(shade(look.hat, 0.8), 2, 5.2, -2.4, 2.4, SHOULDER + 4.6, SHOULDER + 5.2), nil, 2.1) })
    end
  else
    local hair = look.hair or Body.HAIR
    add({ part(drum(hair, -0.3, 0, 3.2, 2.5, SHOULDER + 4.8, SHOULDER + 7), nil, 2) })
    add({ part(box(hair, -3.3, -0.6, -2.6, 2.6, SHOULDER + 1.2, SHOULDER + 5), nil, 0.04) })
  end
  if look.gun then
    local tip = 8 + (look.gunLength or Body.GUN)
    add({ part(box(GUN, 5, tip, -0.8, 0.8, SHOULDER - 2.6, SHOULDER - 1.2)) })
  end
  return list
end

local function partsOf(look)
  local key = keyOf(look)
  local entry = cache[look]
  if not entry or entry.key ~= key then
    entry = { key = key, parts = build(look) }
    cache[look] = entry
  end
  return entry.parts
end

--- A rotation: yaw about z, then pitch about y (+ swings a hanging limb
--- forward), then roll about x (+ swings it out to the right), as 3x3.
local function rotation(yaw, pitch, roll)
  local cy, sy = math.cos(yaw), math.sin(yaw)
  local cp, sp = math.cos(pitch), math.sin(pitch)
  local cr, sr = math.cos(roll), math.sin(roll)
  local ry = {
    { cp, 0, -sp },
    { 0, 1, 0 },
    { sp, 0, cp },
  }
  local rx = {
    { 1, 0, 0 },
    { 0, cr, -sr },
    { 0, sr, cr },
  }
  local rz = {
    { cy, -sy, 0 },
    { sy, cy, 0 },
    { 0, 0, 1 },
  }
  local function mul(a, b)
    local m = {}
    for i = 1, 3 do
      m[i] = {}
      for j = 1, 3 do
        m[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
      end
    end
    return m
  end
  return mul(rz, mul(ry, rx))
end

--- How each limb is turned this frame, from the stride and what they do.
local function poses(swing, look)
  local s = swing * 0.32
  local p = {
    legL = rotation(0, s, 0),
    legR = rotation(0, -s, 0),
    armL = rotation(0, -s * 0.9, -0.08),
    armR = rotation(0, s * 0.9, 0.08),
  }
  if look.gun then
    p.armL = rotation(0.55, 1.4, 0)
    p.armR = rotation(-0.55, 1.4, 0)
  elseif look.panic then
    p.armL = rotation(0, 0.4, -2.3)
    p.armR = rotation(0, 0.4, 2.3)
  elseif look.punch then
    p.armR = rotation(-0.3, 1.55, 0)
  end
  return p
end

local function apply(m, joint, q)
  local x, y, z = q[1] - joint[1], q[2] - joint[2], q[3] - joint[3]
  return joint[1] + m[1][1] * x + m[1][2] * y + m[1][3] * z, joint[2] + m[2][1] * x + m[2][2] * y + m[2][3] * z,
    joint[3] + m[3][1] * x + m[3][2] * y + m[3][3] * z
end

local function turn(m, n)
  return m[1][1] * n[1] + m[1][2] * n[2] + m[1][3] * n[3], m[2][1] * n[1] + m[2][2] * n[2] + m[2][3] * n[3],
    m[3][1] * n[1] + m[3][2] * n[2] + m[3][3] * n[3]
end

local function vertex(x, y, z, r, g, b, a)
  used = used + 1
  local t = verts[used]
  if not t then
    t = {}
    verts[used] = t
  end
  t[1], t[2], t[3], t[4], t[5], t[6], t[7] = x, y, z, r, g, b, a
end

local function flush()
  if used == 0 then
    return
  end
  if used > meshSize then
    meshSize = math.max(used, 1200)
    mesh = love.graphics.newMesh(FORMAT, meshSize, "triangles", "stream")
  end
  for i = used + 1, #verts do
    verts[i] = nil
  end
  mesh:setVertices(verts)
  mesh:setDrawRange(1, used)
  love.graphics.draw(mesh)
end

--- Draws a person standing up, if the camera is tilted; false when it is
--- not (the caller draws the flat one). `Body.person`'s arguments.
function Person.draw(x, y, angle, swing, look)
  local ex, ey, ez, sn, cs, view = View.eye()
  if not ex then
    return false
  end
  local alpha = look.alpha or 1
  -- The shadow on the ground, under the caller's transform as it always was.
  if look.shadow ~= false then
    love.graphics.setColor(0, 0, 0, 0.3 * alpha)
    love.graphics.ellipse("fill", x + 2.5, y + 2.5, Body.SHOULDERS * 0.85, Body.SHOULDERS * 0.85, 14)
  end
  -- Where the caller's (x, y) and its axes land in the world, through
  -- whatever it pushed: the figure's forward and right in world px.
  local cam = view.camera
  local s = cam.scale or 1
  local cx, cy = math.floor(view.w / 2), math.floor(view.h / 2)
  local camx, camy = math.floor(cam.x), math.floor(cam.y)
  local function world(px, py)
    local sx, sy = love.graphics.transformPoint(px, py)
    return camx + (sx - cx) / s, camy + (sy - cy) / s
  end
  local ox, oy = world(x, y)
  local ca, sa = math.cos(angle), math.sin(angle)
  local fx, fy = world(x + ca, y + sa)
  local rx, ry = world(x - sa, y + ca)
  fx, fy, rx, ry = fx - ox, fy - oy, rx - ox, ry - oy
  local k = math.sqrt(fx * fx + fy * fy) -- how much bigger the caller drew it
  if k < 1e-6 then
    return true
  end
  local pose = poses(swing or 0, look)
  local order = {}
  for i, p in ipairs(partsOf(look)) do
    local m = p.limb and pose[p.limb]
    local mx, my, mz = p.mid[1], p.mid[2], p.mid[3]
    if m then
      mx, my, mz = apply(m, p.joint, p.mid)
    end
    local wy, wz = oy + fy * mx + ry * my, mz * k
    order[i] = { part = p, m = m, depth = wy * sn + wz * cs + p.bias * k }
  end
  table.sort(order, function(a, b)
    return a.depth < b.depth
  end)
  used = 0
  for _, o in ipairs(order) do
    local p, m = o.part, o.m
    for _, f in ipairs(p.faces) do
      local nx, ny, nz = f.normal[1], f.normal[2], f.normal[3]
      local qx, qy, qz = f.centre[1], f.centre[2], f.centre[3]
      if m then
        nx, ny, nz = turn(m, f.normal)
        qx, qy, qz = apply(m, p.joint, f.centre)
      end
      local wnx, wny = (fx * nx + rx * ny) / k, (fy * nx + ry * ny) / k
      local wcx, wcy, wcz = ox + fx * qx + rx * qy, oy + fy * qx + ry * qy, qz * k
      if wnx * (ex - wcx) + wny * (ey - wcy) + nz * (ez - wcz) > 0 then
        local light = 0.45 + 0.55 * math.max(0, wnx * LIGHT[1] + wny * LIGHT[2] + nz * LIGHT[3])
        local c = f.color
        local r, g, b = c[1] * light, c[2] * light, c[3] * light
        local pts = f.points
        local wx, wy, wz = {}, {}, {}
        for j, q in ipairs(pts) do
          local px, py, pz = q[1], q[2], q[3]
          if m then
            px, py, pz = apply(m, p.joint, q)
          end
          wx[j], wy[j], wz[j] = ox + fx * px + rx * py, oy + fy * px + ry * py, pz * k
        end
        for j = 2, #pts - 1 do
          vertex(wx[1], wy[1], wz[1], r, g, b, alpha)
          vertex(wx[j], wy[j], wz[j], r, g, b, alpha)
          vertex(wx[j + 1], wy[j + 1], wz[j + 1], r, g, b, alpha)
        end
      end
    end
  end
  -- Drawn in world px, so under the camera's own transform.
  love.graphics.push()
  love.graphics.origin()
  love.graphics.translate(cx, cy)
  love.graphics.scale(s)
  love.graphics.translate(-camx, -camy)
  love.graphics.setColor(1, 1, 1)
  flush()
  love.graphics.pop()
  return true
end

return Person
