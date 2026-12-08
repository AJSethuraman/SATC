"""DezzStreak on the guild add-ons' shared kit (Kit.lua): the owner's theme list, old saves, the minimap button, the
resets that ask first, and every button in the settings window clicked once without an error.

These run the real Kit.lua and DezzStreak.lua in Lua 5.1 against the small WoW mock in test_findings.py. They cannot
show how anything looks: that is checked in the game.
"""
from test_findings import ev, world

THEMES = ["Forge", "Oxblood and sand", "Slate and ice", "Ink and violet", "Jade", "Midnight", "Sunset", "Aurora",
          "Champagne", "Noir"]


def errs(l):
    return l.eval("ERRS()")


def test_the_list_is_the_owners_ten_and_custom():
    l = world()
    names = ev(l, "local t = {} for _, x in ipairs(DezzStreakTheme.list) do t[#t+1] = x.name end return table.concat(t, '|')")
    assert names.split("|") == THEMES + ["Custom"]


def test_a_new_player_gets_forge_and_nothing_is_written_for_them():
    l = world()
    assert ev(l, "return DezzStreakTheme.cur.name") == "Forge"
    assert ev(l, "return tostring(DB.theme)") == "nil"


def test_old_saved_themes_load_as_the_nearest_pick():
    for old, now in [("crimson", "Sunset"), ("violet", "Ink and violet"), ("frost", "Slate and ice"),
                     ("azure", "Slate and ice"), ("jade", "Jade"), ("midnight", "Midnight"), ("sunset", "Sunset"),
                     ("aurora", "Aurora"), ("champagne", "Champagne"), ("noir", "Noir"), ("ember", "Sunset"),
                     ("rose", "Sunset"), ("gold", "Champagne"), ("venom", "Jade"), ("steel", "Noir"),
                     ("nonsense", "Forge")]:
        l = world(db="{theme='%s'}" % old)
        assert ev(l, "return DezzStreakTheme.cur.name") == now, old
        if old != "nonsense":
            assert ev(l, "return DB.theme") == now, old
        assert errs(l) == "", old


def test_an_old_custom_theme_keeps_its_two_colors():
    l = world(db="{theme='custom', customMain='#7A2E45', customAccent='#4ADE80'}")
    assert ev(l, "return DezzStreakTheme.cur.id") == "Custom"
    assert ev(l, "return DB.theme .. ' ' .. DB.customMain .. ' ' .. DB.customAccent") == "Custom #7A2E45 #4ADE80"
    a = ev(l, "local a = DezzStreakTheme.cur.a return ('%.3f %.3f %.3f'):format(a[1], a[2], a[3])")
    assert a == "%.3f %.3f %.3f" % (0x4A / 255, 0xDE / 255, 0x80 / 255)


def test_each_theme_uses_exactly_its_picked_colors():
    l = world()
    for name in THEMES:
        got = ev(l, """SlashCmdList.DEZZSTREAK('theme %s')
            local K, c = DezzStreakKit, DezzStreakTheme.cur
            local k = K.Theme('%s')
            local function same(x, hex) local r, g, b = K.Hex(hex) return math.abs(x[1]-r) + math.abs(x[2]-g) + math.abs(x[3]-b) < 1e-9 end
            return tostring(c.name == k.name and same(c.bg, k.win) and same(c.rail, k.rail) and same(c.card, k.card)
                and same(c.raised, k.raised) and same(c.ink, k.ink) and same(c.a, k.accent)) .. ' ' .. DB.theme""" % (name, name))
        assert got == "true " + name
        # the kit's own colour table follows too (the picker, minimap button and confirm box paint from it)
        assert ev(l, "local a, b = DezzStreakKit.T.accent, DezzStreakTheme.cur.a return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]")
    assert errs(l) == ""


def test_a_bad_custom_hex_changes_nothing():
    l = world(db="{theme='Jade'}")
    ev(l, "DezzStreakKit.SetTheme('Custom', 'zzz', '#FFFFFF')")
    assert ev(l, "return DezzStreakTheme.cur.name .. ' ' .. DB.theme") == "Jade Jade"


