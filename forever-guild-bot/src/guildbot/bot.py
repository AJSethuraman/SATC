"""Discord bot: roster lookups and raid signups."""
from __future__ import annotations

import asyncio
import io
import json
import logging
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import discord
from discord import app_commands
from discord.ext import tasks

from . import raids as R
from . import craft as C
from . import milestones as M
from . import skillup as S
from .links import item_link
from .config import Config
from .db import Database, ms_to_iso, utcnow
from . import blizzard as bz
from . import legacy as L
from . import weapons as W
from . import addons as A
from .sync import (alt_question, board_players, likely_alt_news, sync_guild, sync_item_catalog, sync_legacy_catalog,
                   sync_recipe_catalog)

log = logging.getLogger("guildbot")

BUTTONS = [
    ("tank", "Tank", discord.ButtonStyle.primary),
    ("healer", "Healer", discord.ButtonStyle.success),
    ("dps", "DPS", discord.ButtonStyle.danger),
    ("tentative", "Tentative", discord.ButtonStyle.secondary),
    ("absent", "Can't make it", discord.ButtonStyle.secondary),
]


def rel(iso: str | None) -> str:
    """Discord relative timestamp ('3 hours ago') for an ISO time, or 'never'."""
    if not iso:
        return "never"
    return f"<t:{int(datetime.fromisoformat(iso).timestamp())}:R>"


def data_as_of(rows, fallback: str | None, key: str = "fetched_at") -> str:
    """Footer for lists built from per-row fetch times: the oldest row shown, so stale data is not
    presented as fresh just because a later sync ran."""
    times = [r[key] for r in rows if r[key]]
    return f"Data as of {min(times) if times else (fallback or 'never')} UTC (oldest shown)"


def who_footer(char, profs, gear) -> str:
    """Date each part of /who separately: they are fetched separately and can be different ages."""
    def oldest(rows):
        times = [x["fetched_at"] for x in rows if x["fetched_at"]]
        return min(times) if times else "never"
    return (f"Profile {char['profile_at'] or 'never'} · professions {oldest(profs)} · "
            f"gear {oldest(gear)} (UTC)")


def chunk_lines(lines: list[str], limit: int) -> list[list[str]]:
    """Split lines into groups whose joined length stays under `limit` (one embed field each)."""
    out, cur, used = [], [], 0
    for line in lines:
        if cur and used + len(line) + 1 > limit:
            out.append(cur)
            cur, used = [], 0
        cur.append(line)
        used += len(line) + 1
    if cur:
        out.append(cur)
    return out


def clip(lines: list[str], limit: int) -> str:
    out, used = [], 0
    for i, line in enumerate(lines):
        if used + len(line) + 1 > limit - 20:
            out.append(f"… and {len(lines) - i} more")
            break
        out.append(line)
        used += len(line) + 1
    return "\n".join(out)


def repeats(db: Database, raid) -> bool:
    """The raid belongs to a series that is still going (/raid-repeat-stop turns it off)."""
    sid = raid["series_id"] if "series_id" in raid.keys() else None
    series = db.get_series(sid) if sid else None
    return bool(series and series["active"])


def raid_embed(db: Database, raid) -> discord.Embed:
    g = R.group_signups(db.signups(raid["id"]))
    ts = int(datetime.fromisoformat(raid["starts_at"]).timestamp())
    cancelled = raid["status"] == "cancelled"
    started = raid["status"] == "closed"
    ended = raid["status"] == "ended"
    e = discord.Embed(
        title=f"{'CANCELLED: ' if cancelled else 'STARTED: ' if started else 'COMPLETED: ' if ended else ''}"
              f"{raid['title']}  (#{raid['id']})",
        description=f"<t:{ts}:F> · <t:{ts}:R>\nSlots filled: **{R.filled(g)}/{raid['size']}**"
                    + ("\nRepeats every week" if repeats(db, raid) else ""),
        color=discord.Color.dark_grey() if cancelled or started or ended else discord.Color.blurple(),
    )
    for role in R.ROLES:
        lines = [R.format_entry(s) + (f" (wants {R.ROLE_SINGULAR[s['wanted']]})" if role == "bench" and s["wanted"] else "")
                 for s in g[role]]
        cap = R.caps_of(raid).get(role)
        e.add_field(name=f"{R.ROLE_EMOJI[role] + ' ' if R.ROLE_EMOJI[role] else ''}{R.ROLE_LABEL[role]} ({len(lines)}{'/' + str(cap) if cap else ''})",
                    value=clip(lines, 1024) or "—", inline=role in ("tank", "healer", "dps"))
    times = [x["profile_at"] for rows in g.values() for x in rows if x["profile_at"]]
    e.set_footer(text=f"Character data as of {min(times)} UTC (oldest shown)" if times
                 else "No linked characters shown")
    return e


class RaidView(discord.ui.View):
    """Signup buttons. timeout=None + fixed custom_ids keep them working after a restart."""

    def __init__(self, bot: "GuildBot", raid_id: int):
        super().__init__(timeout=None)
        self.bot, self.raid_id = bot, raid_id
        for role, label, style in BUTTONS:
            b = discord.ui.Button(label=label, style=style, custom_id=f"raid:{raid_id}:{role}")
            b.callback = self._make_callback(role)
            self.add_item(b)

    def _make_callback(self, role: str):
        async def callback(interaction: discord.Interaction):
            await self.bot.handle_signup(interaction, self.raid_id, role)
        return callback


CLAIM_PAGE = 25   # Discord allows 25 options in one dropdown


def char_label(r) -> str:
    return f"{R.full_name(r)} · L{r['level'] or '?'} {r['class_name'] or ''}".strip()[:100]


