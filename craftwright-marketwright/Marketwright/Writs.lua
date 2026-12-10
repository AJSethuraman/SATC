-- Craftsman's Writs: WoW Forever's orders for a crafted item, delivered to a named customer for reputation (Durotar Supply
-- and Logistics for the Horde) and a coin pouch, each order once a day. Writs come from Sealed Writs (dropped, and on
-- the auction house), so the items they ask for are bought to fill them: Advanced Target Dummy and Unstable Trigger
-- sold far more than they seemed to deserve on 9 Dec 2026, and both are on the list. A flag (Flags.lua), with a writ's
-- own icon (item 264030, Craftsman's Writ: Explosive Sheep).
--
--   Marketwright.Writs.Has(id)   true when a writ asks for the item
--
-- The list: Foreverwiki's Craftsman's Writs page (updated 1 Dec 2026), its 150 writs, each named for what it asks for.
-- The item numbers are the game's own names in this account's saved data (130 of the 167 items); the rest are matched by
-- name, once the game has the item's name.

local MW = Marketwright
local W = {}
MW.Writs = W

W.NAMES = {}
for _, n in ipairs({
  "Advanced Target Dummy", "Arcanite Skeleton Key", "Azure Silk Hood", "Barbaric Gloves", "Big Bronze Bomb",
  "Big Bronze Knife", "Big Voodoo Mask", "Big Voodoo Robe", "Black Mageweave Vest", "Blue Glittering Axe",
  "Blue Overalls", "Brightcloth Pants", "Catseye Draught", "Catseye Ultra Goggles", "Cenarion Herb Bag",
  "Chimeric Vest", "Cindercloth Robe", "Colorful Kilt", "Comfortable Leather Hat", "Crafted Solid Shot",
  "Craftsman's Monocle", "Crimson Silk Robe", "Dark Iron Bomb", "Dark Leather Shoulders", "Dark Leather Tunic",
  "Darkrune Gauntlets", "Dense Weightstone", "Distilled Firewater", "Draught of Detect Demon",
  "Draught of Water Breathing", "Dreamless Sleep Potion", "Dusky Bracers", "Earthen Silk Belt", "Ebon Shiv",
  "Elixir of Agility", "Elixir of Defense", "Elixir of Lesser Agility", "Elixir of Ogre's Strength",
  "Elixir of Wisdom", "Enchanted Mageweave Pouch", "Explosive Sheep", "Felcloth Boots", "Field Repair Bot 74A",
  "Fine Leather Pants", "Fire Goggles", "Fire Protection Potion", "Flash Bomb", "Flask of Chromatic Resistance",
  "Flask of Petrification", "Free Action Potion", "Frost Protection Potion", "Frostsaber Boots", "Ghostweave Vest",
  "Gift of Arthas", "Gnomish Alarm-O-Bot", "Gnomish Battle Chicken", "Gnomish Universal Remote",
  "Goblin Jumper Cables XL", "Goblin Land Mine", "Goblin Rocket Fuel", "Goblin Sapper Charge", "Golden Rod",
  "Golden Scale Coif", "Golden Scale Gauntlets", "Gordok Ogre Suit", "Great Rage Potion", "Greater Adept's Robe",
  "Greater Arcane Protection Potion", "Greater Fire Protection Potion", "Green Iron Boots", "Green Iron Gauntlets",
  "Green Lens", "Guardian Cloak", "Gyromatic Micro-Adjuster", "Heavy Bronze Mace", "Heavy Leather Ball",
  "Heavy Mithril Axe", "Heavy Quiver", "Heavy Scorpid Helm", "Herbalist's Gloves", "Huge Thorium Battleaxe",
  "Imperial Plate Chest", "Inlaid Mithril Cylinder", "Iridescent Hammer", "Lesser Invisibility Potion",
  "Lesser Mana Potion", "Lesser Stoneshield Potion", "Lesser Troll's Blood Elixir", "Lesser Wizard's Robe",
  "Lifelike Mechanical Toad", "Lightning Eel", "Limited Invulnerability Potion", "Mageweave Bag",
  "Major Healing Potion", "Major Mana Potion", "Major Rejuvenation Potion", "Mana Potion", "Masterwork Target Dummy",
  "Mechanical Dragonling", "Mechanical Repair Kit", "Minor Recombobulator", "Mithril Frag Bomb", "Mithril Spurs",
  "Moonsight Rifle", "Moonsteel Broadsword", "Nature Protection Potion", "Nightscape Shoulders",
  "Orange Martial Shirt", "Orcish War Leggings", "Ornate Mithril Shoulders", "Ornate Spyglass",
  "Pearl-Handled Dagger", "Phoenix Pants", "Pilferer's Gloves", "Plated Armorfish", "Practice Lock",
  "Quickdraw Quiver", "Radiant Belt", "Radiant Circlet", "Red Mageweave Pants", "Red Whelp Gloves",
  "Red Woolen Boots", "Rough Bronze Leggings", "Rugged Armor Kit", "Runecloth Bag", "Runecloth Boots",
  "Runecloth Robe", "Runic Leather Bracers", "Runic Leather Headband", "Runic Leather Pants", "Shadow Goggles",
  "Shadow Oil", "Shadow Protection Potion", "Shadoweave Gloves", "Shadoweave Mask", "Shadoweave Robe",
  "Silver Skeleton Key", "Small Silk Pack", "Sniper Scope", "Solid Sharpening Stone", "Soul Pouch",
  "Spider Silk Slippers", "Star Belt", "Steel Plate Helm", "Steel Weapon Chain", "Stonescale Eel", "Swift Boots",
  "Thick Leather Ammo Pouch", "Thorium Grenade", "Thorium Tube", "Tranquil Mechanical Yeti", "Truesilver Rod",
  "Truesilver Transformer", "Turtle Scale Breastplate", "Unstable Trigger", "Volcanic Breastplate",
  "Volcanic Hammer", "White Bandit Mask", "Wicked Leather Belt", "Wicked Leather Bracers", "Wicked Leather Headband",
  "Wicked Leather Pants", "Wicked Mithril Blade", "Wild Leather Helmet", "Wild Leather Shoulders", "Wildvine Potion",
  "Wizardweave Turban",
}) do W.NAMES[n] = true end

W.IDS = {
  [2317] = true, [2865] = true, [3383] = true, [3385] = true, [3387] = true, [3388] = true, [3390] = true,
  [3485] = true, [3491] = true, [3823] = true, [3824] = true, [3827] = true, [3837] = true, [3848] = true,
  [3853] = true, [4252] = true, [4254] = true, [4313] = true, [4317] = true, [4329] = true, [4373] = true,
  [4380] = true, [4381] = true, [4383] = true, [4384] = true, [4392] = true, [4393] = true, [4395] = true,
  [4396] = true, [4623] = true, [4852] = true, [5507] = true, [5541] = true, [5633] = true, [5634] = true,
  [5958] = true, [5965] = true, [5996] = true, [6041] = true, [6048] = true, [6049] = true, [6050] = true,
  [6052] = true, [6263] = true, [6712] = true, [7284] = true, [7349] = true, [7358] = true, [7371] = true,
  [7378] = true, [7391] = true, [7506] = true, [7922] = true, [7929] = true, [7941] = true, [7942] = true,
  [7943] = true, [7947] = true, [7964] = true, [7969] = true, [8069] = true, [8174] = true, [8189] = true,
  [8192] = true, [8200] = true, [8201] = true, [8210] = true, [8214] = true, [8217] = true, [8218] = true,
  [8949] = true, [8951] = true, [9060] = true, [9061] = true, [9088] = true, [9144] = true, [9233] = true,
  [10004] = true, [10009] = true, [10023] = true, [10048] = true, [10500] = true, [10501] = true, [10504] = true,
  [10514] = true, [10548] = true, [10560] = true, [10592] = true, [10646] = true, [11128] = true, [11144] = true,
  [11590] = true, [12190] = true, [12416] = true, [12643] = true, [12775] = true, [13422] = true, [13444] = true,
  [13446] = true, [13457] = true, [13461] = true, [13506] = true, [13513] = true, [15053] = true, [15071] = true,
  [15075] = true, [15084] = true, [15086] = true, [15088] = true, [15092] = true, [15094] = true, [15564] = true,
  [15869] = true, [15872] = true, [15993] = true, [15996] = true, [16000] = true, [16005] = true, [16023] = true,
  [18232] = true, [18253] = true, [18587] = true, [18631] = true, [18645] = true, [18662] = true, [21340] = true,
  [22246] = true, [22251] = true, [246948] = true, [286152] = true,
}

function W.Has(id)
  id = tonumber(id)
  if not id then return nil end
  if W.IDS[id] then return true end
  local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
  return name and W.NAMES[name] or nil
end

W.flag = MW.Flags.Add({
  key = "writ", name = "Craftsman's Writ", icon = 264030,
  Has = W.Has,
  Head = function() return "What the writs ask for." end,
  Tip = function() return "a writ asks for it" end,
  Line = function() return "Writs ask for it." end,
})