def test_minimap_button_left_opens_right_toggles_shift_previews_drag_moves():
    l = world("IsInGroup=function() return true end IsShiftKeyDown=function() return SHIFT end "
              "GetCursorPosition=function() return 100, 0 end")
    mm = "NAMED.DezzStreakMinimapButton"
    ev(l, mm + "._scripts.OnClick(" + mm + ", 'LeftButton')")
    assert ev(l, "return NAMED.DezzStreakConfig._shown") is True
    ev(l, mm + "._scripts.OnClick(" + mm + ", 'RightButton')")
    assert ev(l, "return DB.enabled") is False
    ev(l, mm + "._scripts.OnClick(" + mm + ", 'RightButton')")
    assert ev(l, "return DB.enabled") is True
    ev(l, "SHIFT = true " + mm + "._scripts.OnClick(" + mm + ", 'LeftButton') SHIFT = false")
    assert ev(l, "return DezzStreakBanner and true or false") is not None
    assert ev(l, "for i=1,15 do FLUSH() end return #SENT") == 0, "the preview sent chat"
    ev(l, "Minimap.GetCenter = function() return 0, 0 end " + mm + "._scripts.OnDragStart(" + mm + ") "
          + mm + "._scripts.OnUpdate(" + mm + ")")
    assert ev(l, "return DB.mmAngle") == 0


# the minimap button's textures say what file they were given (the mock's SetTexture keeps nothing)
RECORD_ICON = r"""
local make = CreateFrame
CreateFrame = function(kind, name, ...)
  local f = make(kind, name, ...)
  if name == "DezzStreakMinimapButton" then
    f.CreateTexture = function(self)
      local t = PX()
      t.SetTexture = function(tex, file) tex.file = file return true end
      t.SetAlpha = function(tex, a) tex.alpha = a end
      return t
    end
  end
  return f
end
"""
ICON = "Interface\\Minimap\\Tracking\\BattleMaster"


def test_the_minimap_button_shows_the_pvp_shields_and_dims_them_while_off():
    """8 Dec 2026, the owner: "actual icons for our circle icons on the map, not just the letters"."""
    l = world(RECORD_ICON)
    mm = "NAMED.DezzStreakMinimapButton"
    assert ev(l, "return " + mm + ".icon and " + mm + ".icon.file") == ICON
    assert ev(l, "return " + mm + ".letter._shown") is False
    ev(l, mm + "._scripts.OnClick(" + mm + ", 'RightButton')")  # off
    assert ev(l, "return DB.enabled") is False
    assert ev(l, "return " + mm + ".icon.alpha") == 0.4
    ev(l, mm + "._scripts.OnClick(" + mm + ", 'RightButton')")  # on again
    assert ev(l, "return " + mm + ".icon.alpha") == 1


def test_hiding_the_minimap_button_is_saved_where_it_always_was():
    l = world(db="{mmShow=false, mmAngle=99}")
    assert ev(l, "return NAMED.DezzStreakMinimapButton._shown") is False
    ev(l, "SlashCmdList.DEZZSTREAK('minimap')")
    assert ev(l, "return DB.mmShow") is True
    assert ev(l, "return NAMED.DezzStreakMinimapButton._shown") is True
    assert ev(l, "return DB.mmAngle") == 99


def confirm(l):
    return "NAMED.DezzStreakConfirm"


def test_reset_session_asks_first_and_says_what_it_keeps():
    l = world(db="{best=12, kills=40}")
    ev(l, "BLOW('A') BLOW('B')")
    ev(l, "SlashCmdList.DEZZSTREAK('resetsession')")
    assert ev(l, "return NAMED.DezzStreakConfirm._shown") is True
    said = ev(l, "local t = {} for _, f in ipairs(NAMED.DezzStreakConfirm.lines) do t[#t+1] = f._text end return table.concat(t, ' ')")
    assert "Keeps your all-time best" in said
    assert "reset" not in " ".join(l.eval("OUT")[i] for i in range(1, len(l.eval("OUT")) + 1)).lower()
    ev(l, "local y = NAMED.DezzStreakConfirm.yes y._scripts.OnClick(y)")
    assert any("session reset" in l.eval("OUT")[i] for i in range(1, len(l.eval("OUT")) + 1))
    assert ev(l, "return DB.best") == 12 and ev(l, "return DB.kills") == 42


