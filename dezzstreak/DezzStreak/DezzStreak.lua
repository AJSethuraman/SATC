-- DezzStreak: Unreal Tournament style PvP kill streak announcer.
-- Counts player kills from honor messages (the same source the Kill List uses). The streak resets when you die.
-- Keeps a session best (since you logged in) and an all-time best (saved).
-- Fast kills chain a multi-kill (Double Kill, Triple Kill...) on top of the streak title.
--   /dezz (or /ks)              open settings
--   /dezz (or /ks) on | off | toggle   master switch (also the ON/OFF button in settings)
--   /dezz (or /ks) test [n]     preview a streak of n kills (default 5), including the yell rules
--   /dezz (or /ks) kills          list total kills and how many times you killed each player
--   /dezz (or /ks) resetsession clear the session best and the current streak (all-time best is kept)
--   /dezz (or /ks) help         list commands

DezzStreakDB = DezzStreakDB or {}
local DB

-- DezzStreak's own chat lines go to the chat tab named in DB.chatTab (like Marketwright's /mw chat), else the main one
local function ChatFrameByName(name)
    if not name or name == "" then return end
    name = name:lower()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local n = GetChatWindowInfo and GetChatWindowInfo(i)
        local f = rawget(_G, "ChatFrame" .. i)
        if n and n:lower() == name and f and f.AddMessage then return f end
    end
end
local function Out(line)
    local f = ChatFrameByName(DB and DB.chatTab)
    if f then f:AddMessage(line) else print(line) end
end

-- watch for the game's "Interface action failed because of an AddOn" from the very first line of this file, and say
-- which addon and which protected function it was, so the cause is never a guess
local seenBlocked = {}
local watch = CreateFrame("Frame")
watch:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watch:RegisterEvent("ADDON_ACTION_BLOCKED")
watch:SetScript("OnEvent", function(_, _, who, func)
    if who ~= "DezzStreak" then return end -- other addons' blocks are theirs to report
    local key = tostring(who) .. ":" .. tostring(func)
    if seenBlocked[key] then return end
    seenBlocked[key] = true
    if who == "DezzStreak" then
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak was blocked from:|r " .. tostring(func or "?"))
    end
end)

local DEFAULTS = {
    enabled = true,
    banner = true, flash = true, counter = true, sound = true, voice = true,
    yell = true, yellHigh = true, endmsg = true, locked = false,
    yellEvery = 5, highMin = 3, window = 12,
    scale = 1, cscale = 1,
    lang = "Darnassian",
    chatTab = "",
    klCompat = true,
    chYell = true, chSay = false, chGroup = false, chWarn = false, chGuild = false,
    kchYell = true, kchSay = false, kchGroup = false, kchWarn = false, kchGuild = false,
    yellText = "%n kills and still standing! Who is next?",
    highText = "NEW BEST! %n kills in a row! Nobody can stop %p!",
    pFirst = false, capsYell = false, capsHigh = false, capsKL = false, bannerCaps = true,
    klOn = true, klYell = true, honorKills = true,
    noHonorKills = true, radar = true, ptrHideNear = true, blSync = true, blWarn = true, blWrite = true, npForce = true,
    yellTier = true, yellMulti = true, capsTier = false, capsMulti = false, combine = true,
    bannerStreak = true, bannerMulti = true,
    tierText = "%s! %p is on a %n kill streak!", multiText = "%m! %p strikes again!", pointer = true, radarSpecial = true,
    ptrSize = 64, ptrRing = 150, ptrAlpha = 1, ptrColor = 0, ptrLabel = true, radarScale = 1, cCompact = false, radarPanel = true, radarSound = true, radarChat = true, radarListOnly = false, hated = "Olympus",
    klText = "%v was on the Kill List! %g bounty claimed by %p!",
    themeTiers = true, mmShow = true, mmAngle = 215, customMain = "#2B3F7A", customAccent = "#FF9F43",
    best = 0, kills = 0, listKills = 0, bounty = 0,
}

local HOLD, FADE = 2.2, 0.9
local PLAYER_FLAG = 0x400 -- COMBATLOG_OBJECT_TYPE_PLAYER

-- streak thresholds: count, title, color, sound id (built-in game sound), spoken line
-- the classics. Editable in /dezz > Edit streak tiers; c is a colour number from PALETTE
local DEFAULT_TIERS = {
    { n = 1,  t = "First Blood",   s = "First blood",   c = 1 },
    { n = 3,  t = "Killing Spree", s = "Killing spree", c = 2 },
    { n = 5,  t = "Rampage",       s = "Rampage",       c = 3 },
    { n = 7,  t = "Dominating",    s = "Dominating",    c = 4 },
    { n = 9,  t = "Unstoppable",   s = "Unstoppable",   c = 5 },
    { n = 11, t = "Godlike",       s = "Godlike",       c = 6 },
    { n = 15, t = "Wicked Sick",   s = "Wicked sick",   c = 7 },
    { n = 20, t = "Legendary",     s = "Legendary",     c = 8 },
}
-- extra tiers the "Add fun pack" button appends
local FUN_PACK = {
    { n = 13, t = "Bloodthirsty",   c = 1 }, { n = 17, t = "Merciless",     c = 2 },
    { n = 25, t = "Beyond Godlike", c = 9 }, { n = 30, t = "Ludicrous",     c = 7 },
    { n = 35, t = "Unreal",         c = 5 }, { n = 40, t = "Immortal",      c = 8 },
    { n = 50, t = "Unholy",         c = 1 }, { n = 60, t = "Mythic",        c = 6 },
    { n = 75, t = "Apocalyptic",    c = 3 }, { n = 100, t = "Absolute Legend", c = 10 },
}
local PALETTE = {
    { 1.0, 0.25, 0.25 }, { 1.0, 0.55, 0.1 }, { 1.0, 0.8, 0.1 }, { 0.6, 1.0, 0.2 }, { 0.2, 0.9, 1.0 },
    { 0.7, 0.4, 1.0 }, { 1.0, 0.3, 0.9 }, { 1.0, 0.85, 0.2 }, { 0.4, 0.6, 1.0 }, { 1.0, 1.0, 1.0 },
}
local MAX_TIERS = 60
local ACTIVE = {} -- built from DB.tiers: { count, TITLE, colour, sound id, spoken line }
-- multi-kills are a separate thing from streaks: kills landed close together (the chain window), like League
local DEFAULT_MULTIS = {
    { n = 2, t = "Double Kill", s = "Double kill", c = 3 },
    { n = 3, t = "Triple Kill", s = "Triple kill", c = 2 },
    { n = 4, t = "Quadra Kill", s = "Quadra kill", c = 1 },
    { n = 5, t = "Penta Kill",  s = "Penta kill",  c = 7 },
}
local MORE_MULTIS = {
    { n = 6, t = "Hexa Kill", c = 6 }, { n = 7, t = "Hepta Kill", c = 9 },
    { n = 8, t = "Octa Kill", c = 5 }, { n = 10, t = "Deca Kill", c = 8 },
}
local ACTIVEM = {}
local function CopyList(src)
    local o = {}
    for i, t in ipairs(src) do o[i] = { n = t.n, t = t.t, s = t.s or "", c = t.c } end
    return o
end

-- fonts: ARIALN is the condensed face that ships with the game; if it will not load the normal font is used
local FONT_COND = "Fonts\\ARIALN.TTF"
local function ApplyFont(fs, font, size, flags)
    if fs:SetFont(font or STANDARD_TEXT_FONT, size, flags) == false then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
end

-- shrink a one-line font string until its text fits maxW (never overflows its box, never cut with "...").
-- The width is measured with GetUnboundedStringWidth: GetStringWidth on a box with a set width gives the width of the
-- already-cut text, so it never looked too wide and nothing shrank (1.3.1's nearby list: "35-40..." on 5 Dec 2026).
-- text may also be a list of parts, { {text, drop}, ... }, joined by two spaces: when even 8 point is too wide, the part
-- with the highest drop number goes first (a part with no drop number always stays). Returns whether it fits.
local function Fit(fs, text, maxW, size, flags, font)
    local function width()
        local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
        if type(w) ~= "number" then w = fs:GetStringWidth() end
        return type(w) == "number" and w or 0
    end
    local parts = type(text) == "table" and text or { { text } }
    while true do
        local shown = {}
        for _, p in ipairs(parts) do if p[1] and p[1] ~= "" then shown[#shown + 1] = p[1] end end
        fs:SetWordWrap(false)
        ApplyFont(fs, font, size, flags)
        fs:SetText(table.concat(shown, "  "))
        local s, w = size, width()
        while w > maxW and s > 8 do
            s = math.max(8, math.min(s - 1, math.floor(s * maxW / w)))
            ApplyFont(fs, font, s, flags)
            w = width()
        end
        if w <= maxW then return true end
        local worst
        for i, p in ipairs(parts) do
            if p[2] and p[1] and p[1] ~= "" and (not worst or p[2] > parts[worst][2]) then worst = i end
        end
        if not worst then return false end
        parts[worst] = { "" }
    end
end

local lastAct, lastActT = "load", 0
local function Act(name) lastAct, lastActT = name, GetTime() end
local curTitle, curStreakTier, curMulti, lastGuild = "", "", "", -100

local streak, multi, lastKill, lastVictim, lastVictimTime = 0, 0, 0, nil, 0
local lastVictimLow, lastVictimGUID
local lastDeath = -100 -- when you last died: a kill confirmed after it belongs to the life that ended
local sessionBest = 0 -- best streak since you logged in; the all-time best is DB.best and is saved
local yelledRecord = false -- the record yell goes out once per streak, on the kill that first beats the old best
local UpdateCounter, pulse, TierFor, Gold

---------------------------------------------------------------- banner
local BANNER_Y = 150 -- banner centre sits this far above screen centre; the counter lives at the top edge, so they never overlap
local banner = CreateFrame("Frame", "DezzStreakBanner", UIParent)
banner:SetSize(760, 150)
banner:SetPoint("CENTER", UIParent, "CENTER", 0, BANNER_Y)
banner:SetFrameStrata("FULLSCREEN_DIALOG")
banner:Hide()

local title = banner:CreateFontString(nil, "OVERLAY")
ApplyFont(title, FONT_COND, 72, "THICKOUTLINE")
title:SetPoint("TOP", banner, "TOP", 0, 0)
title:SetWidth(560)
title:SetWordWrap(false)

-- a short rule on each side of the headline, in the headline colour
local ruleL = banner:CreateTexture(nil, "ARTWORK")
ruleL:SetSize(72, 3)
ruleL:SetPoint("RIGHT", title, "LEFT", -18, 0)
local ruleR = banner:CreateTexture(nil, "ARTWORK")
ruleR:SetSize(72, 3)
ruleR:SetPoint("LEFT", title, "RIGHT", 18, 0)

local sub = banner:CreateFontString(nil, "OVERLAY")
ApplyFont(sub, FONT_COND, 30, "THICKOUTLINE")
sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
sub:SetWidth(700)
sub:SetWordWrap(false)

local count = banner:CreateFontString(nil, "OVERLAY")
ApplyFont(count, nil, 16, "OUTLINE")
count:SetPoint("TOP", sub, "BOTTOM", 0, -8)
count:SetWidth(700)
count:SetWordWrap(false)

local flash = CreateFrame("Frame", nil, UIParent)
flash:SetAllPoints(UIParent)
flash:SetFrameStrata("FULLSCREEN")
flash:EnableMouse(false)
local flashTex = flash:CreateTexture(nil, "BACKGROUND")
flashTex:SetAllPoints(flash)
flash:Hide()

local anim = { t = 0, power = 1, color = { 1, 1, 1 }, max = 3 }

banner:SetScript("OnUpdate", function(_, dt)
    anim.t = anim.t + dt
    local t = anim.t
    local pop = math.max(0, 1 - t / 0.2)
    local s = math.min((1 + 1.6 * pop * pop) * (DB and DB.scale or 1), anim.max)
    banner:SetScale(s)
    local shake = math.max(0, 1 - t / 0.5) * 14 * anim.power
    banner:ClearAllPoints()
    banner:SetPoint("CENTER", UIParent, "CENTER",
        (math.random() - 0.5) * 2 * shake / s, BANNER_Y + (math.random() - 0.5) * 2 * shake / s)
    local a = 1
    if t > HOLD then a = 1 - (t - HOLD) / FADE end
    if a <= 0 then banner:Hide() return end
    banner:SetAlpha(a)
end)

flash:SetScript("OnUpdate", function(self, dt)
    self.t = (self.t or 0) + dt
    local a = 0.38 * anim.power * (1 - self.t / 0.6)
    if a <= 0 then self:Hide() return end
    local c = anim.color
    flashTex:SetColorTexture(c[1], c[2], c[3], a)
end)

local function ShowBanner(text, subtext, countText, color, power)
    if not DB.banner and not DB.flash then return end
    anim.t, anim.power, anim.color = 0, power, color
    if DB.banner then
        title:SetWidth(560) -- the last banner narrowed it; measured at full width so this one is not cut to that size
        Fit(title, text, 560, 72, "THICKOUTLINE", FONT_COND)
        local tw = math.min(title:GetStringWidth() or 0, 560)
        title:SetWidth(tw + 6)
        title:SetTextColor(color[1], color[2], color[3])
        ruleL:SetColorTexture(color[1], color[2], color[3], 1)
        ruleR:SetColorTexture(color[1], color[2], color[3], 1)
        Fit(sub, subtext or "", 700, 30, "THICKOUTLINE", FONT_COND)
        local sc = DezzStreakTheme.ui.subC
        sub:SetTextColor(sc[1], sc[2], sc[3])
        Fit(count, countText or "", 700, 16, "OUTLINE")
        local lc = DezzStreakTheme.ui.liteC
        count:SetTextColor(lc[1], lc[2], lc[3])
        -- the pop-in is 2.6x; keep the biggest size inside the screen both ways
        local w = math.max(tw + 180, sub:GetStringWidth() or 0, count:GetStringWidth() or 0) + 40
        anim.max = math.max(0.5, math.min(UIParent:GetWidth() * 0.96 / w, (UIParent:GetHeight() / 2 - BANNER_Y) / 80))
        banner:SetAlpha(1)
        banner:Show()
    end
    if DB.flash then flash.t = 0 flash:Show() end
end

---------------------------------------------------------------- counter (always on screen)
-- colour profiles: an accent colour plus matching dark surfaces. Everything coloured by the theme registers a painter here,
-- so picking a profile repaints the counter, the nearby list, the settings windows and the buttons at once.
-- (A global table, because the file is close to Lua's limit of 200 local variables.)
DezzStreakTheme = { reg = {} }
do
    local T = DezzStreakTheme
    -- a theme is two colors: a MAIN (only its hue and tint are used, for the dark backgrounds) and an ACCENT (the highlight)
    local function HSL(h, s, l) -- h in degrees; returns r, g, b
        h = (h % 360) / 360
        if s <= 0 then return l, l, l end
        local q = l < 0.5 and l * (1 + s) or l + s - l * s
        local p = 2 * l - q
        local function f(t)
            if t < 0 then t = t + 1 elseif t > 1 then t = t - 1 end
            if t < 1 / 6 then return p + (q - p) * 6 * t end
            if t < 1 / 2 then return q end
            if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
            return p
        end
        return f(h + 1 / 3), f(h), f(h - 1 / 3)
    end
    local function ToHSL(r, g, b)
        local mx, mn = math.max(r, g, b), math.min(r, g, b)
        local l = (mx + mn) / 2
        if mx == mn then return 0, 0, l end
        local d = mx - mn
        local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
        local h
        if mx == r then h = (g - b) / d + (g < b and 6 or 0) elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
        return h * 60, s, l
    end
    function T.Hex(str)
        local r, g, b = tostring(str or ""):match("^%s*#?(%x%x)(%x%x)(%x%x)%s*$")
        if not r then return nil end
        return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
    end
    function T.NormHex(str)
        local r, g, b = T.Hex(str)
        if not r then return nil end
        return ("#%02X%02X%02X"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
    end
    -- the themes are the guild add-ons' shared list (Kit.lua, picked by the owner on 5 Dec 2026), each with its exact
    -- colours; Custom is worked out from two hex colours by the kit. A theme here is { id, name, a (accent), bg, rail,
    -- card, raised, ink }, the shape the painters below always read.
    local Kit = DezzStreakKit
    T.Kit = Kit
    local function C3(hex) local r, g, b = Kit.Hex(hex) return { r, g, b } end
    T.list = {}
    for _, k in ipairs(Kit.THEMES) do
        T.list[#T.list + 1] = { id = k.name, name = k.name, main = k.main, a = C3(k.accent), bg = C3(k.win), rail = C3(k.rail),
            card = C3(k.card), raised = C3(k.raised), ink = C3(k.ink) }
    end
    T.custom = { id = "Custom", name = "Custom" }
    T.list[#T.list + 1] = T.custom
    -- rebuild the Custom theme from two hex colors; false when either is not a color
    function T.SetCustom(mainHex, accentHex)
        local d = Kit.Derive(mainHex, accentHex)
        if not d then return false end
        local c = T.custom
        c.main, c.a, c.bg, c.rail, c.card, c.raised, c.ink = T.NormHex(mainHex), d.accent, d.win, d.rail, d.card, d.raised, d.ink
        return true
    end
    T.SetCustom("#2B3F7A", "#FF9F43")
    -- inline chat colors and text shades that follow the theme (read at the moment text is built)
    T.ui = { mute = "|cff9aa3b5", lite = "|cffe8eaf0", hot = "|cffff8c1a", brand = "|cffff4040",
        liteC = { 0.91, 0.92, 0.94 }, muteC = { 0.6, 0.64, 0.71 }, hotC = { 1, 0.55, 0.1 }, subC = { 1, 0.95, 0.7 } }
    local function Hx(r, g, b) return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)) end
    local CLASSIC = {}
    for i, c in ipairs(PALETTE) do CLASSIC[i] = { c[1], c[2], c[3] } end
    local OFFS = { 0, 12, -12, 26, -26, 40, -40, 0, 50, 0 }
    local function Tint(t)
        local ah, as = ToHSL(t.a[1], t.a[2], t.a[3])
        local grey = as < 0.1
        local u = T.ui
        u.liteC = { HSL(ah, grey and 0 or math.min(as, 0.5) * 0.35, 0.92) }
        u.muteC = { HSL(ah, grey and 0 or math.min(as, 0.5) * 0.25, 0.66) }
        u.hotC = { HSL(ah, grey and 0 or math.max(0.6, math.min(1, as + 0.1)), 0.68) }
        u.subC = { HSL(ah, grey and 0 or math.max(0.6, as), 0.86) }
        u.lite, u.mute, u.hot = Hx(unpack(u.liteC)), Hx(unpack(u.muteC)), Hx(unpack(u.hotC))
        u.brand = Hx(t.a[1], t.a[2], t.a[3])
    end
    -- the ten tier colors become shades around the theme's accent (switch off for the classic rainbow)
    local function Palette(t)
        local follow = not DB or DB.themeTiers ~= false
        for i = 1, #PALETTE do
            local r, g, b
            if not follow then
                r, g, b = CLASSIC[i][1], CLASSIC[i][2], CLASSIC[i][3]
            else
                local ah, as = ToHSL(t.a[1], t.a[2], t.a[3])
                local sat = as < 0.1 and 0 or math.max(0.6, math.min(1, as + 0.1))
                if i == 10 then r, g, b = 1, 1, 1
                elseif sat == 0 then r, g, b = HSL(0, 0, 0.97 - (i - 1) * 0.04)
                elseif i == 8 then r, g, b = HSL(ah, sat, 0.80)
                elseif i == 9 then r, g, b = HSL(ah + 50, sat * 0.85, 0.72)
                else r, g, b = HSL(ah + OFFS[i], sat, i % 2 == 1 and 0.60 or 0.68) end
            end
            PALETTE[i][1], PALETTE[i][2], PALETTE[i][3] = r, g, b
        end
    end
    T.cur = T.list[1]
    -- a theme by its name, or by a name it went by before (crimson, frost, ...: Kit.RENAMED gives the nearest pick)
    function T.Find(name)
        if tostring(name or ""):lower() == "custom" then return T.custom end
        local k = Kit.Theme(name)
        if not k then return nil end
        for _, t in ipairs(T.list) do if t.id == k.name then return t end end
    end
    function T.Reg(fn) T.reg[#T.reg + 1] = fn pcall(fn, T.cur) end
    -- after every theme change (the kit's, so the picker, minimap button and confirm box repaint with it)
    function T.Sync()
        local name, main, accent = Kit.Current()
        if name == "Custom" then T.SetCustom(main, accent) end
        T.cur = T.Find(name) or T.list[1]
        Tint(T.cur)
        Palette(T.cur)
        for _, fn in ipairs(T.reg) do pcall(fn, T.cur) end
    end
    Kit.OnTheme(T.Sync)
    -- the saved theme: DB.theme is its name ("Custom" for your own two colours, in DB.customMain and DB.customAccent).
    -- Names saved before 1.0.0 were lower case ids (crimson, custom, ...); they still load.
    Kit.Bind({
        get = function()
            if not DB then return nil end
            local n = DB.theme
            if type(n) == "string" and n:lower() == "custom" then n = "Custom" end
            return n, DB.customMain, DB.customAccent
        end,
        set = function(name, main, accent)
            if not DB then return end
            DB.theme = name
            if name == "Custom" then DB.customMain, DB.customAccent = main, accent end
        end,
        log = function(text) Out("" .. T.ui.brand .. "DezzStreak|r " .. text) end,
    })
    function T.Apply(id)
        local t = T.Find(id) or T.list[1]
        local ok
        if t == T.custom then ok = Kit.SetTheme("Custom", DB and DB.customMain, DB and DB.customAccent)
        else ok = Kit.SetTheme(t.name) end
        if not ok then T.Sync() end
    end
end

local COUNTER_W, COUNTER_H, COUNTER_H_LIST = 240, 132, 160
local counter = CreateFrame("Frame", "DezzStreakCounter", UIParent)
counter:SetSize(COUNTER_W, COUNTER_H)
counter:SetPoint("TOP", UIParent, "TOP", 0, -16)
counter:SetFrameStrata("MEDIUM")
counter:SetMovable(true)
counter:SetClampedToScreen(true)
counter:EnableMouse(true)
counter:RegisterForDrag("LeftButton")

local cbg = counter:CreateTexture(nil, "BACKGROUND")
cbg:SetAllPoints(counter)
DezzStreakTheme.Reg(function(t) cbg:SetColorTexture(t.rail[1] * 0.8, t.rail[2] * 0.8, t.rail[3] * 0.8, 0.88) end)

local function Edge(point1, point2, w, h)
    local t = counter:CreateTexture(nil, "BORDER")
    t:SetColorTexture(1, 1, 1, 0.14)
    if type(counter.edgeTex) ~= "table" then counter.edgeTex = {} end
    counter.edgeTex[#counter.edgeTex + 1] = t
    t:SetPoint(point1, counter, point1, 0, 0)
    t:SetPoint(point2, counter, point2, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
end
Edge("TOPLEFT", "TOPRIGHT", nil, 1)
Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
local accent = counter:CreateTexture(nil, "ARTWORK")
accent:SetPoint("TOPLEFT", counter, "TOPLEFT", 1, -1)
accent:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -1, -1)
accent:SetHeight(3)
DezzStreakTheme.Reg(function(t) accent:SetColorTexture(t.a[1], t.a[2], t.a[3], 1) end)

local MUTED = { 0.6, 0.64, 0.71 }
local LIGHT = { 0.91, 0.92, 0.94 }
local function CFS(size, flags, font, justify, width)
    local fs = counter:CreateFontString(nil, "OVERLAY")
    ApplyFont(fs, font, size, flags)
    fs:SetWordWrap(false)
    fs:SetJustifyH(justify or "LEFT")
    if width then fs:SetWidth(width) end
    return fs
end

local clabel = CFS(10, "OUTLINE", nil, "LEFT", 100)
clabel:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -13)
clabel:SetText("KILL STREAK")

local ctier = CFS(13, "OUTLINE", FONT_COND, "RIGHT", 130)
ctier:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, -11)
ctier:SetTextColor(LIGHT[1], LIGHT[2], LIGHT[3])

local cnum = CFS(54, "THICKOUTLINE", FONT_COND, "LEFT", 76)
cnum:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -26)

local statVal = {}
for i, lab in ipairs({ "SESSION BEST", "ALL-TIME BEST", "TOTAL KILLS" }) do
    local y = -30 - (i - 1) * 17
    local l = CFS(9, "OUTLINE", nil, "LEFT", 76)
    l:SetPoint("TOPLEFT", counter, "TOPLEFT", 100, y)
    l:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    Fit(l, lab, 76, 9, "OUTLINE")
    statVal.lab = statVal.lab or {}
    statVal.lab[i] = l
    local v = CFS(15, "OUTLINE", FONT_COND, "RIGHT", 50)
    v:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, y + 2)
    v:SetTextColor(LIGHT[1], LIGHT[2], LIGHT[3])
    statVal[i] = v
end

local chainLab = CFS(9, "OUTLINE", nil, "LEFT", 60)
chainLab:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -88)
chainLab:SetText("CHAIN")
chainLab:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
local chainVal = CFS(9, "OUTLINE", nil, "RIGHT", 60)
chainVal:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, -88)
chainVal:SetTextColor(LIGHT[1], LIGHT[2], LIGHT[3])
local chainBack = counter:CreateTexture(nil, "ARTWORK")
chainBack:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -101)
chainBack:SetSize(216, 4)
chainBack:SetColorTexture(1, 1, 1, 0.12)
local chainFill = counter:CreateTexture(nil, "OVERLAY")
chainFill:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -101)
chainFill:SetSize(216, 4)
chainFill:SetColorTexture(1, 0.25, 0.25, 1)
chainFill:Hide()

local cnext = CFS(10, "OUTLINE", nil, "LEFT", 160)
cnext:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -113)
local ctogo = CFS(10, "OUTLINE", nil, "RIGHT", 60)
ctogo:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, -113)
ctogo:SetTextColor(MUTED[1], MUTED[2], MUTED[3])

local listRule = counter:CreateTexture(nil, "ARTWORK")
listRule:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -130)
listRule:SetSize(216, 1)
listRule:SetColorTexture(1, 1, 1, 0.12)
local listLab = CFS(10, "OUTLINE", nil, "LEFT", 120)
listLab:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, -139)
listLab:SetTextColor(1, 0.55, 0.1)
local listGold = CFS(15, "OUTLINE", FONT_COND, "RIGHT", 100)
listGold:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, -137)
listGold:SetTextColor(1, 0.85, 0.2)
listRule:Hide() listLab:Hide() listGold:Hide()

-- the counter's border, rules and text shades follow the theme
DezzStreakTheme.Reg(function(t)
    local u = DezzStreakTheme.ui
    for _, e in ipairs(counter.edgeTex or {}) do e:SetColorTexture(t.a[1], t.a[2], t.a[3], 0.38) end
    chainBack:SetColorTexture(u.muteC[1], u.muteC[2], u.muteC[3], 0.2)
    listRule:SetColorTexture(u.muteC[1], u.muteC[2], u.muteC[3], 0.22)
    listLab:SetTextColor(u.hotC[1], u.hotC[2], u.hotC[3])
    for _, e in ipairs({ ctier, chainVal, statVal[1], statVal[2], statVal[3] }) do e:SetTextColor(u.liteC[1], u.liteC[2], u.liteC[3]) end
    for _, e in ipairs({ chainLab, ctogo, statVal.lab and statVal.lab[1], statVal.lab and statVal.lab[2], statVal.lab and statVal.lab[3] }) do
        if e then e:SetTextColor(u.muteC[1], u.muteC[2], u.muteC[3]) end
    end
    if UpdateCounter and DB then UpdateCounter() end
end)

