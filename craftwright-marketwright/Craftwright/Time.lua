-- How long things take you: crafting, trips, and clicks at the auction house. Each figure starts from what the game
-- says (a recipe's cast time, a trip's straight-line distance at running speed) and is replaced by what you actually
-- take once there are a few measurements: the middle (median) of the last few, kept in CraftwrightDB.times.
-- Nothing here is a number from memory. Where the game says nothing (buying, listing), a figure is unknown until
-- it's been measured, and what can't be timed yet is left out and said so.
local _, CW = ...
local Tm = {}
CW.Time = Tm

Tm.KEEP = 15     -- measurements kept of each thing
Tm.ENOUGH = 3    -- how many before a figure counts as yours
Tm.RUN = 7       -- yards a second: the game's running speed (GetUnitSpeed while running), as CW.DistanceText uses
Tm.CLICK_GAP = 60     -- seconds: a longer wait between two purchases (or two listings) isn't one click's time
Tm.TRIP_MAX = 30 * 60 -- seconds: a longer trip was a detour (a fight, a break), not the way there

local function Store()
  local DB = CW.DB()
  if not DB then return nil end
  DB.times = DB.times or {}
  local t = DB.times
  t.craft, t.buy, t.list, t.trip, t.tripRatio = t.craft or {}, t.buy or {}, t.list or {}, t.trip or {}, t.tripRatio or {}
  return t
end
Tm.Store = Store

local function Add(list, v)
  list[#list + 1] = math.floor(v * 100 + 0.5) / 100
  while #list > Tm.KEEP do table.remove(list, 1) end
end

function Tm.Median(list)
  if not list or #list == 0 then return nil end
  local s = {}
  for i, v in ipairs(list) do s[i] = v end
  table.sort(s)
  local n = #s
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

-- A recipe's cast time in seconds, as the game gives it (nil when it doesn't): C_Spell.GetSpellInfo's castTime, or
-- the older GetSpellInfo's 4th value, both in milliseconds.
function Tm.CastTime(spell)
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, spell)
    if ok and type(info) == "table" and type(info.castTime) == "number" then return info.castTime / 1000 end
  end
  if GetSpellInfo then
    local ok, _, _, _, ms = pcall(GetSpellInfo, spell)
    if ok and type(ms) == "number" then return ms / 1000 end
  end
  return nil
end

-- One craft of a recipe: seconds, and whether that's yours ("measured") or the game's cast time ("cast", which
-- leaves out the moment between casts). nil when neither is known.
function Tm.Craft(spell)
  local st = Store()
  local list = st and st.craft[spell]
  if list and #list >= Tm.ENOUGH then return Tm.Median(list), "measured" end
  local c = Tm.CastTime(spell)
  if c then return c, "cast" end
  return nil
end

-- One purchase, or one listing, at the auction house: seconds once measured, else nil.
function Tm.Click(kind)
  local st = Store()
  local list = st and st[kind]
  if list and #list >= Tm.ENOUGH then return Tm.Median(list), "measured" end
  return nil
end

-- A trip of a kind ("ah", "vendor", "trainer", "bank", "mail", "station"): seconds and how it's known. With the
-- straight-line yards: at running speed, times how much longer your trips of that kind have taken than that
-- ("measured") or not ("straight"). Without: your trips of that kind ("measured"), else nil.
function Tm.Trip(kind, yards)
  local st = Store()
  local ratio = st and st.tripRatio[kind]
  if yards then
    local sec = yards / Tm.RUN
    if ratio and #ratio >= Tm.ENOUGH then return sec * Tm.Median(ratio), "measured" end
    return sec, "straight"
  end
  local list = st and st.trip[kind]
  if list and #list >= Tm.ENOUGH then return Tm.Median(list), "measured" end
  return nil
end

-- How many measurements there are of a thing: (kind, key) as stored.
function Tm.Count(kind, key)
  local st = Store()
  local l = st and st[kind]
  if key ~= nil then l = l and l[key] end
  return l and #l or 0
end

-- "45 sec", "12 min", "1 hr 20 min".
function Tm.Text(sec)
  if not sec then return "?" end
  sec = math.floor(sec + 0.5)
  if sec < 60 then return math.max(1, sec) .. " sec" end
  local m = math.floor(sec / 60 + 0.5)
  if m < 60 then return m .. " min" end
  local h, r = math.floor(m / 60), m % 60
  return h .. " hr" .. (r > 0 and (" " .. r .. " min") or "")
end

-- For a narrow cell: "45s", "12m", "1h20", "14h".
function Tm.Short(sec)
  if not sec then return "?" end
  sec = math.floor(sec + 0.5)
  if sec < 60 then return math.max(1, sec) .. "s" end
  local m = math.floor(sec / 60 + 0.5)
  if m < 60 then return m .. "m" end
  local h, r = math.floor(m / 60), m % 60
  if h >= 10 or r == 0 then return math.floor(m / 60 + 0.5) .. "h" end
  return h .. "h" .. (r < 10 and "0" or "") .. r