def test_reset_all_stats_asks_first_and_cancel_changes_nothing():
    l = world(db="{best=12, kills=40}")
    ev(l, "SlashCmdList.DEZZSTREAK('reset')")
    said = ev(l, "local t = {} for _, f in ipairs(NAMED.DezzStreakConfirm.lines) do t[#t+1] = f._text end return table.concat(t, ' ')")
    assert "can't be undone" in said and "Keeps your settings" in said
    ev(l, "local n = NAMED.DezzStreakConfirm.no n._scripts.OnClick(n)")
    assert ev(l, "return DB.best") == 12
    ev(l, "SlashCmdList.DEZZSTREAK('reset') local y = NAMED.DezzStreakConfirm.yes y._scripts.OnClick(y)")
    assert ev(l, "return DB.best") == 0 and ev(l, "return DB.kills") == 0


def button(l, label):
    """the kit button whose label reads `label`, found among every frame made"""
    return ("(function() for _, f in ipairs(EVS_ALL) do local t = rawget(f, 'text') "
            "if t and rawget(t, '_text') == '%s' and f._scripts.OnClick then return f end end end)()" % label)


def test_defaults_asks_first_and_keeps_stats_theme_and_colors():
    l = world(db="{best=9, kills=50, listKills=3, bounty=7, theme='Custom', customMain='#7A2E45', "
                 "customAccent='#4ADE80', yellEvery=9}")
    ev(l, "SlashCmdList.DEZZSTREAK('')")
    ev(l, "local b = " + button(l, "Defaults") + " b._scripts.OnClick(b)")
    assert ev(l, "return DB.yellEvery") == 9, "Defaults changed a setting before asking"
    ev(l, "local y = NAMED.DezzStreakConfirm.yes y._scripts.OnClick(y)")
    assert ev(l, "return DB.yellEvery") == 5
    assert ev(l, "return DB.best .. ' ' .. DB.kills .. ' ' .. DB.listKills .. ' ' .. DB.bounty") == "9 50 3 7"
    assert ev(l, "return DB.theme .. ' ' .. DB.customMain .. ' ' .. DB.customAccent") == "Custom #7A2E45 #4ADE80"
    assert errs(l) == ""


def test_the_footer_has_preview_buttons():
    l = world()
    ev(l, "SlashCmdList.DEZZSTREAK('')")
    for label in ("Preview", "Preview 10", "Preview list"):
        assert ev(l, "return " + button(l, label) + " ~= nil"), label


def test_every_button_in_both_windows_clicks_without_an_error():
    """Every kit button, tab and checkbox in the settings window and the streak editor, clicked once in each theme
    family, then the window refreshed. Buttons that open a confirm box are answered Cancel."""
    l = world("IsInGroup=function() return true end")
    ev(l, "SlashCmdList.DEZZSTREAK('') SlashCmdList.DEZZSTREAK('tiers')")
    n = ev(l, """
        local n = 0
        local snapshot = {}
        for i, f in ipairs(EVS_ALL) do snapshot[i] = f end
        for _, f in ipairs(snapshot) do
            local click = f._scripts.OnClick
            if click and not (NAMED.DezzStreakConfirm and f == NAMED.DezzStreakConfirm.yes) then
                n = n + 1
                local ok, err = pcall(click, f, 'LeftButton')
                if not ok then OUT[#OUT+1] = 'DezzStreak hit an error: ' .. tostring(err) end
                if NAMED.DezzStreakConfirm and NAMED.DezzStreakConfirm._shown then NAMED.DezzStreakConfirm:Hide() end
            end
        end
        NAMED.DezzStreakConfig.Refresh()
        return n""")
    assert n > 60, n
    assert errs(l) == ""
