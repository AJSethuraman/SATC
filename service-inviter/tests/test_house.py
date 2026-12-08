"""1.0.0: Service Inviter on the guild add-ons' shared kit (Kit.lua) and their house conventions: the owner's ten
themes and Custom, ON/OFF in the Setup header, /si toggle and /si settings, the minimap button (left opens the
customer list, right turns it on or off, shift-click previews, drag moves it, it can be hidden), and a reset that
asks first. These cannot show how anything looks: that is checked in the game.
"""
import pytest

from conftest import Game

THEMES = ["Forge", "Oxblood and sand", "Slate and ice", "Ink and violet", "Jade", "Midnight", "Sunset", "Aurora",
          "Champagne", "Noir"]

# a minimap to hang the button on (not made with CreateFrame: FRAMES[1] must stay the add-on's event frame)
MINIMAP = """
Minimap = setmetatable({ _scripts = {}, _attr = {}, _shown = true, _text = "" }, getmetatable(UIParent))
Minimap.GetCenter = function() return 0, 0 end
Minimap.GetEffectiveScale = function() return 1 end
GetCursorPosition = function() return 0, 50 end
IsShiftKeyDown = function() return SHIFT end
GameTooltip = setmetatable({ _scripts = {}, _attr = {}, _shown = false, _text = "" }, getmetatable(UIParent))
"""


def game_with(db=""):
    g = Game(MINIMAP)
    if db:
        g.run("for k, v in pairs(" + db + ") do ServiceInviterDB[k] = v end")
    g.event("PLAYER_LOGIN")
    return g


def test_a_player_with_no_saved_theme_gets_forge():
    g = game_with()
    assert g.eval("(ServiceInviterKit.Current())") == "Forge"
    assert g.eval("ServiceInviterDB.theme") is None
    # the accent ("gold" in the code) is Forge's orange
    assert g.eval("ServiceInviter_Test.Jobs.Kit.ToHex(ServiceInviterKit.T.accent[1], ServiceInviterKit.T.accent[2], "
                  "ServiceInviterKit.T.accent[3])") == "#FF8C26"


@pytest.mark.parametrize("name", THEMES)
def test_each_theme_paints_the_windows_in_its_picked_colors(name):
    g = game_with()
    g.run("ServiceInviter_Test.BuildSetup()")
    g.run(f"SlashCmdList.SERVICEINVITER('theme {name}')")
    k = g.eval(f"ServiceInviterKit.Theme('{name}')")
    J = "ServiceInviter_Test.Jobs"
    # INK is read through the Jobs functions: the window, rail, card and raised colours and the accent, exactly
    got = g.eval("(function() local t = {} for _, key in ipairs({'ground','deep','panel','plain','gold','goldInk'}) do "
                 "t[#t+1] = ServiceInviter_Test.Jobs.InkNow(key) end return table.concat(t, ' ') end)()")
    want = " ".join(h.lstrip("#").lower() for h in (k.win, k.rail, k.card, k.raised, k.accent, k.ink))
    assert got == want
    assert g.eval("ServiceInviterDB.theme.name") == name
    # the Setup window's background was painted with "ground", and is repainted in place on the next change
    assert g.eval(J + ".inked[ServiceInviterSetup.bg][1]") == "ground"
    g.run("rawset(ServiceInviterSetup.bg, 'SetColorTexture', function(self, r, g, b) rawset(self, '_c', "
          "ServiceInviter_Test.Jobs.Kit.ToHex(r, g, b)) end) SlashCmdList.SERVICEINVITER('theme Noir')")
    assert g.eval("ServiceInviterSetup.bg._c") == "#111111"


def test_a_theme_dropped_on_5_dec_loads_as_the_nearest_pick():
    g = game_with("{ theme = { name = 'crimson' } }")
    assert g.eval("ServiceInviterDB.theme.name") == "Sunset"


def test_a_custom_theme_survives_a_reload():
    g = game_with("{ theme = { name = 'Custom', main = '#7A2E45', accent = '#4ADE80' } }")
    assert g.eval("(ServiceInviterKit.Current())") == "Custom"
    assert g.eval("ServiceInviter_Test.Jobs.InkNow('gold')") == "4ade80"


def test_setup_header_on_off_and_closing_setup_keeps_it():
    g = game_with()
    g.run("ServiceInviterDB.opts = ServiceInviterDB.opts or {} SlashCmdList.SERVICEINVITER('on')")
    g.run("SlashCmdList.SERVICEINVITER('setup')")
    assert g.eval("ServiceInviterSetup:IsShown()")
    power = "ServiceInviterSetup.power"
    assert g.eval(power + ".text._text") == "ON"
    g.run(power + "._scripts.OnClick(" + power + ")")
    assert g.eval("ServiceInviter_Test.Opt('enabled')") is False
    assert g.eval(power + ".text._text") == "OFF"
    g.run("ServiceInviterSetup:Hide()")   # saves the window: must not put the switch back on
    assert g.eval("ServiceInviter_Test.Opt('enabled')") is False
    g.run("SlashCmdList.SERVICEINVITER('toggle')")
    assert g.eval("ServiceInviter_Test.Opt('enabled')") is True