counter:SetScript("OnDragStart", function(self) if DB and not DB.locked then self:StartMoving() end end)
counter:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB.pos = { p, rp, x, y }
end)

-- the chain bar runs down while a multi-kill window is open
local function UpdateChain()
    if DB and DB.cCompact then return end
    local left = 0
    if DB and streak > 0 and multi >= 1 then left = DB.window - (GetTime() - lastKill) end
    if left > 0 then
        chainVal:SetText(("%.0fs"):format(left))
        chainFill:SetWidth(math.max(1, 216 * math.min(1, left / DB.window)))
        chainFill:Show()
    else
        chainVal:SetText("--")
        chainFill:Hide()
    end
end

local pulseT = 1
local ticker = 0
counter:SetScript("OnUpdate", function(self, dt)
    if pulseT < 1 then
        pulseT = pulseT + dt / 0.35
        local k = math.min(pulseT, 1)
        cnum:SetTextColor(1, 1 - 0.6 * (1 - k), 1 - 0.8 * (1 - k))
    end
    ticker = ticker + dt
    if ticker > 0.1 then
        ticker = 0
        UpdateChain()
    end
end)

function UpdateCounter()
    if not DB then return end
    counter:SetScale(DB.cscale)
    counter:SetShown(DB.counter and DB.enabled)
    local _, last = TierFor(streak)
    local c = last and last[3] or DezzStreakTheme.cur.a
    accent:SetColorTexture(c[1], c[2], c[3], 1)
    clabel:SetTextColor(c[1], c[2], c[3])
    chainFill:SetColorTexture(c[1], c[2], c[3], 1)
    Fit(cnum, tostring(streak), 76, 54, "THICKOUTLINE", FONT_COND)
    if streak > 0 then cnum:SetTextColor(1, 1, 1) else cnum:SetTextColor(0.5, 0.5, 0.55) end
    Fit(ctier, last and last[2] or "--", 130, 13, "OUTLINE", FONT_COND)
    statVal[1]:SetText(tostring(sessionBest))
    statVal[2]:SetText(tostring(DB.best or 0))
    statVal[3]:SetText(tostring(DB.kills or 0))
    -- the next streak title that is still ahead
    local nxt
    for _, t in ipairs(ACTIVE) do
        if t[1] > streak then nxt = t break end
    end
    if nxt then
        Fit(cnext, "" .. DezzStreakTheme.ui.mute .. "Next|r  " .. DezzStreakTheme.ui.lite .. "" .. nxt[6]:gsub("|", "||") .. "|r", 160, 10, "OUTLINE")
        ctogo:SetText((nxt[1] - streak) .. " to go")
    else
        Fit(cnext, "" .. DezzStreakTheme.ui.mute .. "Top tier reached|r", 160, 10, "OUTLINE")
        ctogo:SetText("")
    end
    local compact = DB.cCompact and true or false
    for _, e in ipairs({ chainLab, chainVal, chainBack, cnext, ctogo }) do e:SetShown(not compact) end
    if compact then chainFill:Hide() end
    local base = compact and -98 or -130
    listRule:ClearAllPoints() listRule:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, base)
    listLab:ClearAllPoints() listLab:SetPoint("TOPLEFT", counter, "TOPLEFT", 12, base - 9)
    listGold:ClearAllPoints() listGold:SetPoint("TOPRIGHT", counter, "TOPRIGHT", -12, base - 7)
    local h0 = compact and 96 or COUNTER_H
    if (DB.listKills or 0) > 0 then
        counter:SetHeight(h0 + (COUNTER_H_LIST - COUNTER_H))
        listRule:Show() listLab:Show() listGold:Show()
        listLab:SetText("KILL LIST  " .. DezzStreakTheme.ui.lite .. "" .. DB.listKills .. "|r")
        listGold:SetText(Gold(DB.bounty or 0))
    else
        counter:SetHeight(h0)
        listRule:Hide() listLab:Hide() listGold:Hide()
    end
    UpdateChain()
    if MMRefresh then MMRefresh() end
    if CfgStats then CfgStats() end
end

function pulse(gold)
    pulseT = 0
    if gold then cnum:SetTextColor(1, 0.85, 0.1) end
end



---------------------------------------------------------------- audio and chat
local ttsVoice
local function Speak(text)
    if not DB.voice or not text then return end
    pcall(function()
        if C_VoiceChat and C_VoiceChat.SpeakText then
            -- the voice list is looked up once (asking for it every time can stall the game), and a new line cuts off the old one
            if ttsVoice == nil then
                local voices = C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
                ttsVoice = (voices and voices[1] and voices[1].voiceID) or 0
            end
            if C_VoiceChat.StopSpeakingText then C_VoiceChat.StopSpeakingText() end
            local dest = (Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback) or 1
            C_VoiceChat.SpeakText(ttsVoice, text, dest, 1, 100)
        end
    end)
end

local function Sound(id)
    if DB.sound and id then pcall(PlaySound, id) end
end

local warnedLang
local pendingYell = {}
local testing = false
local function FindLanguage(name)
    if not name or name == "" then return nil end
    local want = name:lower()
    for i = 1, (GetNumLanguages and GetNumLanguages() or 0) do
        local n, id = GetLanguageByIndex(i)
        if n and n:lower() == want then return id or n end
    end
end

function Gold(n)
    n = math.floor(tonumber(n) or 0)
    local s = (tostring(n):reverse():gsub("(%d%d%d)", "%1,")):reverse()
    if s:sub(1, 1) == "," then s = s:sub(2) end
    return s .. "g"
end

-- %p: your name, first name only or the full name (the Message editor switch). Victims are always the full name.
function DezzStreak_PName()
    local n = UnitName("player") or "You"
    if DB and DB.pFirst then n = n:match("^(%S+)") or n end
    return n
end

-- %g on a kill with no bounty to name (any kill but a Kill List kill with a bounty). The words that only go with the
-- bounty go with it, so the line stays a whole sentence:
--   "%s! %p is on a %n kill streak, %g so far!"  the clause between commas goes        "... kill streak!"
--   "%p has %n kills (%g)"                       the brackets go                       "... kills"
--   "%p strikes again for %g!"                   the small word before it goes         "... strikes again!"
--   "... streak. %g bounty collected!"           a sentence that is only bounty goes   "... streak."
-- Dropping every sentence that holds %g (right for the Kill List line below) turned the first into "First Blood!" alone,
-- so when the drops would leave nothing but the title, only the token goes instead.
do -- its own block: the file is at the 200 local variable limit
local BOUNTY_LEAD = { ["for"] = true, of = true, with = true, worth = true, ["and"] = true, plus = true, at = true }
local function BountyToken(text)
    return (text:gsub("(,?%s*)(%a*)(%s*)%%g", function(lead, word)
        if word == "" or BOUNTY_LEAD[word:lower()] then return "" end
        return lead .. word
    end))
