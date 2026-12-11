-- All At Once.
-- Hold the modifier (Alt by default) and right-click an item:
--   at a vendor      a bag item: every stack of it is sold
--   at the bank      a bag item: every stack of it goes into the bank
--   at the bank      a bank item: every stack of it comes out into your bags
-- The right-click itself still does its normal thing with the stack you clicked; this does the rest.
-- Moving items between containers is not a protected call, so the later stacks go one at a time on a timer
-- (the same way Hammerprice does it), each waiting for the last to land.
--   /allatonce key alt|ctrl|shift    choose the modifier
--   /allatonce on|off|toggle         turn it on or off (AllAtOnceDB.off)

AllAtOnceDB = AllAtOnceDB or {}

local STEP = 0.05
local BATCH = 6               -- moves sent per tick before checking they landed
local GUILD_PATIENCE = 40        -- steps (2 s) before a guild move that hasn't confirmed is sent again
local GUILD_BATCH = 2            -- guild moves in flight at once
local RETRIES = 4                -- times an unconfirmed move is sent again before it counts as failed
local PATIENCE = 20            -- steps (1 s) to wait for one move or sale to land before sending it again; a
                               -- stack still locked is still with the server and is waited for longer (LOCKED_WAIT)
local LOCKED_WAIT = 200        -- steps (10 s) a locked stack is waited for before it counts as not landing
local EPIC = 4                 -- selling skips this quality and above

local atMerchant, atBank, atGuild = false, false, false
local debug = false            -- off unless you turn it on (/allatonce debug); read from the save at ADDON_LOADED
local run                      -- the job in progress, or nil
local mine = false             -- true while this addon is the one calling UseContainerItem

