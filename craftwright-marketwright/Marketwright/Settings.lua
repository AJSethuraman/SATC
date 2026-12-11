-- Marketwright's settings window (/mw, or the minimap button). Every control does what its slash command does, and
-- every slash command still works: /mw status prints what the top of this window shows.
local MW = Marketwright
local I = MW.I
local Kit = MW.Kit
local T = Kit.T
local Set = {}
MW.Settings = Set

local W, H, P = 340, 846, 12
local CW_ = W - 2 * P   -- a row's width
local win, mini

local function DB() return I.DB() end

local function Version()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local ok, v = pcall(get, "Marketwright", "Version")
  return ok and v or "?"
end

-- The big numbers: auctions in the last scan, items known, guildmates sharing.
local function Card(parent, x, label)
  local c = CreateFrame("Frame", nil, parent)
  c:SetSize(100, 60)
  c:SetPoint("TOPLEFT", x, -64)
  Kit.Fill(c, "BACKGROUND", T.panel)
  c.n = Kit.Text(c, "GameFontHighlightLarge", 88, "LEFT", T.text)
  c.n:SetPoint("TOPLEFT", 8, -10)
  c.label = Kit.Text(c, "GameFontNormalSmall", 88, "LEFT", T.faint)
  c.label:SetPoint("BOTTOMLEFT", 8, 9)
  Kit.Fit(c.label, label:upper())
  return c
end

local function Row(parent, y, label)
  local t = Kit.Text(parent, "GameFontHighlightSmall", 150, "LEFT", T.text)
  t:SetPoint("TOPLEFT", P, y - 3)
  Kit.Fit(t, label)
  return t
end

local function Box(parent, w)
  local eb = CreateFrame("EditBox", nil, parent)
  eb:SetSize(w, 20)
  eb:SetFontObject(Kit.Font("GameFontHighlightSmall"))
  eb:SetAutoFocus(false)
  eb:SetTextInsets(6, 6, 0, 0)
  Kit.Fill(eb, "BACKGROUND", T.bg)
  Kit.Border(eb, T.line)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() Set.Sync() end)
  return eb
end

local function Run(cmd) SlashCmdList.MARKETWRIGHT(cmd) end

