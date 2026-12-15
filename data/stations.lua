-- Stations you use with C while standing next to them. Pure data.
-- Stations block movement, throws and spear reach like a pillar.
return {
  vein = {
    sprite = 24,
    name = "Ore vein", glyph = "*", color = { 0.80, 0.62, 0.40 },
    uses = 3, mineCost = 5,
    dustRadius = 1, -- mining leaves Dust on floor tiles this close to the vein (8 around it)
  },
  anvil = {
    sprite = 74,
    name = "Anvil", glyph = "T", color = { 0.70, 0.72, 0.78 },
    cost = 6,
    recipes = {
      { weapon = "dagger", ore = 2 },
      { weapon = "spear", ore = 3 },
      { weapon = "hammer", ore = 4 },
    },
  },
  fishing = {
    sprite = 56,
    name = "Fishing spot", glyph = "~", color = { 0.45, 0.75, 1.00 },
    uses = 3, cost = 4,
  },
  campfire = {
    sprite = 29,
    name = "Campfire", glyph = "^", color = { 1.00, 0.55, 0.20 },
    cookCost = 4,
    heatCost = 3, fireHits = 3, -- heat your weapon: the next 3 hits are Fire
  },
  stairs = {
    sprite = 55,
    name = "Stairs down", glyph = ">", color = { 0.95, 0.95, 0.95 },
    cost = 1,
  },
}