class ClaimPicker(discord.ui.View):
    """Private (ephemeral) dropdown of unclaimed characters, paged 25 at a time."""

    def __init__(self, bot: "GuildBot", page: int = 0, query: str = ""):
        super().__init__(timeout=300)
        self.bot, self.query = bot, query
        rows = bot.db.unclaimed_characters(query)
        pages = max(1, -(-len(rows) // CLAIM_PAGE))
        self.page = min(page, pages - 1)
        self._pages = pages
        chunk = rows[self.page * CLAIM_PAGE:(self.page + 1) * CLAIM_PAGE]
        if chunk:
            sel = discord.ui.Select(
                placeholder=f"Pick your character(s)  ·  page {self.page + 1} of {pages}",
                min_values=1, max_values=min(len(chunk), bot.db.MAX_CLAIMS),
                options=[discord.SelectOption(label=char_label(r), value=r["slug"]) for r in chunk])
            sel.callback = self._picked
            self.add_item(sel)
        if pages > 1:
            nxt = discord.ui.Button(label="Next page", style=discord.ButtonStyle.secondary)
            nxt.callback = self._next
            self.add_item(nxt)
        find = discord.ui.Button(label="Search by name", style=discord.ButtonStyle.primary)
        find.callback = self._search
        self.add_item(find)
        if query:
            allb = discord.ui.Button(label="Show everyone", style=discord.ButtonStyle.secondary)
            allb.callback = self._show_all
            self.add_item(allb)

    async def _next(self, interaction: discord.Interaction) -> None:
        view = ClaimPicker(self.bot, (self.page + 1) % self._pages, self.query)
        await interaction.response.edit_message(content=view.header(), view=view)

    async def _search(self, interaction: discord.Interaction) -> None:
        await interaction.response.send_modal(ClaimSearch(self.bot))

    async def _show_all(self, interaction: discord.Interaction) -> None:
        view = ClaimPicker(self.bot)
        await interaction.response.edit_message(content=view.header(), view=view)

    def header(self) -> str:
        n = len(self.bot.db.unclaimed_characters(self.query))
        if self.query:
            return (f"{n} match(es) for \"{self.query}\". Pick yours." if n
                    else f"No unclaimed character matches \"{self.query}\". Try less of the name, or tap Show everyone.")
        return (f"Pick yours from the list ({n} unclaimed)." if n
                else "Every character is already claimed. Ask an officer if one is wrong.")

    async def _picked(self, interaction: discord.Interaction) -> None:
        res = self.bot.db.claim(interaction.user.id, interaction.data["values"])
        names = {r["slug"]: R.full_name(r) for r in self.bot.db.roster()}
        parts = []
        if res["linked"]:
            parts.append("Linked: " + ", ".join(f"**{names[s]}**" for s in res["linked"]) + ". Now tap your role again.")
        if res["taken"]:
            parts.append("Already claimed by someone else: " + ", ".join(names[s] for s in res["taken"])
                         + ". Ask an officer if that is wrong.")
        if res["over_cap"]:
            parts.append(f"You can claim up to {self.bot.db.MAX_CLAIMS} characters; ask an officer for more.")
        log.info("claim by %s: %s", interaction.user.id, res)
        await interaction.response.edit_message(content=" ".join(parts) or "Nothing changed.", view=None)
        if res["linked"]:
            await self.bot.ask_about_alts(interaction)


class ClaimSearch(discord.ui.Modal, title="Find your character"):
    text = discord.ui.TextInput(label="Part of your character's name", min_length=1, max_length=40)

    def __init__(self, bot: "GuildBot"):
        super().__init__()
        self.bot = bot

    async def on_submit(self, interaction: discord.Interaction) -> None:
        view = ClaimPicker(self.bot, 0, str(self.text.value).strip())
        await interaction.response.edit_message(content=view.header(), view=view)


class ClaimPanel(discord.ui.View):
    """The public 'claim your characters' button. Persistent across restarts."""

    def __init__(self, bot: "GuildBot"):
        super().__init__(timeout=None)
        self.bot = bot

    @discord.ui.button(label="Claim my characters", style=discord.ButtonStyle.primary, custom_id="claim:open")
    async def open(self, interaction: discord.Interaction, button: discord.ui.Button) -> None:
        view = ClaimPicker(self.bot)
        await interaction.response.send_message(view.header(), view=view, ephemeral=True)


class RaidDetails(discord.ui.Modal, title="Raid details"):
    name = discord.ui.TextInput(label="Name", default="Raid", min_length=1, max_length=100)
    tanks = discord.ui.TextInput(label="Max tanks (blank = no limit)", required=False, max_length=2)
    healers = discord.ui.TextInput(label="Max healers (blank = no limit)", required=False, max_length=2)
    dps = discord.ui.TextInput(label="Max DPS (blank = no limit)", required=False, max_length=2)

    def __init__(self, bot: "GuildBot", day: str, time: str, size: int, origin=None, repeat: bool = False):
        super().__init__()
        self.bot, self.day, self.time, self.size, self.origin = bot, day, time, size, origin
        self.repeat = repeat

    async def on_submit(self, interaction: discord.Interaction) -> None:
        try:
            caps = {"tank": R.parse_cap(self.tanks.value), "healer": R.parse_cap(self.healers.value),
                    "dps": R.parse_cap(self.dps.value)}
        except ValueError:
            await interaction.response.send_message("Limits must be whole numbers from 1 to 40 (or blank).", ephemeral=True)
            return
        start = R.parse_start(self.day, self.time, self.bot.cfg.timezone)
        posted = await self.bot.post_raid(interaction, str(self.name.value).strip(), start, self.size, caps, self.repeat)
        if posted and self.origin is not None:
            try:
                await self.origin.delete_original_response()      # the private menu has done its job
            except discord.HTTPException:
                pass


class RaidWizard(discord.ui.View):
    """Step-by-step raid creation: pick the day, the time and the size, then name it.
    The day list shows 14 days at a time; Earlier/Later move it, so any date is reachable."""

    def __init__(self, bot: "GuildBot", page: int = 0, day=None, time=None, size=None, origin=None, repeat="once"):
        super().__init__(timeout=900)
        self.bot, self.page, self.day, self.time, self.size = bot, page, day, time, size
        self.repeat = repeat
        self.origin = origin          # the /raid-create interaction that opened this menu
        days = R.day_options(datetime.now(timezone.utc), bot.cfg.timezone, page=page)
        first, last = days[0][0].split(" - ")[1], days[-1][0].split(" - ")[1]
        self._add_select("day", f"1. Day  ({first} to {last})", days, 0)
        self._add_select("time", "2. Time (" + bot.cfg.timezone.split("/")[-1].replace("_", " ") + ")",
                         R.time_options(), 1)
        self._add_select("size", "3. How many players", [(f"{n} players", str(n)) for n in R.SIZE_CHOICES], 2)
        self._add_select("repeat", "4. Repeat?", [("Just this once", "once"), ("Every week", "weekly")], 3)
        if page > 0:
            earlier = discord.ui.Button(label="< Earlier days", style=discord.ButtonStyle.secondary, row=4)
            earlier.callback = lambda i: self._turn(i, -1)
            self.add_item(earlier)
        later = discord.ui.Button(label="Later days >", style=discord.ButtonStyle.secondary, row=4)
        later.callback = lambda i: self._turn(i, 1)
        self.add_item(later)
        nxt = discord.ui.Button(label="Next: name and limits", style=discord.ButtonStyle.success, row=4)
        nxt.callback = self._next
        self.add_item(nxt)

    def _add_select(self, attr: str, placeholder: str, options, row: int) -> None:
        current = getattr(self, attr)
        sel = discord.ui.Select(
            placeholder=placeholder, row=row,
            options=[discord.SelectOption(label=l, value=v, default=(str(current) == v)) for l, v in options])

        async def picked(interaction: discord.Interaction, sel=sel, attr=attr) -> None:
            value = sel.values[0]
            setattr(self, attr, int(value) if attr == "size" else value)
            for o in sel.options:
                o.default = o.value == value
            await interaction.response.edit_message(view=self)
        sel.callback = picked
        self.add_item(sel)

    async def _turn(self, interaction: discord.Interaction, step: int) -> None:
        view = RaidWizard(self.bot, max(0, self.page + step), self.day, self.time, self.size, self.origin, self.repeat)
        await interaction.response.edit_message(view=view)

    async def _next(self, interaction: discord.Interaction) -> None:
        if not (self.day and self.time and self.size):
            await interaction.response.send_message("Pick the day, the time and the size first.", ephemeral=True)
            return
        start = R.parse_start(self.day, self.time, self.bot.cfg.timezone)
        if start <= datetime.now(timezone.utc):
            await interaction.response.send_message("That time has already passed. Pick a later time.", ephemeral=True)
            return
        await interaction.response.send_modal(
            RaidDetails(self.bot, self.day, self.time, self.size, self.origin, self.repeat == "weekly"))


def _craft_line(r, gap: bool) -> str:
    tags = ", ".join(x for x in (r["item_subclass"], r["inventory_type"]) if x)
    lvl = "any level" if not r["required_level"] else f"L{r['required_level']}"
    what = f"{item_link(r['name'], r['item_id'])} ({lvl}, {tags or r['item_class'] or 'item'})"
    return f"*{what}*: **{r['profession']}**" if gap else f"{what}: **{r['profession']}**, {r['knowers']}"


def craftable_result(db: Database, kind, sub, slot, lo, hi, profession, show_all, stat=None):
    """(embed, None) with the results, or (None, message) when there is nothing to show. What the guild can
    make comes first; with show_all, the gaps (nobody can make it) follow, set apart and in italics."""
    if not db.item_facets("item_class", limit=1):
        return None, "I'm still looking up what recipes make (the first run takes a few minutes). Try again shortly."
    slot_f = C.slot_filter(slot)
    have = db.craftable(kind, sub, slot_f, lo, hi, profession, only_known=True, limit=400, stat=stat)
    gaps = db.craftable(kind, sub, slot_f, lo, hi, profession, only_known=False, limit=400, stat=stat,
                        gaps_only=True) if show_all else []
    if not have and not gaps:
        return None, ("Nothing matches. Loosen a filter" + (", or switch gaps on to see what nobody can make."
                                                            if not show_all else "."))
    filt = ", ".join(f"{k}: {v}" for k, v in (("kind", kind), ("type", sub), ("slot", C.slot_label(slot) if slot else None), ("from level", lo),
                     ("to level", hi), ("profession", profession),
                     ("stat", stat.replace("_", " ").title() if stat else None)) if v is not None)
    parts = [f"*{filt}*"] if filt else []
    have_text = clip([_craft_line(r, False) for r in have], 2300 if gaps else 3800) if have else \
        "*Nobody in the guild can make anything that matches.*"
    parts.append(f"**\u2705 The guild can make ({len(have)})**\n{have_text}")
    if show_all:
        room = max(500, 3900 - len("\n\n".join(parts)) - 120)
        gap_text = clip([_craft_line(r, True) for r in gaps], room) if gaps else "*No gaps here.*"
        parts.append(f"**\u26A0\uFE0F Gaps ({len(gaps)})**: nobody in the guild can make these\n{gap_text}")
    e = discord.Embed(title="Who can craft it", description="\n\n".join(parts))
    e.set_footer(text="Items from Blizzard's data, not only what is learnable in game yet. "
                      f"Known recipes as of {db.get_meta('last_sync_at') or 'never'} UTC.")
    return e, None


class LevelModal(discord.ui.Modal, title="What level?"):
    """Two dropdowns, no typing: the lowest and the highest level the item can need."""

    def __init__(self, wizard: "CraftWizard"):
        super().__init__()
        self.wizard = wizard
        lo, hi = C.parse_band(wizard.band)
        frm, to = C.level_choices()

        def build(choices, current):
            cur = str(current) if current is not None else C.ANY
            return discord.ui.Select(
                options=[discord.SelectOption(label=l, value=v, default=(v == cur)) for l, v in choices], required=False)
        self.lo, self.hi = build(frm, lo if lo else None), build(to, hi if hi is not None and hi < 60 else None)
        self.add_item(discord.ui.Label(text="From level", component=self.lo))
        self.add_item(discord.ui.Label(text="To level", component=self.hi))

    async def on_submit(self, interaction: discord.Interaction) -> None:
        pick = lambda sel: (sel.values[0] if sel.values else C.ANY)
        try:
            lo, hi = C.parse_level_range("" if pick(self.lo) == C.ANY else pick(self.lo),
                                         "" if pick(self.hi) == C.ANY else pick(self.hi))
        except ValueError:
            await interaction.response.send_message("'From' can't be higher than 'to'. Open Level again and pick again.",
                                                    ephemeral=True)
            return
        state = self.wizard._state()
        state["band"] = None if lo is None and hi is None else f"{lo if lo is not None else 0}-{hi if hi is not None else 60}"
        await interaction.response.edit_message(view=CraftWizard(self.wizard.bot, **state))


class CraftWizard(discord.ui.View):
    """Guided search. A broad pick first (Armor, Weapon, ...), then it narrows: type, slot, stat. Level is a
    pop-up. Private to the asker."""

    def __init__(self, bot: "GuildBot", kind=None, sub=None, slot=None, band=None, show_all=True, stat=None):
        super().__init__(timeout=900)
        self.bot, self.kind, self.sub, self.slot, self.band = bot, kind, sub, slot, band
        self.show_all, self.stat = show_all, stat
        db = bot.db
        any_opt = [("Any", C.ANY)]
        kinds = [(r["name"], r["name"]) for r in db.item_facets("item_class", limit=24)]
        subs = [(r["name"], r["name"]) for r in db.item_facets("item_subclass", item_class=kind, limit=24)
                if r["name"] != "Cosmetic"] if kind else []
        slots = [(r["name"], r["name"]) for r in db.item_facets("inventory_type", item_class=kind, item_subclass=sub, limit=24)]
        if kind in (None, "Weapon"):                       # Any 1H / Any 2H come first for weapons
            slots = [(C.SLOT_GROUP_LABELS[g], g) for g in C.SLOT_GROUPS] + slots
        stats = [(r["name"], r["code"]) for r in db.stat_facets(limit=24)]
        self._select("kind", "1. Armor, weapon, ...?", any_opt + kinds, 0, kind)
        self._select("sub", "2. What type? (Cloth, Sword, ...)" if kind else "2. What type? (pick armor, weapon, ... first)",
                     any_opt + subs, 1, sub)
        self._select("slot", "3. Which slot? (Head, Any 1H, ...)", any_opt + slots[:24], 2, slot)
        self._select("stat", "4. Which stat? (Intellect, Agility, ...)", any_opt + stats, 3, stat)
        go = discord.ui.Button(label="Show who can make it", style=discord.ButtonStyle.success, row=4)
        go.callback = self._go
        self.add_item(go)
        tog = discord.ui.Button(
            label="Gaps: shown" if show_all else "Gaps: hidden",
            style=discord.ButtonStyle.primary if show_all else discord.ButtonStyle.secondary, row=4)
        tog.callback = self._toggle
        self.add_item(tog)
        lo, hi = C.parse_band(band)
        lvl = discord.ui.Button(label=f"Level: {C.level_text(lo, hi)}", style=discord.ButtonStyle.secondary, row=4)
        lvl.callback = self._level
        self.add_item(lvl)
        reset = discord.ui.Button(label="Start over", style=discord.ButtonStyle.secondary, row=4)
        reset.callback = self._reset
        self.add_item(reset)

    def _select(self, attr: str, placeholder: str, options, row: int, current) -> None:
        opts = [discord.SelectOption(label=l[:100], value=v[:100], default=(v == (current or C.ANY))) for l, v in options[:25]]
        sel = discord.ui.Select(placeholder=placeholder, options=opts, row=row)

        async def picked(interaction: discord.Interaction, attr=attr, sel=sel) -> None:
            v = sel.values[0]
            state = self._state()
            state[attr] = None if v == C.ANY else v
            if attr == "kind":                       # a new kind makes the old type and slot meaningless
                state["sub"] = state["slot"] = None
            elif attr == "sub":
                state["slot"] = None
            await interaction.response.edit_message(view=CraftWizard(self.bot, **state))
        sel.callback = picked
        self.add_item(sel)

    def _state(self) -> dict:
        return dict(kind=self.kind, sub=self.sub, slot=self.slot, band=self.band, show_all=self.show_all, stat=self.stat)

    async def _toggle(self, interaction: discord.Interaction) -> None:
        state = self._state()
        state["show_all"] = not self.show_all
        await interaction.response.edit_message(view=CraftWizard(self.bot, **state))

    async def _level(self, interaction: discord.Interaction) -> None:
        await interaction.response.send_modal(LevelModal(self))

    async def _reset(self, interaction: discord.Interaction) -> None:
        await interaction.response.edit_message(content=CRAFT_PROMPT, embed=None, view=CraftWizard(self.bot))

    async def _go(self, interaction: discord.Interaction) -> None:
        lo, hi = C.parse_band(self.band)
        embed, msg = craftable_result(self.bot.db, self.kind, self.sub, self.slot, lo, hi, None, self.show_all, self.stat)
        await interaction.response.edit_message(content=msg or "Here's what I found. Change anything above and tap the green button again.",
                                                embed=embed, view=CraftWizard(self.bot, **self._state()))


HELP_MEMBER = [
    ("Claim and sign up", [
        ("/link", "claim your character: type a few letters of its name"),
        ("/unlink", "let go of a character"),
        ("/main", "pick which of your characters is your main"),
        ("/raids", "upcoming raids"),
        ("/history", "your raid history"),
        ("/help", "this list"),
    ]),
    ("Look stuff up", [
        ("/who", "a character, or yours"),
        ("/roster", "everyone in the guild"),
        ("/professions", "who has which profession"),
        ("/whohas", "who's wearing an item"),
        ("/weapons", "which weapons a class can train"),
        ("/recipes", "what a profession can make, and who can make it"),
        ("/whocan", "who can craft something"),
        ("/craftable", "find gear by kind, type, slot and level, and who can make it"),
        ("/gaps", "what the guild is missing in professions"),
        ("/skillup", "what to craft to level a profession, cheapest first"),
        ("/legacy", "your Legacy points and what's next"),
    ]),
    ("Fun", [
        ("/addons", "the guild's own add-ons: what they are, and download one"),
    ]),
]
HELP_OFFICER = ("Officers", [
    ("/raid-create", "make a raid"),
    ("/raid-edit", "change a raid"),
    ("/raid-end", "wrap one up"),
    ("/raid-repeat-stop", "stop a raid repeating every week"),
    ("/raid-attendance", "correct who showed up"),
    ("/attendance", "who shows up and who drops late"),
    ("/raid-cancel", "call one off and tell everyone"),
    ("/guild-sync", "refresh from Blizzard now"),
    ("/claim-panel", "post the claim button"),
    ("/claims", "who has claimed what"),
    ("/unlink-member", "clear everything someone claimed"),
    ("/release", "free one character"),
    ("/wanted", "what people searched for that nobody can make"),
    ("/legacy-board", "everyone's Legacy points, and who still needs each raid"),
    ("/inactive", "who hasn't logged in lately"),
    ("/lookup", "any player's guild and its leaders"),
])


@dataclass(frozen=True)
class AddonRelease:
    build: str
    zip: bytes
    interface: str | None
    changes: list
    version: str | None = None      # the .toc's ## Version
    track: str = A.RELEASE          # which track this copy came from


def addon_label(rel: AddonRelease) -> str:
    """How a copy is named to players: "version 1.1.0", and for a test copy "test version 1.1.1 (build `abc1234`)",
    since a test copy can keep its version number while it changes."""
    if rel.track == A.TEST:
        return f"test version {rel.version} (build `{rel.build}`)" if rel.version else f"test build `{rel.build}`"
    return f"version {rel.version}" if rel.version else f"build `{rel.build}`"


def addon_mine_label(row) -> str:
    """What someone has, from their download record."""
    if row["track"] == A.TEST:
        return f"test version {row['version']}" if row["version"] else f"test build `{row['build']}`"
    return f"version {row['version']}" if row["version"] else f"build `{row['build']}`"


TESTING_ON = ("You're testing. Where an add-on has a newer test version, you get that one. Test versions may have "
              "bugs; tell whoever made it what broke.")
TESTING_OFF = "Want to try new versions before everyone else? Press **Test new versions** below."


CLAIM_HINT = ("Not claimed yet? `/link` your character to sign up for raids, see your Legacy points, "
              "and get your name on your shout-outs in the achievements channel.")


def claim_hint(db: Database, discord_id: int) -> str | None:
    """A line for people who haven't claimed a character, in replies only they see. Never sent on its own."""
    return None if db.characters_for(discord_id) else CLAIM_HINT


def legacy_embed(db: Database, chars, who: str) -> discord.Embed:
    """The /legacy card for one member's claimed characters."""
    slugs = [c["slug"] for c in chars]
    progress = db.legacy_progress(slugs)
    skills = {s: {p["profession"]: p["skill"] for p in db.professions_for(s)} for s in slugs}
    card = L.account_card(db.legacy_catalog(), progress, chars, skills)
    e = discord.Embed(title=f"Legacy: {who}",
                      description=f"**{card['earned']} of {card['total']}** points. "
                                  f"Each character can spend up to {L.SPEND_CAP}.")
    for title, lines in card["sections"]:
        e.add_field(name=title, value=clip(lines, 1024), inline=False)
    times = [p["fetched_at"] for p in progress if p["fetched_at"]]
    e.set_footer(text=f"From Blizzard, as of {min(times) if times else 'never'} UTC. Points belong to the "
                      "account; a character shows new ones after it logs out. Spent perks aren't in Blizzard's data.")
    return e


def help_embed(is_officer: bool) -> discord.Embed:
    e = discord.Embed(title="Commands")
    for title, rows in HELP_MEMBER + ([HELP_OFFICER] if is_officer else []):
        e.add_field(name=title, value="\n".join(f"`{c}` {d}" for c, d in rows), inline=False)
    return e


def gaps_overview(db: Database) -> discord.Embed:
    rows = db.profession_coverage()
    lines, none = [], []
    for r in rows:
        if not r["members"]:
            none.append(r["name"])
            continue
        lines.append(f"**{r['name']}**: {r['members']} guildie(s), best {r['best']}; "
                     f"guild knows {r['known']} of {r['total']} recipes")
    text = "\n".join(lines)
    if none:
        text += "\n\n**Nobody has:** " + ", ".join(none)
    e = discord.Embed(title="Profession gaps", description=clip(text.split("\n"), 4000))
    e.set_footer(text="Totals include everything in Blizzard's data, not only what is learnable in game yet. "
                      f"Known recipes as of {db.get_meta('last_sync_at') or 'never'} UTC.")
    return e


def gaps_for(db: Database, profession: str) -> discord.Embed:
    miss = db.missing_recipes(profession)
    best = db.best_in_profession(profession)
    who = ", ".join(f"{R.full_name(b)} {b['skill']}/{b['max_skill']}" for b in best) or "nobody in the guild has this profession"
    lines = []
    for r in miss:
        lvl = "" if not r["required_level"] else f" (L{r['required_level']})"
        kind = ", ".join(x for x in (r["item_subclass"], r["inventory_type"]) if x and x != "Non-equippable")
        lines.append(f"{item_link(r['name'], r['item_id'])}{lvl}" + (f" - {kind}" if kind else ""))
    head = f"**Best in the guild:** {who}\n**Nobody knows these {len(miss)}** (lowest level first). " \
           "Click a name to see on Wowhead where it is learned.\n"
    e = discord.Embed(title=f"{profession}: recipes the guild doesn't have", description=head + clip(lines, 3700 - len(head)))
    e.set_footer(text="Blizzard's data doesn't say where a recipe is learned, so that part is on Wowhead. "
                      f"Known recipes as of {db.get_meta('last_sync_at') or 'never'} UTC.")
    return e


async def addons_overview(bot: "GuildBot", uid: int) -> discord.Embed:
    """What /addons shows first: each add-on, its version, how to start it, and whether yours is the latest.
    A tester sees the copy of their track: the test version where there is a newer one."""
    db = bot.db
    mine, counts, notify = db.addon_mine(uid), db.addon_download_counts(), db.addon_notify(uid)
    testing = db.addon_tester(uid)
    e = discord.Embed(title="The guild's own add-ons",
                      description="Made in the guild, free, and entirely optional. Pick one below to download it.\n\n"
                                  + (TESTING_ON if testing else TESTING_OFF))
    tracks = await bot.addon_heads() if testing else None
    for a in A.catalog(testing):
        rel = await bot.addon_for(a, testing, tracks)
        if rel is None:
            e.add_field(name=a.title, value="Not available right now.", inline=False)
            continue
        have = mine.get(a.key)
        if have is None:
            status = ""
        elif have["build"] == rel.build:
            status = "You have the latest."
        elif (rel.track == A.RELEASE and have["track"] == A.TEST and A.version_key(have["version"])
              and A.version_key(rel.version) and A.version_key(have["version"]) > A.version_key(rel.version)):
            status = f"You have {addon_mine_label(have)}, newer than the released one."
        else:
            status = f"**A newer version is out** (you have {addon_mine_label(have)}): pick it below to update."
        if have and notify.get(a.key):
            status += (" You'll get a message when it's updated." if testing else
                       " You'll get a message when there's a full release.")
        n = counts.get(a.key, 0)
        last = f"Last updated {rel.changes[0]}" if rel.changes else ""
        label = addon_label(rel)
        e.add_field(name=f"{a.title} {rel.version}" if rel.version else a.title, value="\n".join(x for x in (
            a.blurb, f"Start it with `{a.start}`. {label[:1].upper()}{label[1:]}"
            + (", newer than the released one" if rel.track == A.TEST else "")
            + (f". {n} guildie{'s have' if n != 1 else ' has'} it." if n else "."), last,
            status.strip()) if x), inline=False)
    if not e.fields:
        e.description = "No add-ons to hand out right now."
    return e


class AddonsView(discord.ui.View):
    """The dropdown under /addons: pick one and its zip arrives privately, with a button for update messages.
    Below it, one button to join or leave the test track."""

    def __init__(self, bot: "GuildBot", uid: int | None = None):
        super().__init__(timeout=900)
        self.bot = bot
        testing = uid is not None and bot.db.addon_tester(uid)
        opts = [discord.SelectOption(label=a.title, value=a.key, description=a.blurb[:100])
                for a in A.catalog(testing)][:25]
        if opts:
            sel = discord.ui.Select(placeholder="Pick an add-on to download", options=opts)
            sel.callback = self._picked
            self.add_item(sel)
        b = discord.ui.Button(label="Back to released versions" if testing else "Test new versions",
                              style=discord.ButtonStyle.secondary)
        b.callback = self._testing
        self.add_item(b)

    async def _picked(self, interaction: discord.Interaction) -> None:
        await send_addon(self.bot, interaction, interaction.data["values"][0])

    async def _testing(self, interaction: discord.Interaction) -> None:
        uid = interaction.user.id
        on = not self.bot.db.addon_tester(uid)
        self.bot.db.set_addon_tester(uid, on, utcnow())
        text = ("You're on the test track: `/addons` now gives you the newest test version of each add-on where "
                "there is one, and update messages (if you asked for them) cover every change." if on else
                "You're back on released versions. Update messages now come only for full releases.")
        await interaction.response.send_message(text, embed=await addons_overview(self.bot, uid),
                                                view=AddonsView(self.bot, uid), ephemeral=True)


class AddonFollow(discord.ui.View):
    """One button under a download: turn the "new build" messages for that add-on on or off."""

    def __init__(self, bot: "GuildBot", key: str, on: bool):
        super().__init__(timeout=900)
        self.bot, self.key, self.on = bot, key, on
        b = discord.ui.Button(label="Stop update messages" if on else "Message me when it's updated",
                              style=discord.ButtonStyle.secondary if on else discord.ButtonStyle.primary)
        b.callback = self._toggle
        self.add_item(b)

    async def _toggle(self, interaction: discord.Interaction) -> None:
        on = not self.on
        self.bot.db.set_addon_notify(interaction.user.id, self.key, on)
        a = A.by_key(self.key)
        title = a.title if a else self.key
        tester = self.bot.db.addon_tester(interaction.user.id)
        text = (f"You'll get a message when there's a new "
                + ("version of " if tester else "full release of ") + f"{title} (at most one a day)." if on
                else f"No more update messages about {title}.")
        await interaction.response.send_message(text, view=AddonFollow(self.bot, self.key, on), ephemeral=True)


async def send_addon(bot: "GuildBot", interaction: discord.Interaction, key: str) -> None:
    """Privately: the add-on's zip, what's new, install steps, and the update-messages button."""
    uid = interaction.user.id
    testing = bot.db.addon_tester(uid)
    a = A.by_key(key)
    if a not in A.catalog(testing):     # a pick from an older menu (say, from before leaving the test track): only
        a = None                        # what this player's track lists is handed out, whatever files a branch holds
    rel = await bot.addon_for(a, testing) if a else None
    if rel is None:
        await interaction.response.send_message("That add-on isn't available right now.", ephemeral=True)
        return
    had = bot.db.addon_builds(uid).get(a.key)
    news = "\n".join(f"- {c}" for c in rel.changes[:3])
    if rel.track == A.TEST:
        released = await bot.addon_release(a) if a in A.catalog() else None   # not on release yet: nothing to name
        track =("This is the **test version**: newer than the released "
                 + (addon_label(released) if released else "one") + ", and it may have bugs.")
    elif testing:
        track = "This is the **released version**: there's no newer test version of it right now."
    else:
        track = "This is the **released version**."
    head = (f"**{a.title}**, {addon_label(rel)}" + (" (the one you already have)" if had == rel.build else "")
            + f"\n{track}\n{a.blurb}"
            + (f"\n\n**What's new**\n{news}" if news else "")
            + "\n\n**Install**\n" + A.install_steps(a, rel.interface)
            + f"\n\nTo remove it, delete the `{a.name}` folder from AddOns.")
    on = bot.db.addon_notify(uid).get(a.key, False)
    news_kind = "new version" if testing else "full release"
    head += (f"\n\nYou'll get a message when there's a {news_kind}." if on else
             f"\n\nWant a message when there's a {news_kind}? Press the button below.")
    await interaction.response.send_message(head[:2000],
                                            file=discord.File(io.BytesIO(rel.zip), filename=f"{a.name}.zip"),
                                            view=AddonFollow(bot, a.key, on), ephemeral=True)
    bot.db.record_addon_download(uid, a.key, rel.build, utcnow(), version=rel.version, track=rel.track)


class GapsView(discord.ui.View):
    """Overview of every profession, with a dropdown to see what is missing in one."""

    def __init__(self, bot: "GuildBot", chosen=None):
        super().__init__(timeout=900)
        self.bot = bot
        names = [r["name"] for r in bot.db.profession_coverage()][:25]
        sel = discord.ui.Select(placeholder="See what's missing in a profession",
                                options=[discord.SelectOption(label=n, value=n, default=(n == chosen)) for n in names])
        sel.callback = self._picked
        self.add_item(sel)
        if chosen:
            back = discord.ui.Button(label="Back to overview", style=discord.ButtonStyle.secondary)
            back.callback = self._back
            self.add_item(back)

    async def _picked(self, interaction: discord.Interaction) -> None:
        pick = interaction.data["values"][0]
        await interaction.response.edit_message(embed=gaps_for(self.bot.db, pick), view=GapsView(self.bot, pick))

    async def _back(self, interaction: discord.Interaction) -> None:
        await interaction.response.edit_message(embed=gaps_overview(self.bot.db), view=GapsView(self.bot))


def skillup_card(db: Database, row, prof, skill_now: int | None = None):
    """The skill-up plan for one character and profession: an embed, or a plain sentence when there is nothing to plan."""
    who, name, skill = R.full_name(row), prof["profession"], (skill_now or prof["skill"])
    cap = prof["max_skill"]
    if skill >= cap:
        return f"**{who}** is at the {name} cap ({skill}/{cap}). Nothing to level until the cap goes up."
    known = {r["recipe_id"]: r["name"] for r in db.known_recipe_rows(row["slug"], name)}
    if not known:
        return f"**{who}** has no {name} recipes on record, so there is nothing to craft. Try again after a `/guild-sync`."
    reagents, makes, maker = db.recipe_graph()
    ranges = S.load_ranges()
    cands, unknown = [], []
    for r in db.catalog_recipe_rows(name):
        rid = r["recipe_id"]
        if rid not in ranges or rid not in reagents:
            continue
        learn, yellow, gray = ranges[rid]
        c = {"recipe_id": rid, "name": r["name"], "learn_at": learn, "yellow_at": yellow, "gray_at": gray,
             "reagents": reagents[rid], "effort": S.effort(S.raw_cost(rid, reagents, makes, maker))}
        (cands if rid in known else unknown).append(c)
    goal = cap                                   # as far as this tier goes
    p = S.plan(skill, goal, cands)
    e = discord.Embed(title=f"{who}: {name} {skill} to {goal}", color=0xD2B48C)
    lines = []
    for st in p["steps"]:
        r = st["recipe"]
        how = "**guaranteed**" if st["kind"] == "orange" else "**likely** (a few may miss)"
        lines.append(f"**{st['start']} to {st['end']}**: craft {st['crafts']} x **{r['name']}** - {how}\n"
                     f"-# each: {S.materials_text(r['reagents'])}")
    if not lines:
        lines.append(f"Nothing **{who}** knows gives a skill-up at {skill} any more.")
    e.description = "\n\n".join(lines)
    if p["stuck"] and p["steps"]:
        e.description += f"\n\nThe plan stops at **{p['reached']}**: nothing known gives a skill-up past that."
    if p["stuck"]:
        learn = S.worth_learning(p["reached"], unknown)
        if learn:
            e.add_field(name=f"Learn next (they'd give skill-ups at {p['reached']})",
                        value="\n".join(f"**{c['name']}**: {S.materials_text(c['reagents'])}" for c in learn)
                              + "\n-# Blizzard's data doesn't say where each one is learned.", inline=False)
    need = S.shopping_list(p["steps"], makes, maker)
    if need:
        e.add_field(name="Bring", value="\n".join(f"{q} x {n}" for n, q in need[:15]), inline=False)
    orange_now = [c for c in cands if c["learn_at"] <= skill < c["yellow_at"]]
    gamble = S.cheaper_gamble(skill, cands, min(orange_now, key=lambda c: c["effort"]) if orange_now else None)
    if gamble:
        e.add_field(name="Cheaper, but a gamble",
                    value=f"**{gamble['name']}** is yellow at {skill}: {S.materials_text(gamble['reagents'])}. "
                          "Cheaper than the guaranteed pick even counting the misses.", inline=False)
    start = (f"Starting from the skill you entered ({skill}); Blizzard's last read was {prof['skill']}." if skill_now
             else f"Skill as of {str(prof['fetched_at'])[:10]} (Blizzard updates when you log out; type your skill to use today's).")
    e.set_footer(text=f"{start} Skill ranges from the Forever game data (not confirmed by Blizzard's API). Cost = raw materials, not gold.")
    return e


def gap_card(db: Database, name: str, discord_id: int):
    """A 'nobody in the guild has this yet' card for a recipe that exists, or None if there is no such recipe.
    Records the miss so officers can see what people keep looking for."""
    entries = db.catalog_recipe(name)
    if not entries:
        return None
    lines = []
    for en in entries:
        best = db.best_in_profession(en["profession"], 2)
        who = ", ".join(f"{R.full_name(b)} {b['skill']}/{b['max_skill']}" for b in best) \
            or "nobody in the guild has this profession"
        extra = ", ".join(x for x in (en["item_subclass"], en["inventory_type"]) if x and x != "Non-equippable")
        lvl = f", L{en['required_level']}" if en["required_level"] else ""
        lines.append(f"**{en['profession']}**{lvl}{(' - ' + extra) if extra else ''}\nClosest in the guild: {who}")
        db.add_wanted(name, en["profession"], discord_id, utcnow())
    e = discord.Embed(title=f"Gap: nobody in the guild can make {name}",
                      description="\n\n".join(lines))
    e.add_field(name="Where to get it",
                value=f"{item_link(name, entries[0]['item_id'])} (Blizzard's data doesn't say where it is learned)",
                inline=False)
    e.set_footer(text="Noted as something people are looking for. Officers can see the list with /wanted.")
    return e


CRAFT_PROMPT = ("Find who can craft something. Pick what you want, then tap the green button. Skip anything you don't care about.\n"
                "The Gaps button shows or hides items nobody in the guild can make; the guild's own come first.")


class OfferView(discord.ui.View):
    """"Can't make it" under the "you're in" DM sent to someone moved up from the bench.
    Persistent: the custom_id carries the promotion's number (an `offers` row)."""

    def __init__(self, bot: "GuildBot", offer_id: int):
        super().__init__(timeout=None)
        self.bot, self.offer_id = bot, offer_id
        b = discord.ui.Button(label="Can't make it", style=discord.ButtonStyle.secondary, custom_id=f"offer:{offer_id}:no")
        b.callback = self._give_back
        self.add_item(b)

    async def _give_back(self, interaction: discord.Interaction):
        await self.bot.give_back(interaction, self.offer_id)


class AltView(discord.ui.View):
    """Yes, mine / No, not mine, under "Is this character yours too?". Private and short-lived."""

    def __init__(self, bot: "GuildBot", slug: str):
        super().__init__(timeout=900)
        self.bot, self.slug = bot, slug
        for yes, label, style in ((True, "Yes, mine", discord.ButtonStyle.success),
                                  (False, "No, not mine", discord.ButtonStyle.secondary)):
            b = discord.ui.Button(label=label, style=style)
            b.callback = self._make(yes)
            self.add_item(b)

    def _make(self, yes: bool):
        async def callback(interaction: discord.Interaction):
            await self.bot.answer_alt(interaction, self.slug, yes)
        return callback


class RepeatView(discord.ui.View):
    """Same as last time / Tentative / Can't make it, on the DM that asks someone back for next week's raid."""

    def __init__(self, bot: "GuildBot", raid_id: int):
        super().__init__(timeout=None)
        self.bot, self.raid_id = bot, raid_id
        for choice, label, style in (("same", "Same as last time", discord.ButtonStyle.success),
                                     ("tent", "Tentative", discord.ButtonStyle.secondary),
                                     ("no", "Can't make it", discord.ButtonStyle.secondary)):
            btn = discord.ui.Button(label=label, style=style, custom_id=f"again:{raid_id}:{choice}")
            btn.callback = self._make(choice)
            self.add_item(btn)

    def _make(self, choice: str):
        async def callback(interaction: discord.Interaction):
            await self.bot.answer_repeat(interaction, self.raid_id, choice)
        return callback


class GuildTree(app_commands.CommandTree):
    """Slash commands only run in the channels named in BOT_CHANNEL_IDS (if any are set)."""

    async def interaction_check(self, interaction: discord.Interaction) -> bool:
        allowed = self.client.cfg.channel_ids
        if not allowed or interaction.channel_id in allowed:
            return True
        where = " or ".join(f"<#{c}>" for c in sorted(allowed))
        if interaction.type is discord.InteractionType.autocomplete:      # a type-ahead can't take a message: show a hint
            names = [getattr(self.client.get_channel(c), "name", None) for c in sorted(allowed)]
            hint = "Commands only work in " + (" or ".join(f"#{n}" for n in names if n) or "the bot channel")
            await interaction.response.autocomplete([app_commands.Choice(name=hint[:100], value="-")])
            return False
        await interaction.response.send_message(f"Use me in {where}.", ephemeral=True)
        return False


class GuildBot(discord.Client):
    def __init__(self, cfg: Config, db: Database, blizzard):
        super().__init__(intents=discord.Intents.default())
        self.cfg, self.db, self.blizzard = cfg, db, blizzard
        self.tree = GuildTree(self)
        self._sync_lock = asyncio.Lock()
        self._promoting = asyncio.Lock()   # one bench pass at a time: two would promote and DM the same people
        self._busy: set[int] = set()      # raids the bot itself is changing right now (ignore our own deletions)
        register_commands(self)

    ADDON_FETCH_MINUTES = 1                # a push is in /addons within about a minute (the owner, 10 Dec 2026)
    ADDON_DM_GAP = timedelta(hours=20)     # at most one update message per add-on per person a day

    async def addon_release(self, addon: "A.Addon", track: str = A.RELEASE):
        """An add-on's copy on one track (zip, build, interface, version, change notes), or None if it can't be read.
        Packed once per build and kept, so asking again is cheap until the next push lands."""
        cache = self.__dict__.setdefault("_addon_cache", {})
        ref, key = A.TRACK_REF[track], (addon.key, track)
        try:
            build = await asyncio.to_thread(A.build_of, addon, None, ref)
            if cache.get(key) is None or cache[key].build != build:
                data, build = await asyncio.to_thread(A.pack, addon, None, ref)
                toc = await asyncio.to_thread(A.toc, addon, None, ref)
                notes = await asyncio.to_thread(A.changes, addon, None, ref)
                version = (toc.get("Version") or "").strip()[:20] or None
                cache[key] = AddonRelease(build, data, toc.get("Interface"), notes, version, track)
        except Exception:
            log.exception("reading add-on %s (%s track)", addon.key, track)
            return None
        return cache[key]

    async def addon_heads(self) -> tuple[str, str]:
        """Where the two tracks point now: a tester's copy is decided once per pair of heads, not on every ask."""
        try:
            return await asyncio.to_thread(A.heads)
        except Exception:
            log.exception("reading the add-on tracks")
            return ("", "")

    async def addon_track(self, addon: "A.Addon", testing: bool, heads: tuple[str, str] | None = None) -> str:
        """Which track someone gets this add-on from: test only for a tester, and only while it is ahead there."""
        if not testing:
            return A.RELEASE
        heads = heads if heads is not None else await self.addon_heads()
        if not heads[1]:
            return A.RELEASE
        memo = self.__dict__.setdefault("_addon_ahead", {})
        if memo.get("heads") != heads:                  # a push moved a track: decide again (and forget the old)
            memo.clear()
            memo["heads"] = heads
        k = (addon.key, addon.folder)
        if k not in memo:
            try:
                memo[k] = await asyncio.to_thread(A.newer_on_test, addon)
            except Exception:
                log.exception("comparing the tracks for %s", addon.key)
                return A.RELEASE
        return A.TEST if memo[k] else A.RELEASE

    async def addon_for(self, addon: "A.Addon", testing: bool, heads: tuple[str, str] | None = None):
        """The copy of an add-on someone gets: the test one for a tester while it is ahead, else the released one."""
        return await self.addon_release(addon, await self.addon_track(addon, testing, heads))

    async def _watch_addons(self) -> None:
        """Fetch both tracks and the tags. Then message whoever asked for it, at most once a day per add-on: someone
        on the release track when a full release (a new <Name>-x.y.0 tag) is out that they don't have, a tester
        when their track's copy changes."""
        try:
            await asyncio.to_thread(A.fetch)
        except Exception as exc:
            log.warning("add-on fetch failed (serving the last fetched build): %s", exc)
        await asyncio.to_thread(A.refresh)              # the guild list on the branch: new add-ons, no restart
        testers = self.db.addon_testers()
        heads = await self.addon_heads()
        released = {a.key for a in A.catalog()}
        pushed = []
        for a in A.catalog(testing=True):
            rel = await self.addon_release(a) if a.key in released else None
            full = None
            if rel is not None:
                try:
                    full = await asyncio.to_thread(A.full_release, a)
                except Exception as exc:
                    log.warning("couldn't read the full releases of %s: %s", a.key, exc)
            tst = await self.addon_for(a, True, heads)      # also warms the test copy, so a tester's ask is quick
            pushed.extend(self._addon_news(a, rel, tst if tst is not None and tst.track == A.TEST else None))
            now = utcnow()
            quiet = (datetime.fromisoformat(now) - self.ADDON_DM_GAP).isoformat(timespec="seconds")
            for row in self.db.addon_followers(a.key, quiet):
                if row["discord_id"] in testers:
                    if tst is None or row["build"] == tst.build or row["told_build"] == tst.build:
                        continue
                    try:
                        since = await asyncio.to_thread(A.changes, a, None, A.TRACK_REF[tst.track], row["at"])
                    except Exception:
                        since = []
                    since = since or tst.changes[:3]            # a change committed before they downloaded, pushed after
                    text = (f"**{a.title}** has a new {addon_label(tst)} (you have {addon_mine_label(row)})."
                            + ("\n" + "\n".join(f"- {c}" for c in since[:8]) if since else "")
                            + f"\nGet it with `/addons` and pick {a.title}. The button under the download stops these.")
                    told = tst.build
                else:
                    if full is None or A.has_release(full, row["build"], row["version"]) or row["told_build"] == full.tag:
                        continue
                    notes = full.notes
                    if not notes:
                        try:
                            notes = await asyncio.to_thread(A.changes, a, None, "released", row["at"])
                        except Exception:
                            notes = []
                    text = (f"**{a.title} {full.version}** is out (you have {addon_mine_label(row)})."
                            + ("\n" + "\n".join(f"- {c}" for c in notes[:8]) if notes else "")
                            + f"\nGet it with `/addons` and pick {a.title}. The button under the download stops these.")
                    told = full.tag
                try:
                    user = self.get_user(row["discord_id"]) or await self.fetch_user(row["discord_id"])
                    await user.send(text[:2000])
                except (discord.HTTPException, discord.Forbidden):
                    log.info("couldn't message %s about %s", row["discord_id"], a.key)
                self.db.mark_addon_told(row["discord_id"], a.key, told, now)   # once per build or release, sent or not
        await self.tell_owner_of_pushes(pushed)

    def _addon_news(self, addon: "A.Addon", *copies) -> list:
        """The copies of an add-on that /addons hands out now and the owner hasn't been told about yet."""
        out = []
        for rel in copies:
            if rel is None:
                continue
            key = f"addon_live:{rel.track}:{addon.key}"
            if self.db.get_meta(key) == rel.build:
                continue
            if not self.db.get_meta("addon_live_started"):   # the bot's first look: what is out already isn't news
                self.db.set_meta(key, rel.build)
                continue
            out.append((addon, rel, key))
        return out

    async def tell_owner_of_pushes(self, pushed: list) -> None:
        """DM the server owner each time a push reaches /addons (the owner, 10 Dec 2026: "i want it to always ping me
        when a push has been made so i can tell people"). One message per check, every add-on that changed in it.
        A copy counts as told only once the DM has gone, so a failed DM is tried again at the next check."""
        if not self.db.get_meta("addon_live_started"):
            self.db.set_meta("addon_live_started", utcnow())
        if not pushed:
            return
        server = self._server()
        if not server or not server.owner_id:
            log.warning("%d add-on push(es) live but don't know whom to tell", len(pushed))
            return
        lines = ["**Live in `/addons` now**, ready to tell people:"]
        for addon, rel, _ in pushed:
            where = "test track only (testers get it)" if rel.track == A.TEST else "everyone gets it"
            lines.append(f"**{addon.title}** {addon_label(rel)}: {where}")
            lines += [f"- {c}" for c in rel.changes[:3]]
        log.info("add-on push live: %s", ", ".join(f"{a.key} {r.build} ({r.track})" for a, r, _ in pushed))
        if await self.dm_user(server.owner_id, "\n".join(lines)[:2000]):
            for _, rel, key in pushed:
                self.db.set_meta(key, rel.build)

    async def setup_hook(self) -> None:
        self.add_view(ClaimPanel(self))
        if not self.db.get_meta("bench_promotes"):          # timed offers from before the bench promoted people directly
            self.db.expire_all_pending_offers()
            self.db.set_meta("bench_promotes", utcnow())
        for r in self.db.open_raids():
            if r["series_id"]:
                self.add_view(RepeatView(self, r["id"]))
        for o in self.db.pending_offers():
            self.add_view(OfferView(self, o["id"]))
        for raid in self.db.open_raids():
            self.add_view(RaidView(self, raid["id"]))
        if self.cfg.discord_guild_id:
            guild = discord.Object(id=self.cfg.discord_guild_id)
            self.tree.copy_global_to(guild=guild)
            await self.tree.sync(guild=guild)
        else:
            await self.tree.sync()
        self.sync_job = tasks.loop(minutes=self.cfg.sync_minutes)(self._sync_once)
        self.sync_job.start()
        self.reminder_job = tasks.loop(minutes=1)(self._send_reminders)
        self.reminder_job.start()
        self.close_job = tasks.loop(minutes=1)(self._close_started)
        self.close_job.start()
        self.end_job = tasks.loop(minutes=1)(self._end_old_raids)
        self.end_job.start()
        self.bench_job = tasks.loop(minutes=1)(self._tidy_bench)
        self.bench_job.start()
        self.addon_job = tasks.loop(minutes=self.ADDON_FETCH_MINUTES)(self._watch_addons)
        self.addon_job.start()

    async def post_raid(self, interaction: discord.Interaction, title: str, start: datetime, size: int,
                        caps: dict, repeat: bool = False) -> bool:
        """Create the raid row, post the signup message and make the Discord event. Used by the wizard
        and by /raid-create. Returns True once the raid is posted."""
        db = self.db
        if start <= datetime.now(timezone.utc):
            await interaction.response.send_message("That time is in the past.", ephemeral=True)
            return False
        if R.too_big(caps.get("tank"), caps.get("healer"), caps.get("dps")):
            await interaction.response.send_message(R.TOO_BIG, ephemeral=True)
            return False
        raid_id = db.create_raid(title, start.isoformat(timespec="seconds"), size, interaction.user.id, caps)
        raid = db.get_raid(raid_id)
        try:
            await interaction.response.send_message(embed=raid_embed(db, raid), view=RaidView(self, raid_id))
            msg = await interaction.original_response()
        except Exception:
            # Not recorded: take the post down if it went out, and remove the row, so a retry starts clean.
            try:
                await interaction.delete_original_response()
            except discord.HTTPException:
                pass
            db.delete_raid(raid_id)
            raise
        event_id, note = None, ""
        try:
            ev = await interaction.guild.create_scheduled_event(
                name=title, start_time=start, end_time=start + timedelta(hours=3),
                entity_type=discord.EntityType.external, location="In game (WoW Forever)",
                privacy_level=discord.PrivacyLevel.guild_only)
            event_id = ev.id
        except discord.HTTPException:
            note = "Raid posted, but I couldn't create the Discord event (check my Manage Events permission)."
        db.set_raid_posted(raid_id, msg.channel.id, msg.id, event_id)
        if repeat:
            db.create_series(db.get_raid(raid_id), msg.channel.id)
            try:
                await msg.edit(embed=raid_embed(db, db.get_raid(raid_id)))     # now says it repeats
            except discord.HTTPException:
                pass
        try:
            await msg.pin()                          # live raids stay pinned until they end
        except discord.HTTPException:
            log.warning("could not pin raid %s (check my Manage Messages permission)", raid_id)
        if note:
            await interaction.followup.send(note, ephemeral=True)
        return True

    # ---- background jobs ---------------------------------------------
    async def run_sync(self):
        async with self._sync_lock:
            res = await sync_guild(self.db, self.blizzard, self.cfg.guild_slug)
        await self.announce_milestones(res)
        await self.announce_likely_alts()
        return res

    def _server(self):
        """The bot's server: the configured one, or the only one it is in."""
        if self.cfg.discord_guild_id:
            return self.get_guild(self.cfg.discord_guild_id)
        return self.guilds[0] if len(self.guilds) == 1 else None

    def likely_alt_text(self, group: dict) -> str:
        owners = self.db.owners()
        names = []
        for s in group["slugs"]:
            c = self.db.find_character(s)
            name = f"**{R.full_name(c) if c else s}**"
            names.append(name + (f" (<@{owners[s]}>)" if owners.get(s) else ""))
        who = ", ".join(names[:-1]) + " and " + names[-1]
        point, at = group["shared"][0]
        ts = int(datetime.fromisoformat(at).timestamp())
        more = f" (and {len(group['shared']) - 1} more)" if len(group["shared"]) > 1 else ""
        return (f"Possible alts spotted: {who} look like the same player. They got **{point}** in the same "
                f"minute (<t:{ts}:f>){more} and have the same account mounts and toys. It's a guess; "
                "a `/link` claim always wins.")

    async def ask_about_alts(self, interaction: discord.Interaction) -> None:
        """If the likely-alts guess puts an unclaimed character with this member's claim, ask them privately,
        right after whatever they just did. Never a DM; at most once a week per character until answered."""
        try:
            slug = alt_question(self.db, interaction.user.id, utcnow())
            if not slug:
                return
            c = self.db.find_character(slug)
            text = (f"Is **{R.full_name(c) if c else slug}** yours too? It looks like it's on your account. "
                    "If it is, I'll link it so you can sign up with it.")
            self.db.set_alt_asked(interaction.user.id, slug, utcnow())
            if interaction.response.is_done():
                await interaction.followup.send(text, view=AltView(self, slug), ephemeral=True)
            else:
                await interaction.response.send_message(text, view=AltView(self, slug), ephemeral=True)
        except Exception:
            log.exception("could not ask about a likely alt")

    async def answer_alt(self, interaction: discord.Interaction, slug: str, yes: bool) -> None:
        c = self.db.find_character(slug)
        name = f"**{R.full_name(c) if c else slug}**"
        if not yes:
            self.db.set_alt_answer(interaction.user.id, slug, "no", utcnow())
            text = f"Got it, {name} isn't yours. I won't ask again."
        else:
            res = self.db.claim(interaction.user.id, [slug])
            log.info("alt claim by %s: %s", interaction.user.id, res)
            if res["linked"]:
                self.db.set_alt_answer(interaction.user.id, slug, "yes", utcnow())
                text = f"Linked {name}. Use `/main` if it should be the one that signs up."
            elif res["taken"]:
                text = f"{name} was claimed by someone else in the meantime. Ask an officer if that's wrong."
            elif res["over_cap"]:
                text = f"You can claim up to {self.db.MAX_CLAIMS} characters; ask an officer for more."
            else:
                self.db.set_alt_answer(interaction.user.id, slug, "yes", utcnow())
                text = f"{name} is already yours."
        await interaction.response.edit_message(content=text, view=None)

    async def on_app_command_completion(self, interaction: discord.Interaction, command) -> None:
        """After any command a member runs (including /link), maybe ask about a likely alt."""
        if interaction.guild is not None:
            await self.ask_about_alts(interaction)

    async def announce_likely_alts(self) -> None:
        """DM the server owner each time the bot first works out that characters are probably one player.
        A pair counts as told only once the DM has gone, so a failed DM is tried again next sync."""
        news = likely_alt_news(self.db)
        if not news:
            return
        server = self._server()
        if not server or not server.owner_id:
            log.warning("found %d likely alt group(s) but don't know whom to tell", len(news))
            return
        for group, pairs in news:
            log.info("likely alts: %s", ", ".join(group["slugs"]))
            if not await self.dm_user(server.owner_id, self.likely_alt_text(group)):
                return
            self.db.add_likely_alts_seen(pairs, utcnow())

    MILESTONES_PER_POST = 15
    MILESTONES_KEEP_DAYS = 7

    async def announce_milestones(self, res=None) -> None:
        """Post whatever milestones are waiting, 15 to a message, in the guild-achievements channel.
        A milestone counts as posted only once Discord has accepted the message, so a failed post is
        retried on the next sync. Waiting longer than a week, it is dropped instead of posted late."""
        if not self.cfg.achievements_channel_id:
            return
        cutoff = (datetime.now(timezone.utc) - timedelta(days=self.MILESTONES_KEEP_DAYS)).isoformat(timespec="seconds")
        pending = self.db.pending_milestones(cutoff)
        if not pending:
            return
        try:
            chan = self.get_channel(self.cfg.achievements_channel_id) or await self.fetch_channel(self.cfg.achievements_channel_id)
        except discord.HTTPException:
            log.exception("could not find the guild achievements channel")
            return
        for i in range(0, len(pending), self.MILESTONES_PER_POST):
            batch = pending[i:i + self.MILESTONES_PER_POST]
            lines = []
            for kind, slug, detail, value in batch:
                c = self.db.find_character(slug)
                if c:
                    lines.append(M.line(kind, R.full_name(c), c["class_name"], detail, value, self.db.owner_of(slug)))
            try:
                if lines:
                    await chan.send("\n".join(lines), allowed_mentions=discord.AllowedMentions.none())   # credit, no ping
            except discord.HTTPException:
                log.exception("could not post guild achievements; will retry next sync")
                return
            self.db.mark_milestones_posted(batch)

    async def _sync_once(self) -> None:
        try:
            n = await sync_legacy_catalog(self.db, self.blizzard)     # first, so /legacy works from the first sync
            if n:
                log.info("legacy catalogue refreshed: %d achievements", n)
        except Exception:
            log.exception("legacy catalogue refresh failed")
        try:
            res = await self.run_sync()
            log.info("sync ok: %d members, %d failures", res.members, len(res.failures))
        except Exception:
            log.exception("roster sync failed")
        try:
            n = await sync_recipe_catalog(self.db, self.blizzard)
            if n:
                log.info("recipe catalogue refreshed: %d recipes", n)
        except Exception:
            log.exception("recipe catalogue refresh failed")
        try:
            r, i = await sync_item_catalog(self.db, self.blizzard)
            if r or i:
                log.info("item catalogue: looked up %d recipes and %d items", r, i)
        except Exception:
            log.exception("item catalogue refresh failed")

    async def _send_reminders(self) -> None:
        """Private reminder to everyone signed up (slots, bench and tentative). Nothing is posted in the channel.
        Anyone whose DMs are closed is reported privately to whoever created the raid."""
        for raid in self.db.due_reminders(datetime.now(timezone.utc), 60):
            try:
                g = R.group_signups(self.db.signups(raid["id"]))
                ids = list(dict.fromkeys(s["discord_id"] for r in (*R.COUNTED, "bench", "tentative") for s in g[r]))
                text = R.reminder_text(raid)
                blocked = []
                for uid in ids:
                    try:
                        user = self.get_user(uid) or await self.fetch_user(uid)
                        if not user.bot:
                            await user.send(text)
                    except discord.HTTPException:
                        blocked.append(uid)
                self.db.mark_reminded(raid["id"])
                if blocked and raid["created_by"]:
                    try:
                        owner = self.get_user(raid["created_by"]) or await self.fetch_user(raid["created_by"])
                        await owner.send(f"Couldn't remind these players about **{raid['title']}** (their DMs are "
                                         "closed): " + " ".join(f"<@{u}>" for u in blocked))
                    except discord.HTTPException:
                        log.warning("could not tell the raid creator about blocked reminders")
            except Exception:
                log.exception("reminder failed for raid %s", raid["id"])

    async def _close_started(self) -> None:
        """Take the buttons off raids that have started. A raid is only marked closed once its
        message is updated (or is gone), so a Discord hiccup is retried on the next pass."""
        for raid in self.db.started_open(datetime.now(timezone.utc)):
            self.db.record_attendance(raid["id"])    # who held a slot at the start, even if Discord fails below
            try:
                if raid["channel_id"] and raid["message_id"]:
                    chan = self.get_channel(raid["channel_id"]) or await self.fetch_channel(raid["channel_id"])
                    msg = await chan.fetch_message(raid["message_id"])
                    closed = dict(raid) | {"status": "closed"}
                    await msg.edit(embed=raid_embed(self.db, closed), view=None)
                self.db.mark_closed(raid["id"])
                await self.dm_user(raid["created_by"], R.roster_summary(raid, self.db.signups(raid["id"])) +
                                   f"\nEveryone in a slot is credited for showing up. If someone didn't make it, use "
                                   f"`/raid-attendance raid_id:{raid['id']}`.")
            except discord.NotFound:
                self.db.mark_closed(raid["id"])      # message or channel deleted: nothing left to tidy
            except Exception:
                log.exception("could not remove buttons from started raid %s; will retry", raid["id"])

    # ---- repeating raids ------------------------------------------------
    async def publish_raid(self, raid_id: int, channel) -> None:
        """Post a raid that was created by the bot itself (not from a command): message, event, pin."""
        db = self.db
        raid = db.get_raid(raid_id)
        msg = await channel.send(embed=raid_embed(db, raid), view=RaidView(self, raid_id))
        event_id = None
        start = datetime.fromisoformat(raid["starts_at"])
        try:
            ev = await channel.guild.create_scheduled_event(
                name=raid["title"], start_time=start, end_time=start + timedelta(hours=3),
                entity_type=discord.EntityType.external, location="In game (WoW Forever)",
                privacy_level=discord.PrivacyLevel.guild_only)
            event_id = ev.id
        except discord.HTTPException:
            log.warning("could not create the Discord event for repeated raid %s", raid_id)
        db.set_raid_posted(raid_id, msg.channel.id, msg.id, event_id)
        try:
            await msg.pin()
        except discord.HTTPException:
            log.warning("could not pin repeated raid %s", raid_id)

    async def spawn_next(self, raid_id: int):
        """When a repeating raid ends (or is cancelled), post next week's and ask last week's regulars back.
        Returns the new raid's number, or None. Safe to call twice."""
        db = self.db
        raid = db.get_raid(raid_id)
        if not raid or not raid["series_id"]:
            return None
        series = db.get_series(raid["series_id"])
        if not series or not series["active"] or db.series_has_later(series["id"], raid["starts_at"]):
            return None
        nxt = R.next_occurrence(datetime.fromisoformat(raid["starts_at"]), self.cfg.timezone)
        while nxt <= datetime.now(timezone.utc):              # the bot was off for weeks: skip to the next one to come
            nxt = R.next_occurrence(nxt, self.cfg.timezone)
        new_id = db.create_raid(series["title"], nxt.isoformat(timespec="seconds"), series["size"], series["created_by"],
                                {"tank": series["cap_tank"], "healer": series["cap_healer"], "dps": series["cap_dps"]})
        db.set_raid_series(new_id, series["id"])
        try:
            chan = self.get_channel(series["channel_id"]) or await self.fetch_channel(series["channel_id"])
            await self.publish_raid(new_id, chan)
        except discord.HTTPException:
            log.exception("could not post the next raid in series %s", series["id"])
            db.delete_raid(new_id)
            return None
        new = db.get_raid(new_id)
        self.add_view(RepeatView(self, new_id))
        for uid, role, slug in db.invitees(raid_id):          # ask them back; nobody is signed up automatically
            db.add_invite(new_id, uid, role, slug)
            await self.dm_user(uid, R.invite_text(new, role), RepeatView(self, new_id))
        return new_id

    async def answer_repeat(self, interaction: discord.Interaction, raid_id: int, choice: str) -> None:
        db = self.db
        inv = db.get_invite(raid_id, interaction.user.id)
        raid = db.get_raid(raid_id)
        started = raid and datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc)
        if not inv or not raid or raid["status"] != "open" or started:
            await interaction.response.edit_message(content="That raid isn't open any more.", view=None)
            return
        chars = db.characters_for(interaction.user.id)
        if not chars:
            await interaction.response.send_message(
                "Claim a character first (the pinned post in the raids channel), then tap again.", ephemeral=True)
            return
        slug = inv["slug"] if inv["slug"] in {c["slug"] for c in chars} else (db.main_for(interaction.user.id) or chars[0])["slug"]
        role = {"same": inv["role"], "tent": "tentative", "no": "absent"}[choice]
        landed = self.apply_signup(raid, interaction.user.id, role, slug)
        text = {"absent": "Got it, you're out.", "tentative": "Marked as tentative."}.get(
            landed, f"You're in as {R.ROLE_SINGULAR.get(landed, landed)}." if landed != "bench"
            else "That role is full, so you're on the bench. I'll message you if a spot opens.")
        await interaction.response.edit_message(content=text, view=None)
        await self.refresh_raid_post(raid_id)
        await self.fill_open_slots(raid_id)

    # ---- bench queue ----------------------------------------------------
    async def refresh_raid_post(self, raid_id: int) -> None:
        raid = self.db.get_raid(raid_id)
        if not raid or not raid["channel_id"] or not raid["message_id"]:
            return
        try:
            chan = self.get_channel(raid["channel_id"]) or await self.fetch_channel(raid["channel_id"])
            msg = await chan.fetch_message(raid["message_id"])
            await msg.edit(embed=raid_embed(self.db, raid))
        except discord.HTTPException:
            log.exception("could not refresh the post for raid %s", raid_id)

    LOOKUP_LEADERS = 8                                        # profile calls for last-login times, at most

    async def lookup_player(self, name: str):
        """(text, embed) for /lookup: the character, its guild, and that guild's rank 0 and 1 members with their
        last login. Raw responses are kept in `snapshots` (kind lookup-*) so what was shown can be traced."""
        if not self.blizzard:
            return "Blizzard isn't connected right now.", None
        slug, now = bz.character_slug(name), utcnow()
        if not slug:
            return "Type their full name: first name and surname.", None
        try:
            raw = await self.blizzard.character_profile(slug)
        except bz.NotFound:
            return (f"Blizzard has no character called **{name.strip()}**. Check the full name (first name and "
                    "surname). Characters under level 10, or that haven't logged out since being made, often "
                    "can't be found."), None
        except bz.BlizzardError:
            return "Blizzard didn't answer. Try again in a minute.", None
        self.db.save_snapshot(slug, "lookup-profile", "ok", json.dumps(raw), now)
        who, p = name.strip(), bz.parse_profile(raw)
        e = discord.Embed(title=f"{who}")
        about = f"L{p.level or '?'} {p.race_name or ''} {p.class_name or ''}, {p.faction or '?'}. Last on {rel(ms_to_iso(p.last_login_ms))}."
        ref = bz.parse_guild_ref(raw)
        if not ref:
            e.description = about + "\n\nNot in a guild."
            e.set_footer(text=f"From Blizzard, {now} UTC. Report scams in game too: right-click their name > Report.")
            return None, e
        gname, gslug = ref
        try:
            roster_raw = await self.blizzard.guild_roster(gslug)
        except bz.BlizzardError:
            e.description = about + f"\n\nGuild: **{gname}**. Its member list didn't load; try again in a minute."
            return None, e
        self.db.save_snapshot(gslug, "lookup-roster", "ok", json.dumps(roster_raw), now)
        members = bz.parse_roster(roster_raw)
        own = next((m for m in members if m.slug == slug), None)
        leaders = sorted((m for m in members if m.rank in (0, 1)), key=lambda m: (m.rank, m.name))

        async def last_on(m):
            try:
                return bz.parse_profile(await self.blizzard.character_profile(m.slug)).last_login_ms
            except bz.BlizzardError:
                return None
        logins = await asyncio.gather(*(last_on(m) for m in leaders[:self.LOOKUP_LEADERS]))

        def line(m, ms):
            full = f"{m.name} {m.surname}" if m.surname else m.name
            return f"**{full}** L{m.level or '?'} {m.class_name or ''}" + (f", last on {rel(ms_to_iso(ms))}" if ms else "")
        rows = [line(m, ms) for m, ms in zip(leaders, logins)] + [line(m, None) for m in leaders[self.LOOKUP_LEADERS:]]
        gm = [r for m, r in zip(leaders, rows) if m.rank == 0]
        r1 = [r for m, r in zip(leaders, rows) if m.rank == 1]
        e.description = (about + f"\n\nGuild: **{gname}** ({len(members)} members)"
                         + (f", their rank {own.rank}" if own and own.rank is not None else "")
                         + "\n\n**Guild master (rank 0)**\n" + ("\n".join(gm) or "Not shown by Blizzard.")
                         + "\n\n**Rank 1 (usually officers)**\n" + ("\n".join(r1[:15]) or "Nobody."))
        e.set_footer(text=f"From Blizzard, {now} UTC. Rank names aren't in Blizzard's data, so 'officers' is a guess. "
                          "Report scams in game too: right-click their name > Report.")
        return None, e

    def drop_signups_with(self, slug: str) -> list[int]:
        """A character changed hands (/release, an officer's /link): open-raid signups made with it
        were not the signer's to make, so they go. Returns the raids changed; call settle_raids on them."""
        stale = [(r["id"], s["discord_id"]) for r in self.db.open_raids()
                 for s in self.db.signups(r["id"]) if s["slug"] == slug]
        for rid, uid in stale:
            self.db.remove_signup(rid, uid)
            self.db.expire_member_offers(rid, uid)
        return sorted({rid for rid, _ in stale})

    async def settle_raids(self, raid_ids) -> None:
        for rid in raid_ids:
            await self.refresh_raid_post(rid)
            await self.fill_open_slots(rid)                # a freed slot goes to the bench

    async def fill_open_slots(self, raid_id: int) -> None:
        """Slots free and people waiting on the bench: move the next in line up and tell them by DM.
        They are in at once; the DM has a "Can't make it" button that passes the slot to the next person."""
        await self.sweep_offer_messages()                   # close the buttons on promotions that are settled
        async with self._promoting:
            await self._promote(raid_id)

    async def _promote(self, raid_id: int) -> None:
        raid = self.db.get_raid(raid_id)
        if not raid or raid["status"] != "open" or \
                datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc):
            return
        rows = self.db.signups(raid_id)
        picks = R.next_promotions(raid, rows)
        if not picks:
            return
        slug_of = {s["discord_id"]: s["slug"] for s in rows}
        now = utcnow()
        offers = []
        for uid, role in picks:                            # all of them first: a DM below waits on Discord,
            self.db.upsert_signup(raid_id, uid, slug_of.get(uid), role, now, None)   # and anyone may change
            offers.append((uid, role, self.db.create_offer(raid_id, uid, role, now, raid["starts_at"],
                                                           raid["starts_at"])))      # their signup meanwhile
        for uid, role, offer_id in offers:
            o = self.db.get_offer(offer_id)
            if not o or o["state"] != "pending":
                continue                                   # they changed their signup while an earlier DM went out
            try:
                user = self.get_user(uid) or await self.fetch_user(uid)
                msg = await user.send(R.promotion_text(raid, role), view=OfferView(self, offer_id))
                self.db.set_offer_messages(offer_id, dm=msg.id)
            except discord.HTTPException:
                log.info("could not DM %s about moving up in raid %s; they are in all the same", uid, raid_id)
        await self.refresh_raid_post(raid_id)

    async def sweep_offer_messages(self) -> None:
        """Take the button off settled promotion DMs (and old offer pings in the channel)."""
        for o in self.db.offers_to_clean():
            try:
                raid = self.db.get_raid(o["raid_id"])
                if o["chan_msg_id"] and raid and raid["channel_id"]:
                    chan = self.get_channel(raid["channel_id"]) or await self.fetch_channel(raid["channel_id"])
                    try:
                        await chan.get_partial_message(o["chan_msg_id"]).delete()
                    except discord.NotFound:
                        pass
                if o["dm_msg_id"]:
                    try:
                        user = self.get_user(o["discord_id"]) or await self.fetch_user(o["discord_id"])
                        dm = user.dm_channel or await user.create_dm()
                        edit = {"view": None}
                        if o["state"] == "declined":
                            edit["content"] = "You gave the spot back."
                        await dm.get_partial_message(o["dm_msg_id"]).edit(**edit)
                    except discord.NotFound:
                        pass
                self.db.mark_offer_cleaned(o["id"])
            except discord.HTTPException:
                log.exception("could not tidy offer %s; will retry", o["id"])

    async def give_back(self, interaction: discord.Interaction, offer_id: int) -> None:
        """"Can't make it" on a promotion DM: out of the raid, not a late drop, and the next person moves up."""
        db = self.db
        offer = db.get_offer(offer_id)
        if offer and interaction.user.id != offer["discord_id"]:
            await interaction.response.send_message("That spot isn't yours.", ephemeral=True)
            return
        raid = db.get_raid(offer["raid_id"]) if offer else None
        started = raid and datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc)
        if not offer or offer["state"] != "pending" or not raid or raid["status"] != "open" or started:
            await interaction.response.edit_message(
                content="This has already moved on (the raid started, or you changed your signup on the raid post). "
                        "Use the raid post to change it.", view=None)
            return
        db.undo_promotion(raid["id"], offer["discord_id"], offer["sent_at"])
        db.remove_signup(raid["id"], offer["discord_id"])
        db.set_offer_state(offer_id, "declined")
        db.mark_offer_cleaned(offer_id)                    # this DM is edited right here
        await interaction.response.edit_message(
            content="Okay, the spot goes to the next person on the bench. Tap a role on the raid post if your plans change.",
            view=None)
        await self.refresh_raid_post(raid["id"])
        await self.fill_open_slots(raid["id"])

    async def _tidy_bench(self) -> None:
        """Every minute: move people up into any free slot (an edit or a cancel can free one) and tidy DMs."""
        for raid in self.db.open_raids():
            try:
                await self.fill_open_slots(raid["id"])
            except Exception:
                log.exception("could not fill open slots for raid %s", raid["id"])
        await self.sweep_offer_messages()

    # ---- end of a raid --------------------------------------------------
    def busy(self, raid_id: int):
        """`with bot.busy(id):` while the bot itself removes a raid's post or event, so the listeners below
        do not mistake our own deletions for someone doing it by hand."""
        bot = self

        class _Guard:
            def __enter__(self_inner):
                bot._busy.add(raid_id)

            def __exit__(self_inner, *exc):
                bot._busy.discard(raid_id)
        return _Guard()

    async def dm_user(self, user_id: int, text: str, view=None) -> bool:
        try:
            user = self.get_user(user_id) or await self.fetch_user(user_id)
            if user.bot:
                return False
            if view is not None:
                await user.send(text, view=view)
            else:
                await user.send(text)
            return True
        except discord.HTTPException:
            return False

    async def finish_raid(self, raid_id: int, *, remove_event: bool, dm_ids=(), note: str = "") -> bool:
        """End a raid: the post stays as the record (marked COMPLETED, buttons off, unpinned), the event is
        ended (or removed if it never started), and the roster goes to dm_ids. Safe to repeat."""
        db = self.db
        raid = db.get_raid(raid_id)
        if not raid or raid["status"] not in ("open", "closed"):
            return False
        with self.busy(raid_id):
            if raid["status"] == "open" and datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc):
                db.record_attendance(raid_id)      # it started, but the once-a-minute job hadn't marked it yet
            roster = R.roster_summary(raid, db.signups(raid_id))
            event_closed = not remove_event or await self._close_event(raid)
            db.mark_ended(raid_id)
            if not event_closed:
                db.set_event_pending(raid_id, True)       # retried by the minute job until Discord takes it
            if not await self._tidy_post(raid_id):
                db.set_post_pending(raid_id, True)        # retried by the minute job until Discord takes it
        for uid in dict.fromkeys(dm_ids):
            await self.dm_user(uid, (note + "\n" if note else "") + roster)
        try:
            await self.spawn_next(raid_id)              # a repeating raid posts next week's
        except Exception:
            log.exception("could not start the next raid after %s", raid_id)
        return True

    async def _raid_guild(self, raid):
        """The server a raid lives in: the configured one, else the raid channel's own server (DISCORD_GUILD_ID
        is optional), else the only server the bot is in (the raid channel may have been deleted)."""
        if self.cfg.discord_guild_id:
            guild = self.get_guild(self.cfg.discord_guild_id)
            if guild:
                return guild
        if raid["channel_id"]:
            try:
                chan = self.get_channel(raid["channel_id"]) or await self.fetch_channel(raid["channel_id"])
                if getattr(chan, "guild", None):
                    return chan.guild
            except discord.NotFound:
                pass                                   # channel deleted: the event may still be there
        return self._only_guild()

    def _only_guild(self):
        return self.guilds[0] if len(self.guilds) == 1 else None

    async def _close_event(self, raid) -> bool:
        """End the raid's Discord event if it is running, or remove it if it never started. True when done
        (or there is nothing to close); False when Discord failed or the server can't be found, so it is
        tried again. Only Discord saying the event itself is gone counts as gone."""
        if not raid["discord_event_id"]:
            return True
        try:
            guild = await self._raid_guild(raid)
        except discord.HTTPException:
            log.exception("could not find the server for raid %s; will retry", raid["id"])
            return False
        if not guild:
            return False
        try:
            ev = await guild.fetch_scheduled_event(raid["discord_event_id"])
            if ev.status == discord.EventStatus.active:
                await ev.end()
            elif ev.status == discord.EventStatus.scheduled:
                await ev.delete()
        except discord.NotFound:
            return True
        except discord.HTTPException:
            log.exception("could not close the event for raid %s; will retry", raid["id"])
            return False
        return True

    async def _tidy_post(self, raid_id: int) -> bool:
        """Mark an ended raid's post COMPLETED, take the buttons off and unpin it. True when done (or the
        post is gone); False when Discord failed, so it can be tried again."""
        raid = self.db.get_raid(raid_id)
        if not (raid["channel_id"] and raid["message_id"]):
            return True
        try:
            chan = self.get_channel(raid["channel_id"]) or await self.fetch_channel(raid["channel_id"])
            msg = await chan.fetch_message(raid["message_id"])
            await msg.edit(embed=raid_embed(self.db, raid), view=None)
            if getattr(msg, "pinned", True):
                await msg.unpin()
        except discord.NotFound:
            return True
        except discord.HTTPException:
            log.exception("could not update the post for raid %s; will retry", raid_id)
            return False
        return True

    async def _end_old_raids(self) -> None:
        """Three hours after a raid started, mark its post COMPLETED and unpin it. The post stays as the record.
        Posts that Discord refused to update earlier are retried here."""
        for raid in self.db.closed_ended_before(datetime.now(timezone.utc), R.END_AFTER_HOURS):
            try:
                await self.finish_raid(raid["id"], remove_event=False)
            except Exception:
                log.exception("could not clean up raid %s", raid["id"])
        for raid in self.db.posts_pending():
            try:
                if await self._tidy_post(raid["id"]):
                    self.db.set_post_pending(raid["id"], False)
            except Exception:
                log.exception("could not retry the post for raid %s", raid["id"])
        for raid in self.db.events_pending():
            try:
                if await self._close_event(raid):
                    self.db.set_event_pending(raid["id"], False)
            except Exception:
                log.exception("could not retry the event for raid %s", raid["id"])
        for raid in self.db.series_awaiting_next():       # next week's post failed earlier: try again
            try:
                await self.spawn_next(raid["id"])
            except Exception:
                log.exception("could not retry the next raid after %s", raid["id"])

    async def _handled_by_hand(self, raid, what: str) -> None:
        """Someone removed a raid's post or event in Discord itself: close the raid and tell its organizer."""
        if not raid or raid["id"] in self._busy or raid["status"] not in ("open", "closed"):
            return
        note = f"I noticed the {what} for **{raid['title']}** was removed by hand, so I closed the raid."
        if raid["status"] == "open" and datetime.fromisoformat(raid["starts_at"]) > datetime.now(timezone.utc):
            note += " Players weren't told; use /raid-cancel next time to message them."
        await self.finish_raid(raid["id"], remove_event=True, dm_ids=[raid["created_by"]], note=note)

    async def on_message(self, message: discord.Message) -> None:
        """Discord adds a 'the bot pinned a message' line to the channel each time we pin a raid; remove it."""
        if message.type == discord.MessageType.pins_add and self.user and message.author.id == self.user.id:
            try:
                await message.delete()
            except discord.HTTPException:
                pass

    async def on_raw_message_delete(self, payload: discord.RawMessageDeleteEvent) -> None:
        await self._handled_by_hand(self.db.raid_by_message(payload.message_id), "signup post")

    async def on_scheduled_event_delete(self, event: discord.ScheduledEvent) -> None:
        await self._handled_by_hand(self.db.raid_by_event(event.id), "Discord event")

    async def on_scheduled_event_update(self, before: discord.ScheduledEvent, after: discord.ScheduledEvent) -> None:
        if after.status in (discord.EventStatus.completed, discord.EventStatus.cancelled):
            raid = self.db.raid_by_event(after.id)
            if raid:       # ended by hand, or Discord ended it at the 3-hour mark: either way the raid is over
                await self._handled_by_hand(raid, "Discord event")

    # ---- raid signup --------------------------------------------------
    async def handle_signup(self, interaction: discord.Interaction, raid_id: int, role: str) -> None:
        raid = self.db.get_raid(raid_id)
        if not raid or raid["status"] != "open" or \
                datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc):
            await interaction.response.send_message("This raid is closed.", ephemeral=True)
            return
        # A signup is a Discord account, a role and a character: the bot has to know who you are in the guild.
        # With several linked characters it asks which one on every tap (their last choice is pre-selected).
        chars = self.db.characters_for(interaction.user.id)
        if not chars:
            picker = ClaimPicker(self)
            await interaction.response.send_message(
                "To sign up I need to know who you are in the guild. Claim your character first, then tap your role "
                "again.\n" + picker.header(), view=picker, ephemeral=True)
            return
        prior = next((s for s in self.db.signups(raid_id) if s["discord_id"] == interaction.user.id), None)
        if len(chars) > 1 and role != "absent":
            await interaction.response.send_modal(
                SignupModal(self, raid_id, role, chars, current=prior["slug"] if prior else None))
            return
        slugs = {c["slug"] for c in chars}
        main = self.db.main_for(interaction.user.id)
        slug = prior["slug"] if prior and prior["slug"] in slugs else (main["slug"] if main else None)
        landed = self.apply_signup(raid, interaction.user.id, role, slug)
        await interaction.response.edit_message(embed=raid_embed(self.db, raid))
        if landed != role:
            where = "the bench" if landed == "bench" else f"{R.ROLE_LABEL[landed].lower()}"
            await interaction.followup.send(
                f"{R.ROLE_LABEL.get(role, role)} (or the raid) is full, so you're on {where}. "
                "If a spot opens up I'll message you.", ephemeral=True)
        await self.fill_open_slots(raid["id"])         # they may have just left a slot someone is waiting for

    def apply_signup(self, raid, discord_id: int, role: str, slug) -> str:
        """Record the signup; returns the role they actually landed in (bench when full). A slot that is open
        while people wait on the bench is theirs (the next bench pass gives it out), not a newcomer's."""
        rows = self.db.signups(raid["id"])
        owed = dict(R.next_promotions(raid, rows))
        as_if = [dict(s, role=owed[s["discord_id"]]) if s["discord_id"] in owed else s for s in rows]
        landed = R.resolve_role(role, R.group_signups(as_if), raid["size"], discord_id, R.caps_of(raid))
        wanted = role if landed == "bench" and role in R.COUNTED else None     # bounced to the bench: remember why
        prior = next((s for s in self.db.signups(raid["id"]) if s["discord_id"] == discord_id), None)
        promo = self.db.pending_offer(raid["id"], discord_id)
        if promo and landed not in R.COUNTED:       # moved up without asking, now leaving: not a late drop
            self.db.undo_promotion(raid["id"], discord_id, promo["sent_at"])
        # Back on the bench from the bench (a re-tap, or a new character): keep their place in the queue.
        if prior and prior["role"] == "bench" and landed == "bench":
            when = prior["updated_at"]
        else:   # the bench is first come, first served: a join is always after the last one, even in one clock tick
            t = datetime.now(timezone.utc)
            last = max((datetime.fromisoformat(s["updated_at"]) for s in rows if s["role"] == "bench"), default=None)
            if landed == "bench" and last and t <= last:
                t = last + timedelta(microseconds=1)
            when = t.isoformat(timespec="microseconds")
        self.db.upsert_signup(raid["id"], discord_id, slug, landed, when, wanted)
        self.db.expire_member_offers(raid["id"], discord_id)   # any change settles a promotion
        return landed


