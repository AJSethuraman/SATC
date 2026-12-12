-- Marketwright's kit is the guild add-ons' master kit (guild-addons/kit/Kit.lua), copied in byte for byte. The owner,
-- 11 Dec 2026 (question 35): move it onto the shared kit. What that changes for Marketwright and Craftwright:
--   text too long for its box shrinks a point at a time to 8 point before it is ever cut with "..."
--   the theme and window sizes are still kept in MarketwrightDB, now through Kit.Bind
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

for _, f in ipairs({ "Kit.lua", "Marketwright.lua", "Errors.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
FireEvent("ADDON_LOADED", "Marketwright")
local MW = Marketwright
local Kit = MW.Kit
check(type(Kit) == "table" and Kit == rawget(_G, "MarketwrightKit"), "Marketwright.Kit is the kit the master publishes")
check(Kit.ScaleGrip and Kit.Confirm and Kit.Tab and Kit.Bind, "the master's pieces, ScaleGrip with them")

-- text: shrinks before it is cut
local parent = CreateFrame("Frame", nil, UIParent)
local fs = Kit.Text(parent, "GameFontHighlight", 100, "LEFT")
local _, size0 = fs:GetFont()
check(size0 == 12, "starts at 12 point (got " .. tostring(size0) .. ")")
local text = "Gleaming Iron Ore Bundle"   -- wider than 100 at 12 point, narrower at 9
check(Kit.Width(fs, text) > 100, "the test line is too wide at 12 point")
local shown = Kit.Fit(fs, text)
local _, size = fs:GetFont()
check(shown == text, "shrunk to fit, not cut (got '" .. tostring(shown) .. "')")
check(size < 12 and size >= Kit.MIN_SIZE, "smaller, and never under 8 point (got " .. tostring(size) .. ")")
check(Kit.Width(fs, text) <= 100, "and it fits")
-- shorter text later grows back
Kit.Fit(fs, "Ore")
check(select(2, fs:GetFont()) == 12, "short text is back at 12 point")
-- far too long: 8 point, and only then cut
local long = string.rep("Truesilver Bar ", 8)
shown = Kit.Fit(fs, long)
check(select(2, fs:GetFont()) == Kit.MIN_SIZE, "too long: down to 8 point first")
check(shown ~= long and shown:sub(-3) == "...", "then cut with ... (got '" .. tostring(shown) .. "')")

-- the theme is kept where it always was
local db = MarketwrightDB
check(Kit.SetTheme("Custom", "#4A2B5E", "#C9A227"), "a custom theme")
check(db.theme.name == "Custom" and db.theme.main == "#4A2B5E" and db.theme.accent == "#C9A227", "saved as custom")
check(Kit.SetTheme("Jade"), "Jade")
check(db.theme.name == "Jade", "saved as Jade")
check(db.theme.main == "#4A2B5E" and db.theme.accent == "#C9A227", "your custom colours are still kept for next time")
check(Kit.Current() == "Jade", "Jade in use")
-- a repaint that breaks says so in Marketwright's own log
Kit.OnTheme(function() error("boom") end)
Kit.SetTheme("Forge")
local logged = false
for _, l in ipairs(db.log or {}) do if l:find("theme repaint error", 1, true) then logged = true end end
check(logged, "a repaint error goes to /mw log")

-- window sizes: kept in MarketwrightDB.scales by key
local f = CreateFrame("Frame", nil, UIParent)
f:SetSize(200, 100)
f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 100, 800)
Kit.ScaleGrip(f, "kitcheck")
f:SetSizeScale(1.5)
check(db.scales and db.scales.kitcheck == 1.5, "a size is kept (got " .. tostring(db.scales and db.scales.kitcheck) .. ")")
f:SetSizeScale(1)
check(db.scales.kitcheck == nil, "its usual size keeps nothing")
db.scales.kitcheck = 1.25
local g = CreateFrame("Frame", nil, UIParent)
g:SetSize(200, 100)
Kit.ScaleGrip(g, "kitcheck")
check(g.scale == 1.25, "a kept size is used next time (got " .. tostring(g.scale) .. ")")

if fails == 0 then print("unit_kit_master OK") end