end

---------------------------------------------------------------------------------------------------------------------
-- Measuring

local S = CW.S
local lastStart = {}     -- the spell being crafted in a run: { spell, at } of its last cast's start
local lastClick = {}     -- at the auction house: when the last purchase / listing went through
local trip               -- the trip under way: { kind, at, yards }

function Tm.NoteCraft(spell, gap)
  local st = Store()
  if not st or not gap or gap <= 0 then return end
  -- a pause (a break, a fight) isn't a craft's time: no more than three casts' worth, or a cast and 10 seconds
  local cast = Tm.CastTime(spell) or 0
  if gap > math.max(3 * cast, cast + 10) then return end
  st.craft[spell] = st.craft[spell] or {}
  Add(st.craft[spell], gap)
end

-- A cast started: one of a run of the same recipe (S.crafting) is timed from the start of the one before it, so the
-- moment between casts counts.
function Tm.CastStarted(spell, now)
  local c = S.crafting
  if not (c and c.spell == spell) then lastStart.spell = nil return end
  if lastStart.spell == spell and lastStart.run == c then Tm.NoteCraft(spell, now - lastStart.at) end
  lastStart.spell, lastStart.at, lastStart.run = spell, now, c
end

-- A purchase or a listing went through: timed from the one before it, while the auction house stayed open.
function Tm.Clicked(kind, now)
  local st = Store()
  if not st then return end
  local prev = lastClick[kind]
  lastClick[kind] = now
  if prev and now - prev > 0 and now - prev <= Tm.CLICK_GAP then Add(st[kind], now - prev) end
end
function Tm.AHClosed() lastClick = {} end

-- A trip: started (CW.GoTo), and ended at the place it was for (arrived) or not.
function Tm.TripStarted(kind, yards, now) trip = { kind = kind, at = now, yards = yards } end
function Tm.TripEnded(arrived, now)
  local t = trip
  trip = nil
  if not (t and arrived) then return end
  local st = Store()
  local sec = now - t.at
  if not st or sec <= 0 or sec > Tm.TRIP_MAX then return end
  st.trip[t.kind] = st.trip[t.kind] or {}
  Add(st.trip[t.kind], sec)
  if t.yards and t.yards > 20 then
    st.tripRatio[t.kind] = st.tripRatio[t.kind] or {}
    Add(st.tripRatio[t.kind], sec / (t.yards / Tm.RUN))
  end
end
function Tm.Trip_() return trip end

-- What's open that ends a trip of each kind (S.ctx's flags, set as each window opens).
local CTX = { ah = "ah", vendor = "merchant", trainer = "trainer", bank = "bank", mail = "mail" }

-- Hooked into Craftwright's own functions once they're all defined (from PLAYER_LOGIN, on or off: /craft on later must
-- find them in place). Nothing is timed while Craftwright is off.
function Tm.Hook()
  if Tm.hooked then return end
  Tm.hooked = true
  local goTo, endRoute, ahDone = CW.GoTo, CW.EndRoute, CW.AHDone
  CW.EndRoute = function(...)
    local r = S.route
    if r and trip then
      local arrived
      if r.kind == "station" then
        local d = CW.RouteVector and CW.RouteVector()
        arrived = d ~= nil and d < 5
      else
        arrived = S.ctx and S.ctx[CTX[r.kind] or r.kind] and true or false
      end
      Tm.TripEnded(arrived, GetTime())
    end
    return endRoute(...)
  end
  CW.GoTo = function(...)
    local out = goTo(...)
    if S.route and CW.On() then
      local d = CW.RouteVector and CW.RouteVector()
      Tm.TripStarted(S.route.kind, d, GetTime())
    end
    return out
  end
  CW.AHDone = function(kind, ...)
    if not CW.On() then return ahDone(kind, ...) end
    if kind == "buy" or kind == "recipe" then Tm.Clicked("buy", GetTime())
    elseif kind == "list" or kind == "sell" then Tm.Clicked("list", GetTime()) end
    return ahDone(kind, ...)
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("UNIT_SPELLCAST_START")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
ev:SetScript("OnEvent", function(_, event, unit, _, spell)
  if event == "PLAYER_LOGIN" then Tm.Hook() return end
  local DB = CW.DB()
  if not DB or DB.off then return end
  if event == "UNIT_SPELLCAST_START" then
    if unit == "player" then pcall(Tm.CastStarted, spell, GetTime()) end
  elseif event == "AUCTION_HOUSE_CLOSED" then Tm.AHClosed() end
end)

-- With "my time is worth N gold an hour" set: what a skill point's crafting takes of it, in copper. Only crafting
-- time: it's what differs between one recipe and another (trips and buying come to much the same either way).
function Tm.WayCost(r, w, rate)
  local sec = Tm.Craft(r.spell)
  if not sec then return 0 end
  for _, mk in pairs(w.make or {}) do
    local e = Tm.Craft(mk.spell)
    if e then sec = sec + (mk.per or 0) * e end
  end
  return sec / math.max(1e-6, w.points or 1) * rate * 10000 / 3600
