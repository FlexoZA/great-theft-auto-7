-- Heavy tanker (cab over engine): heavy, and a tank of fuel doesn't take
-- much shooting.
return {
  name = "Tanker",
  price = 360,
  hitpoints = 180,
  topSpeed = 420,
  acceleration = 250,
  weight = 2800,
  engine = "truck",
  turning = 1.7,
  length = 62,
  time = 70,
  inputs = { iron = 8, minerals = 2, copper = 3, oil = 6, plastic = 2 },
  shape = "tanker",
}
