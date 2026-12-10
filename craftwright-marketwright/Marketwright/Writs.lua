-- Craftsman's Writs: WoW Forever's orders for a crafted item, delivered to a named customer for reputation (Durotar Supply
-- and Logistics for the Horde) and a coin pouch, each order once a day. Writs come from Sealed Writs (dropped, and on
-- the auction house), and the opened writs sell on the auction house too. A flag (Flags.lua), with a writ's icon.
-- The owner, 10 Dec 2026, on "a writ asks for it": "writ info not good enough - specifics ... how many and do those
-- writs sell too?" So an item a writ wants says how many, and what its writ sells for and how fast (the Forge's
-- figures); a writ says what it wants and what that costs.
--
--   Marketwright.Writs.Has(id)       true when a writ wants the item
--   Marketwright.Writs.WritFor(id)   the item number of the writ that wants it, when known
--   Marketwright.Writs.Wants(id)     for a writ: the name of the item it wants, and that item's number when known
--   Marketwright.Writs.All()         every writ: the item's name and number, the writ's number (Craftwright's list)
--   Marketwright.Writs.Pair(id)      item id, writ id: an item and its writ from either one (the page's Writ view)
--   Marketwright.Writs.Share(a, b)   how much of an item's sales (a a day) its writ's (b a day) take, in words
--
-- Each writ wants 1 (W.EACH): Foreverwiki's list (updated 1 Dec 2026) gives 1 for every "Craftsman's Writ: X", and
-- ForeverDB's player-seen quests say "requesting 1" (Explosive Sheep, Unstable Trigger). Its 24 "Craftsman's Writ -
-- X" are Classic's Argent Dawn writs (120 Dense Weightstones for one) and are left out: nothing says Forever has them.
-- Names from that list; item numbers from this account's saved data (the game's own names), the rest matched by name.
-- Writs' own numbers: the saved data's "Craftsman's Writ: X" names, and any more the game names (W.Learn).

local MW = Marketwright
local W = {}
MW.Writs = W
W.EACH = 1

W.NAMES = {}
for _, n in ipairs({
  "Advanced Target Dummy", "Arcanite Skeleton Key", "Azure Silk Hood", "Barbaric Gloves", "Big Bronze Bomb",
  "Big Bronze Knife", "Big Voodoo Mask", "Big Voodoo Robe", "Black Mageweave Vest", "Blue Glittering Axe",
  "Blue Overalls", "Catseye Draught", "Catseye Ultra Goggles", "Cenarion Herb Bag", "Chimeric Vest",
  "Cindercloth Robe", "Colorful Kilt", "Comfortable Leather Hat", "Crafted Solid Shot", "Craftsman's Monocle",
  "Crimson Silk Robe", "Dark Iron Bomb", "Dark Leather Shoulders", "Dark Leather Tunic", "Darkrune Gauntlets",
  "Distilled Firewater", "Draught of Detect Demon", "Draught of Water Breathing", "Dreamless Sleep Potion",
  "Dusky Bracers", "Earthen Silk Belt", "Ebon Shiv", "Elixir of Agility", "Elixir of Defense",
  "Elixir of Lesser Agility", "Elixir of Ogre's Strength", "Elixir of Wisdom", "Enchanted Mageweave Pouch",
  "Explosive Sheep", "Felcloth Boots", "Field Repair Bot 74A", "Fine Leather Pants", "Fire Goggles",
  "Fire Protection Potion", "Flash Bomb", "Flask of Chromatic Resistance", "Free Action Potion",
  "Frost Protection Potion", "Frostsaber Boots", "Ghostweave Vest", "Gift of Arthas", "Gnomish Alarm-O-Bot",
  "Gnomish Universal Remote", "Goblin Jumper Cables XL", "Goblin Land Mine", "Goblin Rocket Fuel", "Golden Rod",
  "Golden Scale Coif", "Golden Scale Gauntlets", "Gordok Ogre Suit", "Great Rage Potion", "Greater Adept's Robe",
  "Greater Fire Protection Potion", "Green Iron Boots", "Green Iron Gauntlets", "Green Lens", "Guardian Cloak",
  "Gyromatic Micro-Adjuster", "Heavy Bronze Mace", "Heavy Leather Ball", "Heavy Mithril Axe", "Heavy Quiver",
  "Heavy Scorpid Helm", "Herbalist's Gloves", "Huge Thorium Battleaxe", "Imperial Plate Chest",
  "Inlaid Mithril Cylinder", "Iridescent Hammer", "Lesser Invisibility Potion", "Lesser Mana Potion",
  "Lesser Stoneshield Potion", "Lesser Troll's Blood Elixir", "Lesser Wizard's Robe", "Lifelike Mechanical Toad",
  "Limited Invulnerability Potion", "Mageweave Bag", "Major Rejuvenation Potion", "Mana Potion",
  "Masterwork Target Dummy", "Mechanical Dragonling", "Mechanical Repair Kit", "Minor Recombobulator",
  "Mithril Frag Bomb", "Mithril Spurs", "Moonsight Rifle", "Moonsteel Broadsword", "Nature Protection Potion",
  "Nightscape Shoulders", "Orange Martial Shirt", "Orcish War Leggings", "Ornate Mithril Shoulders",
  "Ornate Spyglass", "Pearl-Handled Dagger", "Phoenix Pants", "Pilferer's Gloves", "Potion of Demonslaying", "Practice Lock",
  "Quickdraw Quiver", "Radiant Belt", "Radiant Circlet", "Red Mageweave Pants", "Red Whelp Gloves",
  "Red Woolen Boots", "Rough Bronze Leggings", "Runecloth Bag", "Runecloth Boots", "Runic Leather Bracers",
  "Runic Leather Headband", "Shadow Goggles", "Shadow Oil", "Shadow Protection Potion", "Shadoweave Gloves",
  "Shadoweave Mask", "Shadoweave Robe", "Silver Skeleton Key", "Small Silk Pack", "Sniper Scope",
  "Solid Sharpening Stone", "Soul Pouch", "Spider Silk Slippers", "Star Belt", "Steel Plate Helm",
  "Steel Weapon Chain", "Swift Boots", "Thick Leather Ammo Pouch", "Tranquil Mechanical Yeti", "Truesilver Rod",
  "Truesilver Transformer", "Turtle Scale Breastplate", "Unstable Trigger", "Volcanic Breastplate",
  "White Bandit Mask", "Wicked Leather Bracers", "Wicked Leather Pants", "Wicked Mithril Blade",
  "Wild Leather Helmet", "Wild Leather Shoulders", "Wildvine Potion", "Wizardweave Turban",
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
  [10514] = true, [10548] = true, [10560] = true, [10592] = true, [11128] = true, [11144] = true, [11590] = true,
  [12190] = true, [12416] = true, [12775] = true, [13457] = true, [13513] = true, [15053] = true, [15071] = true,
  [15075] = true, [15084] = true, [15092] = true, [15094] = true, [15869] = true, [15872] = true, [15996] = true,
  [16005] = true, [16023] = true, [18232] = true, [18253] = true, [18587] = true, [18631] = true, [18645] = true,
  [18662] = true, [21340] = true, [22246] = true, [22251] = true, [246948] = true,
}

-- the writ that wants each item, by the item's name
W.WRIT = {
  ["Advanced Target Dummy"] = 264081,
  ["Azure Silk Hood"] = 264049,
  ["Barbaric Gloves"] = 264045,
  ["Big Bronze Bomb"] = 264036,
  ["Big Bronze Knife"] = 264027,
  ["Big Voodoo Mask"] = 264100,
  ["Black Mageweave Vest"] = 264110,
  ["Catseye Draught"] = 264060,
  ["Catseye Ultra Goggles"] = 264084,
  ["Colorful Kilt"] = 264053,
  ["Crafted Solid Shot"] = 264037,
  ["Draught of Detect Demon"] = 264119,
  ["Draught of Water Breathing"] = 264019,
  ["Dreamless Sleep Potion"] = 264117,
  ["Dusky Bracers"] = 264094,
  ["Elixir of Agility"] = 264066,
  ["Elixir of Defense"] = 264018,
  ["Elixir of Lesser Agility"] = 264016,
  ["Elixir of Ogre's Strength"] = 264011,
  ["Elixir of Wisdom"] = 264012,
  ["Explosive Sheep"] = 264030,
  ["Fire Protection Potion"] = 264063,
  ["Flash Bomb"] = 264086,
  ["Free Action Potion"] = 264015,
  ["Frost Protection Potion"] = 264056,
  ["Gift of Arthas"] = 264120,
  ["Goblin Rocket Fuel"] = 264065,
  ["Golden Rod"] = 264021,
  ["Great Rage Potion"] = 264061,
  ["Greater Adept's Robe"] = 264054,
  ["Greater Fire Protection Potion"] = 264118,
  ["Gyromatic Micro-Adjuster"] = 264089,
  ["Heavy Leather Ball"] = 264038,
  ["Heavy Quiver"] = 264043,
  ["Lesser Invisibility Potion"] = 264057,
  ["Lesser Mana Potion"] = 264013,
  ["Lesser Troll's Blood Elixir"] = 264017,
  ["Mageweave Bag"] = 264104,
  ["Mana Potion"] = 264062,
  ["Mechanical Repair Kit"] = 264090,
  ["Mithril Frag Bomb"] = 264088,
  ["Mithril Spurs"] = 264128,
  ["Nature Protection Potion"] = 264059,
  ["Ornate Spyglass"] = 264029,
  ["Potion of Demonslaying"] = 264116,
  ["Practice Lock"] = 264033,
  ["Quickdraw Quiver"] = 264097,
  ["Red Woolen Boots"] = 264052,
  ["Rough Bronze Leggings"] = 264025,
  ["Runic Leather Bracers"] = 264150,
  ["Runic Leather Headband"] = 264146,
  ["Shadow Goggles"] = 264034,
  ["Shadow Oil"] = 264064,
  ["Shadow Protection Potion"] = 264014,
  ["Silver Skeleton Key"] = 264023,
  ["Small Silk Pack"] = 264050,
  ["Solid Sharpening Stone"] = 264075,
  ["Thick Leather Ammo Pouch"] = 264103,
  ["Truesilver Rod"] = 264077,
  ["Unstable Trigger"] = 264085,
  ["White Bandit Mask"] = 264113,
  ["Wicked Leather Bracers"] = 264147,
  ["Wildvine Potion"] = 264067,
}

local PREFIX = "Craftsman's Writ: "
local function NameOf(id)
  local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  if not n and GetItemInfo then n = GetItemInfo(id) end
  if not n and MW.Flips and MW.Flips.ItemName then
    n = MW.Flips.ItemName(id)
    if n == "?" or n == "Item " .. id then n = nil end
  end
  return n
end

-- more writs as the game names them: the names Marketwright keeps (Flips' names), once a session
function W.Learn()
  local d = MW.Flips and MW.Flips.DB and MW.Flips.DB()
  for id, n in pairs(d and d.names or {}) do
    local want = type(n) == "string" and n:sub(1, #PREFIX) == PREFIX and n:sub(#PREFIX + 1)
    if want and W.NAMES[want] and not W.WRIT[want] then W.WRIT[want] = tonumber(id) end
  end
  W.learned = true
end

function W.Has(id)
  id = tonumber(id)
  if not id then return nil end
  if W.IDS[id] then return true end
  local name = NameOf(id)
  return name and W.NAMES[name] or nil
end

function W.WritFor(id)
  if not W.learned then W.Learn() end
  local name = NameOf(tonumber(id))
  return name and W.WRIT[name]
end

function W.Wants(id)
  local name = NameOf(tonumber(id))
  local want = name and name:sub(1, #PREFIX) == PREFIX and name:sub(#PREFIX + 1)
  if not (want and W.NAMES[want]) then return nil end
  for i in pairs(W.IDS) do if NameOf(i) == want then return want, i end end
  local d = MW.Flips and MW.Flips.DB and MW.Flips.DB()
  for i, n in pairs(d and d.names or {}) do if n == want then return want, tonumber(i) end end
  return want
end

-- Every writ: { want = the item's name, item = its number, writ = the writ's number } (either number nil when not
-- known), by the item's name. Craftwright's writ list.
function W.All()
  if not W.learned then W.Learn() end
  local byName = {}
  for i in pairs(W.IDS) do local n = NameOf(i) if n then byName[n] = i end end
  local d = MW.Flips and MW.Flips.DB and MW.Flips.DB()
  for i, n in pairs(d and d.names or {}) do if W.NAMES[n] and not byName[n] then byName[n] = tonumber(i) end end
  local out = {}
  for name in pairs(W.NAMES) do out[#out + 1] = { want = name, item = byName[name], writ = W.WRIT[name] } end
  table.sort(out, function(a, b) return a.want < b.want end)
  return out
end

-- An item and its writ, from either side's id: item id, writ id (either nil when not known). nil without a writ.
function W.Pair(id)
  id = tonumber(id)
  if not id then return nil end
  local want, wid = W.Wants(id)
  if want then return wid, id end
  if W.Has(id) then return id, W.WritFor(id) end
  return nil
end

-- How much of an item's sales its writ takes, each wanting 1: "Writs take about 1 in 9 of its sales.", or the writ
-- selling more than the item: crafted, not bought. nil without both sales figures.
function W.Share(itemSold, writSold)
  if not (itemSold and writSold) or writSold <= 0 then return nil end
  if itemSold <= 0 or writSold >= itemSold then return "Its writ sells more than it does: most are crafted, not bought." end
  local n = math.floor(itemSold / writSold + 0.5)
  if n <= 1 then return "Writs take about all of its sales." end
  return "Writs take about 1 in " .. MW.Commas(n) .. " of its sales."
end

-- an item's price and sales, the Forge's: "12s 50c, about 3 sold a day", "12s 50c, 4 listed", or nil
function W.Fig(id)
  local items = id and MW.ForgeItems()
  local e = items and items[id]
  local price = type(e) == "table" and (tonumber(e.typ) or tonumber(e.low))
  if not price or price <= 0 then return nil end
  local s = MW.Money(price)
  local sold = MW.ForgeSold(id)
  if sold then
    s = s .. ", " .. (sold >= 0.95 and ("about " .. MW.Commas(math.floor(sold + 0.5))) or "under 1") .. " sold a day"
  elseif tonumber(e.listed) then
    s = s .. ", " .. MW.Commas(tonumber(e.listed)) .. " listed"
  end
  return s
end

W.flag = MW.Flags.Add({
  key = "writ", name = "Craftsman's Writ", icon = 264030,
  Has = function(id) return W.Has(id) or W.Wants(id) ~= nil end,
  Head = function() return "What the writs want, 1 each." end,
  Tip = function(id)
    local want = W.Wants(id)
    if want then return "wants " .. W.EACH .. " " .. want end
    return "wants " .. W.EACH
  end,
  -- the next row: the writ's own price, or for a writ, what it wants costs
  More = function(id)
    local want, wid = W.Wants(id)
    if want then return { { want, wid and W.Fig(wid) or "not seen on the auction house" } } end
    local writ = W.WritFor(id)
    return { { "Its writ", writ and W.Fig(writ) or "not seen on the auction house" } }
  end,
  Line = function(id)
    local want, wid = W.Wants(id)
    if want then
      local fig = wid and W.Fig(wid)
      return "Wants " .. W.EACH .. " " .. want .. (fig and (": " .. fig) or "") .. "."
    end
    local fig = W.Fig(W.WritFor(id))
    return "A writ wants " .. W.EACH .. ". The writ: " .. (fig or "not seen on the auction house") .. "."
  end,
})
