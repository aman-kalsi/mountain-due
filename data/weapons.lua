-- Player weapons. Pure data.
--   damage  : damage per hit (before the target's armor)
--   cost    : ticks per attack
--   reach   : how many tiles away in a straight line it can hit (the tiles between must be clear)
--   closeDamage : if set, damage when the target is adjacent (spear)
--   ability : the F action. kind = "twin" | "shove" | "stun"
return {
  order = { "fists", "dagger", "spear", "hammer" }, -- cycle order for the test switch

  abilityCooldown = 12, -- ticks after using any ability before F works again

  fists = {
    name = "Fists", damage = 1, cost = 3, reach = 1,
  },
  dagger = {
    sprite = 103,
    name = "Dagger", damage = 3, cost = 4, reach = 1,
    ability = { kind = "twin", name = "Twin stab", hits = 2, damage = 3, cost = 6, reach = 1 },
  },
  spear = {
    sprite = 131,
    name = "Spear", damage = 3, cost = 5, reach = 2, closeDamage = 1,
    ability = { kind = "shove", name = "Shove", damage = 3, push = 1, cost = 6, reach = 2 },
  },
  hammer = {
    sprite = 117,
    name = "Hammer", damage = 5, cost = 6, reach = 1,
    ability = { kind = "stun", name = "Stun", damage = 4, delay = 5, cost = 8, reach = 1 },
  },
}
