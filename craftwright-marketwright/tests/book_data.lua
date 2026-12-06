-- Craftwright's book of recipes. Written by tools/build_recipes.py from WoW Forever's own game data
-- (client build 1.60.1.71309). Don't edit by hand: run the tool again after a game patch.
local _, CW = ...
CW.DATA = {
  build = "1.60.1.71309",
  lines = { [40] = "Poisons", [129] = "First Aid", [197] = "Tailoring", [333] = "Enchanting", [2942] = "First Aid", [2948] = "Tailoring" },
  icons = { ["Enchanting"] = 136244, ["First Aid"] = 135966, ["Poisons"] = 136242, ["Tailoring"] = 136249 },
  -- spell,item made (0: none),made at least,made at most,learned at,yellow,grey,materials (item:count;...)
  recipes = {
    ["Enchanting"] = {
      "7421,0,1,1,1,10,40,6217:1;10940:1",
    },
    ["First Aid"] = {
      "3275,1251,1,1,1,30,60,2589:1",
    },
    ["Poisons"] = {
      "2835,2892,1,1,90,110,130,2928:1;3371:1",
      "9200,0,1,1,75,30,50,2928:2",
    },
    ["Tailoring"] = {
      "2385,2580,1,1,15,35,55,2996:2;2320:1",
      "1244431,4239,3,3,0,70,90,2996:4",
    },
  },
  -- the recipe items that teach a recipe
  teach = {
    [2385] = "4345",
    [9200] = "4349,4350",
    [1244431] = "4346,4347,4348",
  },
  auto = "3275,7421",
  cooldowns = {
    ["c310"] = { skill = "Tailoring", spells = { [1244431] = 86400 } },
  },
}