def test_settings_opens_setup_and_the_bare_command_opens_the_customer_list():
    g = game_with()
    g.run("SlashCmdList.SERVICEINVITER('settings')")
    assert g.eval("ServiceInviterSetup:IsShown()")
    g.run("SlashCmdList.SERVICEINVITER('')")
    assert g.eval("ServiceInviter_Test.Jobs.JobsOpen()") is True


def test_minimap_button_left_right_shift_drag():
    g = game_with()
    mm = "ServiceInviterMinimapButton"
    assert g.eval(mm) is not None
    g.run(mm + "._scripts.OnClick(" + mm + ", 'LeftButton')")
    assert g.eval("ServiceInviter_Test.Jobs.JobsOpen()") is True
    before = g.eval("ServiceInviter_Test.Opt('enabled') and true or false")
    g.run(mm + "._scripts.OnClick(" + mm + ", 'RightButton')")
    assert g.eval("ServiceInviter_Test.Opt('enabled') and true or false") is (not before)
    n = len(g.printed())
    g.run("SHIFT = true " + mm + "._scripts.OnClick(" + mm + ", 'LeftButton') SHIFT = false")
    assert any("Preview" in l for l in g.printed()[n:])
    assert g.sent() == []
    g.run(mm + "._scripts.OnDragStart(" + mm + ") " + mm + "._scripts.OnUpdate(" + mm + ")")
    assert abs(g.eval("ServiceInviterDB.mm.minimapAngle") - 90) < 1e-6


def test_the_minimap_button_hides_from_the_command_and_from_setup():
    g = game_with()
    mm = "ServiceInviterMinimapButton"
    assert g.eval(mm + ":IsShown()")
    g.run("SlashCmdList.SERVICEINVITER('minimap')")
    assert not g.eval(mm + ":IsShown()")
    assert g.eval("ServiceInviterDB.mm.minimapHide") is True
    g.run("SlashCmdList.SERVICEINVITER('setup')")
    assert g.eval("ServiceInviterSetup.checks.minimap:GetChecked()") is False
    g.run("ServiceInviterSetup.checks.minimap:SetChecked(true) ServiceInviterSetup:Hide()")
    assert g.eval(mm + ":IsShown()")
    assert not g.eval("ServiceInviterDB.mm.minimapHide")


def test_the_minimap_button_shows_a_summoning_swirl_and_dims_it_while_off():
    """8 Dec 2026, the owner: "actual icons for our circle icons on the map, not just the letters"."""
    g = game_with()
    mm = "ServiceInviterMinimapButton"
    assert g.eval(mm + ".icon and " + mm + ".icon._tex") == "Interface\\Minimap\\Raid"
    assert g.eval(mm + ".icon._w") == 24  # the swirl has a wide clear margin: drawn larger to fill the disc
    g.run("ServiceInviter_Test.Jobs.SetOn(false)")
    assert g.eval(mm + ".icon._alpha") == 0.4
    g.run("ServiceInviter_Test.Jobs.SetOn(true)")
    assert g.eval(mm + ".icon._alpha") == 1


def test_reset_asks_first_and_cancel_keeps_everything():
    g = game_with("{ scammers = { bob = true }, theme = { name = 'Jade' } }")
    g.run("SlashCmdList.SERVICEINVITER('reset')")
    assert g.eval("ServiceInviterConfirm:IsShown()")
    said = " ".join(g.eval(f"ServiceInviterConfirm.lines[{i}]._text") for i in range(1, 5))
    assert "Can't be undone" in said and "Keeps your key bindings" in said
    g.run("ServiceInviterConfirm.no._scripts.OnClick(ServiceInviterConfirm.no)")
    assert g.eval("ServiceInviterDB.scammers.bob") is True
    g.run("SlashCmdList.SERVICEINVITER('reset') ServiceInviterConfirm.yes._scripts.OnClick(ServiceInviterConfirm.yes)")
    assert g.eval("ServiceInviterDB.scammers") is None
    assert g.eval("(ServiceInviterKit.Current())") == "Forge"


def test_the_setup_footer_has_a_preview_button():
    g = game_with()
    g.run("ServiceInviter_Test.BuildSetup()")
    assert g.eval("ServiceInviterSetup.preview:GetText()") == "Preview"


def test_every_button_in_both_windows_clicks_without_an_error():
    """Every button made by both windows and the kit's pieces, clicked once (a confirm box answered Cancel)."""
    g = game_with()
    g.run("ServiceInviter_Test.BuildSetup() SlashCmdList.SERVICEINVITER('') SlashCmdList.SERVICEINVITER('theme')")
    errors = g.eval("""(function()
        local bad, n, snap = {}, 0, {}
        for i, f in ipairs(FRAMES) do snap[i] = f end
        for _, f in ipairs(snap) do
            local click = rawget(f, '_scripts') and f._scripts.OnClick
            if click and not (ServiceInviterConfirm and f == rawget(ServiceInviterConfirm, 'yes')) then
                n = n + 1
                local ok, err = pcall(click, f, 'LeftButton')
                if not ok then bad[#bad + 1] = tostring(err) end
                if ServiceInviterConfirm and ServiceInviterConfirm:IsShown() then ServiceInviterConfirm:Hide() end
            end
        end
        return n .. '|' .. table.concat(bad, '\\n')
    end)()""")
    n, _, bad = errors.partition("|")
    assert int(n) > 80, n
    assert bad == ""
