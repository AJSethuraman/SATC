"""Adversarial findings for Service Inviter. Every test here FAILS against the code as it stands.

Run from service-inviter:  python -m pytest -q findings/adversarial_service_inviter.py
This folder is outside testpaths, so plain `python -m pytest -q` never collects it.
tests/conftest.py is not loaded as a plugin from here, so each test builds its own
game with the suite's own helpers (Game, world, pair) instead of using fixtures.

Each docstring says what is expected and why. Tests marked JUDGMENT assert a behavior
the code may have chosen on purpose; they are here for the firm to rule on.
"""
import sys
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent / "tests"))

from conftest import Game  # noqa: E402
from test_group import world, say_trade, whisper  # noqa: E402
from test_team import pair, pump  # noqa: E402

# Me (not a warlock) grouped with one warlock standing in Thunder Bluff.
HELPER = {"player": ("Me", "SHAMAN", 60, "Thunder Bluff"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")}
# Me as the warlock, alone.
LOCK_ME = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}
# Me in Orgrimmar with two warlocks, one in each city.
TWO_CITIES = {"player": ("Me", "SHAMAN", 60, "Orgrimmar"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff"),
              "party2": ("Yeet Lock", "WARLOCK", 60, "Undercity")}


def invited(g):
    return list(g.g.INVITED.values())


def join(g, unit, name, zone="Thunder Bluff", cls="MAGE"):
    g.run(f'UNITS.{unit} = {{ "{name}", "{cls}", 44, "{zone}" }} GROUP["{name}"] = true')
    g.event("CHAT_MSG_SYSTEM", f"{name} joins the party.")


def press(g, button):
    """One physical press of a button registered for AnyUp and AnyDown: the game runs
    the click scripts once for the down half and once for the up half."""
    g.run(f'''local b = {button}
        for _, down in ipairs({{ true, false }}) do
            if rawget(b._scripts, "PreClick") then b._scripts.PreClick(b, "LeftButton", down) end
            if rawget(b._scripts, "PostClick") then b._scripts.PostClick(b, "LeftButton", down) end
        end''')


def click_invite(g, button):
    """One click of an invite button as the game does it: the button's own /invite
    macro runs first (which reaches C_PartyInfo.InviteUnit), then PostClick."""
    g.run(f'''local b = {button}
        local who = (b:GetAttribute("macrotext") or ""):match("^/invite (.+)$")
        if who then C_PartyInfo.InviteUnit(who) end
        b._scripts.PostClick(b)''')


def show(g):
    g.run("ServiceInviter_Test.Refresh() ServiceInviterJobs:Show() ServiceInviter_Test.Refresh()")


def arrive(g, name):
    g.run(f'ServiceInviter_Test.Jobs.Set("{name}", "summoned") ServiceInviter_Test.Jobs.Set("{name}", "arrived")')


def trade(g, copper):
    g.run(f"TRADEMONEY = {copper}")
    g.event("TRADE_SHOW")
    g.event("TRADE_ACCEPT_UPDATE", 1, 1)
    g.event("TRADE_CLOSED")


def price(g, dest=None):
    d = f', "{dest}"' if dest else ""
    return g.eval(f'ServiceInviterCore.Setting(ServiceInviterDB, "summons"{d}).price')


# ------------------------------------------------------------------- money

def test_rival_ad_with_two_prices_does_not_price_both_cities_from_the_first():
    """JUDGMENT. A rival ad "TB 30s, UC 40s" names a price for each city. Undercutting
    by 5 should give 25 for Thunder Bluff and 35 for Undercity. Only the first price
    is read and both cities drop to 25."""
    g = world(TWO_CITIES, 'summons = { price = 60, floor = 10, mode = "undercut", undercut = 5 }')
    say_trade(g, "Rival", "WTS summons TB 30s, UC 40s")
    got = (price(g, "Thunder Bluff"), price(g, "Undercity"))
    assert got == (25, 35), got
