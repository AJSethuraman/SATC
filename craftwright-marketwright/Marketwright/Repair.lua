-- One time, on every copy: a neutral auction house's scan that went in as your faction's, taken back out. Before
-- 0.7.14 Booty Bay's auction house (both sides, listings of its own) counted as the Horde's: on Dec 5 at 7:47 PM a scan
-- there replaced the Horde's prices, added its sales, and went to guildmates. Everything noted in that stretch is
-- taken out of the Horde's market: the scan, its sales, the prices it set (put back to the last Horde scan's), the
-- searches and the auction house list's prices then, and the deposits asked then. The stretch is then kept as a
-- neutral visit, so Hammerprice's notes from it and an older guildmate's copy of it stay out too. Safe to delete once
-- every copy has run it (a month or so).
local MW = Marketwright
local I = MW.I

MW.REPAIRS = {
  { id = "bootybay-2026-12-05", faction = "Horde", from = 1796518030, to = 1796518600,
    -- on the copy that scanned it (Jesus's player's): the prices the scans kept can't put back exactly, as they were
    -- just before ("id:lowest:when:usual:days"), from that copy's saved data at 6:51 PM
    own = "Jesus", exact = "39:8900:1795366800:8900.00:1,202:12000:1795798800:4400.00:3,422:25:1796514844:25.00:2,729:17:1796514847:40.13:2,770:316:1796514850:315.87:2,774:15:1796514856:19.13:2,858:25:1796514859:131.00:2,1211:500:1795366800:500.00:1,1212:90:1795366800:90.00:1,1326:94:1795453200:94.00:2,1455:6000:1795366800:6000.00:1,1688:800:1796514862:806.00:2,2069:400000:1795798800:375000.00:4,2725:384:1796514739:388.73:2,2744:384:1796514742:392.33:2,2745:389:1796514745:930.60:2,2751:375:1796514732:396.07:2,3177:100:1795366800:100.00:1,3383:100:1796514802:138.13:2,3402:600:1796514823:601.00:2,3420:16900:1796511141:18244.00:2,3671:200:1796514814:201.00:2,3770:25:1796514799:25.00:2,3936:1099:1796508729:1085.80:2,4461:208:1796514713:210.60:2,4555:154:1796514870:155.00:2,4586:712:1796514831:714.87:2,4587:806:1796514835:818.67:2,5371:100:1796483563:100.00:2,5485:9979:1796508729:9982.00:2,5526:200:1796508729:210.00:2,5785:498:1796514820:499.87:2,5829:800:1796514817:805.00:2,5964:2600:1796514728:2599.13:2,6120:8900:1795366800:8900.00:1,6305:100:1796501795:12391.93:7,7056:5849:1796511141:5842.47:2,7058:2041:1796514729:4218.07:2,7979:15000:1796511141:15405.27:2,8250:9699:1796513801:9973.33:2,10285:1000:1796514718:1001.60:2,10286:400:1796514721:402.00:2,11846:100:1795453200:100.00:2,12003:400:1795453200:400.00:2,13893:1749:1796513801:1311.00:2,14047:480:1796514727:503.33:2,14856:9699:1796513801:9800.00:2,15326:7500:1796230800:11480.00:5,15727:14500:1796511141:21371.53:2,15906:10000:1796317200:15000.00:2,19221:200:1794502800:200.00:1,19484:90000:1795366800:90000.00:1,19938:579:1796514826:580.00:2,20498:999:1796514838:1000.00:2,20500:1998:1796514841:2013.33:2,250079:100:1796511141:97.80:2,250389:5000:1796513801:4797.80:2,252826:40000:1796501795:33661.78:3,252827:24000:1796427248:33719.00:5,254136:298900:1796513801:298900.00:3,255154:10100:1796431297:10100.00:2,272124:6001:1795366800:6001.00:1,276101:1900:1795366800:1900.00:1,279973:299:1795453200:349.00:2,284063:29400:1796508729:37317.00:5" },
}

local function In(r, t) return t and t >= r.from and t < r.to end