class SignupModal(discord.ui.Modal):
    """Pop-up in the middle of the screen: which of your characters are you signing up as?"""

    def __init__(self, bot: GuildBot, raid_id: int, role: str, chars, current=None):
        super().__init__(title=f"Sign up as {R.ROLE_LABEL[role]}"[:45], timeout=300)
        self.bot, self.raid_id, self.role = bot, raid_id, role
        pre = current or next((c["slug"] for c in chars if c["is_main"]), chars[0]["slug"])
        self.choice = discord.ui.Select(
            placeholder="Pick a character",
            options=[discord.SelectOption(label=char_label(c), value=c["slug"], default=(c["slug"] == pre))
                     for c in chars[:25]])
        self.add_item(discord.ui.Label(text="Which character?", component=self.choice))

    async def on_submit(self, interaction: discord.Interaction) -> None:
        db = self.bot.db
        raid = db.get_raid(self.raid_id)
        if not raid or raid["status"] != "open" or \
                datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc):
            await interaction.response.send_message("This raid is closed.", ephemeral=True)
            return
        slug = self.choice.values[0]
        if slug not in {c["slug"] for c in db.characters_for(interaction.user.id)}:
            await interaction.response.send_message("That character isn't linked to you.", ephemeral=True)
            return
        landed = self.bot.apply_signup(raid, interaction.user.id, self.role, slug)
        await interaction.response.edit_message(embed=raid_embed(db, raid))    # updates the raid post itself
        if landed != self.role:
            where = "the bench" if landed == "bench" else R.ROLE_LABEL[landed].lower()
            await interaction.followup.send(
                f"{R.ROLE_LABEL.get(self.role, self.role)} (or the raid) is full, so you're on {where}. "
                "If a spot opens up I'll message you.", ephemeral=True)
        await self.bot.fill_open_slots(raid["id"])


