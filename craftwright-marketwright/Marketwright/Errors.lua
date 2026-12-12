-- Errors in Marketwright's and Craftwright's own files, kept so they reach whoever makes them. The owner, 6 Dec 2026,
-- on a guildmate's error he only heard about: the add-ons should say so themselves.
--
--   Caught:  the game's error handler is wrapped (seterrorhandler), and the one before is always called after, so
--            BugSack and the game's own error window still work. Only errors whose message or stack names a file in
--            Marketwright\ or Craftwright\ are kept. Errors our own guards catch (an event handler's pcall) come in
--            through MW.Caught. With BugGrabber blocking the wrap, its callback is used instead.
--   Kept:    each different error once (MarketwrightDB.errors, the newest E.KEEP), with how many times, when first and
--            last, the message, a short stack, and both add-ons' versions. Nothing in chat unless "Say in chat when an
--            error is caught" is on (/mw errors notice).
--   Sent:    to the collector (the owner's copy, Record.lua) over guild sync, as kind E, and kept until it answers e.
--            The collector keeps guildmates' in MarketwrightDB.errorsIn. /mw errors lists them, the same message from
--            many guildmates as one line. New kinds: copies from before don't hear them, and nothing they send changed.
--   Checks:  Craftwright's check of its recipe book against the game (Book.lua) comes the same way, kind "check": one
--            per profession, sent again only when what it found changed.
--
--   E "id\tby\tversions\tkind\trev\tcount\tfirst\tlast\tmessage" and then the stack, a line each
--   e "by\tid\trev"
local MW = Marketwright
local I = MW.I
local E = {}
MW.Errors = E

E.KEEP = 30           -- different errors kept on this copy, the newest
E.IN_KEEP = 200       -- the collector's, from guildmates
E.MSG_MAX = 300       -- characters of a message
E.STACK_LINES = 5     -- lines of stack kept
E.LINE_MAX = 140      -- characters of a stack line
E.SHOW = 10           -- what /mw errors lists before "all"
E.SEND_EVERY = 60     -- seconds: a new error goes to the collector this soon; a count that only grew, when it announces
local K_ERR, K_ERR_GOT = "E", "e"

local function DB() return I.DB and I.DB() end
local function Short(name) return (tostring(name or "")):gsub("%-.*$", "") end

-- Whether a message or stack names one of our files: "Interface/AddOns/Marketwright/Record.lua:12", either slash.
-- MarketwrightBrain (the Forge's) is not ours.
function E.Ours(s)
  s = tostring(s or "")
  return (s:find("%f[%w]Marketwright[\\/]") or s:find("%f[%w]Craftwright[\\/]")) and true or false
end

-- One line, without the game's wrapping: Marketwright/Record.lua:12: ...
local function Clean(s)
  s = tostring(s or "")
  s = s:gsub('%[string "[@=]?([^"]*)"%]', "%1")
  s = s:gsub("[Ii]nterface[\\/][Aa]dd[Oo]ns[\\/]", "")
  s = s:gsub("[%c]", " ")
  return strtrim and strtrim(s) or s:match("^%s*(.-)%s*$")
end
E.Clean = Clean

-- The same error is the same message, whatever table it happened to name.
function E.Key(msg)
  local k = Clean(msg)
  k = k:gsub("(%a+): 0x%x+", "%1"):gsub("(%a+): %x%x%x%x%x%x%x%x+", "%1")
  return k
end

-- A short stack: the lines naming our files, else the first few.
local function Stack(raw)
  local mine, all = {}, {}
  for line in tostring(raw or ""):gmatch("[^\n]+") do
    local l = Clean(line):sub(1, E.LINE_MAX)
    if l ~= "" then
      all[#all + 1] = l
      if E.Ours(line) and #mine < E.STACK_LINES then mine[#mine + 1] = l end
    end
  end
  if mine[1] then return mine end
  local out = {}
  for i = 1, math.min(3, #all) do out[i] = all[i] end
  return out
end
E.Stack = Stack

local function Versions()
  local R = MW.Record
  return R and R.Versions and R.Versions() or ""
end

local noticed = {}    -- [key]: said in chat this session
local pending = {}    -- caught before the saved file was read

-- Keep one: a new one, or one more of one kept. kind "error" or "check"; key: what makes it the same one. ok: a
-- check's recipes confirmed against the game, "spell,spell,..." (counted toward /craft check's total).
local function Keep(kind, key, msg, stack, t, ok)
  local d = DB()
  if not d then
    if #pending < E.KEEP then pending[#pending + 1] = { kind, key, msg, stack, t, ok } end
    return nil
  end
  d.errors = type(d.errors) == "table" and d.errors or {}
  for _, e in ipairs(d.errors) do
    if e.kind == kind and e.key == key then
      if kind == "check" then
        -- a check sent again only when what it found changed
        local same = e.msg == msg and table.concat(e.stack or {}, "\n") == table.concat(stack or {}, "\n")
          and (e.ok or "") == (ok or "")
        if same then e.n = (e.n or 1) + 1 else e.msg, e.stack, e.ok, e.n, e.rev = msg, stack, ok, 1, (e.rev or 1) + 1 end
      else
        e.n, e.rev = (e.n or 1) + 1, (e.rev or 1) + 1
      end
      e.last, e.v = t, Versions()
      return e, false
    end
  end
  d.errorSeq = (d.errorSeq or 0) + 1
  local e = { id = t .. "-" .. d.errorSeq, kind = kind, key = key, msg = msg, stack = stack, n = 1, first = t, last = t,
              v = Versions(), rev = 1, ok = ok }
  d.errors[#d.errors + 1] = e
  -- past KEEP, the one seen longest ago goes (checks are a handful, one per profession)
  while #d.errors > E.KEEP do
    local old = 1
    for i, x in ipairs(d.errors) do if (x.last or 0) < (d.errors[old].last or 0) then old = i end end
    table.remove(d.errors, old)
  end
  return e, true
end

local function Flush()
  if not (pending[1] and DB()) then return end
  local list = pending
  pending = {}
  for _, p in ipairs(list) do Keep(p[1], p[2], p[3], p[4], p[5], p[6]) end
end

-- An error: kept, logged once, and a line in chat only with the notice on.
local function Catch(msg, stack)
  Flush()
  local text = Clean(msg):sub(1, E.MSG_MAX)
  if text == "" then text = "an error with no message" end
  local key = E.Key(text)
  local e, new = Keep("error", key, text, stack or {}, I.Now())
  if new then I.Log("error caught: %s", text) end
  local d = DB()
  if d and d.errorNotice and not noticed[key] then
    noticed[key] = true
    MW.Say("caught an error: " .. (text:sub(1, 90):gsub("|", "||")) .. ". /mw errors")
  end
  return e
end

-- One of our own guards caught it (a pcall): ours whatever it names, but its stack is gone by now.
function MW.Caught(err, where)
  pcall(Catch, err, { where and ("caught in " .. tostring(where)) or "caught by a guard" })
end

-- Craftwright's check of its book against the game (Book.lua): one per profession, replaced by the next. ok: the
-- recipes of that profession this account has confirmed, "spell,spell,...".
function E.Report(key, msg, lines, ok)
  Flush()
  local out = {}
  for i = 1, math.min(E.STACK_LINES, #(lines or {})) do out[i] = Clean(lines[i]):sub(1, E.LINE_MAX) end
  ok = type(ok) == "string" and ok:match("^[%d,]+$") and ok or nil
  return Keep("check", tostring(key), Clean(msg):sub(1, E.MSG_MAX), out, I.Now(), ok)
end

---------------------------------------------------------------------------------------------------------------------
-- The game's error handler, wrapped

local prev, lastMsg, lastAt, busy
-- an error from the game (the handler, or BugGrabber's callback): kept when it names our files
local function FromGame(msg, raw)
  if not (E.Ours(msg) or E.Ours(raw)) then return end
  -- heard twice (the handler and BugGrabber both): the same error isn't two
  if msg == lastMsg and GetTime() == lastAt then return end
  lastMsg, lastAt = msg, GetTime()
  Catch(msg, Stack(raw))
end

local function Handler(msg, ...)
  if not busy then
    busy = true
    pcall(function() FromGame(msg, debugstack and debugstack(3) or "") end)
    busy = false
  end
  if prev and prev ~= Handler then return prev(msg, ...) end
end
E.Handler = Handler

-- Wrapped once, as the file loads (ahead of most add-ons' own code). Never wrapped again: an add-on that put its own
-- over ours and calls ours would then call itself.
function E.Install()
  if not (seterrorhandler and geterrorhandler) then return false end
  if prev or geterrorhandler() == Handler then return geterrorhandler() == Handler end
  prev = geterrorhandler()
  pcall(seterrorhandler, Handler)
  return geterrorhandler() == Handler
end

-- BugGrabber stops add-ons replacing the handler: what it grabs, from its callback, when ours isn't the handler
local grabbed
function E.Watch()
  if grabbed or not geterrorhandler or geterrorhandler() == Handler then return grabbed or false end
  local bg = rawget(_G, "BugGrabber")
  if type(bg) == "table" and type(bg.RegisterCallback) == "function" then
    grabbed = pcall(bg.RegisterCallback, E, "BugGrabber_BugGrabbed", function(_, err)
      if type(err) == "table" then pcall(FromGame, err.message, err.stack) end
    end)
    if grabbed then I.Log("errors: caught through BugGrabber") end
  end
  return grabbed or false
end
E.Install()
E.Watch()

---------------------------------------------------------------------------------------------------------------------
-- To the collector, and the collector's

local function Collector() return MW.Record and MW.Record.Collector() or false end
local function Heard() return MW.Record and MW.Record.HeardCollector and MW.Record.HeardCollector() end

E.OK = "#ok "   -- the line that carries a check's confirmed recipes: not a finding, not cut to E.LINE_MAX
function E.Text(e)
  local head = table.concat({ e.id, MW.Me(), e.v or "", e.kind or "error", e.rev or 1, e.n or 1, e.first or 0,
                              e.last or 0, (tostring(e.msg or ""):gsub("[%c]", " ")) }, "\t")
  local lines = {}
  for i, l in ipairs(e.stack or {}) do lines[i] = (tostring(l):gsub("[%c]", " ")) end
  if e.ok then lines[#lines + 1] = E.OK .. e.ok end   -- a check's confirmed recipes, last
  return lines[1] and (head .. "\n" .. table.concat(lines, "\n")) or head
end

-- Send what the collector hasn't got. all: counts that only grew too (when it announces); else just new ones. One
-- not answered isn't sent again for a while (E.RESEND; a minute when the collector announces).
local tried = {}   -- [id] = GetTime() sent
E.RESEND = 600
function E.Send(all)
  local S, d = MW.Sync, DB()
  if not (S and S.SendLater and d and type(d.errors) == "table" and d.errors[1]) then return 0 end
  if Collector() or not Heard() then return 0 end
  local n = 0
  for _, e in ipairs(d.errors) do
    local due = (all and (e.sentRev or 0) < (e.rev or 1)) or not e.sentRev or (e.kind == "check" and e.sentRev < (e.rev or 1))
    if due and GetTime() - (tried[e.id] or -1e9) >= (all and E.SEND_EVERY or E.RESEND) then
      tried[e.id] = GetTime()
      local text = E.Text(e)
      S.SendLater(K_ERR, Short(MW.Me()) .. "#" .. e.id, function() return text end)
      n = n + 1
    end
  end
  if n > 0 then I.Log("errors: %d sent to %s", n, Short(Heard())) end
  return n
end

-- the collector's: kept once a report (the newest of it), and "got it" back
local function GotErr(sender, text)
  if not Collector() then return end
  local head, rest = text:match("^([^\n]*)\n?(.*)$")
  local id, by, v, kind, rev, n, first, last, msg =
    (head or ""):match("^([^\t]+)\t([^\t]*)\t([^\t]*)\t(%a+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(.+)$")
  if not id or (kind ~= "error" and kind ~= "check") then return end
  by = by ~= "" and by or sender
  rev = tonumber(rev)
  local stack, ok = {}, nil
  for l in (rest or ""):gmatch("[^\n]+") do
    if kind == "check" and l:sub(1, #E.OK) == E.OK then
      local list = l:sub(#E.OK + 1)
      if list:match("^[%d,]+$") then ok = list end
    elseif #stack < E.STACK_LINES then
      stack[#stack + 1] = l:sub(1, E.LINE_MAX)
    end
  end
  local d = DB()
  if not d then return end
  d.errorsIn = type(d.errorsIn) == "table" and d.errorsIn or {}
  local x
  for _, k in ipairs(d.errorsIn) do if k.by == by and k.id == id then x = k end end
  if not x then
    x = { by = by, id = id }
    d.errorsIn[#d.errorsIn + 1] = x
    I.Log("errors: from %s: %s", Short(by), msg:sub(1, 120))
    if d.errorNotice and kind == "error" and not noticed[E.Key(msg)] then
      noticed[E.Key(msg)] = true
      MW.Say(("%s's add-ons caught an error: %s. /mw errors"):format(Short(by), (msg:sub(1, 90):gsub("|", "||"))))
    end
  end
  if rev >= (x.rev or 0) then
    x.v, x.kind, x.rev, x.n, x.first, x.last, x.msg, x.stack, x.from, x.ok =
      v, kind, rev, tonumber(n), tonumber(first), tonumber(last), msg:sub(1, E.MSG_MAX), stack, sender, ok
  end
  while #d.errorsIn > E.IN_KEEP do
    local old = 1
    for i, k in ipairs(d.errorsIn) do if (k.last or 0) < (d.errorsIn[old].last or 0) then old = i end end
    table.remove(d.errorsIn, old)
  end
  local S = MW.Sync
  if S and S.Send then
    S.Send(K_ERR_GOT, Short(by) .. "#" .. id, function() return by .. "\t" .. id .. "\t" .. (x.rev or rev) end)
  end
end

-- The recipes guildmates' checks confirmed against the game, on the collector: { [spell] = who }.
function E.Confirmed()
  local out, d = {}, DB()
  if not (d and Collector()) then return out end
  for _, x in ipairs(type(d.errorsIn) == "table" and d.errorsIn or {}) do
    if x.kind == "check" and type(x.ok) == "string" then
      for sp in x.ok:gmatch("%d+") do out[tonumber(sp)] = out[tonumber(sp)] or x.by end
    end
  end
  return out
end

local function GotErrAck(_, text)
  local by, id, rev = text:match("^([^\t]+)\t([^\t]+)\t(%d+)$")
  rev = tonumber(rev)
  local d = DB()
  if not (by and rev and d and type(d.errors) == "table") or not MW.IsMe(by) then return end
  for _, e in ipairs(d.errors) do
    if e.id == id then
      e.sentRev = math.max(e.sentRev or 0, math.min(rev, e.rev or 1))
      return
    end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- /mw errors

local function Esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function Times(n) return n == 1 and "once" or (n .. " times") end
local function Who(names)
  table.sort(names)
  if #names <= 2 then return table.concat(names, " and ") end
  return names[1] .. ", " .. names[2] .. " and " .. (#names - 2) .. " more"
end

-- Every error this copy knows, the same message as one: { msg, n, last, who = { names }, v, at, checks }.
function E.Groups()
  local d = DB() or {}
  local byKey, out, checks = {}, {}, {}
  local function add(e, by)
    if e.kind == "check" then checks[#checks + 1] = { by = by, e = e } return end
    local k = E.Key(e.msg)
    local g = byKey[k]
    if not g then
      g = { msg = e.msg, n = 0, last = 0, who = {}, seen = {}, v = e.v, at = e.stack and e.stack[1] }
      byKey[k] = g
      out[#out + 1] = g
    end
    g.n = g.n + (e.n or 1)
    if (e.last or 0) >= g.last then g.last, g.v, g.at = e.last or 0, e.v, e.stack and e.stack[1] or g.at end
    local name = Short(by)
    if not g.seen[name] then g.seen[name] = true g.who[#g.who + 1] = name end
  end
  for _, e in ipairs(type(d.errors) == "table" and d.errors or {}) do add(e, MW.Me()) end
  if Collector() then for _, e in ipairs(type(d.errorsIn) == "table" and d.errorsIn or {}) do add(e, e.by) end end
  table.sort(out, function(a, b) return a.last > b.last end)
  table.sort(checks, function(a, b) return (a.e.last or 0) > (b.e.last or 0) end)
  return out, checks
end

function E.Lines(all)
  local d = DB() or {}
  local groups, checks = E.Groups()
  local col = Collector()
  local out = {}
  if not groups[1] then
    out[1] = col and "no errors caught, here or from guildmates." or "no errors caught."
  else
    local show = all and #groups or math.min(E.SHOW, #groups)
    out[1] = ("errors, newest first (%d of %d%s):"):format(show, #groups, show < #groups and "; /mw errors all" or "")
    for i = 1, show do
      local g = groups[i]
      local who = (col or #g.who > 1) and (", " .. Who(g.who)) or ""
      out[#out + 1] = ("%s, %s%s: %s"):format(MW.Ago(g.last), Times(g.n), who, Esc(g.msg))
      local more = {}
      if g.at and g.at ~= "" then more[#more + 1] = Esc(g.at) end
      if (g.v or "") ~= "" then more[#more + 1] = Esc(g.v) end
      if more[1] then out[#out + 1] = "   " .. table.concat(more, "; ") end
    end
  end
  for i, c in ipairs(checks) do
    if i > (all and #checks or E.SHOW) then break end
    local e = c.e
    out[#out + 1] = ("recipe book, %s%s: %s"):format(MW.Ago(e.last or 0), col and (", " .. Short(c.by)) or "", Esc(e.msg))
  end
  if not col then
    local waiting = 0
    for _, e in ipairs(type(d.errors) == "table" and d.errors or {}) do if not e.sentRev then waiting = waiting + 1 end end
    if waiting > 0 then out[#out + 1] = waiting .. " waiting to send to whoever makes Marketwright. They go on their own." end
  end
  return out
end

-- /mw errors clear: this copy's; with "all", guildmates' too (the collector's)
function E.Clear(all)
  local d = DB()
  if not d then return 0, 0 end
  local n = type(d.errors) == "table" and #d.errors or 0
  d.errors = {}
  local m = 0
  if all then m = type(d.errorsIn) == "table" and #d.errorsIn or 0 d.errorsIn = {} end
  noticed = {}
  return n, m
end

function E.Slash(rest)
  local d = DB()
  if not d then return end
  rest = strtrim((rest or ""):lower())
  if rest == "notice" or rest == "notice on" or rest == "notice off" then
    d.errorNotice = rest == "notice on" or (rest == "notice" and not d.errorNotice) or nil
    MW.Say("a line in chat when an error is caught: " .. (d.errorNotice and "on" or "off"))
  elseif rest == "clear" or rest == "clear all" then
    local n, m = E.Clear(rest == "clear all")
    if rest == "clear all" then
      MW.Say(("cleared %d caught here and %d from guildmates."):format(n, m))
    else
      MW.Say(("cleared %d caught here."):format(n) .. (Collector() and " Guildmates' are kept: /mw errors clear all." or ""))
    end
  else
    for _, l in ipairs(E.Lines(rest == "all")) do MW.Say(l) end
  end
end

---------------------------------------------------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  Flush()
  E.Watch()   -- BugGrabber loaded after us
  local S = MW.Sync
  if S and S.Register then
    S.Register(K_ERR, GotErr)
    S.Register(K_ERR_GOT, GotErrAck)
  end
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(E.SEND_EVERY, function() pcall(E.Send, false) end) end
end)

-- for tests
function E.Reset() noticed, pending, tried, lastMsg, lastAt, busy = {}, {}, {}, nil, nil, nil end