-- A snapshot's prices, "id,low,typical" a line: { [id] = { low, typical } }
local function Lines(e)
  local out = {}
  local text = e and I.Unpack(e.enc, e.data)
  for id, low, typ in (text or ""):gmatch("(%d+),(%d+),(%d+)") do out[tonumber(id)] = { tonumber(low), tonumber(typ) } end
  return out
end

-- The sales a pair added to its day, taken off again: as many units and hours as it added (its share of hours not
-- counted by a pair before it).
local function TakeSales(m, i, sp)
  local pr = m.pairs and m.pairs[sp[3]]
  local sold = pr and I.SoldFromText(I.Unpack(pr.enc, pr.data)) or nil
  local a, b = sp[1], sp[2]
  if not sold or b <= a then return 0 end
  local earlier = {}
  for k = 1, i - 1 do earlier[k] = m.spans[k] end
  local share = I.Uncovered({ spans = earlier }, a, b)
  if share * (b - a) < 15 * 60 then return 0 end
  local e = m.days[I.DayOf(b)]
  if not e then return 0 end
  local hours = (b - a) / 3600 * share
  e.h = math.max(0, (e.h or 0) - hours)
  for iid, n in pairs(sold) do
    if e.s[iid] then
      e.s[iid] = e.s[iid] - n * share
      if e.s[iid] < 1e-6 then e.s[iid] = nil end
    end
  end
  local spanH = (b - a) / 3600
  local busy = 0
  for _, n in pairs(sold) do busy = busy + math.min(n, 20 * spanH) end
  local t = a
  while t < b do
    local hr = tonumber(date("%H", t))
    local nextT = math.min(b, t - (t % 3600) + 3600)
    local part = (nextT - t) / 3600
    if e.hh and e.hh[hr] then e.hh[hr] = math.max(0, e.hh[hr] - part * share) end
    if e.hu and e.hu[hr] then e.hu[hr] = math.max(0, e.hu[hr] - busy * part / spanH * share) end
    t = nextT
  end
  return hours
end

