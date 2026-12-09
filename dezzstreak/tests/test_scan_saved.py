"""/dezz scan keeps what it found in the saved data (DB.lastScan), so it can be read after a /reload.

The owner, 8 Dec 2026: "it has 4 nearby on the thing when i see legit 10". The list counts every nameplate it's given
(eight on screen fill its rows); what it can't see is a player with no nameplate, and a scan says which ones those are.
"""
from test_findings import SEC, ev, world

PLATES = (SEC + "NP={} for i=1,3 do NP[i]={namePlateUnitToken='nameplate'..i} end "
          "C_NamePlate={GetNamePlates=function() return NP end} "
          "UnitExists=function(u) return u:match('^nameplate[123]$') ~= nil end "
          "UnitIsPlayer=function(u) return u ~= 'nameplate3' end "
          "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
          "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
          "UnitName=function(u) local n=u:match('^nameplate(%d+)') if n then return 'Foe'..string.char(64+n),'' end "
          "return 'Me' end GetGuildInfo=function(u) return nil end ")


def test_scan_is_kept_with_the_nameplate_count():
    l = world(PLATES)
    out = ev(l, """DB.radar=true DB.enabled=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        SlashCmdList.DEZZSTREAK('scan')
        return DB.lastScan.at .. ' // ' .. table.concat(DB.lastScan.lines, ' // ')""")
    assert out.startswith("1700000000 // "), out
    assert "nameplate1: FoeA L?  COUNTED (other faction)" in out and "nameplate3: refused: not a player" in out, out
    assert "nameplates the game lists: 3; on the nearby list: 2" in out, out


def test_every_nameplate_fills_a_row():
    l = world(PLATES.replace("for i=1,3", "for i=1,8").replace("'^nameplate[123]$'", "'^nameplate%d$'")
              .replace("return u ~= 'nameplate3'", "return true"))
    rows = ev(l, """DB.radar=true DB.enabled=true DB.radarPanel=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        local n = 0
        for i=1,5 do if (_G['DezzStreakRadarRow'..i]._attr.macrotext or '') ~= '' then n = n + 1 end end
        return n""")
    assert rows == 5, rows