-- Output: summaries go to the main chat; debug lines go to their own "AAO" chat tab; everything is kept in a log
-- that /allatonce log shows in a box you can copy from.
local logLines = {}
local function Log(msg)
    msg = string.gsub(string.gsub(msg, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")
    logLines[#logLines + 1] = string.format("%.1f", GetTime and GetTime() or 0) .. "  " .. msg
    if #logLines > 400 then table.remove(logLines, 1) end
end

local function Print(msg)
    Log(msg)
    print("|cff66ccffAll At Once:|r " .. msg)
end

local dbgFrame
local function DebugFrame()
    if dbgFrame then return dbgFrame end
    if not (NUM_CHAT_WINDOWS and GetChatWindowInfo) then return end
    for i = 1, NUM_CHAT_WINDOWS do
        if GetChatWindowInfo(i) == "AAO" then dbgFrame = _G["ChatFrame" .. i] return dbgFrame end
    end
    if FCF_OpenNewWindow then
        local ok, f = pcall(FCF_OpenNewWindow, "AAO")
        if ok and f then
            dbgFrame = f
            if ChatFrame_RemoveAllMessageGroups then pcall(ChatFrame_RemoveAllMessageGroups, f) end
            return f
        end
    end
end

local function Dbg(msg)
    Log(msg)
    local f = DebugFrame()
    if f and f.AddMessage then f:AddMessage("|cff66ccff" .. msg .. "|r") else print("|cff66ccffAAO:|r " .. msg) end
end

local logWindow
local function ShowLog()
    if not logWindow then
        local ok, f = pcall(CreateFrame, "Frame", "AllAtOnceLogWindow", UIParent, "BasicFrameTemplateWithInset")
        if not ok then f = CreateFrame("Frame", "AllAtOnceLogWindow", UIParent, "BackdropTemplate") end
        f:SetSize(620, 360)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -6)
        title:SetText("All At Once log (Ctrl+C to copy, Esc to close)")
        local scroll = CreateFrame("ScrollFrame", "AllAtOnceLogScroll", f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -30)
        scroll:SetPoint("BOTTOMRIGHT", -32, 12)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal)
        box:SetWidth(560)
        box:SetScript("OnEscapePressed", function() f:Hide() end)
        scroll:SetScrollChild(box)
        f.box = box
        if UISpecialFrames then table.insert(UISpecialFrames, "AllAtOnceLogWindow") end
        logWindow = f
    end
    logWindow.box:SetText(table.concat(logLines, "\n"))
    logWindow:Show()
    logWindow.box:SetFocus()
    logWindow.box:HighlightText()
end

local function Modifier()
    local key = AllAtOnceDB.key or "alt"
    if key == "ctrl" then return IsControlKeyDown() end
    if key == "shift" then return IsShiftKeyDown() end
    return IsAltKeyDown()
end

---------------------------------------------------------------------------------------------------------------------
-- Containers

local function BagIDs()
    local last = math.max(NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0, NUM_BAG_SLOTS or 4)
    local out = {}
    for bag = 0, last do out[#out + 1] = bag end
    return out
end

-- The bank's containers: the character bank's tabs where the client has them, else the classic bank and its bags.
local function BankIDs()
    local out, seen = {}, {}
    local function add(id) if id and not seen[id] then seen[id] = true out[#out + 1] = id end end
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType and Enum.BankType.Character then
        local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, Enum.BankType.Character)
        if ok then for _, id in ipairs(ids or {}) do add(id) end end
    end
    if #out == 0 then
        add(Enum and Enum.BagIndex and Enum.BagIndex.Bank or -1)
        local first = math.max(NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0, NUM_BAG_SLOTS or 4) + 1
        for i = 0, (NUM_BANKBAGSLOTS or 0) - 1 do add(first + i) end
    end
    return out
end

local function Set(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end

---------------------------------------------------------------------------------------------------------------------
-- Guild bank: the tab on screen, 98 slots, slot = (column - 1) * 14 + row

local function GuildOpen()
    if atGuild then return true end
    if GuildBankFrame and GuildBankFrame.IsShown and GuildBankFrame:IsShown() then return true end
    local b = GuildBankColumn1Button1          -- the first slot button is only visible while the guild bank is open
    if b and b.IsVisible and b:IsVisible() then return true end
    return false
end

local function GuildTab()
    if GetCurrentGuildBankTab then return GetCurrentGuildBankTab() end
    return GuildBankFrame and (GuildBankFrame.currentTab or (GuildBankFrame.GetCurrentTab and GuildBankFrame:GetCurrentTab()))
end

if C_GuildBank then
    GetGuildBankItemInfo = GetGuildBankItemInfo or C_GuildBank.GetItemInfo
    GetGuildBankItemLink = GetGuildBankItemLink or C_GuildBank.GetItemLink
    AutoStoreGuildBankItem = AutoStoreGuildBankItem or C_GuildBank.AutoStoreItem
    PickupGuildBankItem = PickupGuildBankItem or C_GuildBank.PickupItem
end

local GUILD_SLOTS = MAX_GUILDBANK_SLOTS_PER_TAB or 98

local function GuildItemID(tab, slot)
    local link = GetGuildBankItemLink and GetGuildBankItemLink(tab, slot)
    return link and tonumber(string.match(link, "item:(%d+)"))
end

local function GuildStacks(tab, itemID)
    local out = {}
    for slot = 1, GUILD_SLOTS do
        if GuildItemID(tab, slot) == itemID then
            local _, count = GetGuildBankItemInfo(tab, slot)
            out[#out + 1] = { guild = true, tab = tab, slot = slot, count = count or 1, itemID = itemID }
        end
    end
    return out
end

local function GuildEmptySlot(tab, tried)
    for slot = 1, GUILD_SLOTS do
        local texture = GetGuildBankItemInfo(tab, slot)
        if not texture and not tried["g:" .. slot] then return slot end
    end
end

-- Every stack of itemID in the containers: { { bag, slot, count } }, not counting skip ("bag:slot").
local function Stacks(ids, itemID, skip)
    local out = {}
    for _, bag in ipairs(ids) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not (skip and skip[bag .. ":" .. slot]) then
                out[#out + 1] = { bag = bag, slot = slot, count = info.stackCount or 1, locked = info.isLocked }
            end
        end
    end
    return out
end

-- An empty slot in the containers that isn't in tried ("bag:slot", or a whole bag): bag, slot, or nil when they're full.
local function EmptySlot(ids, tried)
    for _, bag in ipairs(ids) do
        for slot = 1, (not tried[bag] and C_Container.GetContainerNumSlots(bag) or 0) do
            if not C_Container.GetContainerItemInfo(bag, slot) and not tried[bag .. ":" .. slot] then
                return bag, slot
            end
        end
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Jobs: each is a queue of stacks handled one per step.

local function Finish(text)
    if run then Print(text or run.summary()) end
    run = nil
end

local function Locked(s)
    if s.guild then
        local _, _, locked = GetGuildBankItemInfo(s.tab, s.slot)
        return locked
    end
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    return info and info.isLocked
end

local function Waiting(s)
    -- true while the stack at s is still as it was (not yet sold or moved)
    if s.guild then
        local texture, count = GetGuildBankItemInfo(s.tab, s.slot)
        return texture and GuildItemID(s.tab, s.slot) == s.itemID and (count or 1) == s.count
    end
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    return info and info.itemID == s.itemID and (info.stackCount or 1) == s.count
end

-- Room in the bags for a guild withdrawal: an empty slot, or (partOK) a stack of the item that isn't full yet.
local function BagRoom(itemID, partOK)
    local bags = BagIDs()
    if EmptySlot(bags, {}) then return true end
    if not partOK then return false end
    local _, _, _, _, _, _, _, max = C_Item.GetItemInfo(itemID)
    if not max then return false end
    for _, s in ipairs(Stacks(bags, itemID)) do
        if s.count < max then return true end
    end
    return false
end

local function CountInBags(itemID)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemID) or 0 end
    return GetItemCount and GetItemCount(itemID) or 0
end

local Step

local function Next()
    -- the timer belongs to this run: one left over from a run that was stopped must not drive the next
    local r = run
    C_Timer.After(STEP, function() if run == r then Step() end end)
end

-- Each tick: settle the moves already sent, then send up to BATCH more without waiting for each one to land.
Step = function()
    if not run then return end
    if run.kind == "sell" and not atMerchant then return Finish("The vendor closed. " .. run.summary()) end
    local guild = run.kind == "gdeposit" or run.kind == "gwithdraw"
    if guild and not GuildOpen() then return Finish("The guild bank closed. " .. run.summary()) end
    if guild and GuildTab() and GuildTab() ~= run.tab then
        return Finish("Tab changed. " .. run.summary())
    end
    if run.kind ~= "sell" and not guild and not atBank then return Finish("The bank closed. " .. run.summary()) end
    if GetCursorInfo() then
        if debug and not run.cursorNoted then run.cursorNoted = true Dbg("waiting: something is on the cursor") end
        return Next()                                       -- don't fight the player's own drag
    end

    run.tick = (run.tick or 0) + 1
    if guild and run.tick % 10 == 0 and QueryGuildBankTab then QueryGuildBankTab(run.tab) end

    -- A withdrawal has landed when its slot on the tab has changed, or when the item count in the bags has risen by
    -- its size. The count arrives faster than the guild bank's own copy of the tab, which can lag by seconds, but it
    -- can't say which stack arrived: what the tab already shows gone is credited first, then the biggest stacks the
    -- rest of the gain covers, so a stack that is stuck is not credited with another's.
    local arrived = {}
    if run.kind == "gwithdraw" then
        local free = CountInBags(run.itemID) - run.base - run.units
        local rest = {}
        for _, p in ipairs(run.pending) do
            if Waiting(p.s) or Locked(p.s) then rest[#rest + 1] = p
            else arrived[p] = true free = free - p.s.count end
        end
        table.sort(rest, function(a, b) return a.s.count > b.s.count end)
        for _, p in ipairs(rest) do
            if free >= p.s.count then arrived[p] = true free = free - p.s.count end
        end
    end

    local still = {}
    for _, p in ipairs(run.pending) do
        local s = p.s
        local landed = false
        if run.kind == "gwithdraw" then
            landed = arrived[p] or false
        elseif not (Waiting(s) or Locked(s)) then
            landed = true
            if not s.guild then
                -- a deposit tops up a partly full stack on the other side: the bag stack shrinks instead of vanishing
                local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
                if info and info.itemID == s.itemID and (info.stackCount or 1) < s.count then
                    run.units = run.units + s.count - (info.stackCount or 1)
                    s.count = info.stackCount or 1
                    s.retries = 0
                    run.queue[#run.queue + 1] = s                -- the rest of it still has to go
                    landed = nil
                end
            end
        end
        if (landed or landed == nil) and run.kind == "gdeposit" then
            run.fresh, run.freshWait = false, 0
            if QueryGuildBankTab then QueryGuildBankTab(run.tab) end
        end
        if landed then
            run.done, run.units = run.done + 1, run.units + s.count
        elseif landed == nil then
            -- partial: already requeued above
        else
            -- a bag stack still locked is with the server, which hasn't answered: it may yet land, so it keeps its
            -- target and its turn (and a guild deposit stays the only one in flight), for up to LOCKED_WAIT steps
            -- (10 s); past that the server isn't coming back to it, and it's sent again like any other
            if not s.guild and Locked(s) then p.locked = (p.locked or 0) + 1 end
            if s.guild or not Locked(s) or p.locked > LOCKED_WAIT then p.tries = p.tries + 1 end
            if p.tries >= GUILD_PATIENCE and run.kind == "gwithdraw" and not BagRoom(run.itemID) then
                -- it hasn't come out and the bags have no empty slot: sending it again can't land, and nor can
                -- the rest of the line, so the run stops once the moves in flight have settled
                run.failed = run.failed + 1
                run.full = true
            elseif p.tries >= (guild and GUILD_PATIENCE or PATIENCE) then
                s.retries = (s.retries or 0) + 1
                if s.retries <= RETRIES then
                    if run.kind == "gwithdraw" then
                        -- sent again where it stands: its arrival is read from the bag count, which only works while
                        -- it is still counted as in flight
                        AutoStoreGuildBankItem(s.tab, s.slot)
                        p.tries = 0
                        still[#still + 1] = p
                    else
                        run.queue[#run.queue + 1] = s          -- send it again at the end of the line
                    end
                    if debug then Dbg("retry " .. s.retries .. " for " .. (s.guild and ("guild slot " .. s.slot) or ("bag " .. s.bag .. "/" .. s.slot))) end
                else
                    run.failed = run.failed + 1
                    if debug then Dbg("gave up on " .. (s.guild and ("guild slot " .. s.slot) or ("bag " .. s.bag .. "/" .. s.slot))) end
                end
            else
                still[#still + 1] = p
            end
        end
    end
    run.pending = still

    local claimed = {}
    for _, p in ipairs(still) do if p.target then claimed[p.target] = true end end

    -- guild deposits go strictly one at a time, each after the tab has refreshed: the game picks the target slot from
    -- its own copy of the tab, and a stale copy sends two deposits to the same slot
    local limit = guild and GUILD_BATCH or BATCH
    if run.kind == "gdeposit" then
        limit = 1
        run.freshWait = (run.freshWait or 0) + 1
        if run.fresh == false and run.freshWait < 10 then limit = 0 end
    end
    while #run.pending < limit and #run.queue > 0 do
        local s = table.remove(run.queue, 1)
        if Waiting(s) then
            if run.kind == "gwithdraw" then
                -- no room in the bags: stop here, as the bank does, rather than send every stack to be refused
                if run.full or not BagRoom(run.itemID, true) then
                    if #run.pending == 0 then return Finish("No room. " .. run.summary(true)) end
                    table.insert(run.queue, 1, s)          -- wait for the moves in flight to settle first
                    break
                end
                AutoStoreGuildBankItem(s.tab, s.slot)
                run.pending[#run.pending + 1] = { s = s, tries = 0 }
            elseif run.kind == "gdeposit" then
                -- the game's own right-click deposit: the server picks the slot, nothing sits on the cursor
                mine = true
                C_Container.UseContainerItem(s.bag, s.slot)
                mine = false
                run.pending[#run.pending + 1] = { s = s, tries = 0 }
            elseif run.kind == "sell" then
                mine = true
                C_Container.UseContainerItem(s.bag, s.slot)
                mine = false
                run.pending[#run.pending + 1] = { s = s, tries = 0 }
            else
                -- pick the stack up and put it in an empty slot of the other side
                local tried, placed = {}, false
                for k in pairs(claimed) do tried[k] = true end
                for _ = 1, #run.targets + 1 do
                    local bag, slot = EmptySlot(run.targets, tried)
                    if not bag then
                        if #run.pending == 0 then return Finish("No room. " .. run.summary(true)) end
                        table.insert(run.queue, 1, s)      -- wait for the moves in flight, then see if room opened
                        placed = nil
                        break
                    end
                    C_Container.PickupContainerItem(s.bag, s.slot)
                    C_Container.PickupContainerItem(bag, slot)
                    if GetCursorInfo() then
                        ClearCursor()                       -- that bag won't take it (a soul bag, a quiver): try the next bag
                        tried[bag] = true
                    else
                        local key = bag .. ":" .. slot
                        claimed[key] = true
                        run.pending[#run.pending + 1] = { s = s, tries = 0, target = key }
                        placed = true
                        break
                    end
                end
                if placed == nil then break end
                if not placed then run.failed = run.failed + 1 end
            end
        end
    end

    if #run.queue == 0 and #run.pending == 0 then return Finish() end
    Next()
end

-- more: the game handles the clicked stack itself, so the stacks counted here are the others ("2 more stacks")
local function Start(kind, itemID, queue, targets, tab, firstBag, firstSlot, more)
    if firstBag then
        table.sort(queue, function(a, b)
            local ac = a.bag == firstBag and a.slot == firstSlot
            local bc = b.bag == firstBag and b.slot == firstSlot
            if ac ~= bc then return ac end
            return false
        end)
    end
    if #queue == 0 then return end
    -- The name is read when a line is printed, so one that loads during the run is used. The name inside the
    -- item's link is the fallback; it is taken now, because the stacks will have moved by the end.
    local first = queue[1]
    local link
    if first.guild then link = GetGuildBankItemLink and GetGuildBankItemLink(first.tab, first.slot)
    elseif C_Container.GetContainerItemLink then link = C_Container.GetContainerItemLink(first.bag, first.slot) end
    local linkName = link and string.match(link, "%[(.+)%]")
    local function Name() return C_Item.GetItemInfo(itemID) or linkName or ("item " .. itemID) end
    local verb = ({ sell = "Sold", deposit = "Deposited", withdraw = "Withdrew", gdeposit = "Deposited", gwithdraw = "Withdrew" })[kind]
    run = {
        base = CountInBags(itemID), kind = kind, itemID = itemID, queue = queue, targets = targets, tab = tab, done = 0, units = 0, failed = 0, pending = {},
    }
    if debug then Dbg("queued " .. #queue .. " stack" .. (#queue == 1 and "" or "s") .. " of " .. Name() .. " (" .. kind .. ")") end
    -- noRoom: the line already starts "No room.", so the full bags are not said again
    run.summary = function(noRoom)
        local t = verb .. " " .. run.units .. " " .. Name() .. " from " .. run.done .. (more and " more stack" or " stack") .. (run.done == 1 and "" or "s") .. "."
        if run.failed > 0 then
            t = t .. " " .. run.failed .. " could not be moved."
            if (kind == "withdraw" or kind == "gwithdraw") and not noRoom and not EmptySlot(BagIDs(), {}) then t = t .. " Your bags are full." end
            if kind == "gdeposit" and run.tab and not GuildEmptySlot(run.tab, {}) then t = t .. " This tab is full." end
            if kind == "deposit" and not EmptySlot(run.targets, {}) then t = t .. " The bank is full." end
        end
        return t
    end
    Step()
end

---------------------------------------------------------------------------------------------------------------------
-- The trigger: a right-click that uses an item. The click's own stack is handled by the game; we do the others.

-- What the tooltip is showing right now: { kind = "bag", bag, slot, itemID } or { kind = "guild", tab, slot }.
-- Cleared when the tooltip hides, so a click can never act on an item the mouse has left.
local hover
if GameTooltip then
    if GameTooltip.SetBagItem then
        hooksecurefunc(GameTooltip, "SetBagItem", function(_, bag, slot)
            local info = bag and slot and C_Container.GetContainerItemInfo(bag, slot)
            hover = bag and slot and { kind = "bag", bag = bag, slot = slot, itemID = info and info.itemID } or nil
        end)
    end
    if GameTooltip.SetGuildBankItem then
        hooksecurefunc(GameTooltip, "SetGuildBankItem", function(_, tab, slot)
            hover = tab and slot and { kind = "guild", tab = tab, slot = slot, itemID = GuildItemID(tab, slot) } or nil
        end)
    end
    if GameTooltip.HookScript then GameTooltip:HookScript("OnHide", function() hover = nil end) end
end

local function Trigger(bag, slot, includeClicked, knownItemID)
    if AllAtOnceDB.off or mine or run or not Modifier() then return end
    if not (atMerchant or atBank or GuildOpen()) then return end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local itemID = knownItemID or (info and info.itemID)
    if not itemID and hover and hover.kind == "bag" and hover.bag == bag and hover.slot == slot then itemID = hover.itemID end
    if not itemID then return end
    local clicked = includeClicked and {} or { [bag .. ":" .. slot] = true }  -- the game handles the clicked stack only for a plain use
    local bags, bank = BagIDs(), BankIDs()
    local inBags, inBank = Set(bags)[bag], Set(bank)[bag]

    if GuildOpen() and inBags then
        local tab = GuildTab()
        if not tab then return end
        local queue = Stacks(bags, itemID, clicked)
        for _, q in ipairs(queue) do q.itemID = itemID end
        Start("gdeposit", itemID, queue, nil, tab, bag, slot, not includeClicked)
    elseif atMerchant and inBags then
        local name, _, quality, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(itemID)
        -- the game has no details for it yet, so it can't be told from an epic
        if not (name and quality) then return Print("The game hasn't loaded that item yet. Try again in a moment.") end
        if sellPrice == 0 then return Print("That has no vendor price, so nothing to sell.") end
        if quality and quality >= EPIC then return Print("Not selling every stack of an epic or better.") end
        local queue = Stacks(bags, itemID, clicked)
        for _, s in ipairs(queue) do s.itemID = itemID end
        Start("sell", itemID, queue, nil, nil, bag, slot, not includeClicked)
    elseif atBank and inBags then
        local queue = Stacks(bags, itemID, clicked)
        for _, s in ipairs(queue) do s.itemID = itemID end
        Start("deposit", itemID, queue, bank, nil, bag, slot, not includeClicked)
    elseif atBank and inBank then
        local queue = Stacks(bank, itemID, clicked)
        for _, s in ipairs(queue) do s.itemID = itemID end
        Start("withdraw", itemID, queue, bags, nil, nil, nil, not includeClicked)
    end
end

-- Path 1: the game's own right-click use (works when the modifier doesn't change what a click does).
hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot) Trigger(bag, slot) end)

-- Path 2: the mouse click itself. Alt, Ctrl and Shift are all "modified click" keys, so the game may never call
-- UseContainerItem for them; watch the right mouse button going up while the tooltip shows a bag or guild bank item.
local function TriggerGuild(tab, slot, knownItemID)
    if AllAtOnceDB.off or run or not Modifier() or not GuildOpen() then return end
    local itemID = knownItemID or GuildItemID(tab, slot)
    if not itemID then return end
    -- The clicked stack goes first, so it is in flight from the start: if the game acts on the click too, what
    -- arrives is credited to that stack and not to one that is stuck.
    local queue = GuildStacks(tab, itemID)
    for i, s in ipairs(queue) do
        if s.slot == slot then table.insert(queue, 1, table.remove(queue, i)) break end
    end
    Start("gwithdraw", itemID, queue, nil, tab)
end

-- The game acts on the button going up, and by the time we hear about it the clicked stack may already be gone.
-- So note what the mouse is pointing at when the button goes DOWN, and act on it at the button-up.
local aim
local mouse = CreateFrame("Frame")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_DOWN")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_UP")
mouse:SetScript("OnEvent", function(_, event, button)
    if button ~= "RightButton" then return end
    if event == "GLOBAL_MOUSE_DOWN" then
        aim = hover and { kind = hover.kind, bag = hover.bag, tab = hover.tab, slot = hover.slot, itemID = hover.itemID } or nil
        return
    end
    local target = aim
    aim = nil
    -- slid off the item (or onto another) before letting go: the game does nothing with that click, and nor do we
    if target and not (hover and hover.kind == target.kind and hover.bag == target.bag and hover.tab == target.tab
        and hover.slot == target.slot) then target = nil end
    if debug then
        Dbg("right-click: modifier=" .. tostring(Modifier()) .. " merchant=" .. tostring(atMerchant) .. " bank=" .. tostring(atBank)
            .. " guild=" .. tostring(GuildOpen()) .. " pointing at " .. (target and (target.kind .. " " .. tostring(target.bag or target.tab)
            .. "/" .. tostring(target.slot) .. " item " .. tostring(target.itemID)) or "nothing"))
    end
    if AllAtOnceDB.off or run or not Modifier() or not (atMerchant or atBank or GuildOpen()) or not target then return end
    if target.kind == "guild" then TriggerGuild(target.tab, target.slot, target.itemID)
    elseif target.kind == "bag" then Trigger(target.bag, target.slot, true, target.itemID) end
end)

---------------------------------------------------------------------------------------------------------------------
-- Events and settings

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:RegisterEvent("BANKFRAME_OPENED")
ev:RegisterEvent("BANKFRAME_CLOSED")
pcall(ev.RegisterEvent, ev, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
pcall(ev.RegisterEvent, ev, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
pcall(ev.RegisterEvent, ev, "GUILDBANKBAGSLOTS_CHANGED")
ev:RegisterEvent("GUILDBANKFRAME_OPENED")
ev:RegisterEvent("GUILDBANKFRAME_CLOSED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        -- the saved settings are in only now, after the file has run
        if arg1 == "AllAtOnce" then AllAtOnceDB = AllAtOnceDB or {} debug = AllAtOnceDB.debug and true or false end
        return
    end
    if event == "MERCHANT_SHOW" then atMerchant = true
    elseif event == "MERCHANT_CLOSED" then atMerchant = false
    elseif event == "BANKFRAME_OPENED" then atBank = true
    elseif event == "BANKFRAME_CLOSED" then atBank = false
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if Enum and Enum.PlayerInteractionType and arg1 == Enum.PlayerInteractionType.GuildBanker then
            atGuild = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
        end
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
        if run then run.fresh = true end
    elseif event == "GUILDBANKFRAME_OPENED" then atGuild = true
    elseif event == "GUILDBANKFRAME_CLOSED" then atGuild = false end
    if debug then Dbg(event) end
    -- a window closing mid-job is left to Step, which says what was done before it stopped
end)

SLASH_ALLATONCE1 = "/allatonce"
SlashCmdList["ALLATONCE"] = function(msg)
    local key = string.match(string.lower(msg or ""), "^key%s+(%a+)")
    local word = string.lower(string.match(msg or "", "^%s*(%S*)") or "")
    if word == "on" or word == "off" or word == "toggle" then
        if word == "toggle" then AllAtOnceDB.off = not AllAtOnceDB.off else AllAtOnceDB.off = word == "off" end
        if AllAtOnceDB.off and run then Finish("Stopped. " .. run.summary()) end
        Print(AllAtOnceDB.off and "off." or "on.")
    elseif string.lower(msg or "") == "log" then
        ShowLog()
    elseif string.lower(msg or "") == "debug" then
        debug = not debug
        AllAtOnceDB.debug = debug or nil
        Print("debug " .. (debug and "on" or "off") .. ". merchant=" .. tostring(atMerchant) .. " bank=" .. tostring(atBank) .. " guild=" .. tostring(GuildOpen()) .. " (event " .. tostring(atGuild) .. ", frame " .. tostring(GuildBankFrame ~= nil) .. ", slotbutton " .. tostring(GuildBankColumn1Button1 ~= nil) .. ")"
            .. " modifier=" .. (AllAtOnceDB.key or "alt") .. " down=" .. tostring(Modifier()))
    elseif key == "alt" or key == "ctrl" or key == "shift" then
        AllAtOnceDB.key = key
        Print("modifier is now " .. key .. ".")
    else
        local k = AllAtOnceDB.key or "alt"
        Print((AllAtOnceDB.off and "off. /allatonce on turns it on." or "on.") .. " " .. k:sub(1, 1):upper() .. k:sub(2) .. " + right-click an item:")
        Print("At a vendor: sells every stack.")
        Print("At the bank: banks every stack, or takes every stack out.")
        Print("At the guild bank: the same, with the tab on screen.")
        Print("/allatonce key alt, ctrl or shift. /allatonce off. /allatonce log.")
    end
end
