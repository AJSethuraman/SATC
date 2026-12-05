#!/usr/bin/env python3
"""Build theme-picker.html: all twenty themes the add-ons ship today, side by side, to pick the shared list from.

The colours are not retyped. Each theme is worked out by the add-on's own Lua, run under lupa:
Marketwright's Kit.Derive (craftwright-marketwright/Marketwright/Kit.lua) for its ten, and DezzStreak's theme
builder (dezzstreak/DezzStreak/DezzStreak.lua) for its ten. Text colours are the kit's, since they will be shared.

    python guild-addons/docs/build_theme_picker.py      writes guild-addons/docs/theme-picker.html
"""
import html
import json
from pathlib import Path

from lupa import lua51

REPO = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent / "theme-picker.html"


def kit_themes():
    src = (REPO / "craftwright-marketwright/Marketwright/Kit.lua").read_text(encoding="utf-8")
    src = src[: src.index("local function C(h, a)")]          # the colour maths and Kit.Derive, nothing that draws
    lua = lua51.LuaRuntime()
    lua.execute("Marketwright = {}")
    lua.execute(src)
    kit = lua.globals().Marketwright.Kit
    out = []
    for t in kit.THEMES.values():
        d = kit.Derive(t.main, t.accent)
        rgb = lambda k: [d[k][1], d[k][2], d[k][3]]
        out.append({"name": t.name, "from": "Marketwright", "main": t.main, "accent_hex": t.accent,
                    "win": rgb("win"), "rail": rgb("rail"), "card": rgb("card"), "raised": rgb("raised"),
                    "ink": rgb("ink"), "accent": rgb("accent")})
    return out


def dezz_themes():
    src = (REPO / "dezzstreak/DezzStreak/DezzStreak.lua").read_text(encoding="utf-8")
    start = src.index("DezzStreakTheme = { reg = {} }")
    stop = src.index("    -- themes from earlier versions map to the nearest current one", start)
    lua = lua51.LuaRuntime()
    lua.execute(src[start:stop] + "\nend")                  # the builder and the ten presets, closed off
    out = []
    for t in lua.globals().DezzStreakTheme.list.values():
        if t.id == "custom":
            continue
        rgb = lambda c: [c[1], c[2], c[3]]
        out.append({"name": t.name, "from": "DezzStreak", "win": rgb(t.bg), "rail": rgb(t.rail),
                    "card": rgb(t.card), "raised": rgb(t.raised), "ink": rgb(t.ink), "accent": rgb(t.a)})
    return out


def css(c):
    return "#%02X%02X%02X" % tuple(round(max(0, min(1, v)) * 255) for v in c)


def card(t, i):
    v = {k: css(t[k]) for k in ("win", "rail", "card", "raised", "ink", "accent")}
    name = html.escape(t["name"])
    return f"""
<label class="theme" style="--win:{v['win']};--rail:{v['rail']};--card:{v['card']};--raised:{v['raised']};--ink:{v['ink']};--acc:{v['accent']}">
  <div class="top"><input type="checkbox" data-name="{name}" data-from="{t['from']}"><b>{name}</b><span>from {t['from']}</span></div>
  <div class="win">
    <div class="head"><i></i><em>SETTINGS</em><u>ON</u></div>
    <div class="body">
      <div class="rail"><p class="sel">General</p><p>Look</p><p>Sound</p><div class="score"><small>STREAK</small><strong>12</strong></div></div>
      <div class="main">
        <small>ON SCREEN</small>
        <div class="row"><span class="box">&#10003;</span>Show the counter</div>
        <div class="row"><span class="box off"></span>Big numbers</div>
        <div class="card"><small>TODAY</small><strong>48<span>g</span></strong><span class="dim">best 112g</span></div>
        <div class="btns"><span class="btn">Preview</span><span class="btn acc">Save</span></div>
      </div>
    </div>
  </div>
  <div class="hex">window {v['win']} &middot; rail {v['rail']} &middot; accent {v['accent']}</div>
</label>"""


def main():
    themes = kit_themes() + dezz_themes()
    assert len(themes) == 20, len(themes)
    cards = "".join(card(t, i) for i, t in enumerate(themes))
    data = json.dumps([{"name": t["name"], "from": t["from"]} for t in themes])
    OUT.write_text(PAGE.replace("{CARDS}", cards).replace("{DATA}", data), encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)} ({len(themes)} themes)")


