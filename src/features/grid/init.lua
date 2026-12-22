-- Draws the background grid. Also the smallest real example of a feature.

local View = require("src.features.tilt-camera.view")

local Grid = {
  name = "grid",
  priority = 10, -- draw early so everything else lands on top
  size = 128,
}

function Grid:drawBelowCars(_client, camera)
  love.graphics.setColor(0.25, 0.25, 0.28)
  local w, h = love.graphics.getDimensions()
  local l, t, r, b = View.rect(camera, w, h, self.size)
  local x0 = math.floor(l / self.size) * self.size
  local y0 = math.floor(t / self.size) * self.size
  for x = x0, r, self.size do
    love.graphics.line(x, t, x, b)
  end
  for y = y0, b, self.size do
    love.graphics.line(l, y, r, y)
  end
  love.graphics.setColor(1, 1, 1)
end

return Grid
