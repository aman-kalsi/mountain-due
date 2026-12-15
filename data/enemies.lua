-- Enemy definitions. Pure data: adding an enemy here needs no UI or rules code.
--   moveCost : ticks per step toward the player (1 = one tile per tick)
--   attack.warning : ticks between declaring the attack and it landing
--   attack.shape :
--     "adjacent" - the 4 tiles beside the enemy, checked when it lands
--     "around"   - all 8 surrounding tiles, checked when it lands
--     "line"     - a straight line toward the player, up to attack.range tiles, stopped by walls.
--                  The tiles are fixed when declared, so stepping off the line dodges it.
--   marks : floor marks for killing it
--   glyph, color : how it is drawn
return {
  rat = {
    sprite = 123,
    marks = 10,
    name = "Rat", glyph = "r", color = { 0.85, 0.55, 0.35 },
    health = 9, armor = 0, moveCost = 1,
    attack = { name = "bite", damage = 4, warning = 5, shape = "adjacent" },
  },
  beetle = {
    sprite = 122,
    marks = 20,
    name = "Beetle", glyph = "b", color = { 0.45, 0.75, 0.55 },
    health = 14, armor = 1, moveCost = 1,
    attack = { name = "crush", damage = 6, warning = 6, shape = "adjacent" },
  },
  imp = {
    sprite = 110,
    marks = 20,
    name = "Imp", glyph = "i", color = { 0.80, 0.50, 0.95 },
    health = 8, armor = 0, moveCost = 1,
    attack = { name = "throw", damage = 3, warning = 6, shape = "line", range = 4 },
  },
  guard = {
    sprite = 111,
    marks = 60,
    name = "Stair guard", glyph = "G", color = { 0.95, 0.80, 0.30 },
    health = 30, armor = 1, moveCost = 1,
    attack = { name = "slam", damage = 9, warning = 8, shape = "around" },
  },
}