PAGE = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Pick the guild add-on themes</title>
<style>
  :root { color-scheme: dark; }
  body { margin: 0; background: #0b0c0f; color: #EEEEF3; font: 14px/1.45 "Segoe UI", system-ui, sans-serif; }
  header { position: sticky; top: 0; z-index: 2; background: #0b0c0fee; border-bottom: 1px solid #ffffff1a;
           padding: 14px 24px; display: flex; gap: 16px; align-items: center; flex-wrap: wrap; }
  header h1 { font-size: 18px; margin: 0; font-weight: 600; }
  header p { margin: 0; color: #B0B3C0; flex: 1 1 420px; }
  #count { font-weight: 600; min-width: 90px; }
  button { background: #EEEEF3; color: #111; border: 0; border-radius: 4px; padding: 8px 14px; font-weight: 600; cursor: pointer; }
  #copied { color: #6BDB7E; }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(330px, 1fr)); gap: 18px; padding: 20px 24px 40px; }
  .theme { display: block; cursor: pointer; border-radius: 6px; padding: 10px; border: 1px solid #ffffff14; }
  .theme:has(input:checked) { border-color: var(--acc); box-shadow: 0 0 0 1px var(--acc); }
  .top { display: flex; gap: 8px; align-items: center; margin-bottom: 8px; }
  .top input { width: 17px; height: 17px; accent-color: var(--acc); }
  .top b { font-size: 15px; }
  .top span { color: #9195A4; font-size: 12px; margin-left: auto; }
  .win { background: var(--win); border: 1px solid #ffffff1a; font-size: 12px; user-select: none; }
  .head { display: flex; align-items: center; gap: 8px; height: 30px; border-bottom: 1px solid #ffffff1a; padding-right: 8px; }
  .head i { width: 3px; align-self: stretch; background: var(--acc); }
  .head em { font-style: normal; font-weight: 700; letter-spacing: .08em; font-family: "Bahnschrift", "Segoe UI", sans-serif; }
  .head u { margin-left: auto; text-decoration: none; background: var(--acc); color: var(--ink); font-weight: 700; padding: 1px 8px; border-radius: 2px; }
  .body { display: flex; min-height: 150px; }
  .rail { width: 86px; background: var(--rail); border-right: 1px solid #ffffff1a; padding: 6px 0; display: flex; flex-direction: column; }
  .rail p { margin: 0; padding: 4px 10px; color: #B0B3C0; }
  .rail p.sel { background: var(--acc); color: var(--ink); font-weight: 600; }
  .score { margin-top: auto; padding: 6px 10px; }
  .score strong { display: block; font: 700 24px "Bahnschrift", "Segoe UI", sans-serif; color: var(--acc); }
  small { display: block; color: #9195A4; font-size: 10px; letter-spacing: .1em; }
  .main { flex: 1; padding: 8px 10px; }
  .row { display: flex; align-items: center; gap: 6px; margin: 4px 0; }
  .box { width: 13px; height: 13px; display: inline-flex; align-items: center; justify-content: center; font-size: 10px;
         background: var(--acc); color: var(--ink); border-radius: 2px; }
  .box.off { background: var(--raised); border: 1px solid #ffffff26; }
  .card { background: var(--card); border: 1px solid #ffffff1a; padding: 5px 8px; margin: 6px 0; }
  .card strong { font: 700 20px "Bahnschrift", "Segoe UI", sans-serif; }
  .card strong span { font-size: 12px; color: #B0B3C0; margin-left: 2px; }
  .dim { display: block; color: #B0B3C0; font-size: 11px; }
  .btns { display: flex; gap: 6px; justify-content: flex-end; }
  .btn { background: var(--raised); border: 1px solid #ffffff1f; padding: 2px 10px; border-radius: 2px; }
  .btn.acc { background: var(--acc); color: var(--ink); font-weight: 600; border-color: transparent; }
  .hex { color: #9195A4; font-size: 11px; margin-top: 6px; font-family: Consolas, monospace; }
</style></head>
<body>
<header>
  <h1>Pick the guild add-on themes</h1>
  <p>All twenty themes the add-ons have today, worked out by their own code. Tick about ten. Every add-on will offer
     the ones you tick, plus Custom, and a saved theme you didn't tick moves to the closest one you did.
     A browser can't show WoW's fonts, so judge the colours, not the text.</p>
  <span id="count">0 picked</span>
  <button id="copy">Copy my picks</button><span id="copied"></span>
</header>
<div class="grid">{CARDS}</div>
<script>
  const THEMES = {DATA};
  const boxes = [...document.querySelectorAll('input[type=checkbox]')];
  const store = { get() { try { return JSON.parse(localStorage.getItem('guild-theme-picks') || '[]'); } catch (e) { return []; } },
                  set(v) { try { localStorage.setItem('guild-theme-picks', JSON.stringify(v)); } catch (e) {} } };
  const saved = store.get();   // remembered between visits where the browser allows it
  boxes.forEach(b => { b.checked = saved.includes(b.dataset.name); });
  function update() {
    const picks = boxes.filter(b => b.checked).map(b => b.dataset.name);
    document.getElementById('count').textContent = picks.length + ' picked';
    store.set(picks);
    return picks;
  }
  boxes.forEach(b => b.addEventListener('change', update));
  document.getElementById('copy').addEventListener('click', async () => {
    const picks = update();
    const text = 'Themes: ' + (picks.length ? picks.join(', ') : '(none)');
    try { await navigator.clipboard.writeText(text); document.getElementById('copied').textContent = 'Copied. Paste it to Claude.'; }
    catch (e) { prompt('Copy this and paste it to Claude:', text); }
  });
  update();
</script>
</body></html>
"""

if __name__ == "__main__":
    main()
