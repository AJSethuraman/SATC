-- Gear sets in your bags: an item that's in one of your equipment sets (the game's Equipment Manager, and addons that
-- save sets there) gets a blue glow and its set's icon in the top-left corner, in your bags and the bank, so it stands
-- apart from gear you could sell or bank. At a vendor its whole picture is covered in blue with the set's icon in the
-- middle, so it can't pass for something to sell (a click on it still works as usual). Works whether Craftwright's
-- window is open or not. /craft sets turns it off and on; /craft sets check says what it found.
local _, CW = ...
local G = {}
CW.GearSets = G

local GLOW = "Interface\\Buttons\\UI-ActionButton-Border"
local COLOR = { 0.30, 0.70, 1.00 }
local ICON = 13
local MAX_ICONS = 2
local COVER_ALPHA = 0.9   -- at a vendor: how solid the blue over the item is
local COVER_ICON = 0.6    -- and the set's icon in the middle, as a share of the slot

local atVendor = false

local function On()
  local db = CW.DB and CW.DB()
  return not (db and db.setMarks == false)
end

---------------------------------------------------------------------------------------------------------------------
-- Which sets an item in a bag slot is in

local setInfo = {}   -- [name] = { icon }, worked out again when the sets change
local byItem          -- [itemID] = { names }: only when the game can't say for a bag slot

local function ReadSets()
  setInfo, byItem = {}, nil
  local ES = C_EquipmentSet
  if not (ES and ES.GetEquipmentSetIDs) then return end
  local ok, ids = pcall(ES.GetEquipmentSetIDs)
  if not ok or type(ids) ~= "table" then return end
  for _, sid in ipairs(ids) do
    local ok2, name, icon = pcall(ES.GetEquipmentSetInfo, sid)
    if ok2 and name then setInfo[name] = { icon = icon, id = sid } end
  end
end

local function ByItem()
  if byItem then return byItem end
  byItem = {}
  local ES = C_EquipmentSet
  for name, s in pairs(setInfo) do
    local ok, items = pcall(ES and ES.GetItemIDs, s.id)
    for _, id in pairs(ok and type(items) == "table" and items or {}) do
      if type(id) == "number" and id > 0 then
        byItem[id] = byItem[id] or {}
        table.insert(byItem[id], name)
      end
    end
  end
  return byItem
end

local function ItemAt(bag, slot)
  if C_Container and C_Container.GetContainerItemID then
    local ok, id = pcall(C_Container.GetContainerItemID, bag, slot)
    if ok then return id end
  end
  if GetContainerItemID then return GetContainerItemID(bag, slot) end
end

