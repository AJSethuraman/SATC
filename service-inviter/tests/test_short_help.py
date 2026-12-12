"""/si help and the macro instructions print one fact a line (the owner, 11 Dec 2026, item 32):
as one line each they wrapped across the chat window."""
from test_group import world
from test_ad_channels import LOCK, CHANNELS, MACROS

WIDTH = 95   # the report's measure: a chat line past this wraps

COMMANDS = ["/si setup", "/si session", "/si customers", "/si stats", "/si shards", "/si worker", "/si workers",
            "/si why", "/si team", "/si teamlog", "/si prices", "/si scam", "/si scammers", "/si unscam",
            "/si stop", "/si start", "/si preview", "/si status", "/si simcast", "/si session new",
            "/si collect", "/si on", "/si off", "/si toggle", "/si settings", "/si theme", "/si minimap",
            "/si reset", "/si selftest"]


def test_si_help_is_one_command_a_line():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('SlashCmdList.SERVICEINVITER("help")')
    lines = g.plain()
    assert len(lines) >= 20
    assert all(len(l) <= WIDTH for l in lines), [l for l in lines if len(l) > WIDTH]
    text = "\n".join(lines)
    for c in COMMANDS:
        assert c in text, c


def test_the_macro_instructions_are_one_fact_a_line():
    g = world(LOCK, "summons = { price = 35 }", extra=CHANNELS + "\n" + MACROS)
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { general = true }')
    g.run('SlashCmdList.SERVICEINVITER("macro")')
    lines = [l for l in g.plain() if "macro" in l.lower() or "bar" in l or "press" in l.lower()]
    assert len(lines) >= 3
    assert all(len(l) <= WIDTH for l in g.plain()), [l for l in g.plain() if len(l) > WIDTH]
    text = "\n".join(lines)
    assert "Made a macro called SI Ad" in text and "/macro" in text and "bind" in text