-- Taller than the screen (846, and a screen is 768 at the game's usual size): drawn smaller to fit, so the top with
-- its close and ON/OFF buttons and the bottom rows are never off screen. Full size when it fits. Looked at each time
-- it opens, so a change of screen or UI size is picked up.
local SCREEN_ROOM = 40
function Set.FitScreen()
  if not win then return 1 end
  local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight()
  local s = 1
  if type(sh) == "number" and sh > SCREEN_ROOM and H > sh - SCREEN_ROOM then s = (sh - SCREEN_ROOM) / H end
  win:SetScale(s)
  return s
end

local function Build()
  win = Kit.Window("MarketwrightSettings", W, H, nil)
  local head = win.head
  head:SetHeight(48)
  win.name = Kit.Text(head, "GameFontHighlightLarge", 200, "LEFT", T.text)
  win.name:SetPoint("TOPLEFT", P, -8)
  Kit.Fit(win.name, "Marketwright")
  win.sub = Kit.Text(head, "GameFontHighlightSmall", 210, "LEFT", T.dim)
  win.sub:SetPoint("TOPLEFT", P, -29)
  win.close:ClearAllPoints()
  win.close:SetPoint("RIGHT", -8, 0)
  -- the master switch
  win.onOff = Kit.Button(head, 44, 22, "ON")
  win.onOff:SetPoint("RIGHT", win.close, "LEFT", -8, 0)
  win.onOff:SetScript("OnClick", function() MW.SetOn(not MW.On()) Set.Sync() end)
  Kit.Tip(win.onOff, function() return MW.On() and "Marketwright is on" or "Marketwright is off" end, function()
    return {
      "Off: no scans start, nothing goes into item tooltips (Hammerprice's comes back), no charts from clicks, and the "
        .. "auction house's own list isn't read.",
      "Guildmates won't get this character's scans while it's off. Prices already saved stay, and Craftwright still "
        .. "plans from them.",
      { "Click to turn it " .. (MW.On() and "off" or "on") .. ". Also /mw on, /mw off, or right-click the minimap button.", T.accent },
    }
  end)

  win.cards = { Card(win, P, "Auctions"), Card(win, P + 106, "Items known"), Card(win, P + 212, "Guildmates") }
  Kit.Tip(win.cards[1], "Auctions", { "In the last full scan." })
  Kit.Tip(win.cards[2], "Items known", { "Items with a price from the scans." })
  Kit.Tip(win.cards[3], "Guildmates sharing", { "Guildmates with Marketwright heard from, sharing their scans." })
  win.status = Kit.Text(win, "GameFontHighlightSmall", CW_, "LEFT", T.dim)
  win.status:SetPoint("TOPLEFT", P, -132)

  local y = -152
  local function section(label)
    local s = Kit.Section(win, label, CW_)
    s:SetPoint("TOPLEFT", P, y)
    y = y - 20
  end
  local function check(label, get, set, tipTitle, tipLines)
    local c = Kit.Check(win, CW_, label, get, function(v) set(v) Set.Sync() end)
    c:SetPoint("TOPLEFT", P, y)
    if tipTitle then Kit.Tip(c, tipTitle, tipLines) end
    y = y - 22
    return c
  end

  section("Scanning")
  -- the box shows auto scan as it is (on unless you turned it off); ticking it is the same as /mw auto
  win.auto = check("Scan when the auction house opens", function() return DB().autoScan end,
    function(v) Run(v and "auto on" or "auto off") end, "Scan when the auction house opens",
    { "A full scan when you open it, and again each time the game allows one (every 15 minutes) while you're there. /mw auto" })
  win.measure = check("Measure sales at the auction house", function() return DB().measure ~= false end,
    function(v) if (DB().measure ~= false) ~= v then Run("measure") end end, "Measure sales at the auction house",
    { "While it's open and you're not using it, one item every 12 seconds is searched: cloth, what you've sold lately,",
      "and with Craftwright its best crafts. It's how sales a day are counted. Never within 2 minutes of your own",
      "search, nor while you sell. /mw measure",
      "One search in five goes to what's sold one at a time and listed from 100g up, each every 20 minutes:",
      "a search shows who sells each, so a seller relisting lower isn't counted as a sale. /mw watch lists them,",
      "and /mw watch <item> pins one." })
  win.next = Kit.Text(win, "GameFontHighlightSmall", 200, "LEFT", T.dim)
  win.next:SetPoint("TOPLEFT", P, y - 4)
  win.scan = Kit.Button(win, 78, 20, "Scan now")
  win.scan:SetPoint("TOPRIGHT", -P, y)
  win.scan:SetScript("OnClick", function() Run("scan") Set.Sync() end)
  Kit.Tip(win.scan, "Scan now", { "A full scan, if the game allows one now (every 15 minutes). /mw scan" })
  y = y - 30

  section("Tooltips")
  win.tip = check("Show my prices in item tooltips", function() return DB().tooltip end,
    function(v) Run(v and "tip on" or "tip off") end, "Prices in item tooltips",
    { "Marketwright's price, sales and listed count in item tooltips, in place of Hammerprice's. /mw tip" })
  win.hp = check("Keep Hammerprice's tooltip too", function() return DB().keepHammerprice end,
    function(v) if (DB().keepHammerprice and true or false) ~= v then Run("hp") end end, "Hammerprice's tooltip too",
    { "Both tooltips, one under the other. /mw hp" })
  win.stack = check("Show a stack's price", function() return DB().tipStack ~= false end,
    function(v) if (DB().tipStack ~= false) ~= v then Run("stack") end end, "A stack's price",
    { "What the stack comes to at its price: the stack in your bags, else a full one. /mw stack" })
  y = y - 6

  section("Guild")
  win.sync = check("Share scans with guildmates", function() return DB().sync ~= false end,
    function(v) if (DB().sync ~= false) ~= v then Run("sync") end end, "Share scans with guildmates",
    { "Your scans go to guildmates with Marketwright, and theirs come to you. /mw sync" })
  win.peers = Kit.Text(win, "GameFontHighlightSmall", CW_, "LEFT", T.dim)
  win.peers:SetPoint("TOPLEFT", P, y - 3)
  y = y - 26

  -- vendor flips (Flips.lua): off until you turn them on
  if MW.Flips then
    local F = MW.Flips
    section("Vendor flips")
    win.flips = Kit.Check(win, 180, "Buy vendor flips", function() return F.On() end,
      function(v) Run(v and "flips on" or "flips off") Set.Sync() end)
    win.flips:SetPoint("TOPLEFT", P, y)
    Kit.Tip(win.flips, "Vendor flips", { "Auctions listed under what a vendor pays.", "A list beside the auction house buys them.",
      "/mw flips" })
    win.sound = Kit.Button(win, 130, 20, "")
    win.sound:SetPoint("TOPRIGHT", -P, y)
    win.sound:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    win.sound:SetScript("OnClick", function(_, button) F.NextFlipSound(button == "RightButton") Set.Sync() end)
    Kit.Tip(win.sound, "Flip sound", { "Plays when a flip is ready to buy.", "Click: the next one. Right-click: back." })
    y = y - 26
    -- what a flip must make, typed: 50c, 2s, 1g, or off
    local function money(label, key, x, tip)
      local t = Kit.Text(win, "GameFontHighlightSmall", 74, "LEFT", T.text)
      t:SetPoint("TOPLEFT", x, y - 3)
      Kit.Fit(t, label)
      local eb = Box(win, 70)
      eb:SetPoint("TOPLEFT", x + 78, y)
      eb:SetJustifyH("CENTER")
      eb:SetMaxLetters(12)
      eb.key = key
      eb:SetScript("OnEnterPressed", function(self)
        local v = F.ParseMoney(self:GetText())
        self:ClearFocus()
        if v ~= nil and F.DB() then F.DB()[key] = v F.SetOn(F.DB().on) end
        Set.Sync()
      end)
      eb:SetScript("OnEditFocusLost", function() Set.Sync() end)
      Kit.Tip(eb, label, tip)
      return eb
    end
    win.flipMin = money("Stacks", "flipMin", P, { "A whole buy must make this: one click.", "Type 50c, 2s or 1g, or off." })
    win.flipMinGear = money("Gear, each", "flipMinGear", P + 160,
      { "Each one must make this: a click and a bag slot each.", "Type 10s or 1g, or off." })
    y = y - 32
    -- resell (Resell.lua): off until you turn it on
    if MW.Resell then
      win.resell = Kit.Check(win, 180, "Find resells", function() return MW.Resell.On() end,
        function(v) Run(v and "resell on" or "resell off") Set.Sync() end)
      win.resell:SetPoint("TOPLEFT", P, y)
      Kit.Tip(win.resell, "Resell", { "Stackables far under their usual price, to buy and list again nearer it.",
        "On the flip list under Resell, with the flip sound. /mw resell" })
      y = y - 26
      win.resellMin = money("Resell, least", "resellMin", P, { "A resell must make this after the cut.", "Type 1g or 50s." })
      win.resellMax = money("Most a buy", "resellMax", P + 160,
        { "The most one resell spends.", "Type 50g, or off for no gold limit." })
      y = y - 32
      -- the share of your gold one buy may spend: 25% unless changed, with a warning over half
      local t = Kit.Text(win, "GameFontHighlightSmall", 74, "LEFT", T.text)
      t:SetPoint("TOPLEFT", P, y - 3)
      Kit.Fit(t, "Of your gold")
      local eb = Box(win, 70)
      eb:SetPoint("TOPLEFT", P + 78, y)
      eb:SetJustifyH("CENTER")
      eb:SetMaxLetters(5)
      eb:SetScript("OnEnterPressed", function(self)
        local v = MW.Resell.ParseShare(self:GetText())
        self:ClearFocus()
        if v ~= nil and F.DB() then F.DB().resellShare = v end
        Set.Sync()
      end)
      eb:SetScript("OnEditFocusLost", function() Set.Sync() end)
      Kit.Tip(eb, "Of your gold", { "The most of the gold you carry one resell spends.",
        "Type 25%, 60%, or off for all of it. Over half says so on the Buy button." })
      win.resellShare = eb
      win.shareWarn = Kit.Text(win, "GameFontHighlightSmall", W - P - 160 - P, "LEFT", T.warn)
      win.shareWarn:SetPoint("TOPLEFT", P + 160, y - 3)
      y = y - 32
    end
  end

  section("Chat")
  Row(win, y, "Chat lines go to the tab")
  win.chat = Box(win, 96)
  win.chat:SetPoint("TOPRIGHT", -P, y)
  win.chat:SetScript("OnEnterPressed", function(self)
    local tab = strtrim(self:GetText() or "")
    self:ClearFocus()
    if tab ~= "" then Run("chat " .. tab) end
    Set.Sync()
  end)
  Kit.Tip(win.chat, "Chat tab", { "The chat tab Marketwright's lines go to (Enter to set). No tab by that name: the main one. /mw chat <tab>" })
  y = y - 30

  section("Look it up")
  Row(win, y, "Item link or name")
  win.price = Kit.Button(win, 48, 20, "Price")
  win.price:SetPoint("TOPRIGHT", -P, y)
  win.item = Box(win, 124)
  win.item:SetPoint("RIGHT", win.price, "LEFT", -4, 0)
  local function lookup()
    local what = strtrim(win.item:GetText() or "")
    win.item:ClearFocus()
    Run("price " .. what)
  end
  win.item:SetScript("OnEnterPressed", lookup)
  win.price:SetScript("OnClick", lookup)
  Kit.Tip(win.price, "Price", { "The item's last week and 3 days: sales and prices. /mw price <item>. Or right-click it in the auction house window, Ctrl+right-click it anywhere." })
  -- an item shift-clicked while the box has the focus goes in as its link
  if hooksecurefunc and ChatEdit_InsertLink then
    pcall(hooksecurefunc, "ChatEdit_InsertLink", function(link)
      if win.item:HasFocus() and link then win.item:SetText(link) end
    end)
  end
  y = y - 28
  win.sales = Kit.Button(win, 96, 20, "Your sales")
  win.sales:SetPoint("TOPLEFT", P, y)
  win.sales:SetScript("OnClick", function() Run("sales") end)
  Kit.Tip(win.sales, "Your sales", { "What you've sold this week: the auction house's mail, and vendor flips. /mw sales" })
  win.log = Kit.Button(win, 56, 20, "Log")
  win.log:SetPoint("LEFT", win.sales, "RIGHT", 4, 0)
  win.log:SetScript("OnClick", function() Run("log") end)
  Kit.Tip(win.log, "Log", { "Marketwright's recent log lines, in chat. /mw log" })
  win.errors = Kit.Button(win, 60, 20, "Errors")
  win.errors:SetPoint("LEFT", win.log, "RIGHT", 4, 0)
  win.errors:SetScript("OnClick", function() Run("errors") end)
  Kit.Tip(win.errors, "Errors", { "Errors Marketwright and Craftwright caught, in chat. They go to whoever makes them on",
    "their own. /mw errors" })
  y = y - 26
  win.debug = check("Print debug lines to chat", function() return DB().debug end,
    function(v) if (DB().debug and true or false) ~= v then Run("debug") end end, "Debug lines", { "/mw debug" })
  win.notice = check("Say in chat when an error is caught", function() return DB().errorNotice end,
    function(v) if (DB().errorNotice and true or false) ~= v then Run("errors notice") end end, "Errors in chat",
    { "A line in chat the first time each error is caught. Off: they're kept quietly for /mw errors. /mw errors notice" })
  y = y - 6

  section("Look")
  Row(win, y, "Theme")
  win.theme = Kit.Button(win, 140, 20, "")
  win.theme:SetPoint("TOPRIGHT", -P, y)
  win.theme:SetScript("OnClick", function() Kit.ShowThemes(win) end)
  Kit.Tip(win.theme, "Theme", { "Ten themes and a custom one, for Marketwright's and Craftwright's windows." })
  win.swatch = CreateFrame("Frame", nil, win)
  win.swatch:SetSize(22, 12)
  win.swatch:SetPoint("RIGHT", win.theme, "LEFT", -6, 0)
  win.swatch.a = Kit.Tex(win.swatch, "ARTWORK", T.panel2)
  win.swatch.a:SetPoint("LEFT") win.swatch.a:SetSize(10, 12)
  win.swatch.b = Kit.Tex(win.swatch, "ARTWORK", T.accent)
  win.swatch.b:SetPoint("RIGHT") win.swatch.b:SetSize(10, 12)
  y = y - 26
  win.mini = check("Show the minimap button", function() return not DB().minimapHide end,
    function(v) if (not DB().minimapHide) ~= v then Run("minimap") end end, "Minimap button",
    { "Left click: this window. Right click: turn Marketwright on or off. Drag: move it around the minimap. /mw minimap" })

  -- the foot: the version, and how to open this
  local foot = CreateFrame("Frame", nil, win)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(28)
  Kit.Fill(foot, "BACKGROUND", T.head)
  win.version = Kit.Text(foot, "GameFontHighlightSmall", 140, "LEFT", T.faint)
  win.version:SetPoint("LEFT", P, 0)
  win.hint = Kit.Text(foot, "GameFontHighlightSmall", 170, "RIGHT", T.faint)
  win.hint:SetPoint("RIGHT", -P, 0)
  Kit.Fit(win.hint, "/mw opens this window")

  win:SetScript("OnShow", function() Set.FitScreen() Set.Sync() end)
  win.ticker = 0
  win:SetScript("OnUpdate", function(self, dt)
    self.ticker = self.ticker + (dt or 0)
    if self.ticker > 1 then self.ticker = 0 Set.Sync() end
  end)
  win:SetPoint("CENTER", UIParent, "CENTER", -200, 40)
end

function Set.Sync()
  if not (win and win:IsShown()) then return end
  local db = DB()
  if not db then return end
  local on = MW.On()
  win.onOff:SetOn(on)
  win.onOff:SetLabel(on and "ON" or "OFF")
  local at, auctions, items, hours, days = MW.Status()
  Kit.Fit(win.sub, at and ("Last full scan " .. MW.Ago(at)) or "No scan yet")
  local peers = MW.Sync and MW.Sync.Peers() or {}
  Kit.Fit(win.cards[1].n, at and MW.Commas(auctions or 0) or "-")
  Kit.Fit(win.cards[2].n, at and MW.Commas(items or 0) or "-")
  Kit.Fit(win.cards[3].n, tostring(#peers))
  if not on then
    win.status.color = T.warn
    Kit.Fit(win.status, "Off: no scans, tooltips or sharing.")
  else
    win.status.color = T.dim
    Kit.Fit(win.status, at and ("Sales from " .. math.floor((hours or 0) + 0.5) .. " hours of scans over " .. (days or 0)
      .. ((days or 0) == 1 and " day" or " days") .. " (last 14 days)") or "Open the auction house: it scans on its own.")
  end
  Kit.Ink(win.status, win.status.color)
  for _, c in ipairs({ win.auto, win.measure, win.tip, win.hp, win.stack, win.sync, win.debug, win.notice, win.mini }) do c:Sync() end
  local F = MW.Flips
  if win.flips and F.DB() then
    win.flips:Sync()
    local _, sname = F.FlipSound()
    win.sound:SetLabel("Sound: " .. (sname or "off"))
    if win.resell then
      win.resell:Sync()
      local R = MW.Resell
      if not win.resellShare:HasFocus() then win.resellShare:SetText(R.ShareText()) end
      Kit.Fit(win.shareWarn, R.ShareRisky() and "Over half your gold a buy" or "")
    end
    for _, eb in ipairs({ win.flipMin, win.flipMinGear, win.resellMin, win.resellMax }) do
      local v = F.DB()[eb.key]
      if not eb:HasFocus() then eb:SetText(v and F.Money(v) or "Off") end
    end
  end
  -- the scan line, as the scan bar says it
  local text = MW.ScanState and select(1, MW.ScanState()) or ""
  text = tostring(text or ""):gsub("^Marketwright: ", "")
  Kit.Fit(win.next, (text:gsub("^%l", string.upper)))
  if db.sync == false then Kit.Fit(win.peers, "Sharing is off.")
  elseif #peers > 0 then Kit.Fit(win.peers, "Sharing with " .. table.concat(peers, ", "))
  else Kit.Fit(win.peers, "None with Marketwright heard from yet.") end
  if not win.chat:HasFocus() then win.chat:SetText(db.chatTab or "SI") end
  local name = Kit.Current()
  win.theme:SetLabel(name)
  Kit.Fit(win.version, "Version " .. Version())
end

function Set.Toggle()
  if not win then Build() end
  if win:IsShown() then win:Hide() else win:Show() end
end
function Set.Show() if not win then Build() end win:Show() end
function Set.Shown() return win and win:IsShown() or false end

-- The minimap button: left click this window, right click on or off, drag to move it.
function Set.Minimap()
  if not mini then
    mini = Kit.MinimapButton({
      -- a stack of gold coins, the game's own round minimap art for the auctioneer (file 136452 in this client)
      name = "MarketwrightMinimapButton", letter = "M", icon = "Interface\\Minimap\\Tracking\\Auctioneer", angle = 210,
      store = function() return DB() end,
      onLeft = function() Set.Toggle() end,
      onRight = function() MW.SetOn(not MW.On()) Set.Sync() end,
      tip = function(tt)
        tt:SetText("Marketwright" .. (MW.On() and "" or " (off)"), 1, 1, 1)
        local at, _, items = MW.Status()
        local peers = MW.Sync and MW.Sync.Peers() or {}
        tt:AddLine(at and ("Last full scan " .. MW.Ago(at)) or "No scan yet", T.dim[1], T.dim[2], T.dim[3])
        tt:AddLine(MW.Commas(items or 0) .. " items, " .. #peers .. (#peers == 1 and " guildmate" or " guildmates") .. " sharing",
          T.dim[1], T.dim[2], T.dim[3])
        tt:AddLine("Left click: settings", T.faint[1], T.faint[2], T.faint[3])
        tt:AddLine("Right click: turn on or off", T.faint[1], T.faint[2], T.faint[3])
        tt:AddLine("Drag: move around the minimap", T.faint[1], T.faint[2], T.faint[3])
      end,
    })
  end
  if mini then mini:Sync() end
end

-- once logged in: the minimap button, and the theme into anything already drawn
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  local ok, err = pcall(Set.Minimap)
  if not ok and I.Log then I.Log("minimap button error: %s", tostring(err)) end
end)
Kit.OnTheme(function() Set.Sync() end)
