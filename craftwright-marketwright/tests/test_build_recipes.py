"""tools/build_recipes.py: Craftwright's book of recipes from WoW Forever's game tables (tests/book_tables, a few rows
of each, shaped as wago.tools exports them). tests/book_data.lua is what it writes from them, and unit_book.lua reads
that file into Craftwright's Book, so the two ends are tested against the same thing."""
import csv
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import build_recipes as B  # noqa: E402

TABLES = os.path.join(ROOT, "tests", "book_tables")


def test_recipes():
    d = B.build(TABLES)
    r = d["recipes"]
    assert r["First Aid"] == ["3275,1251,1,1,1,30,60,2589:1"], "Linen Bandage: learned at 1, yellow 30, grey 60"
    # Forever's own line for a profession counts as that profession; one recipe on both lines is listed once
    assert r["Tailoring"] == ["2385,2580,1,1,15,35,55,2996:2;2320:1", "1244431,4239,3,3,0,70,90,2996:4"]
    assert r["Enchanting"] == ["7421,0,1,1,1,10,40,6217:1;10940:1"], "an enchant: makes no item"
    assert "Poisons" in r, "a class skill that crafts"
    assert r["Poisons"][1].split(",")[4] == "75", "learned at: the lowest skill its recipe items ask for"
    assert r["Tailoring"][0].split(",")[4] == "15", "the table's own learned-at comes first"
    assert r["Tailoring"][1].split(",")[4] == "0", "no item asks a skill, the table says 1: unknown"
    assert "Frost" not in r, "a spell school isn't a profession"
    assert not any("[DNT]" in s for s in r), "the game's test profession isn't one"
    assert not any("3908," in line for lines in r.values() for line in lines), "no materials: not a recipe"


def test_lines_icons_auto():
    d = B.build(TABLES)
    assert d["lines"] == {129: "First Aid", 2942: "First Aid", 197: "Tailoring", 2948: "Tailoring",
                          333: "Enchanting", 40: "Poisons"}
    assert d["icons"]["Tailoring"] == 136249 and d["icons"]["First Aid"] == 135966
    assert d["auto"] == [3275, 7421]


def test_recipe_items():
    d = B.build(TABLES)
    # an item whose use teaches a recipe, or that names the recipe it teaches (TriggerType 6, as most do in WoW
    # Forever's tables: 2,020 of them on build 1.60.1.71309); one used another way (TriggerType 1) doesn't count, nor
    # one that teaches a spell that isn't a recipe
    assert d["teach"] == {2385: [4345], 1244431: [4346, 4347, 4348], 9200: [4349, 4350]}


def test_cooldowns():
    d = B.build(TABLES)
    assert d["cooldowns"] == {"c310": {"skill": "Tailoring", "spells": {1244431: 86400}}}, \
        "a day's cooldown counts; a cast's 1.5 seconds doesn't"


def test_written_file_matches(tmp_path):
    out = tmp_path / "Data.lua"
    B.write_lua(B.build(TABLES), str(out), "1.60.1.71309")
    with open(os.path.join(ROOT, "tests", "book_data.lua"), encoding="utf-8") as f:
        assert out.read_text(encoding="utf-8") == f.read(), \
            "tests/book_data.lua is stale: python tools/build_recipes.py tests/book_tables --out tests/book_data.lua --supply \"\""


def test_refuses_without_tables(tmp_path):
    try:
        B.build(str(tmp_path))
    except SystemExit as e:
        assert "SkillLine.csv" in str(e)
    else:
        raise AssertionError("no tables: should refuse, not write an empty book")


def test_vendor_supply(tmp_path):
    # vendor_supply.csv: what a vendor keeps in stock without limit, and for which faction
    csv_path = tmp_path / "vendor_supply.csv"
    csv_path.write_text("# how it was made\n# and checked\nid,name,factions\n2320,Coarse Thread,AH\n2996,Bolt of Linen Cloth,H\n2589,Linen Cloth,\n"
                        "9999,Not A Material,A\n6217,Copper Rod,ha\n", encoding="utf-8")
    sup = B.read_supply(str(csv_path))
    assert sup == {2320: "AH", 2996: "H", 9999: "A", 6217: "AH"}, "factions read in either case; none: not a supply"
    assert B.read_supply(str(tmp_path / "missing.csv")) == {}, "no file: no supply"
    d = B.build(TABLES, sup)
    assert d["supply"] == {2320: "AH", 2996: "H"}, \
        "only materials in the book, and only with a price in the game's table (Copper Rod has none)"
    assert d["buy"] == {2320: 10, 2996: 4}, "the price of one: 22c for 5 is 4c"
    assert 2589 not in d["buy"], "an item no vendor keeps gets no price, whatever the game's table says"
    out = tmp_path / "Data.lua"
    B.write_lua(d, str(out), "1.60.1.71309")
    text = out.read_text(encoding="utf-8")
    assert '  supply = {\n    [2320] = "AH", [2996] = "H",\n  },' in text
    assert "  buy = {\n    [2320] = 10, [2996] = 4,\n  }," in text
    assert B.build(TABLES)["supply"] == {} and "supply" not in open(os.path.join(ROOT, "tests", "book_data.lua")).read(), \
        "without the list: no supply, and the file is as before"


