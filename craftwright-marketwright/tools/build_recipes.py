"""Write Craftwright/Data.lua, Craftwright's book of recipes, from WoW Forever's own game data.

The tables are the client's (DB2), exported as CSV by wago.tools for the build the game runs, with its hotfixes:
    https://wago.tools/db2/<Table>/csv?build=1.60.1.71346&useHotfixes=1
Without useHotfixes they're as the build shipped: WoW Forever's 9 Dec 2026 hotfix cut the materials of 191 recipes
(Black Cord: 28 Bolts of Mageweave to 8), and none of it is in the build's own tables. Save these in one folder, then run:
    python tools/build_recipes.py <folder> [--build 1.60.1.71346]

    SkillLine.csv          the professions: names, icons, and WoW Forever's own lines for the same ones
    SkillLineAbility.csv   each recipe's profession, the skill it's learned at, where it turns yellow and grey
    SpellEffect.csv        what a recipe makes and how many; what a recipe item teaches
    SpellReagents.csv      each recipe's materials
    ItemXItemEffect.csv    which item has which use
    ItemEffect.csv         and what that use casts (a recipe item: the spell that teaches the recipe)
    SpellCooldowns.csv     crafts with a cooldown of their own (optional)
    SpellCategories.csv    which share one (optional)
    ItemSparse.csv         the skill a recipe item asks for: where a recipe it teaches is learned (optional; without
                           it, most recipes have no learned-at, and Craftwright uses a trainer's or yellow); and what
                           a vendor charges for each material (BuyPrice for VendorStackCount of them)

And from this folder, vendor_supply.csv: the materials some vendor keeps in stock without limit, and which faction's
vendors do. The game's tables don't say what a vendor sells; Wowhead's WoW Forever pages do ("Sold by", its Stock
column: -1 is no limit). tools/check_vendor_supply.md says how it was made and checked.

It took the place of Hammerprice Crafting's list. The owner, 6 Dec 2026: "it's time to completely break from
hammerprice". Nothing here is guessed: a recipe the tables don't give a yellow and grey for has none, and Craftwright
treats it as the game data does (no skill-ups to plan with).
"""
import argparse
import csv
import os
import sys
from collections import defaultdict

CREATE_ITEM, LEARN_SPELL = 24, 36
PROFESSION_CATEGORIES = {9, 11}   # SkillLine.CategoryID: secondary skills, professions
CLASS_PROFESSIONS = {"Poisons"}   # a class skill that crafts like a profession
ON_USE = 0                        # ItemEffect.TriggerType: on use (a recipe item is used to learn it)
LEARNS = 6                        # ItemEffect.TriggerType: the spell the item teaches (most recipe items say it so)


