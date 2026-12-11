-- The big button in combat. A recipe to use can't be set up while fighting ("After combat"): when the fight ends
-- the button comes back by itself. And a secure button left up for one recipe doesn't sit under a live-looking
-- button for another action.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[7001] = { name = "Plans: Something", icon = 6, stack = 1, sell = 10 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.target = { Blacksmithing = 65 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
LEARN_SRC[2667] = { kind = "item", item = 7001, price = 100, from = "vendor" }
RECIPES[2667] = { spell = 2667, name = "Something", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 1 }, yellow = 70, grey = 90, rank = 1 }
VENDOR[7001] = 100
AddItem(7001, 1)
CraftwrightDB.skip.Blacksmithing = { [2663] = true }
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local fight = true
InCombatLockdown = function() return fight end
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1) CW.UI.Render()
local btn, use = _G.CraftwrightActionButton, _G.CraftwrightUseButton
check(CW.Action().useItem == 7001, "the next step uses the recipe in your bags")
check(btn.sub.text == "After combat" and not btn.live and not use:IsShown(), "in combat: After combat, not live")
-- A. the fight ends: no bag or money event, only the game's own
fight = false
FireEvent("PLAYER_REGEN_ENABLED")
Advance(0.5)
check(btn.sub.text ~= "After combat" and btn.live and use:IsShown() and use.attrs.item == "item:7001",
  "combat over: the button is live again by itself (sub " .. tostring(btn.sub.text) .. ")")
-- B. the secure button is up for the recipe; a fight starts; the recipe is gone, the next action is another one
fight = true
RemoveItem(7001, 1)
CW.Replan() Advance(0.5) CW.UI.Render()
local a = CW.Action()
check(not a.useItem, "the action is now another one (" .. tostring(a.label) .. ")")
check(use:IsShown() and use.attrs.item == "item:7001", "the secure button can't be taken down in combat")
check(btn.sub.text == "After combat" and not btn.live, "so the button doesn't look live for it (sub " .. tostring(btn.sub.text) .. ", live " .. tostring(btn.live) .. ")")
fight = false
FireEvent("PLAYER_REGEN_ENABLED")
Advance(0.5)
check(not use:IsShown() and btn.sub.text ~= "After combat", "after the fight: the secure button is down and the action shows")
-- turned off: the fight's end does nothing
print(fails == 0 and "unit_fix_cwui_combat OK" or ("unit_fix_cwui_combat: " .. fails .. " failed"))
