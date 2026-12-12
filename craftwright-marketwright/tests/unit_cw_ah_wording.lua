-- "AH" or "auction house" in Craftwright's text (the owner, 11 Dec 2026, question 20): "AH" only on buttons and in
-- narrow labels and columns, "auction house" in sentences and tooltips. Every quoted string in UI.lua and Core.lua
-- with "AH" in it is one of the short ones below; the longer wording still fits its box.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

local ALLOWED = {
  ["AH"] = true,                               -- the "Crafts go to" button, and a material's source in a narrow cell
  ["On the AH, list"] = true,                  -- a settings label, 110 wide
  ["Count AH sales at"] = true,                -- a settings label, 110 wide
  ["Search prices when the AH opens"] = true,  -- a settings checkbox; its tooltip says auction house
  ["Open the AH to update."] = true,           -- the footer line: "auction house" does not fit there
  ["crafts: AH"] = true,                       -- the settings summary line under the plan
  ["AH lowest, less 5%"] = true,               -- a figure's small caption
  -- names the three buttons as they read: Vendor, AH, Keep
  ["Where crafts go (Vendor, AH, Keep), crafting your own materials, learning recipes, and the recipes you "] = true,
}
for _, f in ipairs({ "UI.lua", "Core.lua" }) do
  local h = assert(io.open(ADDON_ROOT .. "/" .. f, "rb"))
  local n = 0
  for line in h:read("*a"):gmatch("[^\n]*") do
    local code = line:gsub("^%s*%-%-.*$", "")
    for s in code:gmatch('"([^"]*)"') do
      if s:find("%f[%a]AH%f[%A]") then
        n = n + 1
        check(ALLOWED[s], f .. ": \"" .. s .. "\" says AH in a sentence")
      end
    end
  end
  h:close()
  if f == "UI.lua" then check(n > 0, f .. ": set-up, its AH strings were read") end
end

-- the vendor's sell button: "Keeping N for the auction house." fits under the button with a big sum
local fr = CreateFrame("Frame")
local fs = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
fs:SetText("For 999g 99s 99c. Keeping 20 for the auction house.")
check(fs:GetUnboundedStringWidth() <= 360 - 24 - 58, "the sell button's line fits (" .. fs:GetUnboundedStringWidth() .. ")")

print(fails == 0 and "unit_cw_ah_wording OK" or ("unit_cw_ah_wording: " .. fails .. " FAILED"))