end
function DezzStreak_NoBounty(text)
    if not text:find("%g", 1, true) then return text end
    -- brackets that hold only the bounty
    local src = text:gsub("%s*(%b())", function(br) if br:find("%g", 1, true) and not br:find("%%[^g]") then return "" end end)
    src = src:gsub("%s*(%b[])", function(br) if br:find("%g", 1, true) and not br:find("%%[^g]") then return "" end end)
    local out = {}
    for body, stop in src:gmatch("([^%.!?]*)([%.!?]*%s*)") do
        if not body:find("%g", 1, true) then
            out[#out + 1] = body .. stop
        else
            local lead = body:match("^%s*")
            local kept, n, cut = {}, 0, false
            for clause in (body .. ","):gmatch("([^,]*),") do
                n = n + 1
                local open = select(2, clause:gsub("[%(%[]", "")) - select(2, clause:gsub("[%)%]]", ""))
                local piece = (n > 1 and "," or "") .. clause -- each clause carries the comma before it
                if not clause:find("%g", 1, true) then
                    kept[#kept + 1] = piece
                elseif clause:find("%%[^g]") or open ~= 0 then
                    kept[#kept + 1] = BountyToken(piece)
                else
                    cut = cut or n == 1
                end
            end
            local s = table.concat(kept)
            if cut then s = lead .. s:gsub("^,?%s*", "") end
            if s:find("%S") then out[#out + 1] = s .. stop end
        end
    end
    local res = table.concat(out):gsub("%s+$", "")
    -- nothing left but the title: keep the words rather than send the title alone
    if not res:gsub("%%[stm]", ""):find("[%w%%]") then res = BountyToken(src) end
    -- "%n kills - %g": the dash or colon that led up to the bounty goes too
    return (res:gsub("%s*[%-:]+%s*([%.!?]*)$", "%1"))
end
end

-- kl: this is the Kill List line itself (klText), the one line written around the bounty
local function Expand(text, victim, entry, kl)
    if not (entry and kl) and not (entry and (entry.b or 0) > 0) then
        text = DezzStreak_NoBounty(text)
    elseif not ((entry.b or 0) > 0) and text:find("%g", 1, true) then
        -- a Kill List kill with no bounty: drop the sentence that would say "0g bounty"; a line that is only that sentence says "no" instead
        local rest = text:gsub("[^%.!?]*%%g[^%.!?]*[%.!?]*%s*", ""):gsub("%s+$", "")
        if rest ~= "" then text = rest else text = text:gsub("%%g", "no") end
    end
    return (text:gsub("%%(%a)", function(c)
        if c == "n" then return tostring(streak)
        elseif c == "b" then return tostring(DB.best)
        elseif c == "p" then return DezzStreak_PName()
        elseif c == "v" then return victim or "someone"
        elseif c == "t" then return curTitle or ""
        elseif c == "s" then return curStreakTier or ""
        elseif c == "m" then return curMulti or ""
        elseif c == "g" then return Gold(entry and entry.b or 0)
        elseif c == "r" then return (entry and entry.r) or ""
        elseif c == "a" then return (entry and type(entry.ab) == "string" and entry.ab) or "" end
    end))
end

local function Title(str)
    -- bytes 128-255 are the parts of accented letters: part of the word, never the start of a new one
    return (str:lower():gsub("([%a\128-\255])([%a\128-\255]*)", function(a, b) return a:upper() .. b end))
end

-- ALL CAPS when the line's own switch is on
-- only a-z: the game's upper() must never touch the bytes of an accented letter (in a name), or the line is not valid text.
-- The message editor's "Looks like" line uses the same call, so it shows what is sent.
function DezzStreak_Upper(msg)
    return (msg:gsub("[a-z]+", string.upper))
end
local function Caps(msg, key)
    if key and DB[key] then return DezzStreak_Upper(msg) end
    return msg
end

-- banner text: the fixed phrases are stored in capitals; BC drops them to Title Case when banner caps is off
local function BC(str)
    if DB.bannerCaps then return str:upper() end
    return Title(str)
end
local function BT(t) return DB.bannerCaps and t[2] or t[6] end

-- the first n bytes of s, never ending inside a letter (an accented letter is two or more bytes)
local function Cut(s, n)
    if #s <= n then return s end
    while n > 0 and s:byte(n + 1) >= 0x80 and s:byte(n + 1) < 0xC0 do n = n - 1 end
    return s:sub(1, n)
end

-- every chat line (yell, say, group, raid warning, guild) waits for a real key press or click: this game blocks addons that send
-- chat from an event ("blocked from an action only available to the Blizzard UI"). FlushYell sends one per input.
local function Guild(msg)
    if not (IsInGuild and IsInGuild()) then
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak:|r Guild is switched on but this character is not in a guild, so nothing was sent.")
        return
    end
    if testing then Out("|cffffd100[test, not sent: Guild]|r " .. msg) return end
    pendingYell[#pendingYell + 1] = { ch = "GUILD", msg = Cut(msg, 250), t = GetTime() }
end

-- where each yell goes: Yell and Say speak the chosen language (Darnassian); the others use your own
local function GroupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

local function Yell(text, victim, entry, capsKey, pre)
    pre = pre or "ch"
    local msg = Caps(Expand(text, victim, entry, pre == "kch"), capsKey)
    if msg == "" then return end
    msg = Cut(msg, 250)
    local lang = FindLanguage(DB.lang)
    if testing then
        local where = {}
        if DB[pre .. "Yell"] then where[#where + 1] = "Yell/" .. (DB.lang or "") end
        if DB[pre .. "Say"] then where[#where + 1] = "Say/" .. (DB.lang or "") end
        if DB[pre .. "Group"] then where[#where + 1] = "Group" end
        if DB[pre .. "Warn"] then where[#where + 1] = "Raid warning" end
        if DB[pre .. "Guild"] then where[#where + 1] = "Guild" end
        Out("|cffffd100[test, not sent: " .. table.concat(where, ", ") .. "]|r " .. msg)
        return true
    end
    if (DB[pre .. "Yell"] or DB[pre .. "Say"]) and not lang and DB.lang ~= "" and not warnedLang then
        warnedLang = true
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak:|r your character doesn't know " .. DB.lang .. ", so yells and says use your normal language.")
    end
    if DB.debug then
        local w = {}
        for _, c in ipairs({ "Yell", "Say", "Group", "Warn", "Guild" }) do if DB[pre .. c] then w[#w + 1] = c end end
        Out(("|cffffd100DezzStreak debug:|r announce via [%s], yell/say language: %s, in guild: %s, group: %s -> %s"):format(table.concat(w, ","), lang and tostring(DB.lang) or "your normal language", tostring(IsInGuild and IsInGuild() or false), tostring(GroupChannel() or "no"), msg))
    end
    -- the game only lets chat go out from a real key press or click, so every line waits in the queue
    if DB[pre .. "Yell"] then pendingYell[#pendingYell + 1] = { ch = "YELL", msg = msg, lang = lang, t = GetTime() } end
    if DB[pre .. "Say"] then pendingYell[#pendingYell + 1] = { ch = "SAY", msg = msg, lang = lang, t = GetTime() } end
    if DB[pre .. "Group"] then pendingYell[#pendingYell + 1] = { ch = "GROUP", msg = msg, t = GetTime() } end
    if DB[pre .. "Warn"] then pendingYell[#pendingYell + 1] = { ch = "WARN", msg = msg, t = GetTime() } end
    if DB[pre .. "Guild"] then Guild(msg) end
    while #pendingYell > 10 do table.remove(pendingYell, 1) end -- never let a long chain build a pile (guild lines included)
    return true
end

-- one waiting yell or say goes out per key press, jump or click (the game allows one per input)
-- The game allows ONE chat send per real input. A single key press or click reaches several of the hooks below at once
-- (the key itself, the movement function it runs, the mouse button), so a second line sent in the same instant is
-- refused ("blocked from: UNKNOWN()") and never posts. Hence at most one line per 0.15 s; the rest wait for the next input.
local lastChatSend = -100
-- the line as the game will take it: a lone "|" makes the game drop the whole line, so every one is doubled (shown as
-- one "|", as the message editor's preview shows it), then cut to 250 bytes, never inside a letter or a "||" pair
local function ChatLine(msg)
    msg = Cut((msg:gsub("|", "||")), 250)
    if #msg:match("|*$") % 2 == 1 then msg = msg:sub(1, -2) end
    return msg
end
local function FlushYell()
    if GetTime() - lastChatSend < 0.15 then return end
    while pendingYell[1] do
        local p = table.remove(pendingYell, 1)
        if GetTime() - p.t >= 45 then
            if DB and DB.debug then Out("|cffffd100DezzStreak debug:|r a waiting " .. p.ch:lower() .. " line expired (no key press or click for 45 s): " .. p.msg) end
        else
            local ch, lang = p.ch, p.lang
            if ch == "GROUP" then
                ch = GroupChannel()
                if not ch and IsInGroup and IsInGroup(2) then ch = "INSTANCE_CHAT" end
            elseif ch == "WARN" then
                if not (IsInRaid and IsInRaid() and ((UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player")))) then ch = nil else ch = "RAID_WARNING" end
            elseif ch == "GUILD" then
                if not (IsInGuild and IsInGuild()) then ch = nil end
            end
            if ch then
                Act("yell")
                lastChatSend = GetTime()
                local ok, err = pcall(SendChatMessage, ChatLine(p.msg), ch, lang)
                if not ok then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak:|r the game refused a " .. ch:lower() .. " message: " .. tostring(err)) end
                if DB and DB.debug then Out("|cffffd100DezzStreak debug:|r sent to " .. ch:lower() .. ": " .. p.msg) end
                return
            end
        end
    end
end
if hooksecurefunc then
    pcall(hooksecurefunc, "UseAction", FlushYell)
    pcall(hooksecurefunc, "JumpOrAscendStart", FlushYell)
    -- movement and turning keys count as real input too
    for _, fn in ipairs({ "MoveForwardStart", "MoveBackwardStart", "StrafeLeftStart", "StrafeRightStart", "TurnLeftStart", "TurnRightStart",
        "ToggleAutoRun", "CameraOrSelectOrMoveStart", "TurnOrActionStart", "TargetNearestEnemy", "TargetUnit" }) do
        if type(_G[fn]) == "function" then pcall(hooksecurefunc, fn, FlushYell) end
    end
end
if WorldFrame and WorldFrame.HookScript then
    WorldFrame:HookScript("OnMouseDown", FlushYell)
    WorldFrame:HookScript("OnMouseUp", FlushYell)
end
-- any key press, passed through to the game untouched (only set up when the game supports passing keys on)
do
    local kf = CreateFrame("Frame", "DezzStreakKeys", UIParent)
    kf:SetAllPoints(UIParent)
    kf:SetFrameStrata("BACKGROUND")
    if kf.SetPropagateKeyboardInput and kf.EnableKeyboard then
        local ok = pcall(function()
            kf:EnableKeyboard(true)
            kf:SetPropagateKeyboardInput(true)
        end)
        if ok then
            kf:SetScript("OnKeyDown", function(self)
                if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
                FlushYell()
            end)
        else
            pcall(kf.EnableKeyboard, kf, false)
        end
    else
        kf:EnableKeyboard(false)
    end
end

---------------------------------------------------------------- Kill List (Nexium's Kill List, read only)
local function Canon(str) return ((str or ""):lower():gsub("[%s%p%c]", "")) end

-- returns the Kill List entry for a player name, or nil. Reads NexiumKillListDB; never writes to it.
local function ListLookup(victim)
    if not DB.klOn then return nil end
    local nk = _G.NexiumKillListDB
    if type(nk) ~= "table" or type(nk.lists) ~= "table" then return nil end
    local want = Canon(victim)
    if want == "" then return nil end
    for _, l in pairs(nk.lists) do
        if type(l) == "table" and type(l.entries) == "table" then
            for _, e in pairs(l.entries) do
                if type(e) == "table" and not e.d and Canon((e.f or "") .. (e.l or "")) == want then return e end
            end
        end
    end
end

-- The same answer for the nearby list, which asks about every unit it can see twice a second (a raid: 60 units and more).
-- Walking every entry per unit was tens of thousands of throwaway strings a second with a long Kill List, so the names are
-- indexed once per moment of game time (GetTime is the same for a whole frame) and each unit is then one table read.
do
local klIndex, klIndexAt, klIndexOf
function DezzStreak_ListLookupFast(name)
    if not DB.klOn then return nil end
    local nk = _G.NexiumKillListDB
    if type(nk) ~= "table" or type(nk.lists) ~= "table" then return nil end
    local now = GetTime()
    if klIndexAt ~= now or klIndexOf ~= nk.lists then
        klIndex, klIndexAt, klIndexOf = {}, now, nk.lists
        for _, l in pairs(nk.lists) do
            if type(l) == "table" and type(l.entries) == "table" then
                for _, e in pairs(l.entries) do
                    if type(e) == "table" and not e.d then
                        local key = Canon((e.f or "") .. (e.l or ""))
                        if key ~= "" and not klIndex[key] then klIndex[key] = e end
                    end
                end
            end
        end
    end
    return klIndex[Canon(name)]
end
end

---------------------------------------------------------------- logic
local function RebuildTiers()
    ACTIVE = {}
    for _, t in ipairs(DB.tiers) do
        local title = tostring(t.t or "")
        ACTIVE[#ACTIVE + 1] = { t.n, title:upper(), PALETTE[t.c or 1] or PALETTE[1], 8959,
            (t.s and t.s ~= "") and t.s or title, title }
    end
    table.sort(ACTIVE, function(x, y) return x[1] < y[1] end)
    ACTIVEM = {}
    for _, t in ipairs(DB.multis) do
        local title = tostring(t.t or "")
        ACTIVEM[#ACTIVEM + 1] = { t.n, title:upper(), PALETTE[t.c or 1] or PALETTE[1], 8959,
            (t.s and t.s ~= "") and t.s or title, title }
    end
    table.sort(ACTIVEM, function(x, y) return x[1] < y[1] end)
end

-- the multi-kill title for a chain of mk kills (the biggest one that fits)
local function MultiFor(mk)
    local last
    for _, t in ipairs(ACTIVEM) do if mk >= t[1] then last = t end end
    return last
end

function TierFor(n)
    local hit, last
    for _, t in ipairs(ACTIVE) do
        if n >= t[1] then last = t end
        if n == t[1] then hit = t end
    end
    return hit, last
end

local function KV(k, v) return "" .. DezzStreakTheme.ui.mute .. "" .. k .. "|r |cffffffff" .. tostring(v) .. "|r" end

local function Announce(n, mk, name, newHigh, listed, newSession)
    local hit, last = TierFor(n)            -- hit: a streak tier reached on exactly this kill
    local mt = mk and MultiFor(mk)          -- multi-kill title for this chain size
    local tier = hit or last or ACTIVE[1] or { 1, "KILL", PALETTE[1], 8959, "Kill", "Kill" }
    -- the two are separate things: either can be switched off for the banner, and "combine" decides whether a
    -- kill that is both shows one banner (multi-kill on top, streak tier underneath) or two banners one after the other
    if DB.bannerStreak == false then hit = nil end
    if DB.bannerMulti == false then mt = nil end
    local both = hit and mt and not DB.combine
    local headline, subline, color, power, spoken
    if mt then
        headline, color, power, spoken = BT(mt), mt[3], 0.8 + math.min(mk, 6) * 0.1, mt[5]
        subline = (hit and DB.combine) and BT(hit) or name
        if hit and DB.combine then spoken = spoken .. ". " .. hit[5] end
    elseif hit then
        headline, color, power, spoken, subline = BT(hit), hit[3], 1.0 + math.min(n, 20) / 20, hit[5], name
    else
        headline, color, power, subline = BC(n .. " KILL STREAK"), tier[3], 0.5, name
    end
    if newHigh then
        subline = BC("NEW ALL-TIME BEST") power = power + 0.4
    elseif newSession then
        subline = BC("NEW SESSION BEST") power = power + 0.2
    end
    local gap = "      "
    local info = table.concat({ KV("STREAK", n), KV("SESSION", sessionBest), KV("ALL-TIME", DB.best), KV("TOTAL", DB.kills) }, gap)
    if listed then
        -- a Kill List target: its own headline, with the streak tier folded into the info line
        if hit then info = KV("TIER", BT(hit)) .. gap .. info end
        headline = BC("TARGET DOWN")
        subline = (name or "?") .. ((listed.b or 0) > 0 and ("   |   " .. Gold(listed.b) .. " bounty") or "")
        color, power, spoken = DezzStreakTheme.ui.hotC, math.max(power, 1.4), "Kill list target down"
    end
    ShowBanner(headline, subline, info, color, power)
    if hit or mt or newHigh or newSession or listed then Sound(tier[4]) end
    local say = spoken
    if not listed and not say then
        if newHigh then say = "New high score" elseif newSession then say = "New session best" end
    end
    Speak(say)
    if both and not listed then
        -- separate banners: the streak tier follows the multi-kill
        C_Timer.After(2.2, function()
            ShowBanner(BT(hit), name, info, hit[3], 1.0 + math.min(n, 20) / 20)
            Sound(hit[4])
            Speak(hit[5])
        end)
    end
    UpdateCounter()
    pulse(newHigh)
end

local function YellRules(victim, newHigh, listed, hit, mt)
    -- a record or a Kill List kill speaks for itself; otherwise the streak tier and the multi-kill each get their own
    -- line (or one line when "combine" is on), and the every-N-kills milestone only fills in when nothing more specific fired
    if newHigh and DB.yell and DB.yellHigh and not yelledRecord then
        yelledRecord = true
        Yell(DB.highText, victim, listed, "capsHigh")
        return
    elseif listed and DB.klYell then
        Yell(DB.klText, victim, listed, "capsKL", "kch")
        return
    end
    local sentMulti, sentTier = false, false
    -- an empty message sends nothing, so it does not count as sent (the milestone still fills in)
    if mt and DB.yellMulti then
        sentMulti = Yell(DB.multiText, victim, listed, "capsMulti") or false
    end
    if hit and DB.yellTier and not (sentMulti and DB.combine) then
        sentTier = Yell(DB.tierText, victim, listed, "capsTier") or false
    end
    if sentMulti or sentTier then return sentTier end
    if not DB.yell then return end
    if DB.yellEvery > 0 and streak % DB.yellEvery == 0 then
        Yell(DB.yellText, victim, listed, "capsYell")
    end
end

-- where you are right now: zone, sub-zone and map coordinates (any part the game will not give is left out)
local function Sec(v) return issecretvalue and issecretvalue(v) or false end
local function Where()
    local zone, sub, x, y
    pcall(function() zone = GetRealZoneText and GetRealZoneText() or GetZoneText() end)
    pcall(function() sub = GetSubZoneText() end)
    pcall(function()
        if C_Map and C_Map.GetBestMapForUnit then
            local m = C_Map.GetBestMapForUnit("player")
            local pos = m and C_Map.GetPlayerMapPosition(m, "player")
            if pos then
                local px, py = pos:GetXY()
                if type(px) == "number" and type(py) == "number" and not Sec(px) and not Sec(py) and (px > 0 or py > 0) then x, y = math.floor(px * 1000 + 0.5) / 10, math.floor(py * 1000 + 0.5) / 10 end
            end
        end
    end)
    if type(zone) ~= "string" or Sec(zone) or zone == "" then zone = nil end
    if type(sub) ~= "string" or Sec(sub) or sub == "" or sub == zone then sub = nil end
    if not zone and not sub then return nil end
    local label = (zone or sub) .. (zone and sub and (" - " .. sub) or "")
    return { zone = zone or sub, label = label, x = x, y = y }
end
local function WhereText(w)
    if not w then return "" end
    return w.label .. (w.x and (" (%.1f, %.1f)"):format(w.x, w.y) or "")
end
local function Tally(tbl, w)
    if not w or type(tbl) ~= "table" then return end
    tbl[w.zone] = (tbl[w.zone] or 0) + 1
end
local function TopPlace(tbl)
    local bz, bn
    for z, n in pairs(tbl or {}) do if not bn or n > bn or (n == bn and z < bz) then bz, bn = z, n end end
    return bz, bn
end

local function CharTally(field)
    if not DB then return end
    local me
    pcall(function() me = UnitName("player") end)
    if type(me) ~= "string" or me == "" then return end
    DB.chars = DB.chars or {}
    local c = DB.chars[me]
    if not c then c = { k = 0, d = 0 } DB.chars[me] = c end
    c[field] = (c[field] or 0) + 1
end

local function RegisterKill(victimName, victimGUID, isTest, fakeEntry, late)
    if not DB.enabled and not isTest then return end -- switched off: kills are not counted
    local now = GetTime()
    if not isTest then
        -- the combat log and the honor message both report a kill: count it once
        local who = Canon(victimName)
        -- the same player, or the same player named by first name only: whole words, so "Ann Lee" and "Ann Leeson" stay different
        local low = (victimName or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        local lw, ll = " " .. low .. " ", " " .. (lastVictimLow or "") .. " "
        local same = who == lastVictim or (lastVictim and lastVictim ~= "" and who ~= "" and
            ((lw:find(ll, 1, true) == 1) or (ll:find(lw, 1, true) == 1)))
        -- a GUID says exactly who it was: two players with two GUIDs are two kills, whatever their names
        if victimGUID and lastVictimGUID then same = victimGUID == lastVictimGUID end
        if (who ~= "" or victimGUID) and same and now - lastVictimTime < 6 then return end
        lastVictim, lastVictimTime, lastVictimLow, lastVictimGUID = who, now, low, victimGUID
    end
    Act("kill")
    local listed = fakeEntry or ListLookup(victimName)
    if not late then
        if now - lastKill <= DB.window then multi = multi + 1 else multi = 1 end
        lastKill = now
    end
    local prevBest = DB.best or 0
    local prevSession = sessionBest
    if not late then streak = streak + 1 end
    DB.kills = (DB.kills or 0) + 1
    local shownName = victimName
    if not isTest and victimName and victimName ~= "" then
        local key = Canon(victimName)
        DB.victims = DB.victims or {}
        local rec = DB.victims[key]
        if not rec then rec = { n = 0, name = victimName } DB.victims[key] = rec end
        rec.n = rec.n + 1
        rec.name = victimName
        CharTally("k")
        local w = Where()
        if w then
            rec.place, rec.x, rec.y = w.label, w.x, w.y
            Tally(DB.killPlaces, w)
        end
        if rec.n >= 2 then shownName = victimName .. " (x" .. rec.n .. ")" end
    end
    local newHigh = streak > prevBest and streak >= DB.highMin
    local newSession = (not newHigh) and streak > prevSession and streak >= DB.highMin
    if streak > prevBest then DB.best = streak end
    if streak > sessionBest then sessionBest = streak end
    if listed then
        DB.listKills = (DB.listKills or 0) + 1
        DB.bounty = (DB.bounty or 0) + (listed.b or 0)
    end
    -- confirmed after you died: it counts in your totals, but the streak and its announcements belonged to the life that ended
    if late then UpdateCounter() return end
    local hitTier, lastTier = TierFor(streak)
    local mt = multi >= 2 and MultiFor(multi)
    curStreakTier = lastTier and lastTier[6] or ""
    curMulti = mt and mt[6] or ""
    curTitle = (mt and mt[6]) or (hitTier and hitTier[6]) or (streak .. " Kill Streak")
    Announce(streak, multi >= 2 and multi or nil, shownName, newHigh, listed, newSession)
    YellRules(victimName, newHigh, listed, hitTier, mt)
end

local function OnDeath()
    Act("death")
    lastDeath = GetTime()
    if not DB.enabled then
        streak, multi, lastKill, yelledRecord = 0, 0, 0, false
        UpdateCounter()
        return
    end
    if streak >= 3 and DB.endmsg then
        UIErrorsFrame:AddMessage(("Your %d kill streak has ended."):format(streak), 1, 0.3, 0.3)
    end
    streak, multi, lastKill, yelledRecord = 0, 0, 0, false
    UpdateCounter()
end
local RecordKiller -- defined further down; the death handler schedules it
local function OnDeathRecord() if RecordKiller then local w = Where() C_Timer.After(0.7, function() RecordKiller(1, w) end) end end

---------------------------------------------------------------- honor kills (same source the Kill List uses)
local honorPats
local function BuildHonorPats()
    honorPats = { "^(.-) dies, honorable kill" }
    for _, g in ipairs({ "COMBATLOG_HONORGAIN", "COMBATLOG_HONORGAIN_NO_RANK", "COMBATLOG_HONORGAIN_EXHAUSTION1" }) do
        local f = _G[g]
        if type(f) == "string" then
            f = f:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
            f = f:gsub("%%s", "(.-)")
            f = f:gsub("%%d", "%%d+")
            honorPats[#honorPats + 1] = "^" .. f
        end
    end
end

local honorAt = {} -- canonical victim name -> when an honor message named them
local function OnHonor(text)
    if issecretvalue and issecretvalue(text) then
        if DB.debug then Out("|cffffd100DezzStreak debug:|r an honor message arrived but the game marked its text secret, so it cannot be read") end
        return
    end
    if type(text) ~= "string" then
        if DB.debug then Out("|cffffd100DezzStreak debug:|r an honor message arrived with no text") end
        return
    end
    if DB.debug then Out("|cffffd100DezzStreak debug:|r honor message: " .. text) end
    if not honorPats then BuildHonorPats() end
    for _, pat in ipairs(honorPats) do
        local name = text:match(pat)
        if name and name ~= "" then
            if DB.debug then Out("|cffffd100DezzStreak debug:|r honor message read as a kill of " .. name) end
            -- an honor message is also sent when you only helped, so it never counts a kill by itself: the kill is the
            -- PARTY_KILL for your own killing blow. The message only confirms that kill gives honor (see OnPartyKill).
            honorAt[Canon(name:match("^(.-)%-") or name)] = GetTime()
            return
        end
    end
    if DB.debug then Out("|cffffd100DezzStreak debug:|r honor message NOT read as a kill: " .. text) end
end

---------------------------------------------------------------- nearby enemy players
-- Spots enemy players you can attack (opposite faction and flagged, or attackable some other way) from nameplates,
-- target and mouseover. Kill List names are marked. Only reads unit info; it sends nothing.
-- Names here are "First Last". The game hands the surname back in the second value of UnitName, so the full
-- name is built the same way Nexium's Kill List builds it, which is what makes the names match its entries.
local function UnitFull(unit)
    local n, sur = UnitName(unit)
    local function secret(v) return issecretvalue and issecretvalue(v) end
    if type(n) ~= "string" or secret(n) or n == "" then return nil end
    if secret(sur) then sur = nil end
    local full = GetUnitName and GetUnitName(unit, true)
    if secret(full) then full = nil end
    if type(full) ~= "string" or full == "" then full = (type(sur) == "string" and sur ~= "") and (n .. " " .. sur) or n end
    local base, suf = full:match("^(.+)%-([^%-]+)$")
    if base and (suf:find("Realm%d") or (GetRealmName and Canon(suf) == Canon(GetRealmName()))) then full = base end
    return full
end
local function SplitFull(full)
    local f, l = full:match("^(%S+)%s+(.+)$")
    if f then return f, l end
    return full, ""
end

local radarSeen, radarAlertT, radarAlerted = {}, -100, {}
local radarRemote, remoteSt, remoteReady = {}, {}, false -- Kill List players reported by guildmates (see RadarPoll)
local REMOTE_TTL = 180
local RADAR_TTL, RADAR_ROWS = 15, 5
-- the nearby list is wider than the streak counter: a row holds a two-word name, a level and a distance ("35-40 yd")
local RADAR_W = 260

local radarFrame = CreateFrame("Frame", "DezzStreakRadar", UIParent)
radarFrame:SetSize(RADAR_W, 24)
radarFrame:SetPoint("TOP", UIParent, "TOP", 0, -190)
radarFrame:SetFrameStrata("MEDIUM")
radarFrame:SetMovable(true)
radarFrame:SetClampedToScreen(true)
radarFrame:SetAlpha(0)
-- The rows are secure buttons, and the game blocks Show/Hide on a frame holding them while you are in combat.
-- So this frame is never hidden: it is made see-through instead, and only the drag strip below takes the mouse.
local rdrag = CreateFrame("Frame", nil, radarFrame)
rdrag:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 0, 0)
rdrag:SetPoint("TOPRIGHT", radarFrame, "TOPRIGHT", 0, 0)
rdrag:SetHeight(20)
rdrag:EnableMouse(false)
rdrag:RegisterForDrag("LeftButton")
rdrag:SetScript("OnDragStart", function()
    if DB and not DB.locked and not (InCombatLockdown and InCombatLockdown()) then radarFrame:StartMoving() end
end)
rdrag:SetScript("OnDragStop", function()
    radarFrame:StopMovingOrSizing()
    local pt, _, rp, x, y = radarFrame:GetPoint()
    if DB then DB.radarPos = { pt, rp, x, y } end
end)
local rbg = radarFrame:CreateTexture(nil, "BACKGROUND")
rbg:SetAllPoints(radarFrame)
DezzStreakTheme.Reg(function(t) rbg:SetColorTexture(t.rail[1] * 0.8, t.rail[2] * 0.8, t.rail[3] * 0.8, 0.88) end)
local rbar = radarFrame:CreateTexture(nil, "ARTWORK")
rbar:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 0, 0)
rbar:SetPoint("BOTTOMLEFT", radarFrame, "BOTTOMLEFT", 0, 0)
rbar:SetWidth(3)
DezzStreakTheme.Reg(function(t) rbar:SetColorTexture(t.a[1], t.a[2], t.a[3], 1) end)
local rhead = radarFrame:CreateFontString(nil, "OVERLAY")
ApplyFont(rhead, nil, 10, "OUTLINE")
rhead:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 12, -7)
rhead:SetWidth(RADAR_W - 24)
rhead:SetWordWrap(false)
rhead:SetJustifyH("LEFT")
local rrows = {}
-- Each row has a secure button that targets that player when clicked. Secure buttons can only be changed out of combat,
-- and a frame holding them cannot be hidden or resized in combat, so the buttons live in their own container
-- (radarSecure, never hidden) and everything you see (background, text, + LIST) lives in radarFrame, which stays free to
-- update mid-fight. In combat a row can show a new name before its button can target it; a see-through blocker covers
-- such rows so a click on them never targets the wrong player.
local radarSecure = CreateFrame("Frame", "DezzStreakRadarSecure", UIParent)
radarSecure:SetSize(RADAR_W, 100)
radarSecure:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", 0, 0)
radarSecure:SetFrameStrata("MEDIUM")
radarSecure:SetFrameLevel(radarFrame:GetFrameLevel() + 5)
for i = 1, RADAR_ROWS do
    local b = CreateFrame("Button", "DezzStreakRadarRow" .. i, radarSecure, "SecureActionButtonTemplate")
    b:SetSize(RADAR_W - 16 - 46, 15)
    b:SetPoint("TOPLEFT", radarSecure, "TOPLEFT", 8, -5 - i * 15)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "macro")
    b:EnableMouse(false) -- turned on only while the row holds a name, so an empty list never blocks clicks
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.12)
    local blk = CreateFrame("Frame", nil, radarFrame)
    blk:SetAllPoints(b)
    blk:SetFrameLevel(radarSecure:GetFrameLevel() + 5)
    blk:EnableMouse(true)
    blk:Hide()
    local fs = radarFrame:CreateFontString(nil, "OVERLAY")
    ApplyFont(fs, nil, 11, "OUTLINE")
    fs:SetPoint("LEFT", radarFrame, "TOPLEFT", 12, -12.5 - i * 15)
    fs.blk = blk
    fs:SetWidth(RADAR_W - 24 - 46)
    fs:SetWordWrap(false)
    fs:SetJustifyH("LEFT")
    fs.btn = b
    rrows[i] = fs
    -- "+ LIST": adds that player to the Kill List. Two clicks (arm, then confirm) so it never happens by accident.
    local ab = CreateFrame("Button", nil, radarFrame)
    ab:SetSize(40, 15)
    ab:SetPoint("TOPLEFT", radarFrame, "TOPLEFT", RADAR_W - 8 - 40, -5 - i * 15)
    local abg = ab:CreateTexture(nil, "BACKGROUND")
    abg:SetAllPoints(ab)
    abg:SetColorTexture(1, 1, 1, 0.10)
    local ahl = ab:CreateTexture(nil, "HIGHLIGHT")
    ahl:SetAllPoints(ab)
    ahl:SetColorTexture(1, 1, 1, 0.16)
    local at = ab:CreateFontString(nil, "OVERLAY")
    ApplyFont(at, nil, 9, "OUTLINE")
    at:SetPoint("CENTER", ab, "CENTER", 0, 0)
    ab.fs, ab.bg = at, abg
    ab:Hide()
    fs.add = ab
end
local function AddReset(ab)
    ab.armed = nil
    ab.fs:SetText("+ LIST")
    ab.fs:SetTextColor(0.8, 0.82, 0.88)
    ab.bg:SetColorTexture(1, 1, 1, 0.10)
end
local function KLAvailable() return type(SlashCmdList) == "table" and type(SlashCmdList.NEXIUMKILLLIST) == "function" end
-- Opens the Kill List's own add form (name filled in, with its reason and bounty boxes) for the player you have targeted.
-- That is the same form /kl add opens, so a comment and a bounty are entered exactly as there. The Kill List only fills in
-- the name from your current target, so the row's player has to be the target. Holding Shift adds them at once with no
-- reason or bounty.
local function AddToKillList(full, quick, reason)
    if not KLAvailable() then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r The Kill List addon is not loaded.") return false end
    local f, l = SplitFull(full)
    if quick then
        local r = type(reason) == "string" and reason ~= "" and (" " .. reason:gsub("[%c|]", ""):sub(1, 80)) or ""
        return pcall(SlashCmdList.NEXIUMKILLLIST, ("add %s %s%s"):format(f, l, r))
    end
    local tn
    pcall(function() if UnitExists("target") and UnitIsPlayer("target") then tn = UnitFull("target") end end)
    if tn and Canon(tn) == Canon(full) then
        return pcall(SlashCmdList.NEXIUMKILLLIST, "add")
    end
    Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Click " .. full .. " in the list to target them, then press + LIST again so the Kill List form opens with their name, reason and bounty. (Shift+click adds them right away.)")
    return false
end
-- guilds you hate (comma separated, part of a name is enough, capitals ignored). Set with /dezz hate <guild>.
function DezzStreak_Hated(guild)
    if type(guild) ~= "string" or guild == "" or not (DB and type(DB.hated) == "string") then return nil end
    local g = guild:lower()
    for part in DB.hated:gmatch("[^,]+") do
        part = part:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if part ~= "" and g:find(part, 1, true) then return guild end
    end
    return nil
end
-- No raid markers: the owner had the feature taken out in 1.3.2 ("it does not mark just remove it"). See HANDOFF.md.
for i = 1, RADAR_ROWS do
    local ab = rrows[i].add
    AddReset(ab)
    ab:SetScript("OnClick", function(self)
        local r = self.rec
        if not r or r.listed then return end
        local now = GetTime()
        if self.armed and now < self.armed and now - self.armedAt > 0.3 then
            local done = AddToKillList(r.name, IsShiftKeyDown and IsShiftKeyDown())
            AddReset(self)
            if done then self.rec = nil end
        elseif not self.armed then
            self.armedAt, self.armed = now, now + 3.5
            self.fs:SetText("SURE?")
            self.fs:SetTextColor(1, 0.85, 0.2)
            self.bg:SetColorTexture(1, 0.4, 0.1, 0.45)
        end
    end)
end

local function EnemyLabel()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Horde" then return "ALLIANCE" elseif f == "Alliance" then return "HORDE" end
    return "ENEMY"
end

local function RadarRefresh()
    local list = {}
    local now = GetTime()
    for key, r in pairs(radarSeen) do
        if now - r.t > RADAR_TTL then radarSeen[key] = nil else list[#list + 1] = r end
    end
    for key, r in pairs(radarRemote) do
        if now - r.t > REMOTE_TTL then radarRemote[key] = nil
        elseif not radarSeen[key] then list[#list + 1] = r end
    end
    table.sort(list, function(a, b)
        if (a.listed and 1 or 0) ~= (b.listed and 1 or 0) then return a.listed end
        return a.t > b.t
    end)
    local combat0 = InCombatLockdown and InCombatLockdown()
    if not (DB and DB.enabled and DB.radar and DB.radarPanel) or #list == 0 then
        radarFrame:SetAlpha(0)
        rdrag:EnableMouse(false)
        for i = 1, RADAR_ROWS do rrows[i].add:Hide() rrows[i].blk:Hide() rrows[i]:SetText("") end
        if not combat0 then
            for i = 1, RADAR_ROWS do
                rrows[i].bound = nil
                rrows[i]:SetText("")
                rrows[i].btn:SetAttribute("macrotext", "")
                rrows[i].btn:EnableMouse(false)
            end
        end
        return
    end
    -- the list frame carries protected buttons, so its size and scale cannot change in combat (the game blocks it)
    if not combat0 then radarFrame:SetScale(DB.radarScale or 1) radarSecure:SetScale(DB.radarScale or 1) end
    Fit(rhead, ("" .. DezzStreakTheme.ui.mute .. "%s NEARBY|r  |cffffffff%d|r"):format(EnemyLabel(), #list), RADAR_W - 24, 10, "OUTLINE")
    local combat = combat0
    -- which record goes in which row: out of combat the list order; in combat a row keeps the player its button is
    -- bound to, and newcomers take free rows
    local assigned = {}
    if combat then
        local byKey, used = {}, {}
        for _, r in ipairs(list) do byKey[Canon(r.name)] = r end
        for i = 1, RADAR_ROWS do
            local b = rrows[i].bound
            local r = b and byKey[Canon(b)]
            if r then assigned[i] = r used[r] = true end
        end
        local k = 1
        for _, r in ipairs(list) do
            if not used[r] then
                while k <= RADAR_ROWS and assigned[k] do k = k + 1 end
                if k <= RADAR_ROWS then assigned[k] = r k = k + 1 end
            end
        end
    else
        for i = 1, RADAR_ROWS do assigned[i] = list[i] end
    end
    local lastRow = 0
    for i = 1, RADAR_ROWS do if assigned[i] then lastRow = i end end
    if not combat then radarFrame:SetHeight(14 + 15 * (lastRow + 1)) end
    for i = 1, RADAR_ROWS do
        local fs = rrows[i]
        local r = assigned[i]
        if not combat then
            fs.bound = r and r.name or nil
            local safe = r and type(r.name) == "string" and not r.name:find("[%c|/\\]")
            fs.btn:SetAttribute("macrotext", safe and ("/targetexact " .. r.name) or "")
            fs.btn:EnableMouse(safe and true or false)
        end
        -- a row whose button is not bound to the player shown (only possible mid-fight) is covered
        fs.blk:SetShown(r ~= nil and not (fs.bound and Canon(fs.bound) == Canon(r.name)))
        local ab = fs.add
        if ab.armed and GetTime() > ab.armed then AddReset(ab) end
        if not r or r.listed or not KLAvailable() then
            ab.rec = nil
            AddReset(ab)
            ab:Hide()
        else
            if ab.rec ~= r then AddReset(ab) end
            ab.rec = r
            ab:Show()
        end
        if r then
            local c = RAID_CLASS_COLORS and r.class and RAID_CLASS_COLORS[r.class]
            local nm = c and ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, r.name) or r.name
            local mute = DezzStreakTheme.ui.mute
            local hg = DezzStreak_Hated(r.guild)
            -- one row: [guild you hate] [LIST] name level distance. It shrinks to fit; if 8 point is still too wide the
            -- extras go (zone, then level, LIST, the guild tag), never the name or the distance, and nothing is cut with "...".
            -- The guild tag is its first word ("OLYMPUS"); the banner and the chat line give the whole name.
            local row = {
                { hg and ("|cffff2020" .. Cut((hg:match("%S+") or hg):upper(), 10) .. "|r") or "", 2 },
                { r.listed and (DezzStreakTheme.ui.hot .. "LIST|r") or "", 3 },
                { nm },
            }
            if r.remote then
                local ago = math.max(0, math.floor(now - r.t))
                if r.m and r.x and r.y then
                    if not r.awayT or now - r.awayT > 2 then
                        r.awayT = now
                        local d = DezzStreakRNG.ToSpot(r.m, r.x, r.y)
                        r.away = d and ("est. %d yd"):format(math.floor(d + 0.5)) or nil
                    end
                end
                row[#row + 1] = { r.zone ~= "" and (mute .. r.zone .. "|r") or "", 5 }
                row[#row + 1] = { mute .. (ago < 60 and (ago .. "s") or (math.floor(ago / 60) .. "m")) .. "|r", 1 }
                row[#row + 1] = { r.away and ("|cffffd100" .. r.away .. "|r") or "" }
            else
                row[#row + 1] = { mute .. ((r.level and r.level > 0) and ("L" .. r.level) or "L??") .. "|r", 4 }
                -- "under 28 yd" reads as "<28 yd" here; with no fresh reading the row says "? yd" instead of leaving a gap
                local d = (r.dist and r.distT and now - r.distT < 3) and r.dist or nil
                d = d and d:gsub("^under ", "<"):gsub("^over ", ">")
                row[#row + 1] = { d and ("|cffffd100" .. d .. "|r") or (mute .. "? yd|r") }
            end
            Fit(fs, row, RADAR_W - 24 - 46, 11, "OUTLINE")
        else
            fs:SetText("")
        end
    end
    radarFrame:SetAlpha(1)
    rdrag:EnableMouse(true)
end

local function HateAlert(rec, key)
    local g = DezzStreak_Hated(rec.guild)
    local now = GetTime()
    if not g or rec.remote or now - (radarAlerted["g" .. key] or -100) <= 60 then return end
    radarAlerted["g" .. key] = now
    local bits = {}
    if rec.level and rec.level > 0 then bits[#bits + 1] = KV("LEVEL", rec.level) end
    if rec.dist then bits[#bits + 1] = KV("DISTANCE", rec.dist) end
    ShowBanner(BC(g:upper() .. " SPOTTED"), rec.name, table.concat(bits, "      "), DezzStreakTheme.ui.hotC, 1.4)
    Sound(8959)
    Speak(g .. " spotted")
    if DB.radarChat then
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. DezzStreakTheme.ui.hot .. g:upper() .. " nearby:|r " .. rec.name
            .. ((rec.level and rec.level > 0) and (" (level " .. rec.level .. ")") or "") .. (rec.dist and (", " .. rec.dist) or ""))
    end
end
local function RadarAdd(name, class, level, silent, dist, guild)
    local key = Canon(name)
    if key == "" then return end
    local listed = DezzStreak_ListLookupFast(name) and true or false
    local rec = radarSeen[key]
    local now = GetTime()
    if rec then
        rec.t, rec.class, rec.level, rec.listed = now, class or rec.class, level or rec.level, listed
        if dist then rec.dist, rec.distT = dist, now end
        if guild then rec.guild = guild end
        if not silent then HateAlert(rec, key) end
        return
    end
    radarSeen[key] = { name = name, class = class, level = level, t = now, listed = listed, dist = dist, distT = dist and now or nil, guild = guild }
    if not silent then HateAlert(radarSeen[key], key) end
    if silent or (DB.radarListOnly and not listed) then return end
    -- a Kill List target gets the full treatment: banner, flash, voice and sound (once a minute per player)
    if listed and DB.radarSpecial then
        local e = ListLookup(name)
        if now - (radarAlerted[key] or -100) > 60 then
            radarAlerted[key] = now
            local bits = {}
            if e and (e.b or 0) > 0 then bits[#bits + 1] = KV("BOUNTY", Gold(e.b)) end
            if e and e.r and e.r ~= "" then bits[#bits + 1] = KV("REASON", e.r) end
            if level and level > 0 then bits[#bits + 1] = KV("LEVEL", level) end
            if dist then bits[#bits + 1] = KV("DISTANCE", dist) end
            ShowBanner(BC("KILL LIST TARGET SPOTTED"), name, table.concat(bits, "      "), DezzStreakTheme.ui.hotC, 1.4)
            Sound(8959)
            Speak("Kill list target spotted")
            if DB.radarChat and not DB.radarPaused then
                Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. DezzStreakTheme.ui.hot .. "Kill List target nearby:|r " .. name
                    .. ((level and level > 0) and (" (level " .. level .. ")") or "") .. (dist and (", " .. dist) or ""))
            end
            return
        end
    end
    if DB.radarChat and not DB.radarPaused then
        local who = name .. ((level and level > 0) and (" (level " .. level .. ")") or "") .. (dist and (", " .. dist) or "")
        Out(listed and ("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. DezzStreakTheme.ui.hot .. "Kill List target nearby:|r " .. who)
            or ("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. EnemyLabel():sub(1, 1) .. EnemyLabel():sub(2):lower() .. " nearby: " .. who))
    end
    if DB.radarSound and (listed or (not DB.radarPaused and now - radarAlertT > 3)) then
        radarAlertT = now
        Sound(8959)
    end
end

-- Reads one unit the way the Kill List does: every call on its own, and a value the game marks secret counts as "unknown",
-- never as an error. Returns the name, class, level and the reason a unit was refused (used by /dezz scan).
local function Plain(v)
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, v)
        if not ok or sec then return nil end
    end
    return v
end
local function PTrue(fn, ...)
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    v = Plain(v)
    return v == true or v == 1
end
-- Distance to a unit. The game gives addons no exact distance to an enemy player, so this asks it the way the Forever
-- range addons do: "is this unit within N yards" using items whose use range is known (5 8 10 15 20 25 30 35 40 45 60 80).
-- The first one that says yes gives the band (10-15 yd). An exact number is used when the game ever supplies one.
-- Sightings reported by guildmates are measured on the map instead (how far you are from where they were seen).
DezzStreakRNG = { bad = {}, ok = {}, items = {
    -- {yards, item id}. Several items per distance, because this client only knows its own era's items: the first one of a
    -- distance that answers is used. The era list is the one LibRangeCheck uses for Classic Era / Forever.
    { 5, 8149 }, { 5, 16308 }, { 5, 17117 }, { 5, 22432 }, { 5, 37727 }, { 6, 63427 }, { 8, 34368 },
    { 10, 9606 }, { 10, 10699 }, { 10, 17626 }, { 10, 32321 }, { 15, 4559 }, { 15, 33069 },
    { 20, 10645 }, { 20, 4388 }, { 20, 13892 }, { 20, 1191 }, { 25, 13289 }, { 25, 24268 },
    { 30, 835 }, { 30, 5079 }, { 30, 2091 }, { 30, 10720 }, { 35, 18904 }, { 35, 1399 }, { 35, 1402 }, { 35, 24269 },
    { 40, 4945 }, { 40, 8348 }, { 40, 28767 }, { 45, 221316 }, { 45, 23836 }, { 50, 116139 }, { 60, 32825 }, { 70, 41265 },
    { 80, 35278 }, { 100, 23715 }, { 100, 23718 }, { 100, 33119 } },
    spells = {}, spellsT = -100, warmT = -100 }
do
    local R = DezzStreakRNG
    local function plain(v)
        if issecretvalue then
            local ok, sec = pcall(issecretvalue, v)
            if not ok or sec then return nil end
        end
        return v
    end
    -- true, false, or nil when the game can't say (bad item, unit not checkable, restricted)
    function R.InRange(id, unit)
        local fn = (C_Item and C_Item.IsItemInRange) or IsItemInRange
        if not fn then return nil end
        local ok, v = pcall(fn, id, unit)
        if not ok then return nil end
        v = plain(v)
        if v == true or v == 1 then return true end
        if v == false or v == 0 then return false end
        return nil
    end
    -- an item the game has not loaded yet answers nil to every range check; ask for them all so the longer checks work
    function R.Warm()
        R.warmT = GetTime()
        R.firstWarm = R.firstWarm or R.warmT
        local req = C_Item and C_Item.RequestLoadItemDataByID
        for _, it in ipairs(R.items) do
            if req then pcall(req, it[2]) end
            if GetItemInfo then pcall(GetItemInfo, it[2]) end
        end
    end
    -- the player's own harmful spells, one per distinct range: they answer in combat too, and give 30 / 35 / 40 yd steps for some classes
    function R.Spells()
        local now = GetTime()
        if now - R.spellsT < 30 then return R.spells end
        R.spellsT = now
        local list, found = {}, {}
        local SB, CS = C_SpellBook, C_Spell
        if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo and CS and CS.GetSpellInfo then
            local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
            local stype = (Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell) or 1
            local okN, lines = pcall(SB.GetNumSpellBookSkillLines)
            if okN and type(lines) == "number" then
                for i = 1, math.min(lines, 20) do
                    local okL, line = pcall(SB.GetSpellBookSkillLineInfo, i)
                    if okL and type(line) == "table" and type(line.itemIndexOffset) == "number" and type(line.numSpellBookItems) == "number" then
                        for slot = line.itemIndexOffset + 1, line.itemIndexOffset + math.min(line.numSpellBookItems, 200) do
                            local okI, item = pcall(SB.GetSpellBookItemInfo, slot, bank)
                            if okI and type(item) == "table" and item.itemType == stype and not item.isPassive and not item.isOffSpec and type(item.spellID) == "number" then
                                local okS, info = pcall(CS.GetSpellInfo, item.spellID)
                                if okS and type(info) == "table" then
                                    local maxR, minR = plain(info.maxRange), plain(info.minRange)
                                    local harm = true
                                    if CS.IsSpellHarmful then
                                        local okH, h = pcall(CS.IsSpellHarmful, item.spellID)
                                        harm = okH and plain(h) == true
                                    end
                                    if harm and type(maxR) == "number" and maxR >= 5 and maxR <= 100 and not (type(minR) == "number" and minR > 0) then
                                        local r = math.floor(maxR + 0.5)
                                        if not found[r] then found[r] = item.spellID end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        for r, id in pairs(found) do list[#list + 1] = { r, id } end
        R.spells = list
        return list
    end
    -- lo, hi (hi nil = beyond the last check), or nil when no check works. Every check narrows the band: the largest
    -- range that says "out" is the low end, the smallest that says "in" is the high end.
    function R.Band(unit)
        if GetTime() - R.warmT > 20 then R.Warm() end
        local lo, hi, any = 0, nil, false
        local function feed(r, range)
            if r == nil then return end
            any = true
            if r then if not hi or range < hi then hi = range end
            elseif range > lo then lo = range end
        end
        local okS, sp = pcall(R.Spells)
        if okS and sp then
            local CS = C_Spell
            local fn = (CS and CS.IsSpellInRange) or IsSpellInRange
            for _, s in ipairs(sp) do
                if fn then
                    local ok, v = pcall(fn, s[2], unit)
                    if ok then
                        v = plain(v)
                        if v == true or v == 1 then feed(true, s[1]) elseif v == false or v == 0 then feed(false, s[1]) end
                    end
                end
            end
        end
        local done = {}
        for _, it in ipairs(R.items) do
            if not done[it[1]] and not R.bad[it[2]] and (not hi or it[1] < hi) and it[1] > lo then
                local r = R.InRange(it[2], unit)
                if r ~= nil then done[it[1]] = true feed(r, it[1]) end
            end
        end
        if not any then return nil end
        if hi and lo >= hi then lo = 0 end -- contradicting checks: trust the inner one
        return lo, hi
    end
    -- one line per kind of check, for /dezz range and the one-time report when a distance stays wide
    function R.Report(unit)
        local out = {}
        local bits, seen = {}, {}
        for _, it in ipairs(R.items) do
            local r = R.InRange(it[2], unit)
            if r ~= nil and not seen[it[1]] then
                seen[it[1]] = true
                bits[#bits + 1] = it[1] .. "=" .. (r and "yes" or "no")
            end
        end
        local miss = {}
        for _, it in ipairs(R.items) do
            if not seen[it[1]] and not miss[#miss] or (not seen[it[1]] and miss[#miss] ~= it[1]) then miss[#miss + 1] = it[1] end
        end
        out[#out + 1] = "items that answer: " .. (#bits > 0 and table.concat(bits, " ") or "none")
        out[#out + 1] = "no item answers for: " .. (#miss > 0 and table.concat(miss, " ") or "-") .. " yd"
        local sb = {}
        local okS, sp = pcall(R.Spells)
        if okS and sp then
            local fn = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
            for _, s2 in ipairs(sp) do
                local ok, v = pcall(fn, s2[2], unit)
                v = ok and plain(v) or nil
                sb[#sb + 1] = s2[1] .. "=" .. ((v == true or v == 1) and "yes" or ((v == false or v == 0) and "no" or "none"))
            end
        end
        out[#out + 1] = "spells: " .. (#sb > 0 and table.concat(sb, " ") or "no ranged harmful spells found")
        local pos = "no"
        if UnitPosition then
            local ok, y, x = pcall(UnitPosition, unit)
            if ok and plain(y) and plain(x) and (y ~= 0 or x ~= 0) then pos = "yes" end
        end
        out[#out + 1] = "interact: " .. tostring(CheckInteractDistance and select(2, pcall(CheckInteractDistance, unit, 4))) .. "   unit position: " .. pos
        return out
    end
    function R.Exact(unit)
        -- the position of the unit, when the game gives it
        if UnitPosition then
            local ok, y1, x1 = pcall(UnitPosition, "player")
            local ok2, y2, x2 = pcall(UnitPosition, unit)
            y1, x1, y2, x2 = plain(y1), plain(x1), plain(y2), plain(x2)
            if ok and ok2 and type(y1) == "number" and type(x1) == "number" and type(y2) == "number" and type(x2) == "number"
                and (y2 ~= 0 or x2 ~= 0) and (y1 ~= 0 or x1 ~= 0) then
                local d = math.sqrt((y1 - y2) ^ 2 + (x1 - x2) ^ 2)
                if d < 500 then return d end
            end
        end
        if not UnitDistanceSquared then return nil end
        local ok, d2, can = pcall(UnitDistanceSquared, unit)
        if not ok then return nil end
        d2, can = plain(d2), plain(can)
        if type(d2) == "number" and d2 > 0 and can ~= false then return math.sqrt(d2) end
        return nil
    end
    -- text such as "23 yd", "10-15 yd", ">80 yd", or nil
    function R.Text(unit)
        local d = R.Exact(unit)
        if d then return ("%d yd"):format(math.floor(d + 0.5)) end
        local lo, hi = R.Band(unit)
        if lo == nil then
            -- the item checks gave nothing: fall back to the game's interact distances (inspect/follow ~28, trade ~11, duel ~10)
            if CheckInteractDistance then
                local function near(i)
                    local ok, v = pcall(CheckInteractDistance, unit, i)
                    v = ok and plain(v) or nil
                    if v == true or v == 1 then return true end
                    if v == false or v == 0 then return false end
                    return nil
                end
                local d3, d2, d1 = near(3), near(2), near(1)
                if d3 then return "under 10 yd" end
                if d2 then return "under 11 yd" end
                if d1 then return "under 28 yd" end
                if d1 == false then return "over 28 yd" end
            end
            return nil
        end
        if hi == nil then return (">%d yd"):format(lo) end
        if lo == 0 then return ("under %d yd"):format(hi) end
        return ("%d-%d yd"):format(lo, hi)
    end
    -- yards from you to a map spot (map id, x and y as 0-100), or nil when it can't be worked out
    function R.ToSpot(m, x, y)
        if not (m and x and y and C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetBestMapForUnit and CreateVector2D) then return nil end
        local ok, d = pcall(function()
            local my = C_Map.GetBestMapForUnit("player")
            if not my then return nil end
            local pp = C_Map.GetPlayerMapPosition(my, "player")
            if not pp then return nil end
            local px, py = pp:GetXY()
            local c1, w1 = C_Map.GetWorldPosFromMapPos(my, CreateVector2D(px, py))
            local c2, w2 = C_Map.GetWorldPosFromMapPos(m, CreateVector2D(x / 100, y / 100))
            if not (c1 and c2 and w1 and w2) or c1 ~= c2 then return nil end
            local dx, dy = w1.x - w2.x, w1.y - w2.y
            return math.sqrt(dx * dx + dy * dy)
        end)
        if ok and type(d) == "number" and not (issecretvalue and issecretvalue(d)) then return d end
        return nil
    end
end
local function MyFaction()
    local ok, f = pcall(UnitFactionGroup, "player")
    return ok and Plain(f) or nil
end
local function ReadUnit(unit)
    if not PTrue(UnitExists, unit) then return nil, "no unit" end
    if not PTrue(UnitIsPlayer, unit) then return nil, "not a player" end
    if PTrue(UnitIsUnit, unit, "player") then return nil, "you" end
    if PTrue(UnitIsDeadOrGhost, unit) then return nil, "dead" end
    local name = UnitFull(unit)
    if type(name) ~= "string" or Plain(name) == nil or name == "" then return nil, "name hidden by the game" end
    -- the other faction counts, flagged for PvP or not
    local hostile, why
    local okf, f = pcall(UnitFactionGroup, unit)
    f = okf and Plain(f) or nil
    local mine = MyFaction()
    if f and mine and f ~= mine and (f == "Alliance" or f == "Horde") then hostile, why = true, "other faction" end
    -- someone of your own faction can be attackable too (a duel opponent): only trust "hostile" when the faction is unknown
    local sameFaction = f and mine and f == mine
    if not hostile and not sameFaction and (PTrue(UnitCanAttack, "player", unit) or PTrue(UnitIsEnemy, "player", unit)) then hostile, why = true, "hostile" end
    local listed = DezzStreak_ListLookupFast(name) ~= nil
    if not hostile and not listed then return nil, "friendly or neutral" end
    local okc, _, class = pcall(UnitClass, unit)
    local okl, lvl = pcall(UnitLevel, unit)
    local okg, gname = pcall(GetGuildInfo, unit)
    gname = okg and Plain(gname) or nil
    if type(gname) ~= "string" or gname == "" then gname = nil end
    return name, (okc and Plain(class) or nil), (okl and Plain(lvl) or nil), why or "Kill List", gname
end
local function RadarConsider(unit)
    if not (DB and DB.enabled and DB.radar) then return end
    local name, class, level, _, guild = ReadUnit(unit)
    if not name then return end
    local dist = DezzStreakRNG.Text(unit) -- every enemy gets a distance, not only Kill List players
    local RR = DezzStreakRNG
    if dist and dist:sub(1, 1) == ">" and (RR.reports or 0) < 2 and GetTime() - (RR.firstWarm or GetTime()) > 40
        and GetTime() - (RR.reportT or -100) > 90 and not InCombatLockdown() then
        RR.reports, RR.reportT = (RR.reports or 0) + 1, GetTime()
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r distance stayed wide (" .. dist .. "). What the game answered for " .. name .. ":")
        for _, line in ipairs(DezzStreakRNG.Report(unit)) do Out("  " .. line) end
    end
    RadarAdd(name, class, level, nil, dist, guild)
end

-- Kill List players reported by guildmates. Nexium's Kill List shares sightings over the guild channel and files them
-- on each entry (st = when, sz = zone, sb = who saw them, sm/sx/sy = map and spot). That is how it knows about
-- a listed player who is far outside nameplate range. This only reads those fields; it never writes them.
local function RadarPoll()
    local nk = _G.NexiumKillListDB
    if not (DB and DB.klOn and type(nk) == "table" and type(nk.lists) == "table") then return end
    local now = GetServerTime and GetServerTime() or time()
    local me = Canon(UnitFull("player") or "")
    for _, l in pairs(nk.lists) do
        if type(l) == "table" and type(l.entries) == "table" then
            for _, e in pairs(l.entries) do
                if type(e) == "table" and not e.d and type(e.st) == "number" and e.st > 0 then
                    local key = Canon((e.f or "") .. (e.l or ""))
                    local prev = remoteSt[key]
                    if prev == nil then
                        remoteSt[key] = e.st -- first look: remember it without alerting
                    elseif e.st > prev then
                        remoteSt[key] = e.st
                        local by = tostring(e.sb or "")
                        if remoteReady and now - e.st < REMOTE_TTL and Canon(by) ~= me and not radarSeen[key] then
                            local name = (e.f or "?") .. ((e.l and e.l ~= "") and (" " .. e.l) or "")
                            local rec = { name = name, class = e.c, level = e.lv, t = GetTime() - math.max(0, now - e.st), listed = true, remote = true,
                                zone = tostring(e.sz or ""), by = by, m = e.sm, x = e.sx, y = e.sy }
                            radarRemote[key] = rec
                            -- the once-a-minute stamp is on GetTime(), the clock RadarAdd reads it with (now is the server's)
                            if DB.radarSpecial and GetTime() - (radarAlerted[key] or -1000) > 60 then
                                radarAlerted[key] = GetTime()
                                local bits = {}
                                if rec.zone ~= "" then bits[#bits + 1] = KV("ZONE", rec.zone) end
                                if by ~= "" then bits[#bits + 1] = KV("SEEN BY", by) end
                                if (e.b or 0) > 0 then bits[#bits + 1] = KV("BOUNTY", Gold(e.b)) end
                                ShowBanner(BC("KILL LIST TARGET REPORTED"), name, table.concat(bits, "      "), DezzStreakTheme.ui.hotC, 1.2)
                                Sound(8959)
                                Speak("Kill list target reported")
                            end
                            if DB.radarChat and not DB.radarPaused then
                                Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. DezzStreakTheme.ui.hot .. "Kill List target reported:|r " .. name
                                    .. (rec.zone ~= "" and (" in " .. rec.zone) or "") .. (by ~= "" and (" (seen by " .. by .. ")") or ""))
                            end
                        end
                    end
                end
            end
        end
    end
    remoteReady = true
end

local radarTick, pollT = 0, 0
local function RadarTick(el)
    radarTick = radarTick + el
    pollT = pollT + el
    if radarTick < 0.5 then return end
    radarTick = 0
    if not (DB and DB.enabled and DB.radar) then
        if next(radarSeen) or next(radarRemote) then radarSeen, radarRemote = {}, {} end
        RadarRefresh()
        return
    end
    -- only the nameplates that exist right now, instead of asking the game about all 40 slots every half second
    local plates = C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
    if plates then
        for _, pl in ipairs(plates) do
            local tok = pl.namePlateUnitToken
            if tok then RadarConsider(tok) end
        end
    else
        for n = 1, 40 do RadarConsider("nameplate" .. n) end
    end
    RadarConsider("target") RadarConsider("mouseover") RadarConsider("focus")
    RadarConsider("softenemy") RadarConsider("targettarget") RadarConsider("focustarget") RadarConsider("mouseovertarget")
    -- what your groupmates are targeting reaches people outside your own view
    if IsInRaid and IsInRaid() then
        for n = 1, 40 do RadarConsider("raid" .. n .. "target") end
    elseif IsInGroup and IsInGroup() then
        for n = 1, 4 do RadarConsider("party" .. n .. "target") end
    end
    if pollT >= 2 then pollT = 0 pcall(RadarPoll) end
    RadarRefresh()
end
radarFrame:SetScript("OnUpdate", function(_, el) RadarTick(el) end)
-- an arrow around the middle of the screen that points toward your enemy target when it is off to the side.
-- The game gives addons no map position for enemies, so this follows the target's nameplate: it only knows
-- the way when that nameplate exists (the enemy is close enough to be drawn and nameplates are on).
local ptrFrame = CreateFrame("Frame", "DezzStreakPointer", UIParent)
ptrFrame:SetSize(64, 64)
ptrFrame:SetFrameStrata("HIGH")
ptrFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
ptrFrame:Hide()
local ptrTex = ptrFrame:CreateTexture(nil, "ARTWORK")
ptrTex:SetAllPoints(ptrFrame)
ptrTex:SetTexture("Interface\\Minimap\\ROTATING-MINIMAPARROW")
ptrTex:SetVertexColor(1, 0.25, 0.25, 1)
local ptrName = ptrFrame:CreateFontString(nil, "OVERLAY")
ApplyFont(ptrName, nil, 12, "OUTLINE")
ptrName:SetPoint("TOP", ptrFrame, "BOTTOM", 0, -2)
ptrName:SetWidth(200)
ptrName:SetWordWrap(false)
local ptrTick = 0
local ptrPreviewUntil = 0
-- "Move arrow": a handle at the center of the arrow's ring. Drag it and the arrow circles around its new spot.
local ptrHandle = CreateFrame("Frame", "DezzStreakArrowHandle", UIParent)
ptrHandle:SetSize(44, 44)
ptrHandle:SetFrameStrata("DIALOG")
ptrHandle:SetMovable(true)
ptrHandle:SetClampedToScreen(true)
ptrHandle:EnableMouse(true)
ptrHandle:RegisterForDrag("LeftButton")
ptrHandle:Hide()
local hBg = ptrHandle:CreateTexture(nil, "BACKGROUND")
hBg:SetAllPoints(ptrHandle)
hBg:SetColorTexture(1, 1, 1, 0.18)
local hLab = ptrHandle:CreateFontString(nil, "OVERLAY")
hLab:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
hLab:SetPoint("CENTER")
hLab:SetText("DRAG")
local function PlaceHandle()
    ptrHandle:ClearAllPoints()
    ptrHandle:SetPoint("CENTER", UIParent, "CENTER", DB and DB.ptrX or 0, DB and DB.ptrY or 0)
end
ptrHandle:SetScript("OnDragStart", function(self) self:StartMoving() end)
ptrHandle:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local cx, cy = self:GetCenter()
    local ux, uy = UIParent:GetCenter()
    local sc = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
    DB.ptrX, DB.ptrY = math.floor((cx - ux) * sc + 0.5), math.floor((cy - uy) * sc + 0.5)
    PlaceHandle()
end)
local function SetArrowMove(on)
    if on then PlaceHandle() ptrHandle:Show() ptrPreviewUntil = GetTime() + 3600
    else ptrHandle:Hide() ptrPreviewUntil = 0 end
end
local ptrDriver = CreateFrame("Frame")
ptrDriver:SetScript("OnUpdate", function(_, el)
    ptrTick = ptrTick + el
    if ptrTick < 0.05 then return end
    ptrTick = 0
    -- nothing to point at: skip the work (and the closures below) entirely
    if not (DB and DB.enabled and DB.pointer) and GetTime() >= ptrPreviewUntil then
        if ptrFrame:IsShown() then ptrFrame:Hide() end
        return
    end
    if DB and GetTime() < ptrPreviewUntil then
        ptrFrame:SetSize(DB.ptrSize, DB.ptrSize)
        ptrFrame:SetAlpha(DB.ptrAlpha)
        local c = (DB.ptrColor or 0) > 0 and PALETTE[DB.ptrColor] or DezzStreakTheme.cur.a
        ptrTex:SetVertexColor(c[1], c[2], c[3], 1)
        ptrTex:SetRotation(-1.0)
        ptrFrame:ClearAllPoints()
        ptrFrame:SetPoint("CENTER", UIParent, "CENTER", (DB.ptrX or 0) + math.sin(1.0) * DB.ptrRing, (DB.ptrY or 0) + math.cos(1.0) * DB.ptrRing)
        ptrName:SetShown(DB.ptrLabel)
        Fit(ptrName, "Preview", 200, 12, "OUTLINE")
        ptrFrame:Show()
        return
    end
    local liveTarget = false
    local ok, res = pcall(function()
        if not (DB and DB.enabled and DB.pointer) then return nil end
        local tname = ReadUnit("target") -- an enemy-faction player (flagged or not), or a Kill List player
        if not tname then return nil end
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target")
        if not plate then return nil end
        local cx, cy = plate:GetCenter()
        if not cx then return nil end
        liveTarget = true
        local k = plate:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local W, H = UIParent:GetWidth(), UIParent:GetHeight()
        local dx, dy = cx * k - W / 2, cy * k - H / 2
        -- close to the middle of the screen: you are already looking at them
        if DB.ptrHideNear ~= false and math.abs(dx) < W * 0.22 and math.abs(dy) < H * 0.22 then return nil end
        local nm = tname
        return { dx, dy, nm, nm and ListLookup(nm) and true or false }
    end)
    -- no live target to follow: aim at the newest spot a guildmate reported for a Kill List player, using your own
    -- map position and facing (the map spot is where the reporter stood when they saw the player)
    if ok and not res and not liveTarget and DB and DB.enabled and DB.pointer then
        local ok3, r3 = pcall(function()
            local best
            for key, r in pairs(radarRemote) do
                if GetTime() - r.t <= REMOTE_TTL and r.m and r.x and r.y and (not best or r.t > best.t) then best = r end
            end
            if not best then return nil end
            local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            if not map or map ~= best.m then return nil end
            local pos = C_Map.GetPlayerMapPosition(map, "player")
            local px, py = pos:GetXY()
            local facing = GetPlayerFacing and GetPlayerFacing()
            if not px or not facing then return nil end
            local wid, hei = 0, 0
            if C_Map.GetMapWorldSize then wid, hei = C_Map.GetMapWorldSize(map) end
            if not wid or wid <= 0 or not hei or hei <= 0 then wid, hei = 1500, 1000 end
            local dx, dy = (best.x / 100 - px) * wid, (best.y / 100 - py) * hei
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist < 30 then return nil end -- close enough that they should be in view
            local theta = (math.atan2 or math.atan)(dx, -dy) -- clockwise from north
            return { 0, 0, best.name, true, ang = theta + facing, dist = dist }
        end)
        if ok3 then res = r3 end
    end
    if not ok or not res then ptrFrame:Hide() return end
    local dx, dy = res[1], res[2]
    local ang = res.ang or (math.atan2 or math.atan)(dx, dy) -- 0 is straight up, positive to the right
    ptrTex:SetRotation(-ang)
    local pc = DB.ptrColor or 0
    if pc > 0 and PALETTE[pc] then ptrTex:SetVertexColor(PALETTE[pc][1], PALETTE[pc][2], PALETTE[pc][3], 1)
    else
        local c = res[4] and DezzStreakTheme.ui.hotC or DezzStreakTheme.cur.a
        ptrTex:SetVertexColor(c[1], c[2], c[3], 1)
    end
    ptrFrame:SetSize(DB.ptrSize, DB.ptrSize)
    ptrFrame:SetAlpha(DB.ptrAlpha)
    ptrName:SetShown(DB.ptrLabel)
    ptrFrame:ClearAllPoints()
    ptrFrame:SetPoint("CENTER", UIParent, "CENTER", (DB.ptrX or 0) + math.sin(ang) * DB.ptrRing, (DB.ptrY or 0) + math.cos(ang) * DB.ptrRing)
    Fit(ptrName, (res[4] and "" .. DezzStreakTheme.ui.hot .. "KILL LIST|r  " or "") .. (res[3] or "") .. (res.dist and ("  " .. math.floor(res.dist + 0.5) .. "y") or ""), 200, 12, "OUTLINE")
    ptrFrame:Show()
end)

-- Kills. The combat log is closed to addons on WoW: Forever (registering COMBAT_LOG_EVENT_UNFILTERED is forbidden), but
-- the client sends PARTY_KILL(attackerGUID, targetGUID) as a normal event when you (or your pet) land a killing blow,
-- whether or not it gives honor. That, plus the honor message (which also names kills a groupmate got you credit for),
-- is how kills are counted. Nothing is guessed from health bars or targets.
local partySeen, partyCounted = 0, 0
local function NameFromGUID(guid)
    -- a unit we can see right now with that GUID gives the full "First Last" name
    local units = { "target", "focus", "mouseover" }
    for n = 1, 40 do units[#units + 1] = "nameplate" .. n end
    for _, u in ipairs(units) do
        local ok, g = pcall(UnitGUID, u)
        if ok and not (issecretvalue and issecretvalue(g)) and g == guid then
            local nm = UnitFull(u)
            if type(nm) == "string" and Plain(nm) ~= nil and nm ~= "" then return nm end
        end
    end
    if GetPlayerInfoByGUID then
        local ok, _, _, _, _, _, name, realm = pcall(GetPlayerInfoByGUID, guid)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
end
local function OnPartyKill(attacker, target)
    if not (DB and DB.enabled) then return end
    partySeen = partySeen + 1
    if issecretvalue and (issecretvalue(attacker) or issecretvalue(target)) then
        if DB.debug then Out("|cffffd100DezzStreak debug:|r PARTY_KILL arrived but its GUIDs are secret, so it cannot be read") end
        return
    end
    if type(attacker) ~= "string" or type(target) ~= "string" then return end
    local me, pet = UnitGUID("player"), UnitGUID("pet")
    if DB.debug then Out(("|cffffd100DezzStreak debug:|r PARTY_KILL attacker %s target %s (you are %s)"):format(attacker, target, tostring(me))) end
    if attacker ~= me and not (pet and attacker == pet) then return end
    -- creatures do not count: ask the game, fall back to the "Player-" prefix every GUID format has used
    local isP
    if C_PlayerInfo and C_PlayerInfo.GUIDIsPlayer then
        local ok, r = pcall(C_PlayerInfo.GUIDIsPlayer, target)
        if ok and Plain(r) ~= nil then isP = r end
    end
    if isP == nil then isP = target:find("^Player") ~= nil end
    if not isP then return end
    local name = NameFromGUID(target)
    if name then name = name:match("^(.-)%-") or name end -- same as the honor message path: no realm suffix
    if name == "" then name = nil end
    -- not knowing who it was is not "no kill": it still counts, as "someone"
    if not name and DB.debug then Out("|cffffd100DezzStreak debug:|r PARTY_KILL of a player whose name could not be found; counted without a name") end
    local t0 = GetTime()
    -- dead as the blow lands (your DoT or pet finished them after you fell). Read now, not when the kill is counted: the
    -- honor wait is 2 seconds, long enough to be brought back up
    local dead = UnitIsDeadOrGhost and PTrue(UnitIsDeadOrGhost, "player") and not (UnitIsFeignDeath and PTrue(UnitIsFeignDeath, "player"))
    local function count()
        partyCounted = partyCounted + 1
        -- "late": you died after the blow (the honor wait), or you were dead when it landed
        RegisterKill(name, target, nil, nil, lastDeath >= t0 or dead or false)
    end
    if DB.noHonorKills then count()
    else
        -- "also count kills that give no honor" is off: only count it if an honor message names the player
        -- (with no name to match, any honor message in the same moments confirms it)
        C_Timer.After(2, function()
            local at = name and honorAt[Canon(name)]
            if not name then for _, h in pairs(honorAt) do if not at or h > at then at = h end end end
            if (at or -100) >= t0 - 3 then count() end
        end)
    end
end

-- kills as shown in lists: your own count per player, raised to the Kill List addon's count when that is higher
-- (its count is shared across the guild and also covers kills from before DezzStreak was installed; marked with *)
local function KillRows()
    local rows, byKey = {}, {}
    for key, r in pairs(DB.victims or {}) do
        local row = { name = r.name or key, n = r.n or 0, place = r.place, x = r.x, y = r.y }
        rows[#rows + 1] = row
        byKey[key] = row
    end
    local nk = _G.NexiumKillListDB
    if type(nk) == "table" and type(nk.lists) == "table" then
        for _, l in pairs(nk.lists) do
            if type(l) == "table" and type(l.entries) == "table" then
                for _, e in pairs(l.entries) do
                    if type(e) == "table" and not e.d and type(e.kc) == "number" and e.kc > 0 and type(e.f) == "string" then
                        local nm = e.f .. ((type(e.l) == "string" and e.l ~= "") and (" " .. e.l) or "")
                        local key = Canon(nm)
                        local row = byKey[key]
                        if not row then
                            row = { name = nm, n = 0 }
                            rows[#rows + 1] = row
                            byKey[key] = row
                        end
                        if e.kc > row.n then row.n, row.star = e.kc, true end
                    end
                end
            end
        end
    end
    table.sort(rows, function(a, b) if a.n ~= b.n then return a.n > b.n end return (a.name or "") < (b.name or "") end)
    return rows
end

---------------------------------------------------------------- who killed you
-- On death the game keeps a "death recap": the last few things that damaged you, each with its source. Only players count here:
-- the player who landed the last blow is the killer, and any other player in the recap is an assist. A mob, a guard or
-- the environment is skipped. If the game hides the names or the recap is empty, nothing is recorded (it never guesses).
local function FullFromSeen(first)
    local f = Canon(first)
    if f == "" then return first end
    local found, count = nil, 0
    local function look(tbl)
        for _, r in pairs(tbl or {}) do
            local nm = type(r) == "table" and r.name or ""
            local a = type(nm) == "string" and nm:match("^(%S+)%s+")
            if a and Canon(a) == f and (not found or Canon(found) ~= Canon(nm)) then found, count = nm, count + 1 end
        end
    end
    look(radarSeen)
    look(DB.victims)
    if count == 1 then return found end -- two different players with that first name: the killer is not guessed
    return first
end
local function IsPlayerGUID(g)
    if type(g) ~= "string" or Plain(g) == nil then return false end
    if C_PlayerInfo and C_PlayerInfo.GUIDIsPlayer then
        local ok, r = pcall(C_PlayerInfo.GUIDIsPlayer, g)
        if ok and Plain(r) ~= nil then return r and true or false end
    end
    return g:find("^Player") ~= nil
end
RecordKiller = function(tries, where)
    if not (DB and DB.enabled) then return end
    tries = tries or 1
    local CR = C_DeathRecap
    if not (CR and CR.GetRecapEvents) then
        if DB.debug then Out("|cffffd100DezzStreak debug:|r the game has no death recap here, so who killed you cannot be read") end
        return
    end
    local ok, evs = pcall(CR.GetRecapEvents)
    if not ok or type(evs) ~= "table" or #evs == 0 then
        if tries < 4 then C_Timer.After(1.5, function() RecordKiller(tries + 1, where) end)
        elseif DB.debug then Out("|cffffd100DezzStreak debug:|r the death recap was empty") end
        return
    end
    local me = UnitGUID("player")
    local list = {}
    for i, e in ipairs(evs) do
        if type(e) == "table" then list[#list + 1] = { e = e, i = i } end
    end
    -- newest event first: by timestamp when every event has one, otherwise the order the game gave
    local allT = true
    for _, x in ipairs(list) do if type(x.e.timestamp) ~= "number" or Plain(x.e.timestamp) == nil then allT = false end end
    if allT then table.sort(list, function(a, b) if a.e.timestamp ~= b.e.timestamp then return a.e.timestamp > b.e.timestamp end return a.i > b.i end) end
    local killer, assists, seen = nil, {}, {}
    local lastIsPlayer
    for n, x in ipairs(list) do
        local e = x.e
        local g = e.sourceGUID
        if IsPlayerGUID(g) and g ~= me then
            local nm = e.sourceName
            if type(nm) ~= "string" or Plain(nm) == nil or nm == "" then nm = NameFromGUID(g) end
            if type(nm) == "string" and nm ~= "" then
                nm = nm:match("^(.-)%-") or nm
                if not nm:find("%s") then nm = FullFromSeen(nm) end
                local key = Canon(nm)
                if n == 1 then lastIsPlayer = true end
                if not seen[key] then
                    seen[key] = true
                    if not killer then killer = nm else assists[#assists + 1] = nm end
                end
            end
        end
    end
    if not killer then
        if DB.debug then Out(("|cffffd100DezzStreak debug:|r %d recap events, none from a player you can name (mob, environment, or names hidden)"):format(#list)) end
        return
    end
    local now = GetServerTime and GetServerTime() or time()
    local function bump(name, field)
        local key = Canon(name)
        local r = DB.killedBy[key]
        if not r then r = { name = name, n = 0, a = 0, t = 0 } DB.killedBy[key] = r end
        r.name = name
        r[field] = (r[field] or 0) + 1
        r.t = now
        return r
    end
    local r = bump(killer, "n")
    for _, nm in ipairs(assists) do bump(nm, "a") end
    if where then
        r.place, r.x, r.y = where.label, where.x, where.y
        Tally(DB.deathPlaces, where)
    end
    DB.deathsToPlayers = (DB.deathsToPlayers or 0) + 1
    CharTally("d")
    Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Killed by |cffffffff%s|r%s%s."):format(killer, r.n >= 2 and (" (x" .. r.n .. ")") or "",
        #assists > 0 and (", with help from " .. table.concat(assists, ", ")) or "")
        .. (where and ("  |cff9a9aa8" .. WhereText(where) .. "|r") or ""))
end

---------------------------------------------------------------- nameplates
-- The nearby list and the arrow only see players whose nameplate the game draws. Out of the box that is a short distance
-- and, for players you have not targeted, only when "always show" is on. This switches enemy nameplates on, for every
-- enemy and out to the farthest the client allows (60 yards on Forever), and puts your old settings back if you turn it off.
-- Nameplate settings cannot be changed in combat, so it waits for combat to end.
local NP_CVARS = { nameplateShowEnemies = "1", nameplateShowAll = "1", nameplateMaxDistance = "60" }
local function NPGet(name)
    local f = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not f then return nil end
    local ok, v = pcall(f, name)
    return ok and v or nil
end
local function NPSet(name, value)
    local f = (C_CVar and C_CVar.SetCVar) or SetCVar
    if not f then return end
    pcall(f, name, value)
end
local function ApplyNameplates()
    if not DB or (InCombatLockdown and InCombatLockdown()) then return end
    if DB.enabled and DB.npForce then
        if type(DB.npOrig) ~= "table" then
            DB.npOrig = {}
            for k in pairs(NP_CVARS) do DB.npOrig[k] = NPGet(k) end
        end
        for k, v in pairs(NP_CVARS) do
            local cur = NPGet(k)
            if cur ~= nil and tostring(cur) ~= v then NPSet(k, v) end
        end
    elseif type(DB.npOrig) == "table" then
        for k, v in pairs(DB.npOrig) do if v ~= nil then NPSet(k, v) end end
        DB.npOrig = nil
    end
end

---------------------------------------------------------------- find Kill List players by name
-- Targeting by name reaches any player your game has loaded, which is farther than nameplates draw. A secure button runs
-- "/targetexact First Last" for the Kill List names (a few per click, 255 characters is the macro limit). Nothing is
-- targeted unless that exact name is nearby, and a hit is checked against the Kill List again before it is called a target.
-- Use the button in Nearby enemies, or put /click DezzStreakFind in a macro or on a key.
local FIND = { idx = 0, n = 0, last = 0, cur = 0 }
do
    local function FindEntry(name)
        local nk = _G.NexiumKillListDB
        if type(nk) ~= "table" or type(nk.lists) ~= "table" then return nil end
        local want = Canon(name)
        if want == "" then return nil end
        for _, l in pairs(nk.lists) do
            if type(l) == "table" and type(l.entries) == "table" then
                for _, e in pairs(l.entries) do
                    if type(e) == "table" and not e.d and Canon((e.f or "") .. (e.l or "")) == want then return e end
                end
            end
        end
    end
    local function FindChunks()
        local names, seen = {}, {}
        local nk = _G.NexiumKillListDB
        if type(nk) == "table" and type(nk.lists) == "table" then
            for _, l in pairs(nk.lists) do
                if type(l) == "table" and type(l.entries) == "table" then
                    for _, e in pairs(l.entries) do
                        if type(e) == "table" and not e.d and type(e.f) == "string" and e.f ~= "" then
                            local nm = e.f .. ((type(e.l) == "string" and e.l ~= "") and (" " .. e.l) or "")
                            local k = Canon(nm)
                            if k ~= "" and not seen[k] and not nm:find("[%c|/]") then seen[k] = true names[#names + 1] = nm end
                        end
                    end
                end
            end
        end
        table.sort(names)
        local chunks, cur = {}, ""
        for _, nm in ipairs(names) do
            local line = "/targetexact " .. nm
            if #line <= 220 then -- a name that can't fit a macro line at all is skipped
                if cur ~= "" and #cur + 1 + #line > 228 then chunks[#chunks + 1] = cur cur = "" end
                cur = (cur == "" and line) or (cur .. "\n" .. line)
            end
        end
        if cur ~= "" then chunks[#chunks + 1] = cur end
        return chunks, #names
    end
    local btn = CreateFrame("Button", "DezzStreakFind", UIParent, "SecureActionButtonTemplate")
    btn:SetSize(190, 26)
    btn:SetFrameStrata("FULLSCREEN_DIALOG")
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "")
    btn:RegisterForClicks("AnyUp", "AnyDown")
    btn:Hide()
    FIND.btn = btn
    btn:SetScript("PreClick", function()
        if GetTime() - FIND.last < 0.4 then FIND.skip = true return end
        FIND.skip = false
        FIND.last = GetTime()
        if InCombatLockdown() then return end -- the macro cannot be changed in combat: it repeats the last group
        local chunks, count = FindChunks()
        FIND.n, FIND.count = #chunks, count
        if #chunks == 0 then btn:SetAttribute("macrotext", "") FIND.cur = 0 return end
        FIND.idx = FIND.idx % #chunks + 1
        FIND.cur = FIND.idx
        btn:SetAttribute("macrotext", chunks[FIND.idx])
    end)
    btn:SetScript("PostClick", function()
        if FIND.skip then return end
        C_Timer.After(0.3, function()
            if FIND.n == 0 then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak:|r the Kill List has no names to look for.") return end
            local name, class, level
            if UnitExists("target") then name, class, level = ReadUnit("target") end
            local e = name and FindEntry(name)
            if e then
                RadarConsider("target")
                local line = ("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r |cffffd100KILL LIST TARGET found:|r |cffffffff%s|r"):format(name)
                if level then line = line .. (" (level %s%s)"):format(tostring(level), class and (" " .. tostring(class)) or "") end
                local dtxt = DezzStreakRNG.Text("target")
                if dtxt then line = line .. ", " .. dtxt end
                if e.ab and e.ab ~= "" then line = line .. ", listed by " .. tostring(e.ab) end
                if e.r and e.r ~= "" then line = line .. ", " .. tostring(e.r) end
                if (e.b or 0) > 0 then line = line .. (", bounty %s"):format(tostring(e.b)) end
                Out(line)
                UIErrorsFrame:AddMessage("KILL LIST TARGET: " .. name, 1, 0.25, 0.25)
                pcall(PlaySound, 8959)
            else
                Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak:|r no Kill List player nearby (group %d of %d, %d names). %s"):format(FIND.cur, FIND.n, FIND.count or 0, FIND.n > 1 and "Click again for the next group." or ""))
            end
        end)
    end)
    -- The secure button sits over a drawn button, but is NOT anchored to it. A protected frame anchored to the settings
    -- window makes the whole window protected, and a protected window cannot be closed in combat. So it is anchored to
    -- the screen and moved onto the drawn button outside combat.
    local function Place()
        local v = FIND.visual
        if not v or InCombatLockdown() then return end
        local l, t, w, h = v:GetLeft(), v:GetTop(), v:GetWidth(), v:GetHeight()
        local u = UIParent:GetEffectiveScale()
        if not (type(l) == "number" and type(t) == "number" and type(w) == "number" and type(h) == "number" and type(u) == "number" and u > 0) then
            FIND.tries = (FIND.tries or 0) + 1
            if FIND.tries < 20 then C_Timer.After(0.05, Place) end
            return
        end
        FIND.tries = 0
        local r = v:GetEffectiveScale() / u
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * r, t * r)
        btn:SetSize(w * r, h * r)
        btn:SetFrameLevel(v:GetFrameLevel() + 20)
    end
    FIND.Place = Place
    function FIND.Attach(visual)
        FIND.visual = visual
        btn:SetScript("OnEnter", function() visual.hover = true visual:Paint() end)
        btn:SetScript("OnLeave", function() visual.hover = false visual:Paint() end)
    end
    -- in combat the button can't be hidden or moved, so it is made invisible and put right at the next chance
    function FIND.SetShown(on)
        on = on and true or false
        if InCombatLockdown() then
            if btn:IsShown() then btn:SetAlpha(on and 1 or 0) end
            return
        end
        btn:SetAlpha(1)
        btn:SetShown(on)
        if on then Place() C_Timer.After(0.05, Place) end
    end
    local sync = CreateFrame("Frame")
    sync:RegisterEvent("PLAYER_REGEN_ENABLED")
    sync:SetScript("OnEvent", function()
        local v = FIND.visual
        FIND.SetShown(v and v:IsVisible() and true or false)
    end)
end

---------------------------------------------------------------- Black List sync
local BLX = {} -- everything Black List lives in this table, so the file stays under the 200 local limit
do
-- Nexium's Black List shares only scrambled name codes over a hidden server channel, and offers no way for another addon
-- to add to it. So DezzStreak keeps its own copy: it reads your entries from Nexium's Black List (names and reasons,
-- read only), shares them with other DezzStreak users over your guild and group, and keeps what it receives.
-- It warns you when someone on the combined list is in your group. Nothing is written into Nexium's data.
local BL_PREFIX = "DezzStreakBL"
local BL_FLAGS = { "Ninja looter", "Toxic", "Griefer", "Leaver", "Guild abuse" }
local blSendQ, blSending = {}, false
local blWarned, blLastReply = {}, {}
BLX.lastSend = -1000
local function BLClean(name)
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return nil end
    name = name:gsub("[%c|;]", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
    if #name < 2 or #name > 40 then return nil end
    return name
end
local function BLFlagText(f)
    local out = {}
    for i = 1, #BL_FLAGS do
        if math.floor((tonumber(f) or 0) / 2 ^ (i - 1)) % 2 == 1 then out[#out + 1] = BL_FLAGS[i] end
    end
    return table.concat(out, ", ")
end
-- my own entries, read from Nexium's Black List
local function BLMine()
    local out = {}
    local nb = _G.NexiumBlackListDB
    if type(nb) == "table" and type(nb.mine) == "table" then
        for _, e in pairs(nb.mine) do
            if type(e) == "table" and not (type(e.by) == "string" and e.by:find("^dezz:")) then
                local n, f = BLClean(e.n), tonumber(e.f)
                if n and f and f >= 1 and f <= 31 then out[#out + 1] = { n = n, f = math.floor(f), u = math.floor(tonumber(e.u) or 0) } end
            end
        end
    end
    table.sort(out, function(a, b) return a.u > b.u end)
    return out
end
local function BLLookup(name)
    if not name then return nil end
    local key = Canon(name)
    local best = DB.bl and DB.bl[key]
    for _, e in ipairs(BLMine()) do
        if Canon(e.n) == key and (not best or e.u >= best.u) then best = { n = e.n, f = e.f, u = e.u, by = "you" } end
    end
    return best
end
local function BLChannels()
    local ch = {}
    if IsInGuild and IsInGuild() then ch[#ch + 1] = "GUILD" end
    if IsInRaid and IsInRaid() then ch[#ch + 1] = "RAID" elseif IsInGroup and IsInGroup() then ch[#ch + 1] = "PARTY" end
    return ch
end
local function BLPump()
    if blSending then return end
    blSending = true
    local function step()
        local m = table.remove(blSendQ, 1)
        if not m then blSending = false return end
        if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, BL_PREFIX, m.msg, m.ch) end
        C_Timer.After(0.6, step)
    end
    step()
end
local function BLSend(ask, only)
    if not (DB and DB.enabled and DB.blSync) then return end
    local chans = only and { only } or BLChannels()
    if #chans == 0 then return end
    local mine = BLMine()
    -- a line already waiting for that channel is not queued again: a new send on top of an unfinished one (a raid whose
    -- roster keeps changing, a guildmate asking) used to pile up faster than one line per 0.6 s could clear
    local waiting = {}
    for _, m in ipairs(blSendQ) do waiting[m.ch .. "\0" .. m.msg] = true end
    local function add(ch, msg)
        if waiting[ch .. "\0" .. msg] then return end
        waiting[ch .. "\0" .. msg] = true
        blSendQ[#blSendQ + 1] = { ch = ch, msg = msg }
    end
    for _, ch in ipairs(chans) do
        if ask then add(ch, "R") end
        for i = 1, math.min(#mine, 250) do
            local e = mine[i]
            add(ch, ("E;%s;%d;%d"):format(e.n, e.f, e.u))
        end
    end
    BLX.lastSend = GetTime()
    BLPump()
end
-- Writes a received entry into the Kill List addon's own Black List so it shows there and its group-frame watch uses it.
-- It is filed as someone else's report (by = "dezz:<who>"), never as yours, so the Kill List addon doesn't share it as
-- your own and DezzStreak doesn't send it back out. An entry you made yourself is never changed, and one that you
-- delete there is not put back unless the sender updates it.
local function BLWriteBack(key, e)
    if not (DB and DB.blWrite) then return end
    local nb = _G.NexiumBlackListDB
    if type(nb) ~= "table" or type(nb.mine) ~= "table" then return end
    if (DB.blWritten[key] or 0) >= e.u then return end
    if e.n:find("[\128-\255]") then return end -- non-ASCII names: the key rules differ, so leave them out
    local first, last = e.n:match("^(%S+)%s+(.+)$")
    if not first then return end
    local function canon(x) return (x:gsub("[%s%p%c]", ""):lower()) end
    local nkey = canon(first) .. "_" .. canon(last)
    if #nkey > 80 then return end
    local cur = nb.mine[nkey]
    if cur and not (type(cur.by) == "string" and cur.by:find("^dezz:")) then
        DB.blWritten[key] = e.u -- yours already: leave it alone
        return
    end
    if not cur then
        local n = 0
        for _ in pairs(nb.mine) do n = n + 1 end
        if n >= 1990 then return end
    elseif (cur.u or 0) >= e.u then
        DB.blWritten[key] = e.u
        return
    end
    nb.mine[nkey] = { n = e.n, f = e.f, at = (cur and cur.at) or e.u, u = e.u, z = "", by = "dezz:" .. Canon(e.by or "?"):sub(1, 40) }
    DB.blWritten[key] = e.u
end
local function BLWriteAll()
    if not (DB and DB.blWrite) then return end
    for key, e in pairs(DB.bl) do pcall(BLWriteBack, key, e) end
end
local function BLReceive(text, channel, sender)
    if not (DB and DB.enabled and DB.blSync) then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return end
    local who = sender:match("^(.-)%-") or sender
    if Canon(who) == Canon(UnitFull("player") or "") then return end
    if text == "R" then
        local now = GetTime()
        if now - (blLastReply[channel] or -1000) > 60 then
            blLastReply[channel] = now
            BLSend(false, channel)
        end
        return
    end
    local n, f, u = text:match("^E;([^;]+);(%d+);(%d+)$")
    n = BLClean(n)
    f, u = tonumber(f), tonumber(u)
    if not (n and f and u) or f < 1 or f > 31 then return end
    local now = (GetServerTime and GetServerTime()) or (time and time()) or u
    if u > now + 86400 then u = now end
    local key = Canon(n)
    if key == "" or key == Canon(UnitFull("player") or "") then return end
    local cur = DB.bl[key]
    if cur and cur.u >= u then return end
    local count = 0
    for _ in pairs(DB.bl) do count = count + 1 end
    if not cur and count >= 1000 then return end
    DB.bl[key] = { n = n, f = math.floor(f), u = math.floor(u), by = who }
    pcall(BLWriteBack, key, DB.bl[key])
end
-- warn when someone on the list is in my group
local function BLScanGroup()
    if not (DB and DB.enabled and DB.blWarn) then return end
    local units = {}
    if IsInRaid and IsInRaid() then for i = 1, 40 do units[#units + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then for i = 1, 4 do units[#units + 1] = "party" .. i end end
    for _, u in ipairs(units) do
        local nm = UnitFull(u)
        if type(nm) == "string" and nm ~= "" and Plain(nm) ~= nil then
            local e = BLLookup(nm)
            local key = Canon(nm)
            if e and GetTime() - (blWarned[key] or -1000) > 600 then
                blWarned[key] = GetTime()
                local why = BLFlagText(e.f)
                Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. DezzStreakTheme.ui.hot .. "Black List:|r " .. nm .. " is in your group" .. (why ~= "" and (" (" .. why .. ")") or "")
                    .. ((e.by and e.by ~= "you") and (", reported by " .. e.by) or "") .. ".")
                ShowBanner(BC("BLACK LIST"), nm, why, DezzStreakTheme.ui.hotC, 1.2)
                Sound(8959)
            end
        end
    end
end
BLX.PREFIX, BLX.Send, BLX.Receive, BLX.ScanGroup, BLX.WriteAll, BLX.Mine, BLX.FlagText = BL_PREFIX, BLSend, BLReceive, BLScanGroup, BLWriteAll, BLMine, BLFlagText
end

---------------------------------------------------------------- keep the Kill List addon from doubling my announcements
-- The Kill List addon keeps its settings in NexiumKillListDB.settings (the live table). Two of them overlap with DezzStreak:
--   announce  posts every kill to guild chat: a second guild line next to mine, spending the same chat budget
--   sound     plays its own alert for a nearby target: two alerts at once next to mine
-- While DezzStreak does the same job, those are switched off (once, and the old value is remembered); when DezzStreak stops
-- doing that job, or this option is turned off, the old value is put back. Nothing else of the Kill List is touched.
do
    local RULES = {
        { key = "announce", what = "posting kills to guild chat", want = function() return DB.chGuild or DB.kchGuild end },
        { key = "sound", what = "its nearby-target sound", want = function() return DB.radar and (DB.radarSound or DB.radarSpecial) end },
    }
    function FIND.KLCompat(quiet)
        local nk = _G.NexiumKillListDB
        if not DB or type(nk) ~= "table" or type(nk.settings) ~= "table" then return end
        if type(DB.klOrig) ~= "table" then DB.klOrig = {} end
        local off, back = {}, {}
        for _, r in ipairs(RULES) do
            local cur = nk.settings[r.key]
            if DB.klCompat and DB.enabled and r.want() then
                if cur ~= false then
                    if DB.klOrig[r.key] == nil then DB.klOrig[r.key] = (cur ~= false) end
                    nk.settings[r.key] = false
                    off[#off + 1] = r.what
                end
            elseif DB.klOrig[r.key] ~= nil then
                if nk.settings[r.key] == false and DB.klOrig[r.key] == true then
                    nk.settings[r.key] = true
                    back[#back + 1] = r.what
                end
                DB.klOrig[r.key] = nil
            end
        end
        if #off > 0 then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r switched off in the Kill List addon so it does not double mine: " .. table.concat(off, ", ") .. ". (Kill List tab: untick the option to put them back.)") end
        if #back > 0 then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r put back in the Kill List addon: " .. table.concat(back, ", ") .. ".") end
        if not quiet and #off == 0 and #back == 0 then
            local st = {}
            for _, r in ipairs(RULES) do st[#st + 1] = ("%s: %s"):format(r.what, nk.settings[r.key] == false and "off" or "on") end
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Kill List addon settings that overlap mine: " .. table.concat(st, "; ") .. ". Nothing needed changing.")
        end
    end
end

---------------------------------------------------------------- events
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
local function OnEventInner(self, event, arg1, ...)
    if event == "ADDON_LOADED" and arg1 == "DezzStreak" then
        DezzStreakDB = DezzStreakDB or {}
        DB = DezzStreakDB
        if DB.kchYell == nil then -- Kill List used to share the yell channels: carry those choices over
            for _, c in ipairs({ "Yell", "Say", "Group", "Warn", "Guild" }) do
                if DB["ch" .. c] ~= nil then DB["kch" .. c] = DB["ch" .. c] end
            end
        end
        -- "Post tiers to party" is gone (11 Dec 2026): anyone who had it ticked gets the Group channel instead, once
        if DB.say ~= nil then
            if DB.say == true then DB.chGroup = true end
            DB.say = nil
        end
        for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
        DB.clickMark, DB.markIcon, DB.markVariant = nil, nil, nil -- the marker settings of 1.3.1 and older; the feature is gone
        if not DB.migYell1 then -- the streak-tier and multi-kill yells were added switched off, so a kill said nothing: turn them on once
            DB.migYell1 = true
            DB.yellTier, DB.yellMulti = true, true
            if DB.yellText == "%p" or DB.yellText == "" then DB.yellText = DEFAULTS.yellText end
        end
        if type(DB.tiers) ~= "table" or #DB.tiers == 0 then
            DB.tiers = {}
            for i, t in ipairs(DEFAULT_TIERS) do DB.tiers[i] = { n = t.n, t = t.t, s = t.s, c = t.c } end
        end
        if type(DB.multis) ~= "table" or #DB.multis == 0 then DB.multis = CopyList(DEFAULT_MULTIS) end
        if type(DB.blWritten) ~= "table" then DB.blWritten = {} end -- [key] = updated-time already written into the Kill List addon's Black List
        if type(DB.bl) ~= "table" then DB.bl = {} end -- Black List entries received from other DezzStreak users: [key] = { n, f, u, by }
        DB.customMain = DezzStreakTheme.NormHex(DB.customMain) or DEFAULTS.customMain
        DB.customAccent = DezzStreakTheme.NormHex(DB.customAccent) or DEFAULTS.customAccent
        DezzStreakTheme.lastMain, DezzStreakTheme.lastAccent = DB.customMain, DB.customAccent
        DezzStreakTheme.SetCustom(DB.customMain, DB.customAccent)
        if type(DB.theme) == "string" and DB.theme:lower() == "custom" then DB.theme = "Custom" end -- saved as "custom" before 1.0.0
        DezzStreakTheme.Kit.Load() -- the saved theme; one dropped on 5 Dec 2026 loads as its nearest pick (Kit.RENAMED)
        DB.radarPaused = false -- the pause is for the current stretch (a contested town); it never carries over a login
        for _, field in ipairs({ "victims", "killedBy" }) do -- older versions stored a bare number per player
            local t = DB[field]
            if type(t) == "table" then
                for k, v in pairs(t) do
                    if type(v) == "number" then t[k] = { n = v, name = tostring(k) }
                    elseif type(v) ~= "table" then t[k] = nil end
                end
            end
        end
        if type(DB.chars) ~= "table" then DB.chars = {} end -- per character totals; the whole file is account wide (one SavedVariables for every character)
        if type(DB.killPlaces) ~= "table" then DB.killPlaces = {} end
        if type(DB.deathPlaces) ~= "table" then DB.deathPlaces = {} end
        if type(DB.killedBy) ~= "table" then DB.killedBy = {} end -- players who killed you: [lowercase name] = { name, n = killing blows, a = assists, t = last time }
        if type(DB.victims) ~= "table" then DB.victims = {} end -- kills per player: [lowercase name] = { n = count, name = shown name }
        RebuildTiers()
        if DB.radarPos then
            radarFrame:ClearAllPoints()
            radarFrame:SetPoint(DB.radarPos[1], UIParent, DB.radarPos[2], DB.radarPos[3], DB.radarPos[4])
        end
        if DB.pos then
            counter:ClearAllPoints()
            counter:SetPoint(DB.pos[1], UIParent, DB.pos[2], DB.pos[3], DB.pos[4])
        end
        UpdateCounter()
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("UI_ERROR_MESSAGE")
        self:RegisterEvent("PLAYER_DEAD")
        self:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
        for _, ce in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE" }) do self:RegisterEvent(ce) end
        pcall(self.RegisterEvent, self, "PARTY_KILL")
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, BLX.PREFIX) end
        self:RegisterEvent("CHAT_MSG_ADDON")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        if C_Timer.NewTicker then pcall(C_Timer.NewTicker, 600, function() pcall(BLX.Send, false) end) end
        self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r loaded. /dezz for settings.")
    elseif event == "CHAT_MSG_ADDON" then
        local text, channel, sender = ...
        if arg1 == BLX.PREFIX then pcall(BLX.Receive, text, channel, sender) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, function() pcall(ApplyNameplates) end)
        C_Timer.After(12, function() pcall(BLX.Send, true) pcall(BLX.WriteAll) end)
        C_Timer.After(8, function() pcall(FIND.KLCompat, true) end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        pcall(ApplyNameplates)
    elseif event == "GROUP_ROSTER_UPDATE" then
        C_Timer.After(2, function() pcall(BLX.ScanGroup) end)
        if GetTime() - BLX.lastSend > 45 then C_Timer.After(4, function() pcall(BLX.Send, true) end) end
    elseif event == "PARTY_KILL" then
        OnPartyKill(arg1, ...)
    elseif event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" or event == "CHAT_MSG_EMOTE" or event == "CHAT_MSG_TEXT_EMOTE" then
        -- a Kill List player who speaks or emotes is near enough to hear: that finds them without a nameplate
        local sender = ...
        if DB.enabled and DB.radar and type(sender) == "string" and not (issecretvalue and issecretvalue(sender)) then
            sender = sender:match("^(.-)%-") or sender
            if Canon(sender) ~= Canon(UnitFull("player") or "") and ListLookup(sender) then RadarAdd(sender, nil, nil) end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        RadarConsider(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        RadarConsider("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        RadarConsider("mouseover")
    elseif event == "UI_ERROR_MESSAGE" then
        local msg = select(1, ...)
        if type(msg) == "string" and msg:lower():find("too fast", 1, true) and GetTime() - lastActT <= 2 then
            local ago = GetTime() - lastActT
            Out(("|cffffd100DezzStreak:|r game said \"%s\"; last DezzStreak action was \"%s\" %.1fs ago%s"):format(
                msg, lastAct, ago, ago > 2 and " (so probably not DezzStreak)" or ""))
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        OnHonor(arg1)
    elseif event == "PLAYER_DEAD" then
        OnDeath()
        OnDeathRecord()
    end
end
-- a Lua error inside any handler is shown once in chat instead of failing silently
local seenErr = {}
ev:SetScript("OnEvent", function(...)
    local ok, err = pcall(OnEventInner, ...)
    if not ok then
        local key = tostring(err)
        if not seenErr[key] then
            seenErr[key] = true
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak hit an error:|r " .. key)
        end
    end
end)

---------------------------------------------------------------- flat UI kit (settings and streak editor windows)
local WHITE = "Interface\\Buttons\\WHITE8X8"
-- the buttons, tabs, checkboxes and text boxes are the guild add-ons' shared kit (Kit.lua, a copy of the master in
-- guild-addons/kit); the helpers below only keep DezzStreak's own way of placing them
local K = { text = DezzStreakKit.T.text, muted = DezzStreakKit.T.faint }

local function Outline(f, r, g, b, a)
    local edges = {}
    local function E(p1, p2, w, h)
        local t = f:CreateTexture(nil, "BORDER")
        t:SetColorTexture(r, g, b, a)
        t:SetPoint(p1, f, p1, 0, 0)
        t:SetPoint(p2, f, p2, 0, 0)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        edges[#edges + 1] = t
    end
    E("TOPLEFT", "TOPRIGHT", nil, 1)
    E("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    E("TOPLEFT", "BOTTOMLEFT", 1, nil)
    E("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    return edges
end

local function Recolor(edges, r, g, b, a)
    for _, t in ipairs(edges) do t:SetColorTexture(r, g, b, a) end
end

-- a one-line text label at an exact spot; text that would overflow its width shrinks to fit
local function Label(parent, text, x, y, size, color, width, justify, font)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    ApplyFont(fs, font, size or 12, "")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetWordWrap(false)
    fs:SetJustifyH(justify or "LEFT")
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    if width then fs:SetWidth(width) end
    if text then
        if width then Fit(fs, text, width, size or 12, "", font) else fs:SetText(text) end
    end
    return fs
end

-- kind: nil or "normal" (a raised button), "ghost" (no fill), "danger" (resets: an accent edge)
local function FlatButton(parent, text, w, h, onClick, kind)
    local b = DezzStreakKit.Button(parent, w, h, text, kind ~= "normal" and kind or nil)
    b.fs = b.text
    -- the label never runs past the button: it shrinks until it fits
    function b:SetLabel(txt, width)
        if width then self:SetWidth(width) self.text:SetWidth(width - 6) self.text.boxW = width - 6 end
        DezzStreakKit.Fit(self.text, txt)
    end
    function b:SetSelected(on) self.selected = on and true or false self:SetOn(self.selected) end
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- a side-rail tab: the accent bar and a raised fill when it is the open one
local function TabButton(parent, text, x, y, onClick)
    local b = DezzStreakKit.Tab(parent, 148, 40, text)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    function b:SetSelected(on) self.selected = on and true or false self:SetOn(self.selected) end
    b:SetScript("OnClick", onClick)
    return b
end

-- a checkbox bound to DB[key]; w is the label's width (the box and its gap come on top)
local function CheckBox(parent, refreshers, label, key, x, y, w, onChange)
    local b = DezzStreakKit.Check(parent, (w or 160) + 26, label, function() return DB[key] end, function(v)
        DB[key] = v and true or false
        if onChange then onChange() end
    end)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 2)
    refreshers[#refreshers + 1] = function() b:Sync() end
    return b, b.text
end

local function EditField(parent, w, h, size)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w, h)
    e:SetAutoFocus(false)
    e:SetFont(STANDARD_TEXT_FONT, size or 12, "")
    e:SetTextColor(1, 1, 1)
    e:SetTextInsets(8, 8, 0, 0)
    DezzStreakKit.Fill(e, "BACKGROUND", DezzStreakKit.T.bg)
    DezzStreakKit.Border(e, DezzStreakKit.T.line)
    return e
end

local function NumField(parent, refreshers, key, x, y, w, lo, hi, onChange)
    local e = EditField(parent, w, 24, 12)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    e:SetJustifyH("CENTER")
    e:SetMaxLetters(5)
    local function apply(self)
        local v = tonumber(self:GetText())
        if not v then self:SetText(tostring(DB[key])) return end
        v = math.max(lo, math.min(hi, v))
        DB[key] = v
        self:SetText(tostring(v))
        self:ClearFocus()
        if onChange then onChange() end
    end
    e:SetScript("OnEnterPressed", apply)
    e:SetScript("OnEditFocusLost", apply)
    e:SetScript("OnEscapePressed", function(self) self:SetText(tostring(DB[key])) self:ClearFocus() end)
    refreshers[#refreshers + 1] = function() e:SetText(tostring(DB[key])) end
    return e
end

local function TextField(parent, refreshers, key, x, y, w, onChange)
    local e = EditField(parent, w, 24, 12)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    e:SetMaxLetters(40)
    local function apply(self)
        DB[key] = self:GetText()
        self:ClearFocus()
        if onChange then onChange() end
    end
    e:SetScript("OnEnterPressed", apply)
    e:SetScript("OnEditFocusLost", function(self) DB[key] = self:GetText() if onChange then onChange() end end)
    e:SetScript("OnEscapePressed", function(self) self:SetText(DB[key] or "") self:ClearFocus() end)
    refreshers[#refreshers + 1] = function() e:SetText(DB[key] or "") e:SetCursorPosition(0) end
    return e
end

-- a plain slider built from textures, so it does not depend on any Blizzard template
local function SliderRow(parent, refreshers, label, key, lo, hi, step, y, fmt, onChange)
    Label(parent, label, 0, y - 3, 12, K.text, 150)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", 156, y)
    s:SetSize(224, 18)
    s:EnableMouse(true)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetHeight(4)
    track:SetColorTexture(1, 1, 1, 0.16)
    s:SetThumbTexture(WHITE)
    local th = s:GetThumbTexture()
    if th then th:SetSize(10, 18) DezzStreakTheme.Reg(function(t) th:SetVertexColor(t.a[1], t.a[2], t.a[3], 1) end) end
    s:SetMinMaxValues(lo, hi)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local val = Label(parent, "", 384, y - 2, 15, { 1, 1, 1 }, 44, "RIGHT", FONT_COND)
    local busy = false
    s:SetScript("OnValueChanged", function(_, v)
        if busy then return end
        v = tonumber(("%.2f"):format(math.floor(v / step + 0.5) * step))
        DB[key] = v
        val:SetText(fmt(v))
        if onChange then onChange() end
    end)
    refreshers[#refreshers + 1] = function()
        busy = true
        s:SetValue(DB[key])
        busy = false
        val:SetText(fmt(DB[key]))
    end
end

---------------------------------------------------------------- settings window
-- on the counter: pauses the "enemy nearby" chat lines and sound (Kill List targets still get their banner)
do
    local pauseBtn
    local function Refresh()
        local on = DB and DB.radarPaused
        pauseBtn:SetSelected(on and true or false)
        pauseBtn:SetLabel(on and "CHAT PAUSED" or "CHAT ON")
    end
    FIND.PauseToggle = function()
        if not DB then return end
        DB.radarPaused = not DB.radarPaused
        Refresh()
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r nearby-enemy chat lines " .. (DB.radarPaused and "paused. Kill List targets still show a banner." or "back on."))
    end
    pauseBtn = FlatButton(counter, "CHAT ON", 84, 16, function() FIND.PauseToggle() end, "normal")
    pauseBtn:SetPoint("BOTTOMRIGHT", counter, "TOPRIGHT", 0, 2)
    pauseBtn:SetClampedToScreen(true)
    pauseBtn:SetFrameLevel(counter:GetFrameLevel() + 5)
    FIND.PauseRefresh = Refresh
    Refresh()
end

local cfg
local function BuildConfig()
    if cfg then return cfg end
    cfg = CreateFrame("Frame", "DezzStreakConfig", UIParent)
    cfg:SetSize(620, 620)
    cfg:SetPoint("CENTER")
    cfg:SetFrameStrata("DIALOG")
    cfg:SetMovable(true)
    cfg:SetClampedToScreen(true)
    cfg:EnableMouse(true)
    cfg:RegisterForDrag("LeftButton")
    cfg:SetScript("OnDragStart", function(self)
        if InCombatLockdown() and FIND.btn and FIND.btn:IsShown() then return end -- the secure button can't follow in combat
        self:StartMoving()
    end)
    cfg:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() if FIND.Place then FIND.Place() end end)
    cfg:HookScript("OnHide", function() SetArrowMove(false) pcall(FIND.KLCompat, true) end)
    tinsert(UISpecialFrames, "DezzStreakConfig")
    cfg:Hide()

    local bg = cfg:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(cfg)
    DezzStreakTheme.Reg(function(t) bg:SetColorTexture(t.bg[1], t.bg[2], t.bg[3], 1) end)
    Outline(cfg, 1, 1, 1, 0.16)
    local top = cfg:CreateTexture(nil, "ARTWORK")
    top:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, 0)
    top:SetHeight(3)
    DezzStreakTheme.Reg(function(t) top:SetColorTexture(t.a[1], t.a[2], t.a[3], 1) end)
    local hline = cfg:CreateTexture(nil, "ARTWORK")
    hline:SetPoint("TOPLEFT", cfg, "TOPLEFT", 0, -51)
    hline:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", 0, -51)
    hline:SetHeight(1)
    hline:SetColorTexture(1, 1, 1, 0.10)
    local rail = cfg:CreateTexture(nil, "BACKGROUND")
    rail:SetPoint("TOPLEFT", cfg, "TOPLEFT", 1, -52)
    rail:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMLEFT", 148, 61)
    DezzStreakTheme.Reg(function(t) rail:SetColorTexture(t.rail[1], t.rail[2], t.rail[3], 1) end)
    local foot = cfg:CreateTexture(nil, "BACKGROUND")
    foot:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("TOPRIGHT", cfg, "BOTTOMRIGHT", -1, 61)
    DezzStreakTheme.Reg(function(t) foot:SetColorTexture(t.rail[1], t.rail[2], t.rail[3], 1) end)
    local fline = cfg:CreateTexture(nil, "ARTWORK")
    fline:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", 1, 61)
    fline:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMRIGHT", -1, 61)
    fline:SetHeight(1)
    fline:SetColorTexture(1, 1, 1, 0.10)

    local h = cfg:CreateFontString(nil, "OVERLAY")
    ApplyFont(h, FONT_COND, 22, "")
    h:SetPoint("TOPLEFT", cfg, "TOPLEFT", 20, -16)
    h:SetText("DEZZSTREAK")
    h:SetTextColor(1, 1, 1)
    local close = DezzStreakKit.Glyph(cfg, "close")
    close:SetSize(28, 28)
    close.tip = "Close"
    close:SetScript("OnClick", function() cfg:Hide() end)
    close:SetPoint("TOPRIGHT", cfg, "TOPRIGHT", -10, -12)

    local refreshers = {}
    local power = FlatButton(cfg, "ON", 64, 28, function() SlashCmdList.DEZZSTREAK(DB.enabled and "off" or "on") end)
    power:SetPoint("RIGHT", close, "LEFT", -8, 0)
    refreshers[#refreshers + 1] = function()
        power:SetLabel(DB.enabled and "ON" or "OFF")
        power:SetSelected(DB.enabled)
    end
    -- colour profile swatches in the title bar
    do
        local sw = {}
        local function Mark()
            for i, b in ipairs(sw) do
                local a = DezzStreakTheme.list[i].a
                b.dot:SetColorTexture(a[1], a[2], a[3], 1)
                b.ring:SetShown(DezzStreakTheme.list[i].id == DezzStreakTheme.cur.id)
            end
        end
        for i, t in ipairs(DezzStreakTheme.list) do
            local b = CreateFrame("Button", nil, cfg)
            b:SetSize(18, 18)
            b:SetPoint("TOPLEFT", cfg, "TOPLEFT", 196 + (i - 1) * 24, -17)
            b.ring = b:CreateTexture(nil, "BACKGROUND")
            b.ring:SetPoint("TOPLEFT", b, "TOPLEFT", -2, 2)
            b.ring:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, -2)
            b.ring:SetColorTexture(1, 1, 1, 1)
            b.dot = b:CreateTexture(nil, "ARTWORK")
            b.dot:SetAllPoints(b)
            b.dot:SetColorTexture(t.a[1], t.a[2], t.a[3], 1)
            b:SetScript("OnClick", function()
                DB.theme = t.id
                DezzStreakTheme.Apply(t.id)
                UpdateCounter()
                Mark()
            end)
            b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_BOTTOM") GameTooltip:SetText(t.name .. " colors", 1, 1, 1) GameTooltip:Show() end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            sw[i] = b
        end
        refreshers[#refreshers + 1] = Mark
    end
    -- live numbers in the empty part of the rail, so the tabs and the score are visible together
    do
        local rule = cfg:CreateTexture(nil, "ARTWORK")
        rule:SetPoint("TOPLEFT", cfg, "TOPLEFT", 14, -374)
        rule:SetSize(120, 1)
        rule:SetColorTexture(1, 1, 1, 0.10)
        Label(cfg, "SCORE", 14, -384, 10, K.muted, 120)
        local rows = {
            { "STREAK", function() return streak end },
            { "SESSION BEST", function() return sessionBest end },
            { "ALL-TIME BEST", function() return DB.best or 0 end },
            { "TOTAL KILLS", function() return DB.kills or 0 end },
        }
        local vals = {}
        for i, r in ipairs(rows) do
            local y = -402 - (i - 1) * 36
            Label(cfg, r[1], 14, y, 10, K.muted, 120)
            vals[i] = Label(cfg, "0", 14, y - 13, 20, { 1, 1, 1 }, 120, "LEFT", FONT_COND)
        end
        function CfgStats()
            if not (cfg and DB) then return end
            for i, r in ipairs(rows) do vals[i]:SetText(tostring(r[2]())) end
        end
        refreshers[#refreshers + 1] = function() CfgStats() end
    end
    local pages, tabBtns = {}, {}
    local function NewPage(key)
        local p = CreateFrame("Frame", nil, cfg)
        p:SetPoint("TOPLEFT", cfg, "TOPLEFT", 170, -71)
        p:SetSize(428, 480)
        p:Hide()
        pages[key] = p
        return p
    end

    ------------------------------------------------ Display
    local D = NewPage("display")
    -- two groups, one per column: what you see, and what you hear or read
    Label(D, "ON SCREEN", 0, 0, 10, K.muted)
    Label(D, "SOUND AND CHAT", 214, 0, 10, K.muted)
    local SEE = {
        { "Banner", "banner" }, { "Streak banners", "bannerStreak" }, { "Multi-kill banners", "bannerMulti" },
        { "Combine both on one kill", "combine" }, { "Screen flash", "flash" },
        { "Counter", "counter", UpdateCounter }, { "Compact counter", "cCompact", UpdateCounter },
        { "Lock counter and list", "locked" },
    }
    local HEAR = {
        { "Game sound", "sound" }, { "Spoken callouts", "voice" }, { "Streak-ended message", "endmsg" },
        { "Minimap button", "mmShow", function() MMRefresh() end },
    }
    for i, sd in ipairs(SEE) do CheckBox(D, refreshers, sd[1], sd[2], 0, -18 - (i - 1) * 28, 176, sd[3]) end
    for i, sd in ipairs(HEAR) do CheckBox(D, refreshers, sd[1], sd[2], 214, -18 - (i - 1) * 28, 176, sd[3]) end
    Label(D, "Chat tab for messages", 214, -170, 12, K.text, 200)
    TextField(D, refreshers, "chatTab", 214, -190, 160, function() Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r chat lines come here.") end)
    Label(D, "blank = main tab", 214, -220, 11, K.muted, 200)
    Label(D, "SIZE AND TIMING", 0, -252, 10, K.muted)
    SliderRow(D, refreshers, "Banner size", "scale", 0.5, 2, 0.1, -274, function(v) return ("%.1fx"):format(v) end)
    SliderRow(D, refreshers, "Counter size", "cscale", 0.5, 3, 0.1, -310, function(v) return ("%.1fx"):format(v) end, UpdateCounter)
    SliderRow(D, refreshers, "Multi-kill window", "window", 2, 60, 1, -346, function(v) return ("%ds"):format(v) end)
    local card = CreateFrame("Frame", nil, D)
    card:SetSize(428, 56)
    card:SetPoint("TOPLEFT", D, "TOPLEFT", 0, -396)
    local cardBg = card:CreateTexture(nil, "BACKGROUND")
    cardBg:SetAllPoints(card)
    DezzStreakTheme.Reg(function(t) cardBg:SetColorTexture(t.card[1], t.card[2], t.card[3], 1) end)
    Outline(card, 1, 1, 1, 0.10)
    Label(card, "Streak and multi-kill titles", 14, -13, 13, { 1, 1, 1 }, 260)
    local cardSub = Label(card, "", 14, -33, 11, K.muted, 260)
    local editTitles = FlatButton(card, "Edit titles", 104, 30, function() SlashCmdList.DEZZSTREAK("tiers") end)
    editTitles:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -13)
    refreshers[#refreshers + 1] = function()
        cardSub:SetText(("%d kill streaks, %d multi-kills"):format(#DB.tiers, #DB.multis))
    end

    ------------------------------------------------ Yelling
    local Y = NewPage("yelling")
    CheckBox(Y, refreshers, "Yell on milestones", "yell", 0, -4, 200)
    Label(Y, "every", 236, -9, 12, K.muted, 40)
    NumField(Y, refreshers, "yellEvery", 276, -5, 52, 0, 1000)
    Label(Y, "kills (0 = off)", 336, -9, 11, K.muted, 92)
    CheckBox(Y, refreshers, "Yell on new all-time best", "yellHigh", 0, -34, 230)
    Label(Y, "from", 236, -39, 12, K.muted, 40)
    NumField(Y, refreshers, "highMin", 276, -35, 52, 1, 1000)
    Label(Y, "kills", 336, -39, 11, K.muted, 92)
    CheckBox(Y, refreshers, "Yell on streak tiers", "yellTier", 0, -64, 230)
    Label(Y, "kills in a row, until you die", 236, -69, 11, K.muted, 192)
    CheckBox(Y, refreshers, "Yell on multi-kills", "yellMulti", 0, -94, 230)
    Label(Y, "kills close together", 236, -99, 11, K.muted, 192)
    Label(Y, "Language for Yell and Say", 0, -133, 12, K.text, 150)
    TextField(Y, refreshers, "lang", 156, -128, 150, function() warnedLang = false end)
    local darn = FlatButton(Y, "Darnassian", 112, 24, function() DB.lang = "Darnassian" warnedLang = false cfg.Refresh() end)
    darn:SetPoint("TOPLEFT", Y, "TOPLEFT", 316, -128)
    Label(Y, "SEND TO (ANY MIX)", 0, -164, 10, K.muted)
    local SENDS = { { "Yell", "Yell", 56 }, { "Say", "Say", 54 }, { "Group", "Group", 70 }, { "Warn", "Raid warning", 112 }, { "Guild", "Guild", 64 } }
    local function Pills(page, pre, y)
        local px = 0
        for _, sd in ipairs(SENDS) do
            local key = pre .. sd[1]
            local b = FlatButton(page, sd[2], sd[3], 30, function(self) DB[key] = not DB[key] self:SetSelected(DB[key]) end)
            b:SetPoint("TOPLEFT", page, "TOPLEFT", px, y)
            px = px + sd[3] + 8
            refreshers[#refreshers + 1] = function() b:SetSelected(DB[key]) end
        end
    end
    Pills(Y, "ch", -182)

    ------------------------------------------------ Kill List
    local L = NewPage("kill")
    CheckBox(L, refreshers, "Use Kill List targets", "klOn", 0, -4, 300, UpdateCounter)
    CheckBox(L, refreshers, "Announce list kills", "klYell", 0, -38, 300)
    Label(L, "SEND TO (ANY MIX)", 0, -74, 10, K.muted)
    Pills(L, "kch", -92)
    Label(L, "Kills are counted from honor messages (assists count too).", 0, -130, 11, K.muted, 428)
    CheckBox(L, refreshers, "Also count kills that give no honor", "noHonorKills", 0, -154, 380)
    Label(L, "Counts your enemy target dying while you fight, if no honor message comes.", 0, -184, 11, K.muted, 428)
    CheckBox(L, refreshers, "Stop the Kill List addon doubling my alerts", "klCompat", 0, -218, 420, function() FIND.KLCompat() end)
    Label(L, "Turns off its guild kill posts and nearby sound while mine are on. Untick to put them back.", 0, -248, 11, K.muted, 428)

    ------------------------------------------------ Nearby enemies
    local N = NewPage("nearby")
    CheckBox(N, refreshers, "Watch for enemy players", "radar", 0, -4, 300)
    CheckBox(N, refreshers, "Show the nearby list", "radarPanel", 0, -38, 300)
    CheckBox(N, refreshers, "Play a sound when one appears", "radarSound", 0, -72, 300)
    CheckBox(N, refreshers, "Print to chat when one appears", "radarChat", 0, -106, 300)
    CheckBox(N, refreshers, "Only alert for Kill List targets", "radarListOnly", 0, -140, 300)
    CheckBox(N, refreshers, "Big banner and voice for Kill List targets", "radarSpecial", 0, -174, 380)
    SliderRow(N, refreshers, "List size", "radarScale", 0.6, 2, 0.1, -208, function(v) return ("%.1fx"):format(v) end)
    CheckBox(N, refreshers, "Show enemy nameplates out to 60 yards", "npForce", 0, -242, 420, function() ApplyNameplates() end)
    Label(N, "Drag the list by its top edge. Click a name to target.", 0, -272, 11, K.muted, 428)
    local findVis = FlatButton(N, "Find Kill List players", 190, 26, function() end, "normal")
    findVis:SetPoint("TOPLEFT", N, "TOPLEFT", 0, -290)
    findVis:SetLabel("Find Kill List players")
    FIND.Attach(findVis)
    N:SetScript("OnShow", function() FIND.SetShown(true) end)
    N:SetScript("OnHide", function() FIND.SetShown(false) end)
    Label(N, "Targets listed names from far away. Macro: /click DezzStreakFind", 200, -295, 11, K.muted, 228)
    Label(N, "BLACK LIST", 0, -320, 10, K.muted)
    CheckBox(N, refreshers, "Share my Black List with other DezzStreak users", "blSync", 0, -338, 420)
    CheckBox(N, refreshers, "Warn me when someone on it joins my group", "blWarn", 0, -362, 420)
    CheckBox(N, refreshers, "Add received entries to the Kill List addon", "blWrite", 0, -386, 420)

    ------------------------------------------------ Records
    local R = NewPage("records")
    local recHead = Label(R, "", 0, -2, 12, K.text, 428)
    Label(R, "PLAYERS I HAVE KILLED", 0, -34, 10, K.muted, 205)
    Label(R, "PLAYERS WHO HAVE KILLED ME", 218, -34, 10, K.muted, 205)
    local recV, recK, recKb = {}, {}, {}
    for i = 1, 12 do
        recV[i] = Label(R, "", 0, -56 - (i - 1) * 22, 12, K.text, 205)
        recK[i] = Label(R, "", 218, -56 - (i - 1) * 22, 12, K.text, 205)
        -- a click on a name in the killed-by column adds that player to the Kill List through its own add command
        local b = CreateFrame("Button", nil, R)
        b:SetSize(205, 20)
        b:SetPoint("TOPLEFT", R, "TOPLEFT", 218, -54 - (i - 1) * 22)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(b)
        hl:SetColorTexture(1, 0.25, 0.25, 0.15)
        b:SetScript("OnClick", function(self)
            local who = recK[i].who
            if not who then return end
            if ListLookup(who) then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. who .. " is already on the Kill List.") return end
            local r = DB.killedBy[Canon(who)]
            local reason = r and ("Killed me x%d%s"):format(r.n or 1, r.place and (" in " .. r.place) or "") or "Killed me"
            if AddToKillList(who, true, reason) then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Added " .. who .. " to the Kill List. Open the Kill List to add a comment and bounty.") end
        end)
        b:SetScript("OnEnter", function(self)
            if self.tip then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:SetText(self.tip, 1, 1, 1, 1, true) GameTooltip:Show() end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        recKb[i] = b
    end
    local recPlaceV = Label(R, "", 0, -330, 11, K.muted, 205)
    local recPlaceK = Label(R, "", 218, -330, 11, K.muted, 205)
    local recChars = Label(R, "", 0, -352, 11, K.muted, 428)
    local recNote = Label(R, "", 0, -372, 11, K.muted, 428)
    local function RecordsRefresh()
        local v, k = {}, {}
        v = KillRows()
        for _, r in pairs(DB.killedBy or {}) do k[#k + 1] = r end
        table.sort(k, function(a, b) if (a.n or 0) ~= (b.n or 0) then return (a.n or 0) > (b.n or 0) end if (a.a or 0) ~= (b.a or 0) then return (a.a or 0) > (b.a or 0) end return (a.name or "") < (b.name or "") end)
        Fit(recHead, ("Kills %d across %d players     Deaths to players %d across %d players"):format(DB.kills or 0, #v, DB.deathsToPlayers or 0, #k), 428, 12, "")
        for i = 1, 12 do
            local a, b = v[i], k[i]
            Fit(recV[i], a and ("%d.  %s  x%d%s"):format(i, a.name or "?", a.n or 0, a.star and "*" or "") or "", 205, 12, "")
            Fit(recK[i], b and ("%d.  %s  x%d%s%s"):format(i, b.name or "?", b.n or 0, (b.a or 0) > 0 and (" +" .. b.a) or "", (b.name and ListLookup(b.name)) and "  [list]" or "") or "", 205, 12, "")
            recK[i].who = b and b.name
            recKb[i]:SetShown(b ~= nil)
            recKb[i].tip = b and ("Click: add " .. (b.name or "?") .. " to the Kill List (reason filled in; edit comment and bounty there)") or nil
        end
        local zv, nv = TopPlace(DB.killPlaces)
        local zk, nk = TopPlace(DB.deathPlaces)
        Fit(recPlaceV, zv and ("Most kills: %s (%d)"):format(zv, nv) or "Most kills: none yet", 205, 11, "")
        Fit(recPlaceK, zk and ("Most deaths: %s (%d)"):format(zk, nk) or "Most deaths: none yet", 205, 11, "")
        local cl = {}
        for nm, c in pairs(DB.chars or {}) do cl[#cl + 1] = { nm = nm, k = c.k or 0, d = c.d or 0 } end
        table.sort(cl, function(a, b) return (a.k + a.d) > (b.k + b.d) end)
        local parts = {}
        for i = 1, math.min(4, #cl) do parts[#parts + 1] = ("%s %dK/%dD"):format(cl[i].nm, cl[i].k, cl[i].d) end
        Fit(recChars, #parts > 0 and ("All characters on this account: " .. table.concat(parts, "   ")) or "All characters on this account share these lists.", 428, 11, "")
        local more = math.max(#v, #k) - 12
        recNote:SetText(more > 0 and ("Top 12 shown, /dezz kills and /dezz deaths list the rest. * count from the Kill List addon. + is assists.") or "* count from the Kill List addon (guild total). + is assists. Click a killer to add them to the Kill List.")
    end
    refreshers[#refreshers + 1] = RecordsRefresh

    ------------------------------------------------ Arrow
    local A = NewPage("arrow")
    CheckBox(A, refreshers, "Point an arrow toward my enemy target", "pointer", 0, -4, 380)
    CheckBox(A, refreshers, "Show the player's name under the arrow", "ptrLabel", 0, -34, 380)
    CheckBox(A, refreshers, "Hide arrow when they are near screen center", "ptrHideNear", 0, -56, 420)
    SliderRow(A, refreshers, "Arrow size", "ptrSize", 16, 160, 4, -90, function(v) return ("%d"):format(v) end)
    SliderRow(A, refreshers, "Distance from center", "ptrRing", 60, 450, 10, -124, function(v) return ("%d"):format(v) end)
    SliderRow(A, refreshers, "Opacity", "ptrAlpha", 0.2, 1, 0.1, -158, function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end)
    Label(A, "COLOR", 0, -196, 10, K.muted)
    local swatches = {}
    local autoBtn = FlatButton(A, "Auto", 56, 26, function() DB.ptrColor = 0 for _, f in ipairs(swatches) do f() end end)
    autoBtn:SetPoint("TOPLEFT", A, "TOPLEFT", 0, -214)
    local function paintAuto() autoBtn:SetSelected((DB.ptrColor or 0) == 0) end
    swatches[#swatches + 1] = paintAuto
    refreshers[#refreshers + 1] = function() for _, f in ipairs(swatches) do f() end end
    for ci = 1, #PALETTE do
        local sw = CreateFrame("Button", nil, A)
        sw:SetSize(26, 26)
        sw:SetPoint("TOPLEFT", A, "TOPLEFT", 62 + (ci - 1) * 32, -214)
        local t = sw:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints(sw)
        DezzStreakTheme.Reg(function() t:SetColorTexture(PALETTE[ci][1], PALETTE[ci][2], PALETTE[ci][3], 1) end)
        local ed = Outline(sw, 1, 1, 1, 0.25)
        sw:SetScript("OnClick", function() DB.ptrColor = ci for _, f in ipairs(swatches) do f() end end)
        swatches[#swatches + 1] = function()
            if DB.ptrColor == ci then Recolor(ed, 1, 1, 1, 1) else Recolor(ed, 1, 1, 1, 0.25) end
        end
    end
    Label(A, "Auto uses the theme accent, and a brighter shade for Kill List targets.", 0, -250, 11, K.muted, 428)
    local pvb = FlatButton(A, "Preview arrow", 130, 30, function() ptrPreviewUntil = GetTime() + 5 end)
    pvb:SetPoint("TOPLEFT", A, "TOPLEFT", 0, -278)
    local mvb
    mvb = FlatButton(A, "Move arrow", 120, 30, function()
        local on = not ptrHandle:IsShown()
        SetArrowMove(on)
        mvb:SetSelected(on)
    end)
    mvb:SetPoint("TOPLEFT", A, "TOPLEFT", 140, -278)
    local rcb = FlatButton(A, "Center", 90, 30, function() DB.ptrX, DB.ptrY = 0, 0 if ptrHandle:IsShown() then PlaceHandle() end end)
    rcb:SetPoint("TOPLEFT", A, "TOPLEFT", 270, -278)
    Label(A, "Move arrow: drag the DRAG square, click the button again when done.", 0, -322, 11, K.muted, 428)
    Label(A, "It follows your enemy target's nameplate. No nameplate, no arrow.", 0, -340, 11, K.muted, 428)

    ------------------------------------------------ shared message editor
    local EDIT = {
        milestone = { "yellText", "capsYell" }, high = { "highText", "capsHigh" },
        tier = { "tierText", "capsTier" }, multi = { "multiText", "capsMulti" },
        kl = { "klText", "capsKL" },
    }
    local SAMPLE = { n = "7", b = "12", p = UnitName("player") or "You", v = "Foe Name", g = "1,500g",
        r = "Camped my corpse", a = "Buddy", t = "Double Kill", s = "Rampage", m = "Double Kill" }
    local E = CreateFrame("Frame", nil, cfg)
    E:SetSize(428, 206)
    E:Hide()
    local eline = E:CreateTexture(nil, "ARTWORK")
    eline:SetPoint("TOPLEFT", E, "TOPLEFT", 0, 0)
    eline:SetPoint("TOPRIGHT", E, "TOPRIGHT", 0, 0)
    eline:SetHeight(1)
    eline:SetColorTexture(1, 1, 1, 0.10)

    local curLine, curTab = "milestone", "display"
    local segs = {}
    for i = 1, 4 do
        segs[i] = FlatButton(E, "", 90, 28, function(self) if self.key then curLine = self.key self.owner.Load() end end)
    end
    segs[1]:SetPoint("TOPLEFT", E, "TOPLEFT", 0, -12)
    for i = 2, 4 do segs[i]:SetPoint("LEFT", segs[i - 1], "RIGHT", -1, 0) end
    local killTitle = Label(E, "KILL LIST TARGET YELL", 0, -22, 10, K.muted, 260)

    -- (E.Preview is set once the preview line exists)
    local capsBox = DezzStreakKit.Check(E, 56, "CAPS", function() return DB[EDIT[curLine][2]] end,
        function(v) DB[EDIT[curLine][2]] = v and true or false E.Preview() end)
    capsBox:SetPoint("TOPLEFT", E, "TOPLEFT", 372, -16)

    local firstBox = DezzStreakKit.Check(E, 176, "%p: first name only", function() return DB.pFirst end,
        function(v) DB.pFirst = v and true or false E.Preview() end)
    firstBox:SetPoint("TOPLEFT", E, "TOPLEFT", 246, -81)

    local edit = EditField(E, 360, 30, 13)
    edit:SetPoint("TOPLEFT", E, "TOPLEFT", 0, -48)
    edit:SetMaxLetters(200)
    Label(E, "Click to add to the line:", 0, -86, 11, K.muted, 230)

    local pvBg = E:CreateTexture(nil, "BACKGROUND")
    pvBg:SetPoint("TOPLEFT", E, "TOPLEFT", 0, -172)
    pvBg:SetSize(428, 28)
    DezzStreakTheme.Reg(function(t) pvBg:SetColorTexture(t.rail[1], t.rail[2], t.rail[3], 1) end)
    local pv = Label(E, "", 10, -180, 11, K.muted, 408)

    local function Preview()
        local m = EDIT[curLine]
        local txt = DB[m[1]] or ""
        -- only the Kill List line always has a bounty to show: the others are previewed as an ordinary kill, as they are mostly sent
        if curLine ~= "kl" then txt = DezzStreak_NoBounty(txt) end
        local out = txt:gsub("%%(%a)", function(c) if c == "p" then return DezzStreak_PName() end return SAMPLE[c] end)
        if DB[m[2]] then out = DezzStreak_Upper(out) end
        out = out:gsub("|", "||")
        Fit(pv, out == "" and "" or ("" .. DezzStreakTheme.ui.mute .. "Looks like:|r  " .. DezzStreakTheme.ui.lite .. "" .. out .. "|r"), 408, 11, "")
    end
    local function Load()
        local m = EDIT[curLine]
        edit:SetText(DB[m[1]] or "")
        edit.undo, edit.undoKey = DB[m[1]] or "", m[1]
        edit:SetCursorPosition(0)
        capsBox:Sync()
        firstBox:Sync()
        for _, s in ipairs(segs) do s:SetSelected(s.key == curLine) end
        if E.LayTokens then E.LayTokens() end
        Preview()
    end
    for _, s in ipairs(segs) do s.owner = { Load = Load } end
    E.Preview = Preview
    -- Default: the line on screen goes back to its built-in text (a line saved short is never repaired on its own)
    local LINE_NAME = { milestone = "Milestone", high = "High score", tier = "Streak tier", multi = "Multi-kill", kl = "Kill List" }
    local defBtn = FlatButton(E, "Default", 62, 30, function()
        local key, name = EDIT[curLine][1], LINE_NAME[curLine]
        DezzStreakKit.Confirm({
            title = "Put the line back?",
            lines = { name .. " goes back to:", DEFAULTS[key] },
            yes = "Put it back",
            onYes = function()
                DB[key] = DEFAULTS[key]
                Load()
            end,
        })
    end, "ghost")
    defBtn:SetPoint("TOPLEFT", E, "TOPLEFT", 366, -48)
    edit:SetScript("OnTextChanged", function(self, user) if user then DB[EDIT[curLine][1]] = self:GetText() Preview() end end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- every keystroke is saved, so Escape puts back the line as it was when the box was clicked into (or the line was picked)
    edit:SetScript("OnEditFocusGained", function(self) self.undo, self.undoKey = DB[EDIT[curLine][1]] or "", EDIT[curLine][1] end)
    edit:SetScript("OnEscapePressed", function(self)
        local key = EDIT[curLine][1]
        if self.undoKey == key and self.undo then DB[key] = self.undo end
        self:SetText(DB[key] or "")
        self:ClearFocus()
        Preview()
    end)

    local TOKENS = {
        { "Your name", "%p" }, { "Kills in a row", "%n" }, { "All-time best", "%b" }, { "Victim", "%v" }, { "Bounty", "%g" },
        { "Reason", "%r" }, { "Listed by", "%a" }, { "Streak tier", "%s" }, { "Multi-kill", "%m" }, { "Banner title", "%t" },
    }
    local measure = E:CreateFontString(nil, "OVERLAY")
    ApplyFont(measure, nil, 12, "")
    local tokenBtns = {}
    for _, tk in ipairs(TOKENS) do
        measure:SetText(tk[1])
        local w = math.ceil((measure:GetStringWidth() or 60) + 22)
        local token = tk[2]
        local b = FlatButton(E, tk[1], w, 26, function()
            edit:SetFocus()
            edit:Insert(token)
            DB[EDIT[curLine][1]] = edit:GetText()
            Preview()
        end)
        b.token, b.w = token, w
        tokenBtns[#tokenBtns + 1] = b
    end
    measure:SetText("")
    -- the Bounty token is offered only on the Kill List line, the one kill that has a bounty (a line already holding %g still works)
    E.LayTokens = function()
        local cx, cy = 0, -102
        for _, b in ipairs(tokenBtns) do
            if b.token == "%g" and curLine ~= "kl" then
                b:Hide()
            else
                if cx + b.w > 428 then cx, cy = 0, cy - 32 end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", E, "TOPLEFT", cx, cy)
                b:Show()
                cx = cx + b.w + 6
            end
        end
    end
    E.LayTokens()

    local function ConfigSegs(defs)
        for i, s in ipairs(segs) do
            local d = defs[i]
            if d then
                s.key = d[1]
                s:SetLabel(d[2], d[3])
                s:Show()
            else
                s:Hide()
            end
        end
    end

    ------------------------------------------------ Colors
    local C = NewPage("colors")
    Label(C, "THEMES", 0, 0, 10, K.muted)
    local tiles = {}
    for i, t in ipairs(DezzStreakTheme.list) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local b = CreateFrame("Button", nil, C)
        b:SetSize(208, 34)
        b:SetPoint("TOPLEFT", C, "TOPLEFT", col * 220, -18 - row * 40)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.edges = Outline(b, 1, 1, 1, 0.12)
        b.main = b:CreateTexture(nil, "ARTWORK")
        b.main:SetSize(20, 20)
        b.main:SetPoint("LEFT", b, "LEFT", 8, 0)
        b.acc = b:CreateTexture(nil, "OVERLAY")
        b.acc:SetSize(20, 20)
        b.acc:SetPoint("LEFT", b, "LEFT", 32, 0)
        b.fs = Label(b, t.name, 62, -9, 12, K.text, 138)
        b:SetScript("OnClick", function()
            DB.theme = t.id
            DezzStreakTheme.Apply(t.id)
            UpdateCounter()
            cfg.Refresh()
        end)
        b:SetScript("OnEnter", function(self) self.hover = true self:Paint() end)
        b:SetScript("OnLeave", function(self) self.hover = false self:Paint() end)
        function b:Paint()
            local th = DezzStreakTheme.list[i]
            local on = DezzStreakTheme.cur.id == th.id
            self.bg:SetColorTexture(th.card[1], th.card[2], th.card[3], self.hover and 1 or 0.9)
            self.main:SetColorTexture(th.raised[1] * 1.5, th.raised[2] * 1.5, th.raised[3] * 1.5, 1)
            self.acc:SetColorTexture(th.a[1], th.a[2], th.a[3], 1)
            if on then Recolor(self.edges, th.a[1], th.a[2], th.a[3], 1) else Recolor(self.edges, 1, 1, 1, 0.12) end
            self.fs:SetTextColor(on and 1 or 0.78, on and 1 or 0.80, on and 1 or 0.85)
        end
        tiles[i] = b
    end
    refreshers[#refreshers + 1] = function() for _, b in ipairs(tiles) do b:Paint() end end

    Label(C, "CUSTOM COLORS", 0, -272, 10, K.muted)
    local function ApplyCustom()
        local T = DezzStreakTheme
        local m, a = T.NormHex(DB.customMain), T.NormHex(DB.customAccent)
        if m then DB.customMain = m else DB.customMain = T.lastMain or "#2B3F7A" Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r main color needs a hex like #2B3F7A.") end
        if a then DB.customAccent = a else DB.customAccent = T.lastAccent or "#FF9F43" Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r accent needs a hex like #FF9F43.") end
        T.lastMain, T.lastAccent = DB.customMain, DB.customAccent
        T.SetCustom(DB.customMain, DB.customAccent)
        T.Apply("Custom")
        UpdateCounter()
        cfg.Refresh()
    end
    local function ColorRow(label, key, y, chips)
        Label(C, label, 0, y - 4, 12, K.text, 80)
        TextField(C, refreshers, key, 84, y, 92, ApplyCustom)
        local prev = C:CreateTexture(nil, "ARTWORK")
        prev:SetSize(22, 22)
        prev:SetPoint("TOPLEFT", C, "TOPLEFT", 184, y - 1)
        refreshers[#refreshers + 1] = function()
            local r, g, b = DezzStreakTheme.Hex(DB[key])
            prev:SetColorTexture(r or 0.2, g or 0.2, b or 0.2, 1)
        end
        for ci, hex in ipairs(chips) do
            local cb = CreateFrame("Button", nil, C)
            cb:SetSize(22, 22)
            cb:SetPoint("TOPLEFT", C, "TOPLEFT", 222 + (ci - 1) * 26, y - 1)
            local tx = cb:CreateTexture(nil, "ARTWORK")
            tx:SetAllPoints(cb)
            local r, g, b = DezzStreakTheme.Hex(hex)
            tx:SetColorTexture(r, g, b, 1)
            Outline(cb, 1, 1, 1, 0.25)
            cb:SetScript("OnClick", function() DB[key] = hex ApplyCustom() end)
            cb:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText(hex, 1, 1, 1) GameTooltip:Show() end)
            cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end
    ColorRow("Main color", "customMain", -294, DezzStreakKit.CHIPS_MAIN)
    ColorRow("Accent color", "customAccent", -330, DezzStreakKit.CHIPS_ACCENT)
    Label(C, "Type a hex like #5B8DEF, or click a color. Applies right away.", 0, -368, 11, K.muted, 428)
    Label(C, "Main tints the dark backgrounds. Accent is the highlight.", 0, -386, 11, K.muted, 428)
    CheckBox(C, refreshers, "Tier colors follow the theme", "themeTiers", 0, -414, 300, function()
        DezzStreakTheme.Apply(DezzStreakTheme.cur.id)
        UpdateCounter()
        cfg.Refresh()
    end)
    Label(C, "Banners, the flash and tier names use shades of the accent. Off brings back the classic rainbow.", 0, -442, 11, K.muted, 428)

    ------------------------------------------------ Hated guilds
    local H = NewPage("hated")
    Label(H, "Enemy players from these guilds get a red tag in the nearby list, plus a banner, sound and voice when they show up. Part of a name is enough.", 0, 0, 11, K.muted, 428)
    local hIn = EditField(H, 300, 26, 12)
    hIn:SetPoint("TOPLEFT", H, "TOPLEFT", 0, -50)
    hIn:SetMaxLetters(40)
    local hRows = {}
    local function HList()
        local t = {}
        for part in (DB.hated or ""):gmatch("[^,]+") do
            part = part:gsub("^%s+", ""):gsub("%s+$", "")
            if part ~= "" then t[#t + 1] = part end
        end
        return t
    end
    local function HRefresh()
        local t = HList()
        for i = 1, 12 do
            local r = hRows[i]
            if t[i] then r.txt:SetText(t[i]) r:Show() else r.txt:SetText("") r:Hide() end
        end
        hIn:SetText("")
    end
    local function HAdd()
        local g = (hIn:GetText() or ""):gsub(",", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if g == "" then return end
        local t = HList()
        for _, x in ipairs(t) do if x:lower() == g:lower() then HRefresh() return end end
        if #t >= 12 then return end
        t[#t + 1] = g
        DB.hated = table.concat(t, ",")
        HRefresh()
        RadarRefresh()
    end
    hIn:SetScript("OnEnterPressed", function(self) HAdd() self:ClearFocus() end)
    hIn:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    local hAdd = FlatButton(H, "Add", 110, 26, HAdd, "normal")
    hAdd:SetPoint("TOPLEFT", H, "TOPLEFT", 312, -50)
    hAdd:SetLabel("Add")
    Label(H, "GUILDS", 0, -90, 10, K.muted)
    for i = 1, 12 do
        local r = CreateFrame("Frame", nil, H)
        r:SetSize(428, 26)
        r:SetPoint("TOPLEFT", H, "TOPLEFT", 0, -108 - (i - 1) * 28)
        r.txt = Label(r, "", 0, -5, 12, K.text, 340)
        local x = FlatButton(r, "Remove", 76, 22, function()
            local t = HList()
            table.remove(t, i)
            DB.hated = table.concat(t, ",")
            HRefresh()
            RadarRefresh()
        end, "danger")
        x:SetPoint("TOPLEFT", r, "TOPLEFT", 350, -2)
        x:SetLabel("Remove")
        r:Hide()
        hRows[i] = r
    end
    refreshers[#refreshers + 1] = HRefresh

    local EY = { yelling = -222, kill = -214 }
    local function ShowTab(key)
        curTab = key
        for k, p in pairs(pages) do p:SetShown(k == key) end
        for k, b in pairs(tabBtns) do b:SetSelected(k == key) end
        if key == "records" then RecordsRefresh() end
        if key == "display" or key == "nearby" or key == "hated" or key == "arrow" or key == "colors" or key == "records" then E:Hide() return end
        E:ClearAllPoints()
        E:SetPoint("TOPLEFT", pages[key], "TOPLEFT", 0, EY[key])
        if key == "yelling" then
            if curLine ~= "milestone" and curLine ~= "high" and curLine ~= "tier" and curLine ~= "multi" then curLine = "milestone" end
            ConfigSegs({ { "milestone", "Milestone", 92 }, { "high", "High score", 92 }, { "tier", "Streak tier", 92 }, { "multi", "Multi-kill", 92 } })
        else
            curLine = "kl"
            ConfigSegs({})
        end
        killTitle:SetShown(key == "kill")
        E:Show()
        Load()
    end

    local TABS = { { "display", "Display" }, { "yelling", "Yelling" }, { "kill", "Kill List" }, { "nearby", "Nearby enemies" }, { "hated", "Hated guilds" }, { "arrow", "Arrow" }, { "colors", "Colors" }, { "records", "Records" } }
    for i, t in ipairs(TABS) do
        local key = t[1]
        tabBtns[key] = TabButton(cfg, t[2], 0, -63 - (i - 1) * 42, function() ShowTab(key) end)
    end

    ------------------------------------------------ footer
    local function Foot(text, w, x, fromRight, kind, fn)
        local b = FlatButton(cfg, text, w, 32, fn, kind)
        if fromRight then b:SetPoint("BOTTOMRIGHT", cfg, "BOTTOMRIGHT", -x, 14) else b:SetPoint("BOTTOMLEFT", cfg, "BOTTOMLEFT", x, 14) end
        return b
    end
    -- previews: a pretend streak or Kill List kill, shown and heard here only (nothing is sent to chat)
    Foot("Preview", 70, 20, false, "normal", function() SlashCmdList.DEZZSTREAK("test 5") end)
    Foot("Preview 10", 76, 96, false, "normal", function() SlashCmdList.DEZZSTREAK("test 10") end)
    Foot("Preview list", 82, 178, false, "normal", function() SlashCmdList.DEZZSTREAK("testlist") end)
    Foot("Reset all stats", 108, 20, true, "danger", function() SlashCmdList.DEZZSTREAK("reset") end)
    Foot("Reset session", 100, 136, true, "danger", function() SlashCmdList.DEZZSTREAK("resetsession") end)
    Foot("Defaults", 76, 244, true, "ghost", function()
        DezzStreakKit.Confirm({
            title = "Put every setting back?",
            lines = { "Every option and message goes back to how it came.",
                "Keeps your stats and records, your streak names,",
                "your theme and colors, and where the counter sits." },
            yes = "Put settings back",
            onYes = function()
                local keep = { best = DB.best, kills = DB.kills, pos = DB.pos, listKills = DB.listKills, bounty = DB.bounty,
                    customMain = DB.customMain, customAccent = DB.customAccent, mmAngle = DB.mmAngle }
                for k, v in pairs(DEFAULTS) do DB[k] = v end
                for k, v in pairs(keep) do DB[k] = v end
                DezzStreakTheme.Apply(DB.theme)
                MMRefresh()
                UpdateCounter()
                cfg.Refresh()
            end,
        })
    end)

    cfg.Refresh = function()
        for _, r in ipairs(refreshers) do r() end
        ShowTab(curTab)
    end
    ShowTab("display")
    return cfg
end


---------------------------------------------------------------- streak and multi-kill editor
local function PreviewTier(n)
    local keep = { streak, multi, lastKill, yelledRecord, DB.best, DB.kills, DB.listKills, DB.bounty, sessionBest }
    streak, multi, lastKill, yelledRecord = math.max(0, n - 1), 0, 0, false
    testing = true
    RegisterKill("Testdummy", nil, true)
    testing = false
    streak, multi, lastKill, yelledRecord = keep[1], keep[2], keep[3], keep[4]
    DB.best, DB.kills, DB.listKills, DB.bounty = keep[5], keep[6], keep[7], keep[8]
        sessionBest = keep[9]
    UpdateCounter()
end

local function PreviewMulti(k)
    testing = true
    Announce(0, k, "Testdummy", false, nil)
    testing = false
end

local tcfg
local function BuildTierWindow()
    if tcfg then return tcfg end
    tcfg = CreateFrame("Frame", "DezzStreakTiers", UIParent)
    tcfg:SetSize(640, 640)
    tcfg:SetPoint("CENTER", UIParent, "CENTER", 60, 0)
    tcfg:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window and everything inside it
    tcfg:SetMovable(true)
    tcfg:SetClampedToScreen(true)
    tcfg:EnableMouse(true)
    tcfg:RegisterForDrag("LeftButton")
    tcfg:SetScript("OnDragStart", tcfg.StartMoving)
    tcfg:SetScript("OnDragStop", tcfg.StopMovingOrSizing)
    tinsert(UISpecialFrames, "DezzStreakTiers")
    tcfg:Hide()

    local bg = tcfg:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(tcfg)
    DezzStreakTheme.Reg(function(t) bg:SetColorTexture(t.bg[1], t.bg[2], t.bg[3], 1) end)
    Outline(tcfg, 1, 1, 1, 0.16)
    local topbar = tcfg:CreateTexture(nil, "ARTWORK")
    topbar:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 0, 0)
    topbar:SetPoint("TOPRIGHT", tcfg, "TOPRIGHT", 0, 0)
    topbar:SetHeight(3)
    DezzStreakTheme.Reg(function(t) topbar:SetColorTexture(t.a[1], t.a[2], t.a[3], 1) end)
    local hline = tcfg:CreateTexture(nil, "ARTWORK")
    hline:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 0, -51)
    hline:SetPoint("TOPRIGHT", tcfg, "TOPRIGHT", 0, -51)
    hline:SetHeight(1)
    hline:SetColorTexture(1, 1, 1, 0.10)
    local foot = tcfg:CreateTexture(nil, "BACKGROUND")
    foot:SetPoint("BOTTOMLEFT", tcfg, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("TOPRIGHT", tcfg, "BOTTOMRIGHT", -1, 61)
    DezzStreakTheme.Reg(function(t) foot:SetColorTexture(t.rail[1], t.rail[2], t.rail[3], 1) end)

    local h = tcfg:CreateFontString(nil, "OVERLAY")
    ApplyFont(h, FONT_COND, 22, "")
    h:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 20, -16)
    h:SetText("STREAKS AND MULTI-KILLS")
    h:SetTextColor(1, 1, 1)
    local close = FlatButton(tcfg, "X", 28, 28, function() tcfg:Hide() end, "ghost")
    close:SetPoint("TOPRIGHT", tcfg, "TOPRIGHT", -10, -12)

    local tab = "tiers" -- "tiers" = kill streaks, "multis" = multi-kills
    local rows, tabBtns = {}, {}
    local Refresh

    local tabDefs = { { "tiers", "Kill streaks" }, { "multis", "Multi-kills" } }
    for i, d in ipairs(tabDefs) do
        local key = d[1]
        local b = FlatButton(tcfg, d[2], 150, 32, function() tab = key Refresh() end)
        if i == 1 then b:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 20, -65) else b:SetPoint("LEFT", tabBtns.tiers, "RIGHT", -1, 0) end
        tabBtns[key] = b
    end

    local blurb = tcfg:CreateFontString(nil, "OVERLAY")
    ApplyFont(blurb, nil, 12, "")
    blurb:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 20, -107)
    blurb:SetSize(600, 36)
    blurb:SetWordWrap(true)
    blurb:SetJustifyH("LEFT")
    blurb:SetJustifyV("TOP")
    blurb:SetTextColor(K.muted[1], K.muted[2], K.muted[3])

    Label(tcfg, "Kills", 16, -150, 11, K.muted, 52, "CENTER")
    Label(tcfg, "Banner title", 76, -150, 11, K.muted, 190)
    Label(tcfg, "Voice line", 280, -150, 11, K.muted, 150)
    Label(tcfg, "Color", 448, -150, 11, K.muted, 40)

    local scroll = CreateFrame("ScrollFrame", "DezzStreakTiersScroll", tcfg, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", tcfg, "TOPLEFT", 16, -168)
    scroll:SetPoint("BOTTOMRIGHT", tcfg, "BOTTOMRIGHT", -34, 104)
    local P = CreateFrame("Frame", nil, scroll)
    P:SetSize(576, 100)
    scroll:SetScrollChild(P)

    local function list() return DB[tab] end
    local function Resort()
        table.sort(list(), function(a, b) return a.n < b.n end)
        RebuildTiers()
        Refresh()
    end

    -- colour chooser: all ten colours at once
    local pal = CreateFrame("Frame", nil, tcfg)
    pal:SetSize(#PALETTE * 28 + 12, 40)
    pal:SetFrameStrata("TOOLTIP")
    local palBg = pal:CreateTexture(nil, "BACKGROUND")
    palBg:SetAllPoints(pal)
    palBg:SetColorTexture(0.1, 0.12, 0.16, 1)
    Outline(pal, 1, 1, 1, 0.35)
    pal:Hide()
    local palRow
    for k, c in ipairs(PALETTE) do
        local b = CreateFrame("Button", nil, pal)
        b:SetSize(24, 24)
        b:SetPoint("LEFT", pal, "LEFT", 8 + (k - 1) * 28, 0)
        local edge = b:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints(b)
        edge:SetColorTexture(1, 1, 1, 0.6)
        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
        tex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        DezzStreakTheme.Reg(function() tex:SetColorTexture(c[1], c[2], c[3], 1) end) -- c is the live PALETTE row
        b:SetScript("OnClick", function()
            local t = palRow and list()[palRow]
            pal:Hide()
            if t then t.c = k RebuildTiers() Refresh() end
        end)
    end

    local function MakeRow(i)
        local f = CreateFrame("Frame", nil, P)
        f:SetSize(576, 40)
        f:SetPoint("TOPLEFT", P, "TOPLEFT", 0, -((i - 1) * 40))
        local r = { f = f }
        r.bg = f:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(f)
        r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.n = EditField(f, 52, 26, 13)
        r.n:SetPoint("LEFT", f, "LEFT", 0, 0)
        r.n:SetJustifyH("CENTER")
        r.n:SetMaxLetters(4)
        r.t = EditField(f, 196, 26, 14)
        r.t:SetPoint("LEFT", f, "LEFT", 60, 0)
        r.t:SetMaxLetters(24)
        r.s = EditField(f, 160, 26, 12)
        r.s:SetPoint("LEFT", f, "LEFT", 264, 0)
        r.s:SetMaxLetters(30)
        r.sw = CreateFrame("Button", nil, f)
        r.sw:SetSize(32, 26)
        r.sw:SetPoint("LEFT", f, "LEFT", 432, 0)
        local edge = r.sw:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints(r.sw)
        edge:SetColorTexture(1, 1, 1, 0.65)
        r.sw.tex = r.sw:CreateTexture(nil, "ARTWORK")
        r.sw.tex:SetPoint("TOPLEFT", r.sw, "TOPLEFT", 2, -2)
        r.sw.tex:SetPoint("BOTTOMRIGHT", r.sw, "BOTTOMRIGHT", -2, 2)
        r.test = FlatButton(f, "Test", 56, 26, nil)
        r.test:SetPoint("LEFT", f, "LEFT", 472, 0)
        r.del = FlatButton(f, "X", 28, 26, nil, "danger")
        r.del:SetPoint("LEFT", f, "LEFT", 536, 0)

        local function cur() return list()[i] end
        local function applyN(self)
            local t = cur()
            if not t then return end
            local v = tonumber(self:GetText())
            self:ClearFocus()
            if not v then self:SetText(tostring(t.n)) return end
            v = math.max(tab == "multis" and 2 or 1, math.min(9999, math.floor(v)))
            if v ~= t.n then t.n = v Resort() else self:SetText(tostring(v)) end
        end
        r.n:SetScript("OnEnterPressed", applyN)
        r.n:SetScript("OnEditFocusLost", applyN)
        r.n:SetScript("OnEscapePressed", function(self) local t = cur() if t then self:SetText(tostring(t.n)) end self:ClearFocus() end)
        local function applyT(self)
            local t = cur()
            if not t then return end
            local v = self:GetText():gsub("^%s+", ""):gsub("%s+$", "")
            if v == "" then self:SetText(t.t) else t.t = v RebuildTiers() end
            self:ClearFocus()
        end
        r.t:SetScript("OnEnterPressed", applyT)
        r.t:SetScript("OnEditFocusLost", applyT)
        r.t:SetScript("OnEscapePressed", function(self) local t = cur() if t then self:SetText(t.t) end self:ClearFocus() end)
        local function applyS(self)
            local t = cur()
            if not t then return end
            t.s = self:GetText()
            RebuildTiers()
            self:ClearFocus()
        end
        r.s:SetScript("OnEnterPressed", applyS)
        r.s:SetScript("OnEditFocusLost", applyS)
        r.s:SetScript("OnEscapePressed", function(self) local t = cur() if t then self:SetText(t.s or "") end self:ClearFocus() end)
        r.sw:SetScript("OnClick", function()
            if pal:IsShown() and palRow == i then pal:Hide() return end
            palRow = i
            pal:ClearAllPoints()
            pal:SetPoint("TOPRIGHT", r.sw, "BOTTOMRIGHT", 20, -2)
            pal:Show()
        end)
        r.test:SetScript("OnClick", function()
            local t = cur()
            if not t then return end
            if tab == "tiers" then PreviewTier(t.n) else PreviewMulti(t.n) end
        end)
        r.del:SetScript("OnClick", function()
            if list()[i] then table.remove(list(), i) RebuildTiers() Refresh() end
        end)
        return r
    end

    local BLURB = {
        tiers = "Kill streaks count kills in a row without dying. Each row fires when your streak reaches that number, and the streak starts over when you die.",
        multis = "Multi-kills count kills landed close together (set the chain time in the main settings). Each row fires at that chain size, and a bigger chain keeps the biggest title.",
    }
    function Refresh()
        pal:Hide()
        blurb:SetText(BLURB[tab])
        for key, b in pairs(tabBtns) do b:SetSelected(key == tab) end
        local l = list()
        for i = 1, #l do
            if not rows[i] then rows[i] = MakeRow(i) end
            local t, r = l[i], rows[i]
            r.n:SetText(tostring(t.n))
            r.t:SetText(t.t or "")
            r.s:SetText(t.s or "")
            r.t:SetCursorPosition(0)
            r.s:SetCursorPosition(0)
            local c = PALETTE[t.c or 1] or PALETTE[1]
            r.sw.tex:SetColorTexture(c[1], c[2], c[3], 1)
            r.t:SetTextColor(c[1], c[2], c[3])
            r.f:Show()
        end
        for i = #l + 1, #rows do rows[i].f:Hide() end
        P:SetHeight(math.max(34, #l * 40 + 6))
        if #l * 40 + 6 <= (scroll:GetHeight() or 0) then scroll:SetVerticalScroll(0) end
    end

    local function Btn(text, w, x, fromRight, kind, fn)
        local b = FlatButton(tcfg, text, w, 32, fn, kind)
        if fromRight then b:SetPoint("BOTTOMRIGHT", tcfg, "BOTTOMRIGHT", -x, 14) else b:SetPoint("BOTTOMLEFT", tcfg, "BOTTOMLEFT", x, 14) end
    end
    Btn("Add row", 90, 20, false, "normal", function()
        local l = list()
        if #l >= MAX_TIERS then Out("DezzStreak: " .. MAX_TIERS .. " rows is the limit.") return end
        local last = l[#l]
        local entry
        if tab == "tiers" then
            entry = { n = (last and last.n or 0) + 2, t = "New Tier", s = "", c = (#l % #PALETTE) + 1 }
        else
            entry = { n = (last and last.n or 1) + 1, t = "New Multi", s = "", c = (#l % #PALETTE) + 1 }
        end
        l[#l + 1] = entry
        Resort()
        for i, t in ipairs(list()) do
            if t == entry and rows[i] then
                -- scroll only when the new row would be below the visible area; if every row fits, stay at the top
                local viewH = scroll:GetHeight() or 0
                local need = i * 40 + 6
                scroll:SetVerticalScroll(need > viewH and (need - viewH) or 0)
                rows[i].t:SetFocus()
                rows[i].t:HighlightText()
            end
        end
    end)
    Btn("Add more names", 130, 118, false, "normal", function()
        local l, pack = list(), (tab == "tiers") and FUN_PACK or MORE_MULTIS
        local have = {}
        for _, t in ipairs(l) do have[t.n] = true end
        for _, t in ipairs(pack) do
            if not have[t.n] and #l < MAX_TIERS then l[#l + 1] = { n = t.n, t = t.t, s = "", c = t.c } end
        end
        Resort()
    end)
    Btn("Reset to defaults", 140, 20, true, "ghost", function()
        local streaks = tab == "tiers"
        DezzStreakKit.Confirm({
            title = streaks and "Reset the streak names?" or "Reset the multi-kill names?",
            lines = { streaks and "Puts back the eight classic streak names, counts and colors."
                    or "Puts back Double, Triple, Quadra and Penta Kill.",
                "Names you added or changed here are lost.",
                "Keeps your stats, your messages and every other setting." },
            yes = "Reset the names",
            onYes = function()
                DB[tab] = CopyList(streaks and DEFAULT_TIERS or DEFAULT_MULTIS)
                RebuildTiers()
                Refresh()
            end,
        })
    end)

    local cb = DezzStreakKit.Check(tcfg, 546, "Show banner titles in ALL CAPS (off = exactly as typed above)",
        function() return DB.bannerCaps end, function(v) DB.bannerCaps = v and true or false end)
    cb:SetPoint("BOTTOMLEFT", tcfg, "BOTTOMLEFT", 16, 68)
    tcfg.Refresh = function() Refresh() cb:Sync() end
    DezzStreakTheme.Reg(function() if tcfg:IsShown() and DB then Refresh() end end)
    return tcfg
end



-- master switch: off hides the counter and banner, stops counting and stops every yell and post
local function SetEnabled(on)
    DB.enabled = on and true or false
    if FIND and FIND.KLCompat then pcall(FIND.KLCompat, true) end -- off puts the Kill List's own alerts back, on switches the doubles off again
    if not DB.enabled then
        streak, multi, lastKill, yelledRecord = 0, 0, 0, false
        banner:Hide()
        flash:Hide()
        wipe(pendingYell)
    end
    UpdateCounter()
    if cfg and cfg.Refresh then cfg.Refresh() end
    Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. (DB.enabled and "is ON." or "is OFF (nothing is counted, shown or said). /dezz on to turn it back on."))
end


---------------------------------------------------------------- minimap button
-- left click: settings    right click: ON/OFF    shift-left click: preview a 5 kill streak    drag: move around the minimap
;(function() -- own function scope: the main chunk is close to Lua's 200 local limit
    -- the kit's minimap button keeps its angle and whether it's hidden in a table; DezzStreak keeps them as
    -- DB.mmAngle and DB.mmShow (saved before 1.0.0), so this table reads and writes those
    local store = setmetatable({}, {
        __index = function(_, k)
            if not DB then return nil end
            if k == "minimapAngle" then return DB.mmAngle end
            if k == "minimapHide" then return DB.mmShow == false end
        end,
        __newindex = function(_, k, v)
            if not DB then return end
            if k == "minimapAngle" then DB.mmAngle = v % 360 end
            if k == "minimapHide" then DB.mmShow = not v end
        end,
    })
    local mm = DezzStreakKit.MinimapButton({
        -- the Alliance and Horde shields, the game's own round minimap art for PvP (file 136454 in this client)
        name = "DezzStreakMinimapButton", letter = "D", icon = "Interface\\Minimap\\Tracking\\BattleMaster", angle = 215,
        store = function() return store end,
        onLeft = function()
            if IsShiftKeyDown and IsShiftKeyDown() then SlashCmdList.DEZZSTREAK("test 5")
            else SlashCmdList.DEZZSTREAK("") end
        end,
        onRight = function() SetEnabled(not DB.enabled) end,
        tip = function(tt)
            local T = DezzStreakKit.T
            tt:AddLine("DezzStreak", T.accent[1], T.accent[2], T.accent[3])
            tt:AddLine(DB.enabled and "ON" or "OFF (nothing is counted)", DB.enabled and 0.4 or 1, DB.enabled and 1 or 0.4, 0.4)
            tt:AddDoubleLine("Streak", tostring(streak), 0.8, 0.8, 0.85, 1, 1, 1)
            tt:AddDoubleLine("Session best", tostring(sessionBest), 0.8, 0.8, 0.85, 1, 1, 1)
            tt:AddDoubleLine("All-time best", tostring(DB.best or 0), 0.8, 0.8, 0.85, 1, 1, 1)
            tt:AddDoubleLine("Total kills", tostring(DB.kills or 0), 0.8, 0.8, 0.85, 1, 1, 1)
            tt:AddLine(" ")
            tt:AddLine("Left click: settings", T.dim[1], T.dim[2], T.dim[3])
            tt:AddLine("Right click: turn ON or OFF", T.dim[1], T.dim[2], T.dim[3])
            tt:AddLine("Shift click: preview a streak", T.dim[1], T.dim[2], T.dim[3])
            tt:AddLine("Drag: move this button", T.dim[1], T.dim[2], T.dim[3])
        end,
    })
    if not mm then function MMRefresh() end return end
    -- the live streak, shown on the button while one is running
    local num = mm:CreateFontString(nil, "OVERLAY")
    ApplyFont(num, FONT_COND, 12, "THICKOUTLINE")
    num:SetPoint("BOTTOMRIGHT", mm, "BOTTOMRIGHT", 2, -2)

    function MMRefresh()
        if not DB then return end
        mm:Sync()
        -- dimmed while off: the icon, or the letter if the game wouldn't load the icon
        local face = mm.icon or mm.letter
        face:SetAlpha(DB.enabled and 1 or 0.4)
        if DB.enabled and streak > 0 then
            local _, last = TierFor(streak)
            local c = last and last[3] or DezzStreakTheme.cur.a
            num:SetTextColor(c[1], c[2], c[3])
            num:SetText(tostring(streak))
        else
            num:SetText("")
        end
    end
end)()


---------------------------------------------------------------- commands
SLASH_DEZZSTREAK1, SLASH_DEZZSTREAK2 = "/dezz", "/ks"
SlashCmdList["DEZZSTREAK"] = function(msg)
    local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    Act("command " .. (cmd == "" and "open" or cmd))
    if cmd == "test" or cmd == "testlist" then
        -- previews use the real announce and yell rules, then put the real streak and stats back
        local keep = { streak, multi, lastKill, yelledRecord, DB.best, DB.kills, DB.listKills, DB.bounty, sessionBest }
        streak, multi, lastKill, yelledRecord = 0, 0, 0, false
        testing = true
        if cmd == "testlist" then
            RegisterKill("Test Target", nil, true, { f = "Test", l = "Target", b = 1500, r = "Camped my corpse", ab = "Buddy" })
        else
            for _ = 1, math.min(200, math.max(1, tonumber(arg) or 5)) do RegisterKill("Testdummy", nil, true) end
        end
        testing = false
        streak, multi, lastKill, yelledRecord = keep[1], keep[2], keep[3], keep[4]
        DB.best, DB.kills, DB.listKills, DB.bounty = keep[5], keep[6], keep[7], keep[8]
        sessionBest = keep[9]
        UpdateCounter()
    elseif cmd == "bl" or cmd == "blacklist" then
        if arg == "sync" then
            BLX.Send(true)
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Black List sent to your guild and group; asking for theirs.")
        else
            local mine, n, rec = BLX.Mine(), 0, {}
            for _, e in pairs(DB.bl) do n = n + 1 rec[#rec + 1] = e end
            table.sort(rec, function(a, b) return a.u > b.u end)
            Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Black List: %d of yours (from the Kill List addon's Black List), %d received from others."):format(#mine, n))
            for i = 1, math.min(10, #rec) do
                Out(("  %s  %s  (from %s)"):format(rec[i].n, BLX.FlagText(rec[i].f), tostring(rec[i].by)))
            end
            if #rec > 10 then Out(("  ...and %d more"):format(#rec - 10)) end
            if not NexiumBlackListDB then Out("  The Black List part of the Kill List addon isn't loaded, so only received entries are here.") end
        end
    elseif cmd == "chat" then
        if arg ~= "" then DB.chatTab = arg end
        if cfg and cfg.Refresh then cfg.Refresh() end
        Out(ChatFrameByName(DB.chatTab) and ("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r chat lines go to the " .. DB.chatTab .. " tab.")
            or ("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r no chat tab called " .. tostring(arg ~= "" and arg or DB.chatTab) .. ": using the main one. /dezz chat <tab name>"))
    elseif cmd == "scan" then
        -- what the addon can see right now, and why each unit is or is not counted. Kept in DB.lastScan too (saved at the
        -- next /reload or logout), so it can be read from the saved file. The owner, 8 Dec 2026: "it has 4 nearby on the
        -- thing when i see legit 10".
        local n = 0
        local kept = {}
        local Out = function(line) Out(line) kept[#kept + 1] = line end
        local function look(u)
            local ok, ex = pcall(UnitExists, u)
            if not (ok and Plain(ex) == true) then return end
            n = n + 1
            local name, _, lvl, why = ReadUnit(u)
            if name then Out(("  %s: %s L%s  COUNTED (%s)"):format(u, name, tostring(lvl or "?"), why))
            else Out(("  %s: refused: %s"):format(u, tostring(select(2, ReadUnit(u))))) end
        end
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r units visible right now:")
        for _, u in ipairs({ "target", "mouseover", "focus", "softenemy", "targettarget" }) do look(u) end
        for i = 1, 40 do look("nameplate" .. i) end
        if IsInRaid and IsInRaid() then for i = 1, 40 do look("raid" .. i .. "target") end
        elseif IsInGroup and IsInGroup() then for i = 1, 4 do look("party" .. i .. "target") end end
        Out(("  kills: %d PARTY_KILL events received, %d counted as yours%s"):format(partySeen, partyCounted,
            partySeen == 0 and " (none yet: kill something, then run this again)" or ""))
        Out(("  %d unit(s) found. Enemy nameplates (V) = %s, show all = %s, distance = %s"):format(n, tostring(NPGet("nameplateShowEnemies")), tostring(NPGet("nameplateShowAll")), tostring(NPGet("nameplateMaxDistance"))))
        local plates = C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
        Out(("  nameplates the game lists: %s; on the nearby list: %d"):format(plates and tostring(#plates) or "?", (function()
            local c = 0 for _ in pairs(radarSeen) do c = c + 1 end return c end)()))
        DB.lastScan = { at = GetServerTime and GetServerTime() or time(), lines = kept }
    elseif cmd == "debug" then
        DB.debug = not DB.debug
        Out("DezzStreak: debug " .. (DB.debug and "on: honor messages and kill events will be printed." or "off."))
    elseif cmd == "add" then
        local ok, full = pcall(function()
            if UnitExists("target") and UnitIsPlayer("target") and UnitCanAttack("player", "target") then return UnitFull("target") end
        end)
        if ok and full then
            if ListLookup(full) then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r " .. full .. " is already on the Kill List.")
            else AddToKillList(full) end
        else
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r Target an enemy player first, then /dezz add.")
        end
    elseif cmd == "radartest" then
        RadarAdd("Testenemy", "ROGUE", 60, false)
        RadarAdd("Listedfoe", "MAGE", 58, false)
        RadarRefresh()
    elseif cmd == "kills" then
        local list = KillRows()
        Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r total kills: %d, different players: %d  (* = count from the Kill List addon)"):format(DB.kills or 0, #list))
        for i = 1, math.min(10, #list) do
            local r = list[i]
            Out(("  %d.  %s  x%d%s%s"):format(i, r.name, r.n, r.star and "*" or "", r.place and ("  last: " .. r.place .. (r.x and (" (%.1f, %.1f)"):format(r.x, r.y) or "")) or ""))
        end
        local zv, nv = TopPlace(DB.killPlaces)
        if zv then Out(("  most kills in: %s (%d)"):format(zv, nv)) end
        if #list > 10 then Out(("  ...and %d more"):format(#list - 10)) end
    elseif cmd == "hate" then
        local arg = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if arg:lower() == "clear" then DB.hated = "" Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r no hated guilds.")
        elseif arg ~= "" then DB.hated = arg Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r hated guilds: " .. arg)
        else Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r hated guilds: " .. ((DB.hated and DB.hated ~= "") and DB.hated or "none") .. "  (/dezz hate Guild One, Guild Two  or  /dezz hate clear)") end
        RadarRefresh()
    elseif cmd == "range" then
        -- what the game answers for your current target, check by check
        local R = DezzStreakRNG
        if not UnitExists("target") then Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r range: target someone first.") return end
        local ex = R.Exact("target")
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r range to target: " .. (R.Text("target") or "unknown (the game would not answer)")
            .. (ex and "  (exact number from the game)" or "  (from item checks)"))
        for _, line in ipairs(R.Report("target")) do Out("  " .. line) end
    elseif cmd == "kl" then
        FIND.KLCompat(false)
    elseif cmd == "theme" or cmd == "colors" then
        local T = DezzStreakTheme
        local t = T.Find(arg)
        if not t then
            local names = {}
            for _, x in ipairs(T.list) do names[#names + 1] = x.name end
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r color profiles: " .. table.concat(names, ", ") .. ". Now: " .. T.cur.name .. ". /dezz theme <name>")
        else
            DB.theme = t.id
            T.Apply(t.id)
            UpdateCounter()
            if cfg and cfg.Refresh then cfg.Refresh() end
            Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r colors: " .. t.name)
        end
    elseif cmd == "pause" then
        FIND.PauseToggle()
    elseif cmd == "perf" then
        -- times each part of an announcement on its own, so a stall can be pinned on one of them
        local clock = debugprofilestop or function() return GetTime() * 1000 end
        local function timed(label, fn)
            local t0 = clock()
            local ok, err = pcall(fn)
            local ms = clock() - t0
            Out(("  %-28s %7.1f ms%s"):format(label, ms, ok and "" or ("   error: " .. tostring(err))))
            return ms
        end
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r timing each part (a stall of seconds would show here as thousands of ms):")
        local hasTts = C_VoiceChat and C_VoiceChat.SpeakText
        if hasTts then
            local vid = 0
            timed("TTS: voice list", function()
                local v = C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
                vid = (v and v[1] and v[1].voiceID) or 0
            end)
            local dest = (Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback) or 1
            timed("TTS: first spoken line", function() C_VoiceChat.SpeakText(vid, "Unstoppable", dest, 1, 100) end)
            timed("TTS: second spoken line", function() C_VoiceChat.SpeakText(vid, "Rampage", dest, 1, 100) end)
        else
            Out("  TTS is not available in this game.")
        end
        timed("banner and flash", function() ShowBanner("PERF TEST", "timing", "", PALETTE[5] or PALETTE[1], 1) end)
        timed("game sound", function() PlaySound(8959) end)
        timed("counter update", function() UpdateCounter() end)
        timed("where am I (zone, spot)", function() Where() end)
        timed("Kill List lookup", function() ListLookup("Nobody Here") end)
        timed("kill and death lists", function() KillRows() end)
        timed("nearby scan (one pass)", function() RadarTick(1) end)
        timed("Black List read", function() BLX.Mine() end)
        Out("  If TTS shows a large number, the spoken callouts are the stall: turn off Spoken callouts on the Display tab.")
    elseif cmd == "lang" or cmd == "languages" then
        local names = {}
        for i = 1, (GetNumLanguages and GetNumLanguages() or 0) do
            local n = GetLanguageByIndex(i)
            if n then names[#names + 1] = n end
        end
        Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r this character can speak: %s"):format(#names > 0 and table.concat(names, ", ") or "(the game lists none)"))
        Out(("  chosen for yells and says: %s  ->  %s"):format(DB.lang ~= "" and DB.lang or "(none)", FindLanguage(DB.lang) and "will be used" or "NOT known, so your normal language is used"))
        Out("  Group, raid warning and guild messages never use a language (the game ignores it there).")
    elseif cmd == "deaths" then
        local list = {}
        for _, r in pairs(DB.killedBy) do list[#list + 1] = r end
        table.sort(list, function(a, b) if (a.n or 0) ~= (b.n or 0) then return (a.n or 0) > (b.n or 0) end return (a.a or 0) > (b.a or 0) end)
        Out(("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r killed by players: %d times, %d different players"):format(DB.deathsToPlayers or 0, #list))
        for i = 1, math.min(10, #list) do Out(("  %d.  %s  x%d%s"):format(i, list[i].name, list[i].n or 0, (list[i].a or 0) > 0 and (("  (+%d assists)"):format(list[i].a)) or "")
            .. (list[i].place and ("  last: " .. list[i].place .. (list[i].x and (" (%.1f, %.1f)"):format(list[i].x, list[i].y) or "")) or "")) end
        local zk, nk = TopPlace(DB.deathPlaces)
        if zk then Out(("  most deaths in: %s (%d)"):format(zk, nk)) end
        if #list > 10 then Out(("  ...and %d more"):format(#list - 10)) end
    elseif cmd == "reset" then
        -- asks first: this wipes the all-time best, total kills, and every kill and death record (all characters)
        DezzStreakKit.Confirm({
            title = "Reset all stats?",
            lines = { "Erases your all-time best, total kills, everyone you killed,",
                "who killed you, the places, and every character's totals.",
                "This can't be undone.",
                "Keeps your settings, and the Kill List add-on is not touched." },
            yes = "Reset everything",
            onYes = function() SlashCmdList.DEZZSTREAK("resetnow") end,
        })
    elseif cmd == "resetnow" then
        streak, multi, lastKill, yelledRecord, sessionBest = 0, 0, 0, false, 0
        DB.best, DB.kills, DB.listKills, DB.bounty = 0, 0, 0, 0
        DB.victims = {}
        DB.killedBy, DB.deathsToPlayers, DB.killPlaces, DB.deathPlaces = {}, 0, {}, {}
        DB.chars = {}
        UpdateCounter()
        if RecordsRefresh then pcall(RecordsRefresh) end
        if CfgStats then CfgStats() end
        Out("DezzStreak: all stats reset.")
    elseif cmd == "resetsession" then
        DezzStreakKit.Confirm({
            title = "Reset this session?",
            lines = { "Your current streak and session best go back to 0.",
                "Keeps your all-time best, total kills and every record." },
            yes = "Reset session",
            onYes = function()
                streak, multi, lastKill, yelledRecord, sessionBest = 0, 0, 0, false, 0
                UpdateCounter()
                if CfgStats then CfgStats() end
                Out("DezzStreak: session reset. Your all-time best and total kills are kept.")
            end,
        })
    elseif cmd == "testtier" then
        PreviewTier(math.max(1, tonumber(arg) or 1))
    elseif cmd == "tiers" then
        local w = BuildTierWindow()
        w.Refresh()
        w:SetScale(math.min(1, (UIParent:GetHeight() - 40) / 640))
        w:SetShown(not w:IsShown())
    elseif cmd == "resetpos" then
        DB.pos = nil
        counter:ClearAllPoints()
        counter:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -160)
        DB.radarPos = nil
        DB.ptrX, DB.ptrY = 0, 0
        if not (InCombatLockdown and InCombatLockdown()) then
            radarFrame:ClearAllPoints()
            radarFrame:SetPoint("TOP", UIParent, "TOP", 0, -190)
        end
        Out("DezzStreak: counter moved back to the top left and the nearby list to the top middle.")
    elseif cmd == "minimap" then
        DB.mmShow = not (DB.mmShow ~= false)
        MMRefresh()
        if cfg and cfg.Refresh then cfg.Refresh() end
        Out("" .. DezzStreakTheme.ui.brand .. "DezzStreak|r minimap button " .. (DB.mmShow and "shown." or "hidden. /dezz minimap brings it back."))
    elseif cmd == "on" then
        SetEnabled(true)
    elseif cmd == "off" then
        SetEnabled(false)
    elseif cmd == "toggle" then
        SetEnabled(not DB.enabled)
    elseif cmd == "help" then
        Out("/dezz on   /dezz off   /dezz settings   /dezz test [n]   /dezz testlist   /dezz deaths   /dezz range   /dezz kl   /dezz theme   /dezz pause   /dezz perf   /dezz lang   /dezz bl [sync]   /dezz chat <tab>   /dezz scan   /dezz debug   /dezz add   /dezz kills   /dezz radartest   /dezz resetsession   /dezz reset   /dezz resetpos   /dezz tiers   /dezz minimap")
    else
        local c = BuildConfig()
        c.Refresh()
        c:SetScale(math.min(1, (UIParent:GetHeight() - 40) / 620))
        c:SetShown(not c:IsShown())
    end
end
