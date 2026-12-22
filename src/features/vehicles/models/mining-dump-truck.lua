-- Mining dump truck: a building on wheels. Barely moves, barely turns,
-- and nothing on the road will stop it.
return {
  name = "Dump Truck",
  price = 450,
  hitpoints = 250,
  topSpeed = 330,
  acceleration = 220,
  weight = 3000,
  engine = "hauler",
  turning = 1.5,
  length = 70,
  time = 90,
  inputs = { iron = 12, minerals = 6, copper = 3, oil = 4, plastic = 2 },
  shape = "dump",
}
