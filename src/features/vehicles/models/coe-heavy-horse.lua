-- Heavy truck tractor (cab over engine), no trailer: all engine, so it pulls
-- away quicker than the other trucks.
return {
  name = "Truck Tractor",
  price = 320,
  hitpoints = 220,
  topSpeed = 470,
  acceleration = 300,
  weight = 2600,
  engine = "truck",
  turning = 1.9,
  length = 54,
  time = 60,
  inputs = { iron = 7, minerals = 3, copper = 3, oil = 3, plastic = 2 },
  shape = "tractor",
}
