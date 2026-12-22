-- Model: a vehicle's shape in 3D for the tilted camera, made of a few
-- convex parts plus its wheels.
--
-- A shape is drawn in its own px: x forward, y to its right, z up, for a
-- vehicle `size` = { length, width, height }. `Model.parts(shape, body)`
-- stretches it to a vehicle's length and width (and height, if the body
-- gives one) and paints it.
--
-- Parts, each convex so its own faces never overlap:
--
--   { stations = {...}, tops, sides, front, back }  a loft: stations along x,
--       each { x, half width at the bottom, half width at the top, z bottom,
--       z top }, joined by faces (top, sides, bottom) and closed at both
--       ends. `tops[i]` and `sides[i]` are segment i's materials; `front`
--       and `back` the end caps' ({ material, lights = material }).
--   { box = { x0, x1, y0, y1, z0, z1 }, material }  a box; a thin one laid
--       on a face is a window.
--   { tube = { x0, x1, radius, z }, material }      an eight-sided tank along x.
--
-- Materials: "paint" (the vehicle's colour, the default), "shade" (the
-- paint in shadow), "paint2" (the shape's `trim2`), or a name in
-- Model.MATERIALS. `wheels` gives the axles
-- (x), radius, how far out the wheels' faces sit and how thick they are;
-- `inline` puts one wheel per axle in the middle (a bike).

local Model = {}

Model.MATERIALS = {
  glass = { 0.2, 0.27, 0.36 },
  trim = { 0.13, 0.13, 0.14 },
  white = { 0.92, 0.92, 0.9 },
  metal = { 0.62, 0.64, 0.66 },
  chrome = { 0.78, 0.8, 0.82 },
  bed = { 0.22, 0.2, 0.19 },
  headlight = { 1, 0.95, 0.75 },
  taillight = { 0.85, 0.12, 0.1 },
}
local M = Model.MATERIALS
local TYRE = { 0.09, 0.09, 0.1 }
local HUB = { 0.55, 0.56, 0.58 }

Model.shapes = {}

-- Window slabs on both sides, `y` out from the middle, from x `from` back
-- to `to`, each `width` long with `gap` between.
local function sideWindows(list, y, z0, z1, from, to, width, gap)
  local x = from
  while x - width >= to - 0.01 do
    for _, s in ipairs({ -1, 1 }) do
      list[#list + 1] = { box = { x, x - width, s * y, s * (y + 0.4), z0, z1 }, material = "glass" }
    end
    x = x - width - gap
  end
end

-- An ordinary saloon: a bonnet that slopes to the bumper, a cabin with a
-- raked windscreen and a pillar between the side windows, four wheels.
Model.shapes.car = {
  size = { 40, 20, 14 },
  parts = {
    {
      stations = {
        { 20, 8.5, 7.2, 4.6, 7 },
        { 18.5, 10, 9, 4.2, 8.2 },
        { 7, 10, 9.3, 4.2, 8.8 },
        { -17, 10, 9.3, 4.2, 9 },
        { -20, 8.5, 7.4, 4.6, 8.2 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    {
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
  wheels = { axles = { 12, -12 }, radius = 4.2, out = 9.7, thick = 2.5 },
}

-- A hatchback: short at both ends, its roof running to an upright tailgate.
Model.shapes.hatchback = {
  size = { 44, 21, 15 },
  parts = {
    {
      stations = {
        { 22, 9, 7.6, 4.6, 7.4 },
        { 20.5, 10.5, 9.5, 4.2, 8.6 },
        { 9, 10.5, 9.8, 4.2, 9.2 },
        { -20, 10.5, 9.8, 4.2, 9.4 },
        { -22, 9.5, 8.6, 4.6, 9 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    {
      stations = {
        { 9.5, 9.5, 9.5, 9.2, 9.2 },
        { 4, 9.5, 8, 9.2, 15 },
        { -1, 9.5, 8, 9.2, 15 },
        { -3, 9.5, 8, 9.2, 15 },
        { -16, 9.5, 8, 9.2, 15 },
        { -19.5, 9.5, 9.5, 9.2, 9.2 },
      },
      tops = { "glass", "paint", "paint", "paint", "glass" },
      sides = { "glass", "glass", "paint", "glass", "glass" },
    },
  },
  wheels = { axles = { 13, -13 }, radius = 4.4, out = 10.2, thick = 2.5 },
}

-- A tall estate on big wheels.
Model.shapes.suv = {
  size = { 50, 23, 19 },
  parts = {
    {
      stations = {
        { 25, 10, 9, 5.4, 10 },
        { 23.5, 11.5, 10.5, 5, 11 },
        { 10, 11.5, 10.8, 5, 11.6 },
        { -23, 11.5, 10.8, 5, 11.8 },
        { -25, 10.5, 9.6, 5.4, 11.4 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    {
      stations = {
        { 10.5, 10.5, 10.5, 11.6, 11.6 },
        { 5.5, 10.5, 9.5, 11.6, 19 },
        { 0, 10.5, 9.5, 11.6, 19 },
        { -2.5, 10.5, 9.5, 11.6, 19 },
        { -21, 10.5, 9.5, 11.6, 19 },
        { -22.5, 10.5, 10.5, 11.6, 11.6 },
      },
      tops = { "glass", "paint", "paint", "paint", "glass" },
      sides = { "glass", "glass", "paint", "glass", "glass" },
    },
  },
  wheels = { axles = { 15, -15 }, radius = 5.2, out = 11, thick = 3 },
}

-- An open buggy: a low tub, a windscreen, a roll bar over the seats and
-- big wheels.
Model.shapes.buggy = {
  size = { 52, 24, 16 },
  parts = {
    {
      stations = {
        { 26, 8, 7, 5.6, 8.4 },
        { 23, 11, 10, 5, 10 },
        { -23, 11, 10, 5, 10.4 },
        { -26, 9.5, 8.5, 5.6, 9.6 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    { box = { 2, -16, -8, 8, 10, 10.6 }, material = "bed" }, -- the seats' tub
    { box = { 4, 2.6, -9, 9, 10, 15.5 }, material = "glass" }, -- windscreen
    { box = { -5, -7, -9.5, -8.2, 10, 16 }, material = "trim" }, -- roll bar
    { box = { -5, -7, 8.2, 9.5, 10, 16 }, material = "trim" },
    { box = { -5, -7, -9.5, 9.5, 15, 16 }, material = "trim" },
    { box = { -16, -22, -9, 9, 10.4, 12 }, material = "metal" }, -- engine
  },
  wheels = { axles = { 16, -16 }, radius = 6.2, out = 12.5, thick = 3.5 },
}

-- A pickup: a cab and an open bed with low sides.
Model.shapes.pickup = {
  size = { 52, 23, 17 },
  parts = {
    {
      stations = {
        { 26, 10, 9, 5.4, 9.8 },
        { 24.5, 11.5, 10.5, 5, 10.8 },
        { -25, 11.5, 10.5, 5, 11 },
        { -26, 10.5, 10, 5.4, 10.6 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    {
      stations = {
        { 10.5, 10.5, 10.5, 10.8, 10.8 },
        { 5, 10.5, 9.5, 10.8, 17 },
        { -4, 10.5, 9.5, 10.8, 17 },
        { -5, 10.5, 10.5, 10.8, 10.8 },
      },
      tops = { "glass", "paint", "glass" },
      sides = { "glass", "glass", "glass" },
    },
    { box = { -6, -24.5, -9.5, 9.5, 11, 11.3 }, material = "bed" },
    { box = { -6, -25.5, -11, -9.5, 11, 14 } },
    { box = { -6, -25.5, 9.5, 11, 11, 14 } },
    { box = { -24.5, -25.5, -9.5, 9.5, 11, 14 } },
  },
  wheels = { axles = { 16, -15 }, radius = 5, out = 11, thick = 3 },
}

-- A van: a short bonnet, then one tall box. `windows` puts a row of
-- windows down the sides (a minibus); without, only the doors have them.
local function van(windows)
  local parts = {
    {
      stations = {
        { 28, 10.5, 9.5, 5, 10 },
        { 26.5, 12, 11, 4.6, 11 },
        { 19, 12, 11.5, 4.6, 12.4 },
        { -28, 12, 11.5, 4.6, 12.4 },
      },
      front = { "paint", lights = "headlight" },
      back = { "paint", lights = "taillight" },
    },
    {
      stations = {
        { 20, 11.5, 11.5, 12.4, 12.4 },
        { 15, 11.5, 11.5, 12.4, 22 },
        { -27.5, 11.5, 11.5, 12.4, 22 },
        { -28, 11.5, 11.5, 12.4, 12.4 },
      },
      tops = { "glass", "paint", "paint" },
      sides = { "glass", "paint", "paint" },
    },
  }
  sideWindows(parts, 11.5, 14, 20.5, 14, 6, 8, 0)
  if windows then
    sideWindows(parts, 11.5, 14, 20.5, 3, -26, 7, 2)
  end
  parts[#parts + 1] = { box = { -28, -28.4, -8, 8, 13.5, 20.5 }, material = "glass" }
  return {
    size = { 56, 24, 22 },
    parts = parts,
    wheels = { axles = { 18, -18 }, radius = 5, out = 11.5, thick = 3 },
  }
end
Model.shapes.van = van(false)
Model.shapes.minibus = van(true)

-- A city bus: one long box with a white roof, a windscreen and a row of windows.
local busParts = {
  {
    stations = {
      { 38, 12.5, 12.5, 4.6, 26 },
      { 37.4, 13, 13, 4.2, 30 },
      { -37.4, 13, 13, 4.2, 30 },
      { -38, 12.5, 12.5, 4.6, 29 },
    },
    tops = { "paint", "white", "paint" },
    front = { "paint", lights = "headlight" },
    back = { "paint", lights = "taillight" },
  },
  { box = { 38.4, 38, -11, 11, 13, 25 }, material = "glass" },
  { box = { -38, -38.4, -10, 10, 18, 26 }, material = "glass" },
}
sideWindows(busParts, 13, 16, 25, 32, -34, 7, 1.5)
Model.shapes.bus = {
  size = { 76, 26, 30 },
  parts = busParts,
  wheels = { axles = { 24, -24 }, radius = 5.4, out = 12.2, thick = 3 },
}

-- A lorry's cab that sits over its engine, flat fronted, from x = `front`
-- back to `back`, `w` half wide and `h` high.
local function cabOver(list, front, back, w, h)
  list[#list + 1] = {
    stations = {
      { front, w - 0.5, w - 0.5, 5, h * 0.6 },
      { front - 1.5, w, w, 4.6, h },
      { back, w, w, 4.6, h },
    },
    tops = { "glass", "paint" },
    front = { "paint", lights = "headlight" },
  }
  sideWindows(list, w, h * 0.62, h * 0.92, front - 2.5, front - 8.5, 6, 0)
end

-- A chassis under the load, from x0 back to x1.
local function chassis(list, x0, x1)
  list[#list + 1] = { box = { x0, x1, -7, 7, 3.6, 6.4 }, material = "trim" }
end

-- A refrigerated lorry: a cab and a tall white box.
local reefer = {}
chassis(reefer, 20, -31)
cabOver(reefer, 32, 20, 12.5, 26)
reefer[#reefer + 1] = { box = { 19, -32, -13, 13, 6.4, 30 }, material = "paint2" }
reefer[#reefer + 1] = { box = { 18.8, 16, -9, 9, 26, 29 }, material = "metal" } -- the cooler
Model.shapes.reefer = {
  size = { 64, 26, 30 },
  trim2 = "white",
  parts = reefer,
  wheels = { axles = { 22, -19, -26 }, radius = 5, out = 11.6, thick = 3 },
}

-- A tanker: a cab and a round tank.
local tanker = {}
chassis(tanker, 18, -29)
cabOver(tanker, 31, 19, 12.5, 25)
tanker[#tanker + 1] = { tube = { 17.5, -30, 11, 17.5 }, material = "paint2" }
tanker[#tanker + 1] = { box = { 4, -8, -2, 2, 28, 29.4 }, material = "trim" } -- the walkway
Model.shapes.tanker = {
  size = { 62, 25, 29 },
  trim2 = "chrome",
  parts = tanker,
  wheels = { axles = { 21, -17, -24 }, radius = 5, out = 11.4, thick = 3 },
}

-- A tractor unit: a cab, and a bare chassis with the coupling on it.
local tractor = {}
chassis(tractor, 16, -27)
cabOver(tractor, 27, 14, 12.5, 26)
tractor[#tractor + 1] = { box = { -10, -20, -6, 6, 6.4, 8 }, material = "metal" }
tractor[#tractor + 1] = { box = { 13.8, 12, 9, 11, 6, 30 }, material = "chrome" } -- exhaust stacks
tractor[#tractor + 1] = { box = { 13.8, 12, -11, -9, 6, 30 }, material = "chrome" }
Model.shapes.tractor = {
  size = { 54, 25, 30 },
  parts = tractor,
  wheels = { axles = { 17, -12, -20 }, radius = 5, out = 11.4, thick = 3 },
}

-- A long-nosed semi: a bonnet, the cab behind it and a long chassis.
local semi = {}
chassis(semi, 10, -33)
semi[#semi + 1] = {
  stations = {
    { 34, 9, 8, 5.4, 13 },
    { 32, 10.5, 9.5, 5, 15 },
    { 20, 11, 10, 5, 16 },
  },
  front = { "chrome", lights = "headlight" },
}
semi[#semi + 1] = {
  stations = {
    { 20, 12.5, 12.5, 5, 16 },
    { 18, 12.5, 12.5, 5, 27 },
    { 6, 12.5, 12.5, 5, 27 },
  },
  tops = { "glass", "paint" },
}
sideWindows(semi, 12.5, 17, 25, 16.5, 10.5, 6, 0)
semi[#semi + 1] = { box = { -14, -24, -6, 6, 6.4, 8 }, material = "metal" }
semi[#semi + 1] = { box = { 5.8, 4, 9, 11, 6, 31 }, material = "chrome" }
semi[#semi + 1] = { box = { 5.8, 4, -11, -9, 6, 31 }, material = "chrome" }
Model.shapes.semi = {
  size = { 68, 25, 30 },
  parts = semi,
  wheels = { axles = { 26, -15, -23, -31 }, radius = 5, out = 11.4, thick = 3 },
}

-- A mine's dump truck: huge wheels, a cab on one side, a deep bed.
local dump = {
  { box = { 34, -34, -9, 9, 7, 12 }, material = "trim" },
  { box = { 35, 22, -15, 15, 10, 16 } }, -- the deck over the engine
  { box = { 33, 23, -15, -3, 16, 28 } }, -- cab
  { box = { 33.4, 33, -14, -4, 20, 27 }, material = "glass" },
  { box = { 32, 24, -15.4, -15, 20, 27 }, material = "glass" },
  {
    stations = {
      { 21, 14, 16, 12, 30 },
      { -33, 14, 16, 12, 30 },
      { -36, 14, 16, 18, 30 },
    },
    tops = { "shade", "shade" },
  },
}
Model.shapes.dump = {
  size = { 70, 32, 32 },
  parts = dump,
  wheels = { axles = { 22, -20 }, radius = 8, out = 15, thick = 5 },
}

-- A motorbike: two wheels in line, a tank and a seat, bars across.
Model.shapes.bike = {
  size = { 30, 8, 12 },
  parts = {
    {
      stations = {
        { 8, 1.6, 1.2, 5, 8 },
        { 5, 2.4, 2, 5, 10.5 },
        { -1, 2.6, 2.2, 5, 10.5 },
        { -4, 2, 1.6, 5.5, 9 },
      },
      front = { "paint", lights = "headlight" },
    },
    { box = { -1, -10, -1.8, 1.8, 9, 11 }, material = "trim" }, -- seat
    { box = { -9, -12, -1, 1, 8.5, 9.5 }, material = "taillight" },
    { box = { 9.5, 8, -4.5, 4.5, 11, 12 }, material = "chrome" }, -- bars
    { box = { -2, -11, 2.4, 3.2, 3.5, 5.5 }, material = "chrome" }, -- exhaust
  },
  wheels = { axles = { 10, -10 }, radius = 4.5, thick = 2, inline = true },
}

-- A face: points in shape px, a colour, and whether it lies on another.
local function face(list, color, points, decal)
  list[#list + 1] = { color = color, points = points, decal = decal }
end

local function loft(part, mat, sx, sy, sz)
  local faces = {}
  local rings = {}
  for i, s in ipairs(part.stations) do
    local x = s[1] * sx
    -- Bottom left, top left, top right, bottom right.
    rings[i] = {
      { x, -s[2] * sy, s[4] * sz },
      { x, -s[3] * sy, s[5] * sz },
      { x, s[3] * sy, s[5] * sz },
      { x, s[2] * sy, s[4] * sz },
    }
  end
  for i = 1, #rings - 1 do
    local a, b = rings[i], rings[i + 1]
    local top = mat(part.tops and part.tops[i] or part.material)
    local side = mat(part.sides and part.sides[i] or part.material)
    face(faces, top, { a[2], b[2], b[3], a[3] })
    face(faces, side, { a[1], b[1], b[2], a[2] })
    face(faces, side, { a[3], b[3], b[4], a[4] })
    face(faces, M.trim, { a[4], b[4], b[1], a[1] })
  end
  local function cap(ring, info, front)
    if ring[1][3] == ring[2][3] then
      return -- an edge, not a face
    end
    face(faces, mat(info and info[1] or part.material), { ring[1], ring[2], ring[3], ring[4] })
    if info and info.lights then
      -- A lamp at each top corner, a hair proud of the cap.
      local x = ring[1][1] + (front and 0.05 or -0.05)
      local zt, zb = ring[2][3] - 0.8 * sz, ring[2][3] - 2.6 * sz
      local half = ring[3][2]
      for _, sign in ipairs({ -1, 1 }) do
        local yo, yi = sign * (half - 0.7 * sy), sign * (half - 3.6 * sy)
        face(faces, M[info.lights], { { x, yo, zb }, { x, yo, zt }, { x, yi, zt }, { x, yi, zb } }, true)
      end
    end
  end
  cap(rings[1], part.front, true)
  cap(rings[#rings], part.back, false)
  return faces
end

local function box(part, mat, sx, sy, sz)
  local b = part.box
  local x0, x1, y0, y1, z0, z1 = b[1] * sx, b[2] * sx, b[3] * sy, b[4] * sy, b[5] * sz, b[6] * sz
  local c = mat(part.material)
  local faces = {}
  face(faces, c, { { x0, y0, z1 }, { x1, y0, z1 }, { x1, y1, z1 }, { x0, y1, z1 } })
  face(faces, c, { { x0, y0, z0 }, { x0, y0, z1 }, { x0, y1, z1 }, { x0, y1, z0 } })
  face(faces, c, { { x1, y0, z0 }, { x1, y0, z1 }, { x1, y1, z1 }, { x1, y1, z0 } })
  face(faces, c, { { x0, y0, z0 }, { x1, y0, z0 }, { x1, y0, z1 }, { x0, y0, z1 } })
  face(faces, c, { { x0, y1, z0 }, { x1, y1, z0 }, { x1, y1, z1 }, { x0, y1, z1 } })
  return faces
end

local function tube(part, mat, sx, sy, sz)
  local t = part.tube
  local x0, x1 = t[1] * sx, t[2] * sx
  local c = mat(part.material)
  local front, back = {}, {}
  for i = 1, 8 do
    local a = (i - 0.5) * math.pi / 4
    local y, z = math.cos(a) * t[3] * sy, (t[4] + math.sin(a) * t[3]) * sz
    front[i], back[i] = { x0, y, z }, { x1, y, z }
  end
  local faces = {}
  for i = 1, 8 do
    local j = i % 8 + 1
    face(faces, c, { front[i], back[i], back[j], front[j] })
  end
  face(faces, c, front)
  face(faces, c, back)
  return faces
end

-- One wheel: an eight-sided drum on its side, its outer face at `y`,
-- `sign` the way out.
local function wheel(x, y, r, thick, sign, sx, sz)
  local faces = {}
  local inner, outer = {}, {}
  for i = 0, 7 do
    local a = (i + 0.5) * math.pi / 4
    local px, pz = x + math.cos(a) * r * sx, (r + math.sin(a) * r) * sz
    outer[i + 1] = { px, y, pz }
    inner[i + 1] = { px, y - sign * thick, pz }
  end
  for i = 1, 8 do
    local j = i % 8 + 1
    face(faces, TYRE, { outer[i], outer[j], inner[j], inner[i] })
  end
  face(faces, TYRE, outer)
  face(faces, TYRE, inner)
  local hub = {}
  for i = 1, 8 do
    local p = outer[i]
    hub[i] = { x + (p[1] - x) * 0.45, y + sign * 0.05, r * sz + (p[3] - r * sz) * 0.45 }
  end
  face(faces, HUB, hub, true)
  return faces
end

--- The parts of `shape` stretched to vehicle `body` ({ length, width,
--- height?, color }): a list of { wheel?, faces }, each face { color,
--- points = {{x, y, z}, ...}, decal }. The wheels come first.
function Model.parts(shape, body)
  local sx = body.length / shape.size[1]
  local sy = body.width / shape.size[2]
  local sz = body.height and body.height / shape.size[3] or 1
  local function mat(name)
    if name == nil or name == "paint" then
      return body.color
    elseif name == "paint2" then
      return M[shape.trim2 or "white"]
    elseif name == "shade" then
      local c = body.color
      return { c[1] * 0.55, c[2] * 0.55, c[3] * 0.55 }
    end
    return M[name] or body.color
  end
  local list = {}
  local w = shape.wheels
  for _, ax in ipairs(w.axles) do
    if w.inline then
      list[#list + 1] = { wheel = true, faces = wheel(ax * sx, w.thick / 2 * sy, w.radius, w.thick * sy, 1, sx, sz) }
    else
      for _, sign in ipairs({ -1, 1 }) do
        local faces = wheel(ax * sx, sign * w.out * sy, w.radius, w.thick * sy, sign, sx, sz)
        list[#list + 1] = { wheel = true, faces = faces }
      end
    end
  end
  for _, part in ipairs(shape.parts) do
    local make = part.stations and loft or part.box and box or tube
    list[#list + 1] = { faces = make(part, mat, sx, sy, sz) }
  end
  return list
end

--- How high `shape` stands at its own size.
function Model.height(shape)
  return shape.size[3]
end

return Model