-- The set names an item in a bag slot is in ({} when none). The game says, slot by slot, where it can; else by item.
function G.SetsAt(bag, slot)
  local api = (C_Container and C_Container.GetContainerItemEquipmentSetInfo) or GetContainerItemEquipmentSetInfo
  if api then
    local ok, inSet, list = pcall(api, bag, slot)
    if ok and inSet ~= nil then
      if not inSet then return {} end
      -- the game lists them as "A, B": a name with a comma in it ("Tank, AoE") is found whole among your sets first
      if not next(setInfo) then ReadSets() end
      list = tostring(list or "")
      local found, rest = {}, list
      local known = {}
      for name in pairs(setInfo) do known[#known + 1] = name end
      table.sort(known, function(a, b) return #a > #b end)
      for _, name in ipairs(known) do
        local at = rest:find(name, 1, true)
        if at then
          found[#found + 1] = { at = list:find(name, 1, true), name = name }
          rest = rest:sub(1, at - 1) .. string.rep("\0", #name) .. rest:sub(at + #name)
        end
      end
      table.sort(found, function(a, b) return a.at < b.at end)
      local names = {}
      for _, f in ipairs(found) do names[#names + 1] = f.name end
      if #names == 0 then
        for n in list:gmatch("[^,]+") do names[#names + 1] = (n:gsub("^%s+", ""):gsub("%s+$", "")) end
      end
      if #names == 0 then names[1] = "?" end
      return names
    end
  end
  local id = ItemAt(bag, slot)
  return id and ByItem()[id] or {}
end

---------------------------------------------------------------------------------------------------------------------
-- The slot buttons: the game's bag windows (one per bag, or the combined backpack) and the bank

local function Frames()
  local list = {}
  for i = 1, 13 do local f = _G["ContainerFrame" .. i] if f then list[#list + 1] = f end end
  for _, n in ipairs({ "ContainerFrameCombinedBags", "BankPanel", "AccountBankPanel" }) do
    if _G[n] then list[#list + 1] = _G[n] end
  end
  return list
end

local function ButtonsOf(frame, out)
  local iter, state, start
  if frame.EnumerateValidItems then
    local ok, a, b, c = pcall(frame.EnumerateValidItems, frame)
    if ok then iter, state, start = a, b, c end
  end
  if type(iter) == "function" then
    for _, b in iter, state, start do out[#out + 1] = b end
  elseif frame.Items then
    for _, b in ipairs(frame.Items) do out[#out + 1] = b end
  elseif frame.GetName and frame:GetName() then
    local name = frame:GetName()
    for j = 1, 40 do
      local b = _G[name .. "Item" .. j]
      if not b then break end
      out[#out + 1] = b
    end
  end
end

local function Buttons()
  local out = {}
  for _, f in ipairs(Frames()) do if f.IsShown and f:IsShown() then ButtonsOf(f, out) end end
  -- the bank's own slots (the old bank window)
  if _G.BankFrame and BankFrame.IsShown and BankFrame:IsShown() then
    for j = 1, 40 do
      local b = _G["BankFrameItem" .. j]
      if not b then break end
      b.cwBank = true
      out[#out + 1] = b
    end
  end
  return out
end

local function BagAndSlot(b)
  local bag
  if b.cwBank then bag = BANK_CONTAINER or -1 end
  if bag == nil and b.GetBagID then local ok, x = pcall(b.GetBagID, b) if ok then bag = x end end
  if bag == nil then local p = b.GetParent and b:GetParent() bag = p and p.GetID and p:GetID() end
  local slot
  if b.GetContainerSlotID then local ok, x = pcall(b.GetContainerSlotID, b) if ok then slot = x end end
  if slot == nil and b.GetID then slot = b:GetID() end
  return bag, slot
end

---------------------------------------------------------------------------------------------------------------------
-- Drawing

local marked = setmetatable({}, { __mode = "k" })   -- buttons we've drawn on

local function Mark(b, names)
  local m = b.cwSet
  if not m then
    m = { icons = {} }
    local glow = b:CreateTexture(nil, "OVERLAY", nil, 6)
    glow:SetTexture(GLOW)
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(COLOR[1], COLOR[2], COLOR[3])
    glow:SetPoint("CENTER")
    m.glow = glow
    b.cwSet = m
  end
  marked[b] = true
  local w = (b.GetWidth and b:GetWidth() or 37)
  if not w or w <= 0 then w = 37 end
  m.glow:SetSize(w * 1.75, w * 1.75)
  m.glow:Show()
  -- at a vendor: the whole slot covered, above the item's picture, count and border; clicks go through to the slot
  local cover = m.cover
  if atVendor then
    if not cover then
      cover = CreateFrame("Frame", nil, b)
      cover:SetAllPoints(b)
      if cover.EnableMouse then cover:EnableMouse(false) end
      cover.fill = cover:CreateTexture(nil, "ARTWORK", nil, 1)
      cover.fill:SetAllPoints(cover)
      cover.fill:SetColorTexture(COLOR[1] * 0.35, COLOR[2] * 0.35, COLOR[3] * 0.45, COVER_ALPHA)
      cover.back = cover:CreateTexture(nil, "ARTWORK", nil, 2)
      cover.back:SetColorTexture(0, 0, 0, 1)
      cover.back:SetPoint("CENTER")
      cover.icon = cover:CreateTexture(nil, "ARTWORK", nil, 3)
      cover.icon:SetPoint("CENTER")
      if cover.icon.SetTexCoord then cover.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      cover.edge = cover:CreateTexture(nil, "OVERLAY", nil, 1)
      cover.edge:SetTexture(GLOW)
      cover.edge:SetBlendMode("ADD")
      cover.edge:SetVertexColor(COLOR[1], COLOR[2], COLOR[3])
      cover.edge:SetPoint("CENTER")
      m.cover = cover
    end
    if cover.SetFrameLevel and b.GetFrameLevel then cover:SetFrameLevel((b:GetFrameLevel() or 1) + 3) end
    local first = names[1] and setInfo[names[1]] and setInfo[names[1]].icon
    local size = math.floor(w * COVER_ICON + 0.5)
    cover.back:SetSize(size + 2, size + 2)
    cover.icon:SetSize(size, size)
    cover.edge:SetSize(w * 1.75, w * 1.75)
    if first then cover.icon:SetTexture(first) cover.icon:Show() cover.back:Show()
    else cover.icon:Hide() cover.back:Hide() end
    cover:Show()
  elseif cover then
    cover:Hide()
  end
  for i = 1, MAX_ICONS do
    local name = names[i]
    local icon = name and setInfo[name] and setInfo[name].icon
    local t = m.icons[i]
    if icon then
      if not t then
        t = { bg = b:CreateTexture(nil, "OVERLAY", nil, 6), tex = b:CreateTexture(nil, "OVERLAY", nil, 7) }
        t.bg:SetColorTexture(0, 0, 0, 0.9)
        t.bg:SetSize(ICON + 2, ICON + 2)
        t.bg:SetPoint("TOPLEFT", b, "TOPLEFT", 1 + (i - 1) * (ICON + 1), -1)
        t.tex:SetSize(ICON, ICON)
        t.tex:SetPoint("TOPLEFT", t.bg, "TOPLEFT", 1, -1)
        if t.tex.SetTexCoord then t.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        m.icons[i] = t
      end
      t.tex:SetTexture(icon)
      t.bg:Show() t.tex:Show()
    elseif t then
      t.bg:Hide() t.tex:Hide()
    end
  end
end

local function Unmark(b)
  local m = b.cwSet
  if not m then return end
  m.glow:Hide()
  for _, t in ipairs(m.icons) do t.bg:Hide() t.tex:Hide() end
  if m.cover then m.cover:Hide() end
  marked[b] = nil
end

local lastCount = 0
function G.Refresh()
  if not On() then
    for b in pairs(marked) do Unmark(b) end
    lastCount = 0
    return 0
  end
  if not next(setInfo) then ReadSets() end
  local n = 0
  for _, b in ipairs(Buttons()) do
    local names
    if b.IsShown and b:IsShown() then
      local bag, slot = BagAndSlot(b)
      if bag and slot then names = G.SetsAt(bag, slot) end
    end
    if names and #names > 0 then Mark(b, names) n = n + 1 else Unmark(b) end
  end
  lastCount = n
  return n
end

local pending
local function Soon()
  if pending then return end
  pending = true
  C_Timer.After(0.1, function() pending = false pcall(G.Refresh) end)
end
G.Soon = Soon

function G.AtVendor() return atVendor end

-- What it found: how many sets, how many items marked, and whether the game can say slot by slot.
function G.Check()
  ReadSets()
  local names = {}
  for name in pairs(setInfo) do names[#names + 1] = name end
  table.sort(names)
  local n = G.Refresh()
  local api = (C_Container and C_Container.GetContainerItemEquipmentSetInfo) or GetContainerItemEquipmentSetInfo
  return names, n, api ~= nil, #Buttons()
end

---------------------------------------------------------------------------------------------------------------------
-- When to draw: the bags or bank open, items move, sets change

local hooked = {}
local function Hook()
  for _, f in ipairs(Frames()) do
    if not hooked[f] then
      hooked[f] = true
      if f.HookScript then f:HookScript("OnShow", Soon) end
      if f.UpdateItems and hooksecurefunc then pcall(hooksecurefunc, f, "UpdateItems", Soon) end
    end
  end
  if hooksecurefunc and not hooked.global then
    hooked.global = true
    for _, name in ipairs({ "ContainerFrame_Update", "ToggleAllBags", "OpenAllBags", "ToggleBackpack", "OpenBackpack", "BankFrameItemButton_Update" }) do
      if type(_G[name]) == "function" then pcall(hooksecurefunc, name, Soon) end
    end
  end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
                     "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "EQUIPMENT_SWAP_FINISHED", "MERCHANT_SHOW",
                     "MERCHANT_CLOSED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then Hook() end
  if e == "EQUIPMENT_SETS_CHANGED" or e == "PLAYER_LOGIN" then ReadSets() end
  if e == "BANKFRAME_OPENED" then Hook() end
  if e == "MERCHANT_SHOW" then atVendor = true Hook() end
  if e == "MERCHANT_CLOSED" then atVendor = false end
  Soon()
end)
