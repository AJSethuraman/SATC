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

local MW = Marketwright
local W = {}
MW.Writs = W
W.EACH = 1

-- Every writ: what it wants (the writ's own words), that item's number, the writ's number. Nothing is matched by name,
-- since the two don't always agree: "Craftsman's Writ: Gyromatic Micro-Adjuster" wants the Gyromatic Micro-Adjustor,
-- "Potion of Demonslaying" is the game's Potion of Demon Slaying, "Elixir of Ogre's Strength" its Elixir of Ogre
-- Strength. Numbers from the owner's CraftRoute list (wowreputations.com, 23 Nov 2026), which agrees with every number
-- this account's saved data has; Tuxedo Jacket from that list too (its writ, 264155, seen on the auction house).
W.LIST = {
  { "Advanced Target Dummy", 4392, 264081 },
  { "Arcanite Skeleton Key", 15872, 264132 },
  { "Azure Silk Hood", 7048, 264049 },
  { "Barbaric Gloves", 4254, 264045 },
  { "Big Bronze Bomb", 4380, 264036 },
  { "Big Bronze Knife", 3848, 264027 },
  { "Big Voodoo Mask", 8201, 264100 },
  { "Big Voodoo Robe", 8200, 264101 },
  { "Black Mageweave Vest", 9998, 264110 },
  { "Blue Glittering Axe", 7942, 264072 },
  { "Blue Overalls", 6263, 264048 },
  { "Catseye Draught", 10592, 264060 },
  { "Catseye Ultra Goggles", 10501, 264084 },
  { "Cenarion Herb Bag", 22251, 264157 },
  { "Chimeric Vest", 15075, 264148 },
  { "Cindercloth Robe", 10042, 264114 },
  { "Colorful Kilt", 10048, 264053 },
  { "Comfortable Leather Hat", 8174, 264092 },
  { "Crafted Solid Shot", 8069, 264037 },
  { "Craftsman's Monocle", 4393, 264082 },
  { "Crimson Silk Robe", 7063, 264106 },
  { "Dark Iron Bomb", 16005, 264091 },
  { "Dark Leather Shoulders", 4252, 264044 },
  { "Dark Leather Tunic", 2317, 264041 },
  { "Darkrune Gauntlets", 20549, 264130 },
  { "Distilled Firewater", 246948, 264124 },
  { "Draught of Detect Demon", 9233, 264119 },
  { "Draught of Water Breathing", 5996, 264019 },
  { "Dreamless Sleep Potion", 12190, 264117 },
  { "Dusky Bracers", 7378, 264094 },
  { "Earthen Silk Belt", 7061, 264115 },
  { "Ebon Shiv", 7947, 264133 },
  { "Elixir of Agility", 8949, 264066 },
  { "Elixir of Defense", 8951, 264018 },
  { "Elixir of Lesser Agility", 3390, 264016 },
  { "Elixir of Ogre's Strength", 3391, 264011 },
  { "Elixir of Wisdom", 3383, 264012 },
  { "Enchanted Mageweave Pouch", 22246, 264108 },
  { "Explosive Sheep", 4384, 264030 },
  { "Felcloth Boots", 14108, 264156 },
  { "Field Repair Bot 74A", 18232, 264139 },
  { "Fine Leather Pants", 5958, 264039 },
  { "Fire Goggles", 10500, 264087 },
  { "Fire Protection Potion", 6049, 264063 },
  { "Flash Bomb", 4852, 264086 },
  { "Flask of Chromatic Resistance", 13513, 264121 },
  { "Free Action Potion", 5634, 264015 },
  { "Frost Protection Potion", 6050, 264056 },
  { "Frostsaber Boots", 15071, 264151 },
  { "Ghostweave Vest", 14141, 264159 },
  { "Gift of Arthas", 9088, 264120 },
  { "Gnomish Alarm-O-Bot", 18645, 264137 },
  { "Gnomish Universal Remote", 7506, 264035 },
  { "Goblin Jumper Cables XL", 18587, 264138 },
  { "Goblin Land Mine", 4395, 264083 },
  { "Goblin Rocket Fuel", 9061, 264065 },
  { "Golden Rod", 11128, 264021 },
  { "Golden Scale Coif", 3837, 264074 },
  { "Golden Scale Gauntlets", 9366, 264078 },
  { "Gordok Ogre Suit", 18258, 264144 },
  { "Great Rage Potion", 5633, 264061 },
  { "Greater Adept's Robe", 6264, 264054 },
  { "Greater Fire Protection Potion", 13457, 264118 },
  { "Green Iron Boots", 3484, 264028 },
  { "Green Iron Gauntlets", 3485, 264026 },
  { "Green Lens", 10504, 264135 },
  { "Guardian Cloak", 5965, 264093 },
  { "Gyromatic Micro-Adjuster", 10498, 264089 },
  { "Heavy Bronze Mace", 3491, 264024 },
  { "Heavy Leather Ball", 18662, 264038 },
  { "Heavy Mithril Axe", 7941, 264079 },
  { "Heavy Quiver", 7371, 264043 },
  { "Heavy Scorpid Helm", 15080, 264149 },
  { "Herbalist's Gloves", 7349, 264040 },
  { "Huge Thorium Battleaxe", 12775, 264131 },
  { "Imperial Plate Chest", 12422, 264129 },
  { "Inlaid Mithril Cylinder", 9060, 264069 },
  { "Iridescent Hammer", 5541, 264022 },
  { "Lesser Invisibility Potion", 3823, 264057 },
  { "Lesser Mana Potion", 3385, 264013 },
  { "Lesser Stoneshield Potion", 4623, 264058 },
  { "Lesser Troll's Blood Elixir", 3388, 264017 },
  { "Lesser Wizard's Robe", 5766, 264047 },
  { "Lifelike Mechanical Toad", 15996, 264136 },
  { "Limited Invulnerability Potion", 3387, 264122 },
  { "Mageweave Bag", 10050, 264104 },
  { "Major Rejuvenation Potion", 18253, 264123 },
  { "Mana Potion", 3827, 264062 },
  { "Masterwork Target Dummy", 16023, 264134 },
  { "Mechanical Dragonling", 4396, 264080 },
  { "Mechanical Repair Kit", 11590, 264090 },
  { "Minor Recombobulator", 4381, 264032 },
  { "Mithril Frag Bomb", 10514, 264088 },
  { "Mithril Spurs", 7969, 264128 },
  { "Moonsight Rifle", 4383, 264031 },
  { "Moonsteel Broadsword", 3853, 264073 },
  { "Nature Protection Potion", 6052, 264059 },
  { "Nightscape Shoulders", 8192, 264099 },
  { "Orange Martial Shirt", 10052, 264112 },
  { "Orcish War Leggings", 7929, 264127 },
  { "Ornate Mithril Shoulders", 7928, 264071 },
  { "Ornate Spyglass", 5507, 264029 },
  { "Pearl-Handled Dagger", 5540, 264020 },
  { "Phoenix Pants", 4317, 264051 },
  { "Pilferer's Gloves", 7358, 264042 },
  { "Potion of Demonslaying", 9224, 264116 },
  { "Practice Lock", 6712, 264033 },
  { "Quickdraw Quiver", 8217, 264097 },
  { "Radiant Belt", 12416, 264126 },
  { "Radiant Circlet", 12417, 264125 },
  { "Red Mageweave Pants", 10009, 264111 },
  { "Red Whelp Gloves", 7284, 264046 },
  { "Red Woolen Boots", 4313, 264052 },
  { "Rough Bronze Leggings", 2865, 264025 },
  { "Runecloth Bag", 14046, 264153 },
  { "Runecloth Boots", 13864, 264154 },
  { "Runic Leather Bracers", 15092, 264150 },
  { "Runic Leather Headband", 15094, 264146 },
  { "Shadow Goggles", 4373, 264034 },
  { "Shadow Oil", 3824, 264064 },
  { "Shadow Protection Potion", 6048, 264014 },
  { "Shadoweave Gloves", 10023, 264105 },
  { "Shadoweave Mask", 10025, 264158 },
  { "Shadoweave Robe", 10004, 264107 },
  { "Silver Skeleton Key", 15869, 264023 },
  { "Small Silk Pack", 4245, 264050 },
  { "Sniper Scope", 10548, 264141 },
  { "Solid Sharpening Stone", 7964, 264075 },
  { "Soul Pouch", 21340, 264160 },
  { "Spider Silk Slippers", 4321, 264055 },
  { "Star Belt", 4329, 264109 },
  { "Steel Plate Helm", 7922, 264068 },
  { "Steel Weapon Chain", 6041, 264070 },
  { "Swift Boots", 7391, 264098 },
  { "Thick Leather Ammo Pouch", 8218, 264103 },
  { "Tranquil Mechanical Yeti", 21277, 264142 },
  { "Truesilver Rod", 11144, 264077 },
  { "Truesilver Transformer", 18631, 264140 },
  { "Turtle Scale Breastplate", 8189, 264102 },
  { "Tuxedo Jacket", 10036, 264155 },
  { "Unstable Trigger", 10560, 264085 },
  { "Volcanic Breastplate", 15053, 264145 },
  { "White Bandit Mask", 10008, 264113 },
  { "Wicked Leather Bracers", 15084, 264147 },
  { "Wicked Leather Pants", 15087, 264143 },
  { "Wicked Mithril Blade", 7943, 264076 },
  { "Wild Leather Helmet", 8214, 264095 },
  { "Wild Leather Shoulders", 8210, 264096 },
  { "Wildvine Potion", 9144, 264067 },
  { "Wizardweave Turban", 14130, 264152 },
}
W.NAMES, W.IDS, W.WRIT, W.ITEM, W.BYWRIT, W.WRITOF = {}, {}, {}, {}, {}, {}
for _, e in ipairs(W.LIST) do
  local want, item, writ = e[1], e[2], e[3]
  W.NAMES[want], W.IDS[item], W.WRIT[want], W.ITEM[want] = true, true, writ, item
  W.BYWRIT[writ], W.WRITOF[item] = want, writ
end

local PREFIX = "Craftsman's Writ: "
-- An item the list doesn't have by number, by its name: { has = true } when a writ wants it, { want = name } for a
-- writ, false for neither, nil while the game hasn't its name. One name lookup and nothing else: the market window
-- asks about every item the Forge prices, about 7,000, every few seconds, and until 11 Dec 2026 each was looked up
-- four ways and asked to load. Kept once the name is known.
local BYNAME = {}
local function ByName(id)
  local m = BYNAME[id]
  if m ~= nil then return m end
  local n
  if C_Item and C_Item.GetItemNameByID then n = C_Item.GetItemNameByID(id) elseif GetItemInfo then n = GetItemInfo(id) end
  if type(n) ~= "string" or n == "" then return nil end
  m = false
  if W.NAMES[n] then
    m = { has = true }
  elseif n:sub(1, #PREFIX) == PREFIX and W.NAMES[n:sub(#PREFIX + 1)] then
    m = { want = n:sub(#PREFIX + 1) }
  end
  BYNAME[id] = m
  return m
end

function W.Has(id)
  id = tonumber(id)
  if not id then return nil end
  if W.IDS[id] then return true end
  if W.BYWRIT[id] then return nil end
  local m = ByName(id)
  return m and m.has or nil
end

function W.WritFor(id)
  id = tonumber(id)
  return id and W.WRITOF[id]
end

function W.Wants(id)
  id = tonumber(id)
  local want = id and W.BYWRIT[id]
  if not want then
    if not id or W.IDS[id] then return nil end
    local m = ByName(id)
    want = m and m.want
    if not want then return nil end
  end
  return want, W.ITEM[want]
end

-- Every writ: { want = what it wants, item = that item's number, writ = the writ's number }, by what it wants.
-- Craftwright's writ list.
function W.All()
  local out = {}
  for _, e in ipairs(W.LIST) do out[#out + 1] = { want = e[1], item = e[2], writ = e[3] } end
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

-- How much of an item's sales its writ takes, each wanting 1: "Est: writs take 1 in 9 of its sales.", or the writ
-- selling more than the item: crafted, not bought. nil without both sales figures.
function W.Share(itemSold, writSold)
  if not (itemSold and writSold) or writSold <= 0 then return nil end
  if itemSold <= 0 or writSold >= itemSold then return "Its writ sells more than it does: most are crafted, not bought." end
  local n = math.floor(itemSold / writSold + 0.5)
  if n <= 1 then return "Est: writs take all of its sales." end
  return "Est: writs take 1 in " .. MW.Commas(n) .. " of its sales."
end

-- an item's price and sales, the Forge's: "12s 50c, est. 3 sold a day", "12s 50c, 4 listed", or nil
function W.Fig(id)
  local items = id and MW.ForgeItems()
  local e = items and items[id]
  local price = type(e) == "table" and (tonumber(e.typ) or tonumber(e.low))
  if not price or price <= 0 then return nil end
  local s = MW.Money(price)
  local sold = MW.ForgeSold(id)
  if sold then
    s = s .. ", " .. (sold >= 0.95 and ("est. " .. MW.Commas(math.floor(sold + 0.5))) or "under 1") .. " sold a day"
  elseif tonumber(e.listed) then
    s = s .. ", " .. MW.Commas(tonumber(e.listed)) .. " listed"
  end
  return s
end

W.flag = MW.Flags.Add({
  key = "writ", name = "Craftsman's Writ", icon = 264030,
  -- by number first; an item not on the list, by one look at its name
  Has = function(id)
    id = tonumber(id)
    if not id then return false end
    if W.IDS[id] or W.BYWRIT[id] then return true end
    return ByName(id) and true or false
  end,
  Head = function() return "Writs: 1 each." end,
  Tip = function(id)
    local want = W.Wants(id)
    if want then return W.EACH .. " " .. want end
    return tostring(W.EACH)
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
      return W.EACH .. " " .. want .. (fig and (": " .. fig) or "") .. "."
    end
    local fig = W.Fig(W.WritFor(id))
    return "Writ: " .. (fig or "not seen on the auction house") .. "."
  end,
})