-- One market: what's stamped in r's stretch, out. Returns what was done.
local function RepairMarket(m, r)
  local done = { scans = 0, hours = 0, prices = 0, looks = 0 }
  -- the stretch's own prices (for undoing the usual price's step), from its snapshot and searches
  local bad = {}
  for _, e in pairs(m.intra or {}) do if In(r, e.t) then for id, p in pairs(Lines(e)) do bad[id] = bad[id] or p end end end
  for _, e in pairs(m.daily or {}) do if In(r, e.t) then for id, p in pairs(Lines(e)) do bad[id] = bad[id] or p end end end
  for id, l in pairs(m.looks or {}) do
    for _, x in ipairs(l) do if In(r, x[1]) and not bad[id] then bad[id] = { x[2], x[3] } end end
  end
  -- the snapshots before it, newest first: each item's last price there
  local before = {}
  for _, e in pairs(m.intra or {}) do if e.t and e.t < r.from then before[#before + 1] = e end end
  for _, e in pairs(m.daily or {}) do if e.t and e.t < r.from then before[#before + 1] = e end end
  table.sort(before, function(x, y) return x.t > y.t end)
  local hist = m.hist or {}
  local todo = {}
  for id, h in pairs(hist) do if In(r, h.t) then todo[id] = h end end
  local lastSeen = {}
  if next(todo) then
    for _, e in ipairs(before) do
      for id, p in pairs(Lines(e)) do
        if todo[id] and not lastSeen[id] then lastSeen[id] = { p[1], e.t } end
      end
    end
  end
  local alpha = MW.History and MW.History.ALPHA or (2 / 15)
  for id, h in pairs(todo) do
    local seen, b = lastSeen[id], bad[id]
    local day = I.DayOf(h.t)
    if not seen and (h.d or 1) <= 1 then
      hist[id] = nil   -- only ever seen there
    else
      -- a usual price stepped toward the stretch's typical on its first look of a day: stepped back
      if b and h.a and (not seen or I.DayOf(seen[2]) ~= day) and (h.d or 1) > 1 then
        h.a = (h.a - b[2] * alpha) / (1 - alpha)
        h.d = h.d - 1
      end
      if seen then h.l, h.t = seen[1], seen[2] else h.l, h.t = nil, nil end
    end
    done.prices = done.prices + 1
  end
  -- sales: every pair with either end in the stretch (a later scan of yours counted against it too)
  local keep = {}
  for i, sp in ipairs(m.spans or {}) do
    if In(r, sp[1]) or In(r, sp[2]) then
      done.hours = done.hours + TakeSales(m, i, sp)
      if sp[3] and m.pairs then m.pairs[sp[3]] = nil end
    else
      keep[#keep + 1] = sp
    end
  end
  m.spans = keep
  for id, pr in pairs(m.pairs or {}) do if In(r, pr.a) or In(r, pr.b) then m.pairs[id] = nil end end
  for id, b in pairs(m.skipPairs or {}) do if In(r, b) then m.skipPairs[id] = nil end end
  -- the scan itself
  local scans = {}
  for _, s in ipairs(m.scans or {}) do if In(r, s.t) then done.scans = done.scans + 1 else scans[#scans + 1] = s end end
  m.scans = scans
  for k, e in pairs(m.intra or {}) do if In(r, e.t) then m.intra[k] = nil end end
  for d, e in pairs(m.daily or {}) do
    if In(r, e.t) then
      -- the day's last scan before it, if one's kept
      local back
      for _, x in ipairs(before) do if I.DayOf(x.t) == d then back = x break end end
      m.daily[d] = back and { t = back.t, enc = back.enc, data = back.data } or nil
    end
  end
  if In(r, m.scanAt) then
    m.items, m.itemCount, m.scanAt, m.auctions, m.from = nil, nil, nil, nil, nil
    done.prices = done.prices + 1
  end
  if m.prev and In(r, m.prev.t) then m.prev = nil end
  for id, e in pairs(m.browsed or {}) do if In(r, e.t) then m.browsed[id] = nil done.looks = done.looks + 1 end end
  for id, e in pairs(m.searched or {}) do if In(r, e.t) then m.searched[id] = nil done.looks = done.looks + 1 end end
  for id, l in pairs(m.looks or {}) do
    local k = {}
    for _, x in ipairs(l) do if not In(r, x[1]) then k[#k + 1] = x end end
    m.looks[id] = k[1] and k or nil
  end
  return done
end

-- Every repair not run yet on this copy. At load, once the saved data is in.
function MW.RunRepairs()
  local DB = I.DB()
  if not DB then return end
  DB.repaired = DB.repaired or {}
  for _, r in ipairs(MW.REPAIRS) do
    if not DB.repaired[r.id] then
      DB.repaired[r.id] = I.Now()
      -- kept as a neutral visit: what Hammerprice or an older copy noted then stays out
      DB.neutralVisits = DB.neutralVisits or {}
      table.insert(DB.neutralVisits, 1, { r.from, r.to })
      local total = { scans = 0, hours = 0, prices = 0, looks = 0 }
      for key, m in pairs(DB.markets or {}) do
        if key:sub(-#r.faction - 1) == "-" .. r.faction then
          local ok, d = pcall(RepairMarket, m, r)
          if ok and r.exact and DB.chars and DB.chars[r.own] and m.hist then
            for id, l, t, a, n in r.exact:gmatch("(%d+):(%d+):(%d+):([%d.]+):(%d+)") do
              local h = m.hist[tonumber(id)]
              if h then
                h.l, h.t = tonumber(l) > 0 and tonumber(l) or nil, tonumber(t) > 0 and tonumber(t) or nil
                h.a, h.d = tonumber(a), tonumber(n)
              end
            end
          end
          if ok then
            for k, v in pairs(d) do total[k] = total[k] + v end
          else
            I.Log("repair %s, %s: %s", r.id, key, tostring(d))
          end
        end
      end
      for id, e in pairs(DB.deposits or {}) do if In(r, e.t) then DB.deposits[id] = nil end end
      I.Log("repair %s: %d scan(s), %.1f hours of sales, %d prices, %d looks taken out", r.id, total.scans, total.hours,
        total.prices, total.looks)
      if total.scans + total.prices + total.looks > 0 or total.hours > 0 then MW.S.repaired = total end
    end
  end
end
