"""tools/build_recipes.py: Craftwright's book of recipes from WoW Forever's game tables (tests/book_tables, a few rows
of each, shaped as wago.tools exports them). tests/book_data.lua is what it writes from them, and unit_book.lua reads
that file into Craftwright's Book, so the two ends are tested against the same thing."""
import os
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
            "tests/book_data.lua is stale: python tools/build_recipes.py tests/book_tables --out tests/book_data.lua"


def test_refuses_without_tables(tmp_path):
    try:
        B.build(str(tmp_path))
    except SystemExit as e:
        assert "SkillLine.csv" in str(e)
    else:
        raise AssertionError("no tables: should refuse, not write an empty book")
