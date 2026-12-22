-- Model: a vehicle's shape in 3D for the tilted camera, made of a few
-- convex parts lofted through cross-sections, plus its wheels.
--
-- Shapes are drawn in a car's own px: x forward, y to its right, z up,
-- for a car 40 long, 20 wide and 14 high. `Model.parts(shape, body)`
-- stretches one to a vehicle's size and paints it.
--
-- A part is a loft: stations along x, each { x, half width at the bottom,
-- half width at the top, z bottom, z top }. Its faces join one station to
-- the next (top, sides, bottom) and close both ends. `tops` and `sides`
-- name what each segment is made of: "paint", "glass" or "trim".

local Model = {}

local GLASS = { 0.2, 0.27, 0.36 }
local TRIM = { 0.13, 0.13, 0.14 }
local TYRE = { 0.09, 0.09, 0.1 }
local HUB = { 0.55, 0.56, 0.58 }
local HEADLIGHT = { 1, 0.95, 0.75 }
local TAILLIGHT = { 0.85, 0.12, 0.1 }

Model.shapes = {}

-- An ordinary saloon: a body with a bonnet that slopes to the bumper, a
-- cabin with a raked windscreen, a pillar between the side windows, and
-- four wheels half under the sills.
Model.shapes.car = {
  size = { 40, 20, 14 },
  parts = {
    {
      name = "body",
      stations = {
        { 20, 8.5, 7.2, 4.6, 7 },
        { 18.5, 10, 9, 4.2, 8.2 },
        { 7, 10, 9.3, 4.2, 8.8 },
        { -17, 10, 9.3, 4.2, 9 },
        { -20, 8.5, 7.4, 4.6, 8.2 },
      },
      tops = { "paint", "paint", "paint", "paint" },
      sides = { "paint", "paint", "paint", "paint" },
      front = { "paint", lights = HEADLIGHT },
      back = { "paint", lights = TAILLIGHT },
    },
    {
      name = "cabin",
      stations = {
        { 7.5, 9, 9, 8.8, 8.8 },
        { 2, 9, 7.6, 8.8, 14 },
        { -2.5, 9, 7.6, 8.8, 14 },
        { -4.5, 9, 7.6, 8.8, 14 },
        { -9.5, 9, 7.6, 8.8, 14 },
        { -14.5, 9, 9, 8.8, 8.8 },
      },
      tops = { "glass", "paint", "paint", "paint", "glass" },
      sides = { "glass", "glass", "paint", "glass", "glass" },
    },
  },
  -- x of each axle, the wheels' radius and how far out their faces sit.
  wheels = { axles = { 12, -12 }, radius = 4.2, out = 9.7, thick = 2.5 },
}

local function material(name, paint)
  if name == "glass" then
    return GLASS
  elseif name == "trim" then
    return TRIM
  end
  return paint
end

-- A quad (or triangle) face: four points in car px and a colour.
local function face(list, color, a, b, c, d, decal)
  list[#list + 1] = { color = color, points = d and { a, b, c, d } or { a, b, c }, decal = decal }
end

local function loft(part, paint, sx, sy, sz)
  local faces = {}
  local rings = {}
  for i, s in ipairs(part.stations) do
    local x = s[1] * sx
    -- Corners round the station: bottom left, top left, top right, bottom right.
    rings[i] = {
      { x, -s[2] * sy, s[4] * sz },
      { x, -s[3] * sy, s[5] * sz },
      { x, s[3] * sy, s[5] * sz },
      { x, s[2] * sy, s[4] * sz },
    }
  end
  for i = 1, #rings - 1 do
    local a, b = rings[i], rings[i + 1]
    local top, side = material(part.tops[i], paint), material(part.sides[i], paint)
    -- Each wound so it faces outward (anticlockwise seen from outside).
    face(faces, top, a[2], b[2], b[3], a[3])
    face(faces, side, a[1], b[1], b[2], a[2])
    face(faces, side, a[3], b[3], b[4], a[4])
    face(faces, TRIM, a[4], b[4], b[1], a[1])
  end
  local first, last = rings[1], rings[#rings]
  local function cap(ring, info, front)
    if ring[1][3] == ring[2][3] then
      return -- an edge, not a face
    end
    local color = info and material(info[1], paint) or paint
    if front then
      face(faces, color, ring[4], ring[3], ring[2], ring[1])
    else
      face(faces, color, ring[1], ring[2], ring[3], ring[4])
    end
    if info and info.lights then
      -- A lamp at each top corner of the cap, a little proud of it.
      local x = ring[1][1] + (front and 0.05 or -0.05)
      local zt, zb = ring[2][3] - 0.8 * sz, ring[2][3] - 2.6 * sz
      for _, sign in ipairs({ -1, 1 }) do
        local half = ring[3][2]
        local yo, yi = sign * (half - 0.7 * sy), sign * (half - 3.6 * sy)
        local p1, p2, p3, p4 = { x, yo, zb }, { x, yo, zt }, { x, yi, zt }, { x, yi, zb }
        if (sign > 0) == front then
          face(faces, info.lights, p1, p2, p3, p4, true)
        else
          face(faces, info.lights, p4, p3, p2, p1, true)
        end
      end
    end
  end
  cap(first, part.front, true)
  cap(last, part.back, false)
  return faces
end

-- One wheel as an octagonal drum on its side, wound outward.
local function wheel(x, y, r, thick, sx, sz)
  local faces = {}
  local inner, outer = {}, {}
  local sign = y > 0 and 1 or -1
  for i = 0, 7 do
    local a = (i + 0.5) * math.pi / 4
    local px, pz = x + math.cos(a) * r * sx, r * sz + math.sin(a) * r * sz
    outer[i + 1] = { px, y, pz }
    inner[i + 1] = { px, y - sign * thick, pz }
  end
  for i = 1, 8 do
    local j = i % 8 + 1
    if sign > 0 then
      face(faces, TYRE, outer[i], outer[j], inner[j], inner[i])
    else
      face(faces, TYRE, inner[i], inner[j], outer[j], outer[i])
    end
  end
  local tread = {}
  for i = 1, 8 do
    tread[i] = outer[sign > 0 and (9 - i) or i]
  end
  faces[#faces + 1] = { color = TYRE, points = tread }
  -- The hub, a smaller octagon just proud of the tyre.
  local hub = {}
  for i = 1, 8 do
    local p = tread[i]
    hub[i] = { x + (p[1] - x) * 0.45, y + sign * 0.05, r * sz + (p[3] - r * sz) * 0.45 }
  end
  faces[#faces + 1] = { color = HUB, points = hub, decal = true }
  return faces
end

--- The parts of `shape` stretched to vehicle `body` ({ length, width,
--- height, color }): a list of { name, faces }, where each face is
--- { color, points = {{x, y, z}, ...}, decal }. The wheels come first.
function Model.parts(shape, body)
  local sx = body.length / shape.size[1]
  local sy = body.width / shape.size[2]
  local sz = body.height / shape.size[3]
  local paint = body.color
  local list = {}
  local w = shape.wheels
  for _, ax in ipairs(w.axles) do
    for _, sign in ipairs({ -1, 1 }) do
      list[#list + 1] = { name = "wheel", faces = wheel(ax * sx, sign * w.out * sy, w.radius, w.thick * sy, sx, sz) }
    end
  end
  for _, part in ipairs(shape.parts) do
    list[#list + 1] = { name = part.name, faces = loft(part, paint, sx, sy, sz) }
  end
  return list
end

return Model
