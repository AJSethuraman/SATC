-- How old the Forge's figures are (owner's picks of 11 Dec 2026):
--   the gaming PC's figures (MarketwrightBrain) are used at any age, but once over 3 days old the tooltip and the
--   market window say so ("Forge: 6 days old"); every cap stays;
--   a resell's "Sold up to" says the figures' age instead of "last day" once they are over a day old, in yellow.
-- MW.ForgeAt() says when the figures in use were made.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Resell.lua", "Recipes.lua", "Crafters.lua", "History.lua",
                     "Flags.lua", "Faire.lua", "Writs.lua", "Holidays.lua", "Repair.lua", "Charts.lua", "Index.lua",
                     "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local DAY = 86400
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 13 }
local function plain(s) return s and (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- 1. MW.ForgeAt: the brain's time, a guildmate's copy's time, or nil
MW.Brain = nil
MarketwrightDB.forge = nil
check(MW.ForgeAt() == nil, "no figures: no time")
MW.Brain = { at = SERVER - 6 * DAY, markets = { [MW.MarketKey()] = { [2589] = { sold = 40, hrs = 30, paid = 4200 } } } }
check(MW.ForgeAt() == SERVER - 6 * DAY, "the brain's figures: the brain's time")
check(MW.ForgeItems() ~= nil and MW.ForgePaid(2589) == 4200, "6 days old on the gaming PC: still used, the cap with them")
MW.Brain = nil
MarketwrightDB.forge = { [MW.MarketKey()] = { at = SERVER - 2 * DAY, items = { [2589] = { sold = 40, hrs = 30 } }, from = "Mate" } }
check(MW.ForgeAt() == SERVER - 2 * DAY, "a guildmate's copy: its time")
MW.Brain = { at = SERVER - 9 * DAY, markets = { ["Elsewhere-Alliance"] = { [2589] = { sold = 1, hrs = 30 } } } }
check(MW.ForgeAt() == SERVER - 2 * DAY, "a brain for another house only: the guildmate's copy's time, not the brain's")
MW.Brain = nil
MarketwrightDB.forge[MW.MarketKey()].at = SERVER - 4 * DAY
check(MW.ForgeAt() == nil, "a guildmate's copy set aside after 3 days: no time")
MarketwrightDB.forge = nil

-- 2. the tooltip: "Forge | 6 days old" past 3 days, nothing under
local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = plain(l .. " | " .. r) end,
                  AddLine = function(self, l) tip[#tip + 1] = plain(l) end,
                  GetItem = function() return "Linen Cloth", "|Hitem:2589::|h[Linen Cloth]|h" end }
local hook = GameTooltip.scripts and GameTooltip.scripts.OnTooltipSetItem
local function has(t) for _, l in ipairs(tip) do if l == t then return true end end return false end
local function any(p) for _, l in ipairs(tip) do if l:find(p, 1, true) then return l end end end
MW.NoteSearch(2589, { { price = 100, qty = 20 } })
MW.Brain = { at = SERVER - 6 * DAY, markets = { [MW.MarketKey()] = { [2589] = { sold = 40, hrs = 30 } } } }
tip = {} hook(fakeTip)
check(has("  Forge | 6 days old"), "6 days old: the tooltip says so (got " .. table.concat(tip, " / ") .. ")")
check(has("  Sells | Est: 40 a day"), "and the sales still show")
MW.Brain.at = SERVER - 2 * DAY
tip = {} hook(fakeTip)
check(not any("days old"), "2 days old: nothing said (got " .. table.concat(tip, " / ") .. ")")
MW.Brain.at = SERVER - 3 * DAY - 3600
tip = {} hook(fakeTip)
check(has("  Forge | 3 days old"), "just past 3 days: said (got " .. table.concat(tip, " / ") .. ")")
MW.Brain.at = nil
tip = {} hook(fakeTip)
check(not any("days old"), "a brain with no time: nothing said")

-- 3. the market window's footer line
MW.Brain = { at = SERVER - 6 * DAY, scans = 312, days = 9, markets = { [MW.MarketKey()] = { [2589] = { sold = 40, hrs = 30 } } } }
local src = plain(MW.Index.Source())
check(src:find("Forge: 6 days old.", 1, true) == 1, "the market window: its age first (got " .. src .. ")")
check(src:find("312 scans over 9 days", 1, true), "and what it's from")
check(MW.Index.Source():find("|c", 1, true), "in colour")
MW.Brain.at = SERVER - 3 * 3600
src = plain(MW.Index.Source())
check(not src:find("days old", 1, true) and src:find("3 hours ago", 1, true), "fresh: as before (got " .. src .. ")")

-- 4. resell's "Sold up to": "last day" while the figures are under a day old, their age once over
local R = MW.Resell
local function row(paidAt)
  return { id = 2589, plan = { n = 10, cost = 4000, relist = 4500, profit = 300, ref = 5000, bands = {} },
           known = { usual = 5000, sold = 40, paid = 4200, paidAt = paidAt } }
end
local function sold(r)
  for _, x in ipairs(R.TipLines(r)) do if x[1] == "Sold up to" then return x[2], x[3] end end
end
local v, tone = sold(row(SERVER - 3 * 3600))
check(v == "42s, last day" and tone == "warn", "3 hours old: last day, yellow as the relist is over it (got " .. tostring(v) .. ")")
v, tone = sold(row(SERVER - 2 * DAY))
check(v == "42s, 2 days ago" and tone == "warn", "2 days old: says so, yellow (got " .. tostring(v) .. ", " .. tostring(tone) .. ")")
local low = row(SERVER - 2 * DAY)
low.plan.relist = 4000
v, tone = sold(low)
check(v == "42s, 2 days ago" and tone == "warn", "old, relist under it: still yellow (got " .. tostring(tone) .. ")")
low.known.paidAt = SERVER - 3 * 3600
v, tone = sold(low)
check(v == "42s, last day" and tone == nil, "fresh, relist under it: plain")
v = sold(row(nil))
check(v == "42s, last day", "no time known: as before")
-- R.Known keeps when the figures were made
MW.Brain = { at = SERVER - 2 * DAY, markets = { [MW.MarketKey()] = { [2589] = { sold = 40, hrs = 30, paid = 4200 } } } }
local k = R.Known(2589)
check(k.paid == 4200 and k.paidAt == SERVER - 2 * DAY, "R.Known: the paid figure and when (got " .. tostring(k.paidAt) .. ")")
MW.Brain = nil

print(fails == 0 and "MW FORGE AGE OK" or ("MW FORGE AGE FAILS " .. fails))