def register_commands(bot: GuildBot) -> None:
    tree, db = bot.tree, bot.db
    officer = app_commands.checks.has_permissions(manage_events=True)

    async def char_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(
                    name=f"{R.full_name(r)} (L{r['level'] or '?'} {r['class_name'] or ''})".strip()[:100],
                    value=r["slug"])
                for r in db.search_characters(current)]

    async def unclaimed_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=char_label(r), value=r["slug"])
                for r in db.unclaimed_characters(current)[:25]]

    async def mine_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=char_label(r), value=r["slug"])
                for r in db.characters_for(interaction.user.id)
                if current.strip().lower() in R.full_name(r).lower()][:25]

    @tree.error
    async def on_error(interaction: discord.Interaction, error: app_commands.AppCommandError):
        if isinstance(error, app_commands.MissingPermissions):
            msg = "You need the Manage Events permission for that."
        else:
            log.exception("command error", exc_info=error)
            msg = "Something went wrong. It's been logged."
        if interaction.response.is_done():
            await interaction.followup.send(msg, ephemeral=True)
        else:
            await interaction.response.send_message(msg, ephemeral=True)

    # ---- who is who ---------------------------------------------------
    @tree.command(name="link", description="Claim your character: type a few letters of its name")
    @app_commands.autocomplete(character=unclaimed_ac)
    @app_commands.guild_only()
    async def link(interaction: discord.Interaction, character: str):
        row = db.find_character(character)
        if not row:
            several = db.find_characters(character)
            await interaction.response.send_message(
                f"More than one character is called `{character}`: "
                + ", ".join(f"**{R.full_name(r)}**" for r in several[:10]) + ". Type the full name."
                if len(several) > 1 else
                f"No guild member found for `{character}`. Roster last synced {rel(db.get_meta('last_sync_at'))}.",
                ephemeral=True)
            return
        owner = db.owner_of(row["slug"])
        if not interaction.permissions.manage_events:       # members: first come, capped, never steal
            res = db.claim(interaction.user.id, [row["slug"]])
            log.info("link by %s: %s", interaction.user.id, res)
            if res["linked"]:
                msg = f"Linked **{R.full_name(row)}**."
            elif res["taken"]:
                msg = f"**{R.full_name(row)}** is already claimed. Ask a Moderator if that is wrong."
            elif res["over_cap"]:
                msg = f"You can claim up to {db.MAX_CLAIMS} characters; ask a Moderator for more."
            else:
                msg = f"**{R.full_name(row)}** is already yours."
            await interaction.response.send_message(msg, ephemeral=True)
            return
        changed = []
        if owner and owner != interaction.user.id:
            db.release(row["slug"])                          # officers may take over a claimed character
            changed = bot.drop_signups_with(row["slug"])   # and the old owner's signups
        became_main = db.link(interaction.user.id, row["slug"])
        await interaction.response.send_message(
            f"Linked **{R.full_name(row)}**" + (" as your main." if became_main else ". Use `/main` to make it your main.")
            + (f" Took it off {len(changed)} open raid(s) the previous owner signed up for." if changed else ""),
            ephemeral=True)
        await bot.settle_raids(changed)

    @tree.command(name="unlink", description="Remove a character link from your Discord account")
    @app_commands.autocomplete(character=mine_ac)
    async def unlink(interaction: discord.Interaction, character: str):
        row = db.find_character(character, owner=interaction.user.id)   # yours, even if it has left the guild
        if not row:
            await interaction.response.send_message(
                f"You haven't claimed `{character}`. `/who` shows your characters.", ephemeral=True)
            return
        db.unlink(interaction.user.id, row["slug"])
        await interaction.response.send_message("Done.", ephemeral=True)

    @tree.command(name="main", description="Choose which of your linked characters signs up for raids")
    @app_commands.autocomplete(character=char_ac)
    async def main_cmd(interaction: discord.Interaction, character: str):
        row = db.find_character(character)
        ok = bool(row) and db.set_main(interaction.user.id, row["slug"])
        await interaction.response.send_message(
            f"**{R.full_name(row)}** is now your main." if ok else "Link that character first with `/link`.",
            ephemeral=True)

    @tree.command(name="who", description="Show a character, a member's characters, or your own")
    @app_commands.autocomplete(character=char_ac)
    async def who(interaction: discord.Interaction, character: str | None = None,
                  member: discord.Member | None = None):
        if character:
            row = db.find_character(character)
            rows = [row] if row else []
        else:
            rows = db.characters_for((member or interaction.user).id)
        if not rows:
            await interaction.response.send_message(
                "Nothing found. Link a character with `/link`, or give a character name.", ephemeral=True)
            return
        # Discord takes at most 6,000 characters across a message's embeds: with several geared characters,
        # gear drops its Wowhead links, then (if still too long) points to /who for one character.
        for gear_style in ("links", "names", "none"):
            embeds = []
            for r in rows[:5]:
                desc = f"L{r['level'] or '?'} {r['race_name'] or ''} {r['class_name'] or ''}".strip()
                if r["item_level"]:
                    desc += f" · item level {r['item_level']}"
                if r["last_login_at"]:
                    desc += f"\nLast on {rel(r['last_login_at'])}"
                e = discord.Embed(title=R.full_name(r), description=desc)
                profs = db.professions_for(r["slug"])
                e.add_field(name="Professions",
                            value="\n".join(f"{p['profession']} {p['skill']}/{p['max_skill']}" for p in profs) or "—")
                gear = db.equipment_for(r["slug"])
                gear_lines = [f"{g['slot']}: " + (item_link(g['item_name'], g['item_id']) if gear_style == "links"
                                                  else g["item_name"]) for g in gear]
                if gear_style == "none" and gear:
                    gear_lines = [f"{len(gear)} items: `/who character:{r['slug']}` for the list"]
                for n, chunk in enumerate(chunk_lines(gear_lines, 1000) or [["—"]]):
                    e.add_field(name="Gear" if n == 0 else "Gear (cont.)", value="\n".join(chunk), inline=False)
                e.set_footer(text=who_footer(r, profs, gear))
                embeds.append(e)
            if sum(len(e) for e in embeds) <= 6000:
                break
        await interaction.response.send_message(embeds=embeds, ephemeral=True)

    @tree.command(name="roster", description="List guild characters")
    async def roster(interaction: discord.Interaction, class_name: str | None = None,
                     min_level: int | None = None):
        rows = db.roster(class_name, min_level)
        lines = [f"**{R.full_name(r)}**: L{r['level'] or '?'} {r['class_name'] or ''}"
                 + (f", ilvl {r['item_level']}" if r["item_level"] else "") for r in rows]
        hint = claim_hint(db, interaction.user.id)
        e = discord.Embed(title=f"Roster ({len(rows)})",
                          description=((hint + "\n\n") if hint else "") + (clip(lines, 3700) or "Nobody found."))
        e.set_footer(text=data_as_of(rows, db.get_meta('last_sync_at'), key="profile_at"))
        await interaction.response.send_message(embed=e, ephemeral=True)

    async def item_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=f"{r['name']} ({r['n']})"[:100], value=r["name"][:100])
                for r in db.item_names(current)]

    async def profession_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=f"{r['name']} ({r['n']})", value=r["name"])
                for r in db.profession_names(current)]

    @tree.command(name="professions", description="Who has which profession (leave blank for all)")
    @app_commands.autocomplete(profession=profession_ac)
    async def professions(interaction: discord.Interaction, profession: str = ""):
        rows = db.who_has_profession(profession)
        by: dict[str, list[str]] = {}
        for r in rows:
            by.setdefault(r["profession"], []).append(f"{R.full_name(r)} {r['skill']}/{r['max_skill']}")
        lines = [f"**{p}** ({len(v)}): {', '.join(v)}" for p, v in sorted(by.items())]
        e = discord.Embed(title="Professions", description=clip(lines, 4000) or "Nobody found.")
        e.set_footer(text=data_as_of(rows, db.get_meta('last_sync_at')))
        await interaction.response.send_message(embed=e, ephemeral=True)

    async def my_profession_ac(interaction: discord.Interaction, current: str):
        rows = db.characters_for(interaction.user.id)
        if not rows:
            return [app_commands.Choice(name="You have no character yet: claim one with /link first", value="-")]
        out = []
        for r in rows:
            for pr in db.professions_for(r["slug"]):
                label = f"{pr['profession']} {pr['skill']}/{pr['max_skill']}" + (f" ({R.full_name(r)})" if len(rows) > 1 else "")
                if current.lower() in label.lower():
                    out.append(app_commands.Choice(name=label[:100], value=f"{r['slug']}:{pr['profession']}"[:100]))
        return out[:25] or [app_commands.Choice(name="No professions found on your characters yet", value="-")]

    @tree.command(name="skillup", description="What to craft to level one of your professions, cheapest first")
    @app_commands.describe(profession="Pick one of your professions",
                           skill="Your skill right now (blank = what Blizzard saw when you last logged out)")
    @app_commands.autocomplete(profession=my_profession_ac)
    async def skillup(interaction: discord.Interaction, profession: str,
                      skill: app_commands.Range[int, 1, 300] | None = None):
        rows = db.characters_for(interaction.user.id)
        if not rows:
            await interaction.response.send_message("Claim your character first with `/link`, then this works from your profession levels.",
                                                    ephemeral=True)
            return
        slug, _, want = profession.partition(":")
        if not want:
            slug, want = "", profession
        pick = None
        for r in rows:
            if slug and r["slug"] != slug:
                continue
            for pr in db.professions_for(r["slug"]):
                if pr["profession"].lower() == want.strip().lower():
                    pick = (r, pr)
                    break
            if pick:
                break
        if not pick:
            await interaction.response.send_message(
                "Pick one of your professions from the list. If the list is empty, your characters have no professions on record yet.",
                ephemeral=True)
            return
        card = skillup_card(db, pick[0], pick[1], skill)
        if isinstance(card, str):
            await interaction.response.send_message(card, ephemeral=True)
        else:
            await interaction.response.send_message(embed=card, ephemeral=True)

    async def catalog_profession_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=f"{r['name']} ({r['n']} recipes)", value=r["name"])
                for r in db.catalog_professions(current)]

    async def recipe_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(
                    name=(f"{r['name']} - {r['profession']} ({r['n']})" if r["n"]
                          else f"{r['name']} - {r['profession']} (gap)")[:100],
                    value=r["name"][:100])
                for r in db.recipe_names_all(current)]

    @tree.command(name="recipes", description="What a profession can make, and which guildies can make it")
    @app_commands.describe(profession="Pick a profession", match="Part of a recipe name (blank = overview)")
    @app_commands.autocomplete(profession=catalog_profession_ac)
    async def recipes(interaction: discord.Interaction, profession: str, match: str = ""):
        rows = db.recipes_for(profession, match)
        if not rows:
            await interaction.response.send_message(
                "No recipes found. Pick a profession from the list" + (" or try a different search word." if match else "."),
                ephemeral=True)
            return
        title = f"{profession}: {len(rows)} recipe(s)" + (f" matching '{match}'" if match else "")
        if not match:
            by: dict[str, list] = {}
            for r in rows:
                by.setdefault(r["category"] or "Other", []).append(r)
            known = [r for r in rows if r["knowers"]]
            lines = [f"**{cat}** - {len(rs)} recipes" for cat, rs in by.items()]
            head = "\n".join(lines)
            head += (f"\n\n**Known in the guild ({len(known)}):**\n" +
                     "\n".join(f"{item_link(r['name'], r['item_id'])}: {r['knowers']}" for r in known)) if known else \
                "\n\nNobody in the guild has learned any of these yet."
            head += "\n\nAdd a search word to list the recipes themselves."
        else:
            head = "\n".join(f"{item_link(r['name'], r['item_id'])}" + (f": {r['knowers']}" if r["knowers"] else "") for r in rows)
        e = discord.Embed(title=title[:256], description=clip(head.split("\n"), 4000))
        e.set_footer(text="Recipe list is everything in Blizzard's data, not only what is learnable in game yet. "
                          f"Known recipes as of {db.get_meta('last_sync_at') or 'never'} UTC.")
        await interaction.response.send_message(embed=e, ephemeral=True)

    async def facet_ac(column: str, interaction: discord.Interaction, current: str):
        chosen = getattr(interaction.namespace, "kind", None) if column == "item_subclass" else None
        return [app_commands.Choice(name=f"{r['name']} ({r['n']})", value=r["name"])
                for r in db.item_facets(column, current, chosen)]

    async def kind_ac(interaction: discord.Interaction, current: str):
        return await facet_ac("item_class", interaction, current)

    async def type_ac(interaction: discord.Interaction, current: str):
        return await facet_ac("item_subclass", interaction, current)

    async def slot_ac(interaction: discord.Interaction, current: str):
        groups = [app_commands.Choice(name=lab, value=g) for g, lab in C.SLOT_GROUP_LABELS.items()
                  if current.strip().lower() in lab.lower()]
        return (groups + await facet_ac("inventory_type", interaction, current))[:25]   # Discord's limit

    async def stat_ac(interaction: discord.Interaction, current: str):
        return [app_commands.Choice(name=f"{r['name']} ({r['n']})", value=r["code"]) for r in db.stat_facets(current)]

    @tree.command(name="craftable", description="Find who can craft gear (guided; or fill in the options to skip it)")
    @app_commands.describe(kind="Weapon, Armor, ...", type="Sword, Plate, Cloth, ...", slot="Head, Chest, One-Hand, ...",
                           min_level="Lowest level needed to use it", max_level="Highest level needed to use it",
                           profession="Only this profession", hide_gaps="Leave out items nobody in the guild can make",
                           stat="Intellect, Agility, Strength, Stamina, ...")
    @app_commands.autocomplete(kind=kind_ac, type=type_ac, slot=slot_ac, profession=catalog_profession_ac, stat=stat_ac)
    async def craftable(interaction: discord.Interaction, kind: str | None = None, type: str | None = None,
                        slot: str | None = None, min_level: int | None = None, max_level: int | None = None,
                        profession: str | None = None, hide_gaps: bool = False, stat: str | None = None):
        if not any(v is not None for v in (kind, type, slot, min_level, max_level, profession, stat)) and not hide_gaps:
            if not db.item_facets("item_class", limit=1):
                await interaction.response.send_message(
                    "I'm still looking up what recipes make (the first run takes a few minutes). Try again shortly.",
                    ephemeral=True)
                return
            await interaction.response.send_message(CRAFT_PROMPT, view=CraftWizard(bot), ephemeral=True)
            return
        embed, msg = craftable_result(db, kind, type, slot, min_level, max_level, profession, not hide_gaps, stat)
        if msg:
            await interaction.response.send_message(msg, ephemeral=True)
        else:
            await interaction.response.send_message(embed=embed, ephemeral=True)

    @tree.command(name="gaps", description="What the guild is missing in professions, and where to look it up")
    @app_commands.describe(profession="Leave blank for an overview of every profession")
    @app_commands.autocomplete(profession=catalog_profession_ac)
    async def gaps(interaction: discord.Interaction, profession: str | None = None):
        if not db.catalog_professions():
            await interaction.response.send_message(
                "I'm still loading the recipe list (the first run takes a few minutes). Try again shortly.", ephemeral=True)
            return
        if profession:
            found = [r["name"] for r in db.catalog_professions(profession)]
            exact = [n for n in found if n.lower() == profession.strip().lower()]
            if len(exact) != 1 and len(found) != 1:        # typed, not picked: only an unambiguous match counts
                await interaction.response.send_message("Pick a profession from the list.", ephemeral=True)
                return
            name = exact[0] if exact else found[0]
            await interaction.response.send_message(embed=gaps_for(db, name), ephemeral=True)
            return
        await interaction.response.send_message(embed=gaps_overview(db), view=GapsView(bot), ephemeral=True)

    @tree.command(name="wanted", description="What people searched for that nobody in the guild can make (officers)")
    @app_commands.guild_only()
    @officer
    async def wanted(interaction: discord.Interaction):
        rows = db.wanted_top()
        if not rows:
            await interaction.response.send_message("Nothing yet. Searches that find nobody show up here.", ephemeral=True)
            return
        lines = [f"{item_link(r['name'])} ({r['profession']}): searched {r['n']}x by {r['people']} "
                 f"person{'s' if r['people'] != 1 else ''}, last <t:{int(datetime.fromisoformat(r['last_at']).timestamp())}:R>"
                 for r in rows]
        e = discord.Embed(title="Most wanted, and nobody has it", description=clip(lines, 4000))
        await interaction.response.send_message(embed=e, ephemeral=True)

    async def send_help(interaction: discord.Interaction):
        e = help_embed(bool(interaction.permissions.manage_events))
        hint = claim_hint(db, interaction.user.id)
        if hint:
            e.description = hint
        await interaction.response.send_message(embed=e, ephemeral=True)

    @tree.command(name="help", description="Every command, in a message only you can see")
    async def help_cmd(interaction: discord.Interaction):
        await send_help(interaction)

    @tree.command(name="commands", description="Same as /help: every command, only you see it")
    async def commands_cmd(interaction: discord.Interaction):
        await send_help(interaction)

    @tree.command(name="whocan", description="Who in the guild can craft something (type a few letters)")
    @app_commands.autocomplete(recipe=recipe_ac)
    async def whocan(interaction: discord.Interaction, recipe: str):
        rows = db.who_can_craft(recipe)
        if not rows:
            card = gap_card(db, recipe, interaction.user.id)
            if card:
                await interaction.response.send_message(embed=card, ephemeral=True)
            else:
                await interaction.response.send_message(
                    f"I don't know a recipe called \"{recipe}\". Look it up: {item_link(recipe)}", ephemeral=True)
            return
        lines = [f"**{R.full_name(r)}**: {r['profession']} {r['skill']}/{r['max_skill']}" for r in rows]
        e = discord.Embed(title=f"Who can make {recipe}", description=clip(lines, 4000))
        found = db.catalog_recipe(recipe)
        e.add_field(name="Look it up", value=item_link(recipe, found[0]["item_id"] if found else None), inline=False)
        e.set_footer(text=data_as_of(rows, db.get_meta('last_sync_at')))
        await interaction.response.send_message(embed=e, ephemeral=True)

    @tree.command(name="whohas", description="Who has an item equipped (type a few letters of its name)")
    @app_commands.autocomplete(item=item_ac)
    async def whohas(interaction: discord.Interaction, item: str):
        rows = db.search_items(item)
        lines = [f"**{R.full_name(r)}**: {item_link(r['item_name'], r['item_id'])} ({r['slot']})" for r in rows]
        e = discord.Embed(title=f"Equipped: {item}", description=clip(lines, 4000) or "Nobody has it equipped.")
        e.set_footer(text=data_as_of(rows, db.get_meta('last_sync_at')))
        await interaction.response.send_message(embed=e, ephemeral=True)

    @tree.command(name="weapons", description="Which weapons a class can train (leave blank for your main's class)")
    @app_commands.describe(cls="The class (default: your main's)")
    @app_commands.rename(cls="class")
    @app_commands.choices(cls=[app_commands.Choice(name=c, value=c) for c in W.CLASSES])
    async def weapons(interaction: discord.Interaction, cls: app_commands.Choice[str] | None = None):
        name = cls.value if cls else ((db.main_for(interaction.user.id) or {"class_name": None})["class_name"])
        if name not in W.CLASSIC:
            await interaction.response.send_message("Pick a class.", ephemeral=True)
            return
        rows = db.wielded_by_class(name)
        listed, extra = W.report(name, [(R.full_name(r), r["item_subclass"], r["inventory_type"]) for r in rows])
        lines = [("✓ " if who else "· ") + skill + (f" ({note})" if note else "")
                 + (f": {', '.join(who[:3])}" + (f" +{len(who) - 3}" if len(who) > 3 else "") if who else "")
                 for skill, note, who in listed]
        text = "\n".join(lines)
        if extra:
            text += ("\n\n**Seen in the guild but not on Classic's list** (so Forever differs here):\n"
                     + "\n".join(f"✓ {s}: {', '.join(who[:3])}" for s, who in extra))
        e = discord.Embed(title=f"{name}: weapons it can train", description=text[:4000])
        e.set_footer(text="List from Classic, not confirmed for Forever (Blizzard does not publish it). "
                          "✓ = a guild member of this class has one equipped, so it works here. "
                          + data_as_of(rows, db.get_meta('last_sync_at')))
        await interaction.response.send_message(embed=e, ephemeral=True)

    @tree.command(name="addons", description="The guild's own WoW add-ons: see them, and pick one to download it")
    async def addons(interaction: discord.Interaction):
        await interaction.response.send_message(embed=await addons_overview(bot, interaction.user.id),
                                                view=AddonsView(bot, interaction.user.id), ephemeral=True)

    # ---- raids ----------------------------------------------------------
    @tree.command(name="raid-create", description="Create a raid (step by step, or fill in everything at once)")
    @app_commands.describe(title="Leave everything blank to be walked through it", date="YYYY-MM-DD",
                           time="HH:MM, 24-hour, in the guild timezone", size="Raid size",
                           tanks="Max tanks (leave blank for no limit)", healers="Max healers (blank = no limit)",
                           dps="Max DPS (blank = no limit)", repeat="Post it again every week")
    @app_commands.guild_only()
    @officer
    async def raid_create(interaction: discord.Interaction, title: app_commands.Range[str, 1, 100] | None = None,
                          date: str | None = None, time: str | None = None,
                          size: app_commands.Range[int, 1, 40] | None = None,
                          tanks: app_commands.Range[int, 1, 40] | None = None,
                          healers: app_commands.Range[int, 1, 40] | None = None,
                          dps: app_commands.Range[int, 1, 40] | None = None, repeat: bool = False):
        if not (title and date and time and size):
            await interaction.response.send_message(
                "Let's set up a raid. Pick the day, time and size, then tap **Next**.",
                view=RaidWizard(bot, origin=interaction), ephemeral=True)
            return
        try:
            start = R.parse_start(date, time, bot.cfg.timezone)
        except ValueError:
            await interaction.response.send_message(
                "Couldn't read that date/time. Use `2026-11-15` and `20:00`.", ephemeral=True)
            return
        await bot.post_raid(interaction, title, start, size, {"tank": tanks, "healer": healers, "dps": dps}, repeat)

    @tree.command(name="raid-edit", description="Change a raid's title, time or size")
    @app_commands.describe(date="YYYY-MM-DD (give date and time together)", time="HH:MM, guild timezone",
                           tanks="Max tanks (0 removes the limit)", healers="Max healers (0 removes the limit)",
                           dps="Max DPS (0 removes the limit)")
    @app_commands.guild_only()
    @officer
    async def raid_edit(interaction: discord.Interaction, raid_id: int, title: app_commands.Range[str, 1, 100] | None = None,
                        date: str | None = None, time: str | None = None,
                        size: app_commands.Range[int, 1, 40] | None = None,
                        tanks: app_commands.Range[int, 0, 40] | None = None,
                        healers: app_commands.Range[int, 0, 40] | None = None,
                        dps: app_commands.Range[int, 0, 40] | None = None):
        raid = db.get_raid(raid_id)
        if not raid or raid["status"] != "open":
            await interaction.response.send_message("No open raid with that number.", ephemeral=True)
            return
        if (date is None) != (time is None):
            await interaction.response.send_message("Give the date and the time together.", ephemeral=True)
            return
        start = None
        if date:
            try:
                start = R.parse_start(date, time, bot.cfg.timezone)
            except ValueError:
                await interaction.response.send_message(
                    "Couldn't read that date/time. Use `2026-11-15` and `20:00`.", ephemeral=True)
                return
            if start <= datetime.now(timezone.utc):
                await interaction.response.send_message("That time is in the past.", ephemeral=True)
                return
        caps = {r: n for r, n in (("tank", tanks), ("healer", healers), ("dps", dps)) if n is not None}
        if not (title or start or size or caps):
            await interaction.response.send_message("Nothing to change.", ephemeral=True)
            return
        after = {r: raid[f"cap_{r}"] for r in ("tank", "healer", "dps")} | {r: n or None for r, n in caps.items()}
        if R.too_big(after["tank"], after["healer"], after["dps"]):
            await interaction.response.send_message(R.TOO_BIG, ephemeral=True)
            return
        if size and not caps and R.size_from_limits(raid["cap_tank"], raid["cap_healer"], raid["cap_dps"]):
            await interaction.response.send_message(
                "This raid's size comes from its tank, healer and DPS limits. To add a spot, raise one of them "
                "(for example `dps:4`) and the total updates by itself.", ephemeral=True)
            return
        await interaction.response.defer(ephemeral=True)     # Discord calls below can exceed the 3-second limit
        db.update_raid(raid_id, title, start.isoformat(timespec="seconds") if start else None, size, caps)
        raid = db.get_raid(raid_id)
        note = ""
        try:
            chan = bot.get_channel(raid["channel_id"]) or await bot.fetch_channel(raid["channel_id"])
            msg = await chan.fetch_message(raid["message_id"])
            await msg.edit(embed=raid_embed(db, raid))
            if raid["discord_event_id"]:
                try:
                    ev = await interaction.guild.fetch_scheduled_event(raid["discord_event_id"])
                    new_start = datetime.fromisoformat(raid["starts_at"])
                    await ev.edit(name=raid["title"], start_time=new_start, end_time=new_start + timedelta(hours=3))
                except discord.NotFound:
                    pass                          # event was deleted by hand
        except discord.HTTPException:
            log.exception("could not refresh edited raid %s", raid_id)
            note = " Saved, but I couldn't refresh the post or event."
        if caps:
            note += " Lower limits don't remove anyone already signed up; they only block new signups."
        await interaction.followup.send(f"Raid #{raid_id} updated.{note}", ephemeral=True)
        await bot.fill_open_slots(raid_id)             # more room? ask the bench

    @tree.command(name="raid-cancel", description="Cancel a raid: removes the post and event and tells everyone signed up")
    @app_commands.guild_only()
    @officer
    async def raid_cancel(interaction: discord.Interaction, raid_id: int):
        with bot.busy(raid_id):
            await cancel_raid_flow(interaction, raid_id)

    @tree.command(name="raid-repeat-stop", description="Stop a raid from repeating every week (officers)")
    @app_commands.guild_only()
    @officer
    async def raid_repeat_stop(interaction: discord.Interaction, raid_id: int):
        raid = db.get_raid(raid_id)
        if not raid or not raid["series_id"]:
            await interaction.response.send_message("That raid doesn't repeat.", ephemeral=True)
            return
        db.stop_series(raid["series_id"])
        await interaction.response.send_message(
            f"**{raid['title']}** won't repeat any more. This one still runs as planned.", ephemeral=True)
        await bot.refresh_raid_post(raid_id)               # the post stops saying "Repeats every week"

    @tree.command(name="raid-attendance", description="Correct who showed up to a raid (officers)")
    @app_commands.describe(raid_id="The raid number", member="The person", showed="True if they were there, False if not")
    @app_commands.guild_only()
    @officer
    async def raid_attendance(interaction: discord.Interaction, raid_id: int, member: discord.Member, showed: bool):
        raid = db.get_raid(raid_id)
        if not raid or raid["status"] not in ("closed", "ended") or not raid["started"]:
            await interaction.response.send_message("That raid hasn't started yet, or doesn't exist.", ephemeral=True)
            return
        db.set_attendance(raid_id, member.id, showed)
        await interaction.response.send_message(
            f"{member.display_name} marked as {'there' if showed else 'not there'} for **{raid['title']}**.", ephemeral=True)

    def history_embed(discord_id: int, who: str) -> discord.Embed:
        h = db.history(discord_id)
        lines = [f"**Raids attended:** {h['attended']} of {h['signed_up']} signed up",
                 f"**No-shows:** {h['no_shows']}", f"**Late drops** (out of a slot within {R.LATE_DROP_HOURS}h): {h['late_drops']}"]
        if h["recent"]:
            lines.append("\n**Recent**")
            for title, starts, role, credited in h["recent"]:
                ts = int(datetime.fromisoformat(starts).timestamp())
                lines.append(f"<t:{ts}:d> {title}: " + (R.ROLE_SINGULAR.get(role, role or "?") if credited else "no-show"))
        e = discord.Embed(title=f"Raid history: {who}", description="\n".join(lines))
        e.set_footer(text="Credit goes to whoever was in a slot when the raid started, adjusted by the organizer.")
        return e

    @tree.command(name="history", description="Your raid history (officers can look up anyone)")
    @app_commands.guild_only()
    async def history(interaction: discord.Interaction, member: discord.Member | None = None):
        target = member or interaction.user
        if target.id != interaction.user.id and not interaction.permissions.manage_events:
            await interaction.response.send_message("You can look up your own history. Officers can see anyone's.", ephemeral=True)
            return
        await interaction.response.send_message(embed=history_embed(target.id, target.display_name), ephemeral=True)

    @tree.command(name="legacy", description="Your Legacy points and what's next (officers can look up anyone)")
    @app_commands.guild_only()
    async def legacy(interaction: discord.Interaction, member: discord.Member | None = None):
        target = member or interaction.user
        if target.id != interaction.user.id and not interaction.permissions.manage_events:
            await interaction.response.send_message("You can look up your own. Officers can see anyone's.", ephemeral=True)
            return
        if not db.legacy_catalog():
            await interaction.response.send_message("I haven't loaded the Legacy list from Blizzard yet. "
                                                    "Try again after the next sync.", ephemeral=True)
            return
        chars = db.characters_for(target.id)
        if not chars:
            mine = target.id == interaction.user.id
            await interaction.response.send_message(
                "Claim your character with `/link` first, then I can read its Legacy points." if mine
                else f"{target.display_name} hasn't claimed a character.", ephemeral=True)
            return
        await interaction.response.send_message(embed=legacy_embed(db, chars, target.display_name), ephemeral=True)

    @tree.command(name="legacy-board", description="Everyone's Legacy points, and who still needs each raid (officers)")
    @app_commands.guild_only()
    @officer
    async def legacy_board(interaction: discord.Interaction):
        catalog = db.legacy_catalog()
        in_guild = {r["slug"]: r for r in db.roster()}
        with_data = db.achievement_slugs() & set(in_guild)
        people = board_players(db)
        if not catalog or not people:
            await interaction.response.send_message(
                "Nothing to show yet: " + ("the Legacy list hasn't loaded." if not catalog else "no Legacy data from Blizzard yet."),
                ephemeral=True)
            return

        def name(s):
            return R.full_name(in_guild[s]) if s in in_guild else s

        raids = [c for c in catalog if c["category"] == "Raids"]
        ids = {c["challenge_id"] for c in catalog}
        rows, need = [], {c["challenge_id"]: 0 for c in raids}
        for p in people:
            done = {x["challenge_id"] for x in db.legacy_progress(p["slugs"]) if x["completed_at"]}
            if p["owner"]:
                label = f"<@{p['owner']}>" + (" (+ probably " + ", ".join(map(name, p["guessed"])) + ")"
                                              if p["guessed"] else "")
            else:
                label = " + ".join(name(s) for s in p["slugs"]) + (" *(probably one player)*" if p["guessed"] else "")
            rows.append((len(done & ids), label))
            for c in raids:
                if c["challenge_id"] not in done:
                    need[c["challenge_id"]] += 1
        rows.sort(key=lambda x: (-x[0], x[1]))
        lines = [f"{label}: {n} of {len(catalog)}" for n, label in rows]
        e = discord.Embed(title="Legacy points", description=clip(lines, 3000))
        for c in raids:
            e.add_field(name=f"{c['name']}: {L.raid_place(c['description'])}",
                        value=f"{need[c['challenge_id']]} of {len(people)} still need it", inline=False)
        missing = len(set(in_guild) - with_data - {s for p in people for s in p["slugs"]})
        e.set_footer(text="Whole guild. \"Probably\" = same solo Legacy point in the same minute and the same account "
                          "mounts and toys; a claim always wins. Points as of each character's last logout."
                          + (f" {missing} character(s) have no Legacy data from Blizzard yet." if missing else ""))
        await interaction.response.send_message(embed=e, ephemeral=True, allowed_mentions=discord.AllowedMentions.none())

    @tree.command(name="inactive", description="Who hasn't logged in lately (officers)")
    @app_commands.guild_only()
    @officer
    @app_commands.describe(days="Not logged in for at least this many days (default 7)")
    async def inactive(interaction: discord.Interaction, days: app_commands.Range[int, 1, 365] = 7):
        cutoff = (datetime.now(timezone.utc) - timedelta(days=days)).isoformat(timespec="seconds")
        rows = db.inactive(cutoff)
        quiet = [r for r in rows if r["last_login_at"]]
        unknown = [r for r in rows if not r["last_login_at"]]
        lines = [f"**{R.full_name(r)}** L{r['level'] or '?'} {r['class_name'] or ''}: last on {rel(r['last_login_at'])}"
                 + (f" · <@{r['owner']}>" if r["owner"] else "") for r in quiet]
        text = clip(lines, 3000) or f"Everyone has logged in within {days} days."
        if unknown:
            text += ("\n\nNo login time from Blizzard (under level 10, or not logged out since joining): "
                     + ", ".join(R.full_name(r) for r in unknown))
        e = discord.Embed(title=f"Not on for {days}+ days", description=text[:4000])
        e.set_footer(text=f"Blizzard updates a character's last login when it logs out. Last sync {db.get_meta('last_sync_at') or 'never'} UTC.")
        await interaction.response.send_message(embed=e, ephemeral=True, allowed_mentions=discord.AllowedMentions.none())

    @tree.command(name="attendance", description="Who shows up, who drops late (officers)")
    @app_commands.guild_only()
    @officer
    async def attendance(interaction: discord.Interaction):
        rows = db.attendance_board()
        if not rows:
            await interaction.response.send_message("No raids have started yet.", ephemeral=True)
            return
        lines = []
        for x in rows[:25]:
            main = db.main_for(x["discord_id"])
            who = f"**{R.full_name(main)}**" if main else f"<@{x['discord_id']}>"
            lines.append(f"{who}: {x['attended']}/{x['signed_up']} attended"
                         + (f", {x['no_shows']} no-show" if x["no_shows"] else "")
                         + (f", {x['late_drops']} late drop" if x["late_drops"] else ""))
        await interaction.response.send_message(
            embed=discord.Embed(title="Attendance", description=clip(lines, 4000)), ephemeral=True,
            allowed_mentions=discord.AllowedMentions.none())

    @tree.command(name="raid-end", description="End a raid now: marks the post completed, unpins it and sends the roster to you")
    @app_commands.guild_only()
    @officer
    async def raid_end(interaction: discord.Interaction, raid_id: int):
        raid = db.get_raid(raid_id)
        if not raid or raid["status"] not in ("open", "closed"):
            await interaction.response.send_message("No running or open raid with that number.", ephemeral=True)
            return
        await interaction.response.defer(ephemeral=True)
        who = [interaction.user.id, raid["created_by"]]
        await bot.finish_raid(raid_id, remove_event=True, dm_ids=who, note="You ended the raid.")
        await interaction.followup.send(f"Raid #{raid_id} ended. The post stays as the record (unpinned); the roster is in your DMs.",
                                        ephemeral=True)

    async def cancel_raid_flow(interaction: discord.Interaction, raid_id: int):
        raid = db.get_raid(raid_id)
        if not raid or raid["status"] != "open":
            await interaction.response.send_message("No open raid with that number.", ephemeral=True)
            return
        if datetime.fromisoformat(raid["starts_at"]) <= datetime.now(timezone.utc):
            await interaction.response.send_message(          # it ran: cancelling would wipe its attendance
                "That raid has already started. Use `/raid-end` to end it.", ephemeral=True)
            return
        await interaction.response.defer(ephemeral=True)     # Discord calls below can exceed the 3-second limit
        # Tidy Discord first and cancel only once that worked, so a failure can be retried by running
        # /raid-cancel again. The event goes first: if it fails, the post is untouched and still
        # matches the open raid. A message or event that is already gone counts as tidy.
        try:
            if raid["discord_event_id"]:
                ev = await interaction.guild.fetch_scheduled_event(raid["discord_event_id"])
                await ev.delete()
                db.forget_event(raid_id)          # Discord tells us about it later: that is not a removal by hand
        except discord.NotFound:
            db.forget_event(raid_id)              # already gone
        except discord.HTTPException:
            log.exception("could not delete the event for raid %s", raid_id)
            await interaction.followup.send(
                f"Couldn't remove the Discord event, so #{raid_id} is not cancelled yet. Try again.",
                ephemeral=True)
            return
        chan = None
        try:
            if raid["channel_id"] and raid["message_id"]:
                chan = bot.get_channel(raid["channel_id"]) or await bot.fetch_channel(raid["channel_id"])
                msg = await chan.fetch_message(raid["message_id"])
                await msg.delete()                      # the signup post goes away entirely
        except discord.NotFound:
            pass
        except discord.HTTPException:
            log.exception("could not delete the post for raid %s", raid_id)
            await interaction.followup.send(
                f"Couldn't remove the raid post, so #{raid_id} is not cancelled yet. Try again.", ephemeral=True)
            return
        who = [s["discord_id"] for s in db.signups(raid_id) if s["role"] != "absent"]   # everyone involved
        db.cancel_raid(raid_id)                         # the row stays, marked cancelled, as a record
        try:
            await bot.spawn_next(raid_id)               # a repeating raid carries on next week
        except Exception:
            log.exception("could not start the next raid after cancelling %s", raid_id)
        notice = R.cancel_notice(raid, interaction.user.id)
        told, blocked = 0, []
        for uid in dict.fromkeys(who):
            if uid == interaction.user.id:
                continue                                # the officer who cancelled it already knows
            try:
                user = bot.get_user(uid) or await bot.fetch_user(uid)
                if user.bot:
                    continue
                await user.send(notice)
                told += 1
            except discord.HTTPException:               # DMs closed, or the account is gone
                blocked.append(uid)
        msg = f"Raid #{raid_id} cancelled. The post and event are gone; {told} player(s) were messaged privately."
        if blocked:
            msg += " Couldn't message (their DMs are closed): " + " ".join(f"<@{u}>" for u in blocked)
        await interaction.followup.send(msg, ephemeral=True, allowed_mentions=discord.AllowedMentions.none())

    @tree.command(name="lookup", description="Any player's guild and its leaders, e.g. to report a scammer (officers)")
    @app_commands.guild_only()
    @officer
    @app_commands.describe(name="Their full in-game name: first name and surname")
    async def lookup(interaction: discord.Interaction, name: str):
        await interaction.response.defer(ephemeral=True, thinking=True)
        text, embed = await bot.lookup_player(name)
        await interaction.followup.send(text, embed=embed, ephemeral=True)

    @tree.command(name="raids", description="List upcoming raids")
    @app_commands.guild_only()
    async def raids(interaction: discord.Interaction):
        now = datetime.now(timezone.utc)
        rows = [r for r in db.open_raids() if datetime.fromisoformat(r["starts_at"]) > now]
        lines = []
        for r in rows:
            ts = int(datetime.fromisoformat(r["starts_at"]).timestamp())
            url = f"https://discord.com/channels/{interaction.guild_id}/{r['channel_id']}/{r['message_id']}"
            lines.append(f"#{r['id']} [{r['title']}]({url}) <t:{ts}:F>")
        text = "\n".join(lines) or "No upcoming raids."
        hint = claim_hint(db, interaction.user.id)
        await interaction.response.send_message(text + (f"\n\n{hint}" if hint else ""), ephemeral=True)

    @tree.command(name="guild-sync", description="Refresh guild data from Blizzard now")
    @app_commands.guild_only()
    @officer
    async def sync_cmd(interaction: discord.Interaction):
        await interaction.response.defer(ephemeral=True, thinking=True)
        res = await bot.run_sync()
        msg = (f"Synced {res.members} members, {res.removed} left the roster, {len(res.failures)} fetch problems."
               f"\n{res.summary()}")
        if res.failures:
            msg += "\n" + "\n".join(f"`{s}` {k}: {e}" for s, k, e in res.failures[:8])
        await interaction.followup.send(msg, ephemeral=True)


    # ---- claiming characters (officers moderate) ----------------------
    @tree.command(name="claim-panel", description="Post the 'claim your characters' button in this channel")
    @app_commands.guild_only()
    @officer
    async def claim_panel(interaction: discord.Interaction):
        await interaction.response.send_message(
            "**Claim your characters.**\nTap the button, pick yours from the list, or type `/link` and a few letters of the name.\nMissing? `/guild-sync` or ask a Moderator.",
            view=ClaimPanel(bot))

    @tree.command(name="claims", description="Who has claimed which characters (officers)")
    @app_commands.guild_only()
    @officer
    async def claims(interaction: discord.Interaction):
        by: dict[int, list[str]] = {}
        for r in db.claims():
            by.setdefault(r["discord_id"], []).append(f"{R.full_name(r)}{'*' if r['is_main'] else ''}")
        lines = [f"<@{d}>: {', '.join(n)}" for d, n in by.items()]
        left = len(db.unclaimed_characters())
        text = clip(lines, 1800) or "No claims yet."
        await interaction.response.send_message(
            f"{text}\n\n{left} character(s) unclaimed. `*` = main.", ephemeral=True,
            allowed_mentions=discord.AllowedMentions.none())

    @tree.command(name="unlink-member", description="Remove every character link a Discord member holds (officers)")
    @app_commands.guild_only()
    @officer
    async def unlink_member(interaction: discord.Interaction, member: discord.Member):
        n = db.unlink_all(member.id)
        raids = [r["id"] for r in db.open_raids()
                 if any(s["discord_id"] == member.id for s in db.signups(r["id"]))]
        for rid in raids:                                  # the characters were not theirs: out of every open raid
            db.remove_signup(rid, member.id)
            db.expire_member_offers(rid, member.id)
        await interaction.response.send_message(
            f"Removed {n} link(s) from {member.display_name}. Their characters can be claimed again."
            + (f" Also took them off {len(raids)} open raid(s)." if raids else ""),
            ephemeral=True)
        for rid in raids:
            await bot.refresh_raid_post(rid)
            await bot.fill_open_slots(rid)                 # a freed slot goes to the bench

    @tree.command(name="release", description="Free a character so its rightful owner can claim it (officers)")
    @app_commands.autocomplete(character=char_ac)
    @app_commands.guild_only()
    @officer
    async def release(interaction: discord.Interaction, character: str):
        row = db.find_character(character)
        if not row:
            await interaction.response.send_message("No such character.", ephemeral=True)
            return
        db.release(row["slug"])
        changed = bot.drop_signups_with(row["slug"])       # it was not theirs: its open-raid signups go too
        await interaction.response.send_message(
            f"**{R.full_name(row)}** is free to claim again."
            + (f" Also took it off {len(changed)} open raid(s)." if changed else ""), ephemeral=True)
        await bot.settle_raids(changed)