def _rows(folder, name, required=True):
    path = os.path.join(folder, name + ".csv")
    if not os.path.exists(path):
        if required:
            raise SystemExit(f"missing {path}")
        return []
    with open(path, newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def _int(v, default=0):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return default


def build(folder, supply=None):
    """Everything Data.lua holds, as Python: {lines, icons, recipes, teach, auto, cooldowns, counts}; and two lists
    for whoever runs the tool, not written to the file: varying, learned_grey."""
    lines_rows = _rows(folder, "SkillLine")
    by_id = {_int(r["ID"]): r for r in lines_rows}

    def name_of(line_id, seen=()):
        r = by_id.get(line_id)
        if not r:
            return None
        parent = _int(r.get("ParentSkillLineID"))
        if parent and parent in by_id and parent not in seen:
            return name_of(parent, seen + (line_id,))
        return (r.get("DisplayName_lang") or "").strip() or None

    def is_profession(line_id, seen=()):
        r = by_id.get(line_id)
        if not r:
            return False
        if _int(r.get("CategoryID")) in PROFESSION_CATEGORIES or name_of(line_id) in CLASS_PROFESSIONS:
            return True
        parent = _int(r.get("ParentSkillLineID"))
        return bool(parent) and parent not in seen and is_profession(parent, seen + (line_id,))

    effects = defaultdict(list)
    for r in _rows(folder, "SpellEffect"):
        effects[_int(r["SpellID"])].append(r)
    reagents = {}
    for r in _rows(folder, "SpellReagents"):
        mats = []
        for i in range(8):
            item, n = _int(r.get(f"Reagent_{i}")), _int(r.get(f"ReagentCount_{i}"))
            if item > 0 and n > 0:
                mats.append((item, n))
        if mats:
            reagents[_int(r["SpellID"])] = mats

    def made(spell):
        """(item, count, die) the spell creates, or (0, 1, 0) for one that makes no item. die: the row's
        EffectDieSides, above 1 for a recipe that makes a varying number."""
        for e in sorted(effects.get(spell, []), key=lambda e: _int(e.get("EffectIndex"))):
            if _int(e.get("Effect")) == CREATE_ITEM and _int(e.get("EffectItemType")) > 0:
                return (_int(e["EffectItemType"]), max(1, round(float(e.get("EffectBasePointsF") or 1))),
                        _int(e.get("EffectDieSides")))
        return 0, 1, 0

    lines, recipes, auto, used_lines, varying = {}, defaultdict(list), [], set(), []
    seen_spell = set()
    for r in _rows(folder, "SkillLineAbility"):
        line, spell = _int(r["SkillLine"]), _int(r["Spell"])
        if not is_profession(line) or spell in seen_spell or spell not in reagents:
            continue
        skill = name_of(line)
        if not skill or "[DNT]" in skill:   # the game's own test lines ("do not translate")
            continue
        seen_spell.add(spell)
        used_lines.add(line)
        item, count, die = made(spell)
        # One count is written as both the least and the most made: no recipe in Data.lua has a range (0 of 2,522 on
        # build 1.60.1.71346), and how these tables would spell one (count to count + die - 1, or count + 1 to
        # count + die) hasn't been checked against a recipe in game. So a row with a die is listed for whoever runs
        # this (main), not guessed at; Craftwright's own check then says "makes 1-3, the book says 2" for it.
        if die > 1:
            varying.append((spell, count, die))
        rank, yellow, grey = _int(r.get("MinSkillLineRank")), _int(r.get("TrivialSkillLineRankLow")), \
            _int(r.get("TrivialSkillLineRankHigh"))
        learned_with = _int(r.get("AcquireMethod")) in (1, 2)   # with the profession, or on reaching its rank
        # WoW Forever's tables say 1 here for nearly every recipe (7,837 of 7,845 rows on build 1.60.1.71309), so a 1
        # says nothing unless the recipe comes with the profession: none, and Craftwright takes a trainer's rank or
        # where it turns yellow instead
        if rank <= 1 and not learned_with:
            rank = 0
        mats = ";".join(f"{i}:{n}" for i, n in reagents[spell])
        recipes[skill].append((spell, f"{spell},{item},{count},{count},{rank},{yellow},{grey},{mats}"))
        if learned_with:
            auto.append(spell)
    # every line of a profession we have recipes for: Forever's tier lines and the game's own
    names = {name_of(l) for l in used_lines}
    icons = {}
    for lid in by_id:
        n = name_of(lid)
        if n in names and is_profession(lid):
            lines[lid] = n
            icon = _int(by_id[lid].get("SpellIconFileID"))
            if icon and n not in icons and not _int(by_id[lid].get("ParentSkillLineID")):
                icons[n] = icon
    for lid, n in lines.items():
        icon = _int(by_id[lid].get("SpellIconFileID"))
        if icon and n not in icons:
            icons[n] = icon

    # recipe items: item -> on-use spell -> the recipe it teaches
    teaches = {}
    for spell, es in effects.items():
        for e in es:
            if _int(e.get("Effect")) == LEARN_SPELL and _int(e.get("EffectTriggerSpell")) in seen_spell:
                teaches[spell] = _int(e["EffectTriggerSpell"])
    item_effects = {_int(r["ID"]): r for r in _rows(folder, "ItemEffect")}
    teach = defaultdict(set)
    for r in _rows(folder, "ItemXItemEffect"):
        ie = item_effects.get(_int(r["ItemEffectID"]))
        if not ie or _int(ie.get("TriggerType")) not in (ON_USE, LEARNS):
            continue
        learned = teaches.get(_int(ie["SpellID"]))
        if learned is None and _int(ie["SpellID"]) in seen_spell:
            learned = _int(ie["SpellID"])   # a recipe item whose use is the recipe itself
        if learned:
            teach[learned].add(_int(r["ItemID"]))

    # crafts with a cooldown of their own, grouped by the category they share
    cats = {_int(r["SpellID"]): _int(r.get("Category")) for r in _rows(folder, "SpellCategories", False)}
    skill_of = {sp: s for s, lst in recipes.items() for sp, _ in lst}
    cooldowns = defaultdict(lambda: {"spells": {}})
    for r in _rows(folder, "SpellCooldowns", False):
        spell = _int(r["SpellID"])
        ms = max(_int(r.get("RecoveryTime")), _int(r.get("CategoryRecoveryTime")))
        if spell in skill_of and ms >= 60000:
            key = f"c{cats[spell]}" if cats.get(spell) else f"s{spell}"
            cooldowns[key]["skill"] = skill_of[spell]
            cooldowns[key]["spells"][spell] = ms // 1000

    # the skill a recipe is learned at, for one a recipe item teaches: the skill the item asks for (the lowest, when
    # several teach it). Matched Hammerprice's on 1,542 of 1,544 recipes both had (the other two: an older build's)
    asks = {}
    wanted = {i for items in teach.values() for i in items}
    for r in _rows(folder, "ItemSparse", False):
        i = _int(r["ID"])
        if i in wanted and _int(r.get("RequiredSkillRank")) > 0:
            asks[i] = _int(r["RequiredSkillRank"])
    for skill, lst in recipes.items():
        for n, (spell, line) in enumerate(lst):
            f = line.split(",")
            ranks = [asks[i] for i in teach.get(spell, ()) if i in asks]
            if f[4] == "0" and ranks:
                f[4] = str(min(ranks))
                lst[n] = (spell, ",".join(f))

    out_recipes = {s: [line for _, line in sorted(lst)] for s, lst in recipes.items()}
    # learned at or above the skill it turns grey at: Craftwright's route never counts a point from one (Book.lua,
    # Level.Chance). Written as the tables have it, and listed (main) so a stale rank or grey gets looked at in game.
    # One learned between yellow and grey is ordinary and isn't listed.
    learned_grey = []
    for lst in out_recipes.values():
        for line in lst:
            f = line.split(",")
            spell, rank, yellow, grey = int(f[0]), int(f[4]), int(f[5]), int(f[6])
            if rank > 0 and grey > 0 and rank >= grey:
                learned_grey.append((spell, rank, yellow, grey))
    learned_grey.sort()
    counts = {s: len(v) for s, v in out_recipes.items()}

    # the materials a vendor keeps in stock without limit (supply: id -> "A", "H" or "AH", from vendor_supply.csv), and
    # what that vendor charges for one, as the game's item table has it: BuyPrice is for a bundle of VendorStackCount
    # (Mild Spices: 10c for 5). On 8 Dec 2026 that matched what 368 of 455 merchants charged on the owner's PC; 68 more
    # were 10% under it (a reputation discount) and the rest were gear sold at its level.
    mats = {int(p.split(":")[0]) for lst in out_recipes.values() for line in lst
            for p in line.split(",")[7].split(";") if ":" in p}
    supply = {i: f for i, f in (supply or {}).items() if i in mats}
    buy = {}
    for r in _rows(folder, "ItemSparse", False):
        i = _int(r["ID"])
        price = _int(r.get("BuyPrice"))
        if i in supply and price > 0:
            buy[i] = max(1, round(price / max(1, _int(r.get("VendorStackCount"), 1))))
    supply = {i: f for i, f in supply.items() if i in buy}
    return {"lines": lines, "icons": icons, "recipes": out_recipes,
            "teach": {sp: sorted(items) for sp, items in teach.items()},
            "auto": sorted(set(auto)), "cooldowns": dict(cooldowns), "counts": counts, "buy": buy, "supply": supply,
            "varying": sorted(varying), "learned_grey": learned_grey}


def read_supply(path):
    """vendor_supply.csv: id,name,factions (A, H or AH: a vendor of that faction keeps it in stock without limit), after
    lines starting with # that say how it was made."""
    if not path or not os.path.exists(path):
        return {}
    out = {}
    with open(path, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            fac = "".join(c for c in "AH" if c in (r.get("factions") or "").upper())
            if fac:
                out[_int(r["id"])] = fac
    return out


def _lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_lua(data, path, build_id):
    out = ["-- Craftwright's book of recipes. Written by tools/build_recipes.py from WoW Forever's own game data",
           f"-- (client build {build_id}). Don't edit by hand: run the tool again after a game patch.",
           "local _, CW = ...",
           "CW.DATA = {",
           f"  build = {_lua_str(build_id)},"]
    out.append("  lines = { " + ", ".join(f"[{k}] = {_lua_str(v)}" for k, v in sorted(data["lines"].items())) + " },")
    out.append("  icons = { " + ", ".join(f"[{_lua_str(k)}] = {v}" for k, v in sorted(data["icons"].items())) + " },")
    out.append("  -- spell,item made (0: none),made at least,made at most,learned at,yellow,grey,materials (item:count;...)")
    out.append("  recipes = {")
    for skill in sorted(data["recipes"]):
        out.append(f"    [{_lua_str(skill)}] = {{")
        for line in data["recipes"][skill]:
            out.append(f"      {_lua_str(line)},")
        out.append("    },")
    out.append("  },")
    out.append("  -- the recipe items that teach a recipe")
    out.append("  teach = {")
    for sp in sorted(data["teach"]):
        out.append(f"    [{sp}] = {_lua_str(','.join(str(i) for i in data['teach'][sp]))},")
    out.append("  },")
    out.append("  auto = " + _lua_str(",".join(str(s) for s in data["auto"])) + ",")
    out.append("  cooldowns = {")
    for key in sorted(data["cooldowns"]):
        c = data["cooldowns"][key]
        spells = ", ".join(f"[{sp}] = {sec}" for sp, sec in sorted(c["spells"].items()))
        out.append(f"    [{_lua_str(key)}] = {{ skill = {_lua_str(c['skill'])}, spells = {{ {spells} }} }},")
    out.append("  },")
    if data.get("supply"):
        out.append("  -- materials a vendor keeps in stock without limit, by the factions it sells to (vendor_supply.csv)")
        items = sorted(data["supply"].items())
        out.append("  supply = {")
        for k in range(0, len(items), 12):
            out.append("    " + " ".join(f"[{i}] = {_lua_str(f)}," for i, f in items[k:k + 12]))
        out.append("  },")
        out.append("  -- and what that vendor charges for one (copper), from the game's item table")
        items = sorted(data["buy"].items())
        out.append("  buy = {")
        for k in range(0, len(items), 12):
            out.append("    " + " ".join(f"[{i}] = {p}," for i, p in items[k:k + 12]))
        out.append("  },")
    out.append("}")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("folder", help="the folder holding the CSV tables")
    ap.add_argument("--build", default="1.60.1.71346")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "Craftwright", "Data.lua"))
    ap.add_argument("--supply", default=os.path.join(os.path.dirname(__file__), "vendor_supply.csv"))
    a = ap.parse_args(argv)
    data = build(a.folder, read_supply(a.supply))
    if not data["recipes"]:
        raise SystemExit("no recipes found: are these the right tables?")
    write_lua(data, a.out, a.build)
    total = sum(data["counts"].values())
    print(f"{total} recipes over {len(data['counts'])} professions, {len(data['teach'])} taught by recipe items, "
          f"{len(data['auto'])} learned with the profession, {len(data['cooldowns'])} cooldowns, "
          f"{len(data.get('supply', {}))} materials a vendor keeps in stock")
    for s, n in sorted(data["counts"].items()):
        print(f"  {s}: {n}")
    # for whoever ran it: what the tables say that the book can't hold or the route can't use (not in the file)
    rows = data.get("varying", [])
    if rows:
        print(f"{len(rows)} recipe{' makes' if len(rows) == 1 else 's make'} a varying number "
              "(written as one count: check in game, /craft check):")
        for spell, count, die in rows:
            print(f"  {spell} (count {count}, die {die})")
    rows = data.get("learned_grey", [])
    if rows:
        print(f"{len(rows)} recipe{'' if len(rows) == 1 else 's'} learned at or above grey "
              "(never a point in the route: check the trainer's skill in game):")
        for spell, rank, yellow, grey in rows:
            print(f"  {spell} (learned {rank}, yellow {yellow}, grey {grey})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
