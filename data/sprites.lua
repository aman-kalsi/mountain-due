-- Sprite choices from Kenney's Tiny Dungeon (CC0), assets/kenney_tiny-dungeon/tilemap_packed.png.
-- Indices count from 0, left to right, top to bottom, 12 per row, 16x16 px each.
-- Enemies, stations and weapons keep their own `sprite` in their data files.
return {
  sheet = "assets/kenney_tiny-dungeon/tilemap_packed.png",
  tileSize = 16,
  columns = 12,

  floor = { 48, 48, 48, 49 },      -- picked per tile from its position, for variety
  wall = 40,
  pillar = 40,
  door = 45,
  player = 97,
  ore = 102,     -- inventory icon (fish have no sprite in the pack; the UI draws them)
}
