-- A craft of yours that a search finds none of listed (the owner, 11 Dec 2026, question 17):
--   listed at the Forge's usual price when the Forge has one
--   never under what a vendor pays for it
--   with no Forge usual (only this copy's own history, or nothing), passed over as before
--   a material bought and not needed (sell back) is not listed at a usual price: only your crafts
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1)
CW.S.ctx.ah = true
MW.AH.PostPrice = function(_, unit) return unit end

MW.SoldPerDay = function(id) if id == 2853 then return 6, 20 end return nil end
CraftwrightDB.resale = "ah" CraftwrightDB.minListed = 20
CraftwrightDB.made[CW.Char()] = { [2853] = 20 }
AddItem(2853, 20)
CW.Replan() Advance(0.1)
local t = CW.ToList(2853)
check(t and t.n > 0, "set-up: bracers to list")
t.vendor = 20

local forge = nil
MW.ForgeItems = function() return forge end
local function searchedNone() CW.S.books[2853] = { t = CW.Now(), list = {}, total = 0, unit = nil, commodity = false } end

-- the Forge has a usual price: listed at it
forge = { [2853] = { sold = 6, hrs = 40, usual = 6000, udays = 20 } }
searchedNone()
local unit, _, _, why = CW.ListPrice(t)
check(unit == 6000 and why == "usual", "none listed, Forge usual 60s: listed at 60s (got " .. tostring(unit) .. ", " .. tostring(why) .. ")")
CW.S.ahList = nil
local L = CW.AHList()
local first = CW.AHNext(L)
check(first and first.kind == "list" and first.id == 2853, "set-up: the list row is first")
local a = CW.AHRowAction(first)
check(a and a.label:match("^List %d+ Copper Bracers$"), "the row lists them (got " .. tostring(a and a.label) .. ")")
check(a and a.sub:find("none listed, usual price", 1, true), "and says why that price (got " .. tostring(a and a.sub) .. ")")
check(not first.skip, "not passed over")
-- the line under the button fits it (360 wide, less the margins and the icon), with a deposit too: the pace goes to
-- the tooltip, so the price and why aren't the part cut off
local fr = CreateFrame("Frame")
local fs = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
local deposit = MW.AH.Deposit
MW.AH.Deposit = function() return 12550 end
a = CW.AHRowAction(first)
MW.AH.Deposit = deposit
fs:SetText(a and a.sub or "")
check(fs:GetUnboundedStringWidth() <= 360 - 24 - 58, "the line fits under the button (" .. fs:GetUnboundedStringWidth() .. ": " .. tostring(a and a.sub) .. ")")
check(a and a.tip and a.tip[1] and a.tip[1][2]:find("sell a day", 1, true), "how fast they sell is in the tooltip")

-- the usual is under what a vendor pays: not listed under the vendor
t.vendor = 7000
unit, _, _, why = CW.ListPrice(t)
check(unit == false and why == "vendor", "Forge usual 60s, vendor pays 70s: not listed (got " .. tostring(unit) .. ", " .. tostring(why) .. ")")
t.vendor = 20

-- no Forge usual, only this copy's own history: passed over as before
forge = nil
MW.History.Note(2853, 4000, 4000, CW.Now() - 86400)
local hu, _, _, _, src = MW.History.Get(2853)
check(hu and src ~= "forge", "set-up: an own usual, not the Forge's (got " .. tostring(hu) .. ", " .. tostring(src) .. ")")
unit, _, _, why = CW.ListPrice(t)
check(unit == false and why == "none", "no Forge usual: passed over (got " .. tostring(unit) .. ", " .. tostring(why) .. ")")
CW.S.ahList = nil
L = CW.AHList()
first = CW.AHNext(L)
a = CW.AHRowAction(first)
check(a == nil and first.skip == "none listed, no price to go by", "the row says so (got " .. tostring(first.skip) .. ")")

-- a Forge entry with no usual: passed over
forge = { [2853] = { sold = 6, hrs = 40 } }
unit, _, _, why = CW.ListPrice(t)
check(unit == false and why == "none", "Forge with no usual: passed over (got " .. tostring(why) .. ")")

-- a leftover material (sell back) with none listed: not at a usual price
forge = { [2840] = { sold = 6, hrs = 40, usual = 300, udays = 20 } }
CW.S.books[2840] = { t = CW.Now(), list = {}, total = 0, unit = nil, commodity = true }
unit, _, _, why = CW.ListPrice({ id = 2840, n = 5, vendor = 2, leftover = true })
check(unit == false and why == "none", "a leftover material: passed over as before (got " .. tostring(unit) .. ", " .. tostring(why) .. ")")

-- something listed: undercut as before
forge = { [2853] = { sold = 6, hrs = 40, usual = 6000, udays = 20 } }
MW.AH.Step = function() return 1 end
CW.S.books[2853] = { t = CW.Now(), list = { { price = 5000, qty = 1 } }, total = 1, unit = 5000, commodity = false }
unit, _, _, why = CW.ListPrice(t)
check(unit == 4999 and why == nil, "listed at 50s: undercut to 49s 99c (got " .. tostring(unit) .. ")")

print(fails == 0 and "unit_cw_list_usual OK" or ("unit_cw_list_usual: " .. fails .. " FAILED"))