def _tables_with(tmp_path, name, change):
    """A copy of the test tables with one of them changed: change(rows, fields) edits the rows and the column names."""
    folder = tmp_path / "tables"
    shutil.copytree(TABLES, str(folder))
    path = folder / (name + ".csv")
    with open(str(path), newline="", encoding="utf-8-sig") as f:
        reader = csv.DictReader(f)
        rows, fields = list(reader), list(reader.fieldnames)
    change(rows, fields)
    with open(str(path), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    return str(folder)


def test_a_varying_yield_is_reported_not_flattened_unseen(tmp_path, capsys):
    # the book writes one count as both the least and the most made. A recipe whose table row carries a die (it makes a
    # varying number) can't be written that way: it's listed for whoever runs the tool, and the data is left as it is
    assert B.build(TABLES)["varying"] == [], "the test tables: none"

    def die(rows, fields):
        fields.append("EffectDieSides")
        for r in rows:
            r["EffectDieSides"] = "3" if r["SpellID"] == "1244431" else ("1" if r["SpellID"] == "2385" else "0")
    folder = _tables_with(tmp_path, "SpellEffect", die)
    d = B.build(folder)
    assert d["varying"] == [(1244431, 3, 3)], "the spell, the count written, the die: a die of 0 or 1 is no range"
    assert d["recipes"] == B.build(TABLES)["recipes"], "what's written is unchanged: nothing guessed"
    out = tmp_path / "Data.lua"
    assert B.main([folder, "--out", str(out), "--supply", ""]) == 0
    said = capsys.readouterr().out
    assert "1 recipe makes a varying number" in said and "1244431" in said, said
    assert "varying" not in out.read_text(encoding="utf-8"), "not in the data file"
    B.main([TABLES, "--out", str(out), "--supply", ""])
    assert "varying number" not in capsys.readouterr().out, "none: not a line"


def test_learned_at_or_above_grey_is_reported(tmp_path, capsys):
    # a recipe learned at or above the skill it turns grey at never gives a point in Craftwright's route (Book.lua,
    # Level.Chance). Either the table is right or one side of it is stale: listed for whoever runs the tool to look at
    assert B.build(TABLES)["learned_grey"] == [(9200, 75, 30, 50)], \
        "the test tables: one, learned at the skill its recipe item asks for"

    def ranks(rows, fields):
        for r in rows:
            if r["Spell"] == "2385":      # learned at 60, yellow 35, grey 55
                r["MinSkillLineRank"] = "60"
            if r["Spell"] == "2835":      # learned at 120, yellow 110, grey 130: already yellow, still gives points
                r["MinSkillLineRank"] = "120"
            if r["Spell"] == "3275":      # learned at 60, grey 60: none from the start
                r["MinSkillLineRank"] = "60"
    folder = _tables_with(tmp_path, "SkillLineAbility", ranks)
    d = B.build(folder)
    assert d["learned_grey"] == [(2385, 60, 35, 55), (3275, 60, 30, 60), (9200, 75, 30, 50)], \
        "spell, learned at, yellow, grey: at or above grey only, and never one with no learned-at or no grey"
    assert d["recipes"]["Tailoring"][0] == "2385,2580,1,1,60,35,55,2996:2;2320:1", "written as the table has it"
    out = tmp_path / "Data.lua"
    assert B.main([folder, "--out", str(out), "--supply", ""]) == 0
    said = capsys.readouterr().out
    assert "3 recipes learned at or above grey" in said and "2385 (learned 60, yellow 35, grey 55)" in said, said
    assert "learned_grey" not in out.read_text(encoding="utf-8"), "not in the data file"