end

-- One route step's crafting: seconds (nil when a recipe's cast time isn't known), and whether it's all measured.
function Tm.StepCraft(st)
  local n = math.ceil((st.crafts or 0) - 1e-9)
  local each, how = Tm.Craft(st.spell)
  if not each then return nil end
  local sec, measured = n * each, how == "measured"
  for _, m in pairs(st.make or {}) do
    local e2, h2 = Tm.Craft(m.spell)
    if not e2 then return nil end
    sec = sec + math.ceil((m.per or 0) * n - 1e-9) * e2
    if h2 ~= "measured" then measured = false end
  end
  return sec, measured
end

---------------------------------------------------------------------------------------------------------------------
-- A leveling route's hands-on time: crafting, buying at the auction house, and the trips it needs (one to each kind
-- of place). Returns { total, craft, buy, trips, buys, tripKinds = { kind = seconds or false }, unknown = { what } },
-- where unknown lists what isn't timed yet (left out of the total).
function Tm.Plan(plan)
  if not (plan and plan.steps) then return nil end
  local K = CW.K
  local out = { craft = 0, buy = 0, trips = 0, buys = 0, tripKinds = {}, unknown = {} }
  local castOnly, ahIds, vendor, lists = false, {}, false, 0
  local resaleAH = (CW.DB() or {}).resale == "ah"
  local held = {}   -- what you hold goes to the first step that needs it, as the route's money has it (CW.PlanMoney)
  for _, st in ipairs(plan.steps) do
    local sec, measured = Tm.StepCraft(st)
    if sec then out.craft = out.craft + sec else out.unknown.craft = true end
    if sec and not measured then castOnly = true end
    local ok, b = pcall(CW.StepBreakdown, st, held)
    for _, l in ipairs(ok and b and b.lines or {}) do
      if not l.made and (l.buy or 0) > 0 then
        if l.kind == "vendor" then vendor = true else ahIds[l.id] = true end
      end
    end
    if resaleAH and (st.back or 0) > 0 then lists = lists + 1 end
    if #CW.StepLearns(st) > 0 then out.tripKinds.trainer = true end
  end
  for _ in pairs(ahIds) do out.buys = out.buys + 1 end
  local buyEach = Tm.Click("buy")
  if out.buys > 0 then
    if buyEach then out.buy = out.buys * buyEach else out.unknown.buy = true end
  end
  local listEach = Tm.Click("list")
  if lists > 0 then
    if listEach then out.buy = out.buy + lists * listEach else out.unknown.list = true end
  end
  if out.buys > 0 or lists > 0 then out.tripKinds.ah = true end
  if vendor then out.tripKinds.vendor = true end
  for kind in pairs(out.tripKinds) do
    local sec = Tm.Trip(kind)
    out.tripKinds[kind] = sec or false
    if sec then out.trips = out.trips + sec else out.unknown.trips = true end
  end
  out.castOnly = castOnly
  out.total = out.craft + out.buy + out.trips
  out.about = castOnly or next(out.unknown) ~= nil or nil
  return out
end

-- "est. 1 hr 20 min" (or without "est." when every part of it is your own measurement).
function Tm.PlanText(t)
  if not t or t.total <= 0 then return nil end
  return (t.about and "est. " or "") .. Tm.Text(t.total)
end

-- The same, worked out no more than every few seconds for one plan (the main window draws often).
function Tm.PlanCached(plan)
  if not plan then return nil end
  local now = GetTime()
  if plan.timeAt and now - plan.timeAt < 5 then return plan.time end
  local ok, t = pcall(Tm.Plan, plan)
  plan.time, plan.timeAt = ok and t or nil, now
  return plan.time
end

-- A plan's time in a tooltip: the total and what it's made of, and what isn't timed yet.
function Tm.PlanLines(t, Line, Double, T)
  if not t then return end
  Double("Your time", Tm.PlanText(t) or "?", T.text, T.text)
  local parts = { "crafting " .. Tm.Text(t.craft) .. (t.castOnly and " (partly the game's cast times)" or "") }
  if t.buy > 0 then parts[#parts + 1] = "buying and listing " .. Tm.Text(t.buy) end
  if t.trips > 0 then parts[#parts + 1] = "trips " .. Tm.Text(t.trips) end
  Line("  " .. table.concat(parts, ", ") .. ".", T.dim)
  local left = {}
  if t.unknown.craft then left[#left + 1] = "crafts whose cast time the game doesn't give" end
  if t.unknown.buy then left[#left + 1] = "buying" end
  if t.unknown.list then left[#left + 1] = "listing" end
  if t.unknown.trips then left[#left + 1] = "trips" end
  if #left > 0 then Line("  Not timed yet, so not counted: " .. table.concat(left, ", ") .. ". Craftwright times them as you do them.", T.dim) end
end
