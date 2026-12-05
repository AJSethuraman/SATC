# SATC Monorepo — Working Notes for Claude

This repo holds the software for **Sethuraman Accounting, Tax & Consulting (SATC)**.
It's a monorepo with a **one-folder-per-project** layout. The projects are
independent — treat each folder as its own codebase with its own stack,
conventions, and way of verifying.

**Positioning (from `PLAN.md`):** SATC is **practice-operations software for the
owner** — not a tax engine, not a TaxDome/Canopy competitor. **Drake stays the
system of record** for filed returns and computations. SATC runs the business,
collects/retains client info, and provides small services around Drake.

## Projects

| Folder | What it is | Stack | How to verify a change |
|---|---|---|---|
| `website/` | Public site — intake form, price page, privacy, and three generated client guides. **Taking this over? `website/HANDOFF.md` first**, then `website/INTAKE.md` for the intake form's log. | Hand-written HTML/CSS/JS, **plus two generators**: `pricing-config.js` is written from `client-documents/registry/fee-schedule.yaml` by `build-pricing-config.py`, and `guides/*.html` from `docs/guides/*.md` by `build-guides.py`. **Never hand-edit either output.** | `cd website && python3 pricing.spec.py && python3 copy.spec.py && python3 build-guides.py --check && python3 intake.spec.py`. Then serve and eyeball: `python3 -m http.server 8000` |
| `invoice-generator/` | "Invoicer" — self-hosted invoice web app (accounts, PDF, Stripe, email, JSON API) | Python / Flask + SQLAlchemy | `pytest` in `invoice-generator/tests`; run locally (`run.ps1`, `docker compose up`, or Render) |
| `satc_system/` | The SATC practice-ops app: local Flask GUI, client intake, document readers, tax line-sheets, encrypted identity vault + de-identified data mart, Drake input/reconcile seam, withholding estimator | Python (`satc` package), Flask, SQLite | `cd satc_system && PYTHONPATH=src pytest -q`; run the app (`SATC.bat` / `satc-app`, default port 5050); `satc doctor` for a readiness check |
| `cowork-plugin/` | Claude/Cowork plugin + MCP server (`mcp/satc_mcp.py`) to drive SATC's withholding API in plain language; **read-only by default** | Python MCP server + plugin manifest | Load the MCP; exercise against the local withholding API |
| `client-documents/` | The document pipeline and the whole life of an engagement: interview → priced documents → billing → delivery, extension, disengagement → close-out and reconciliation. CLI **and** browser front doors over one core. **Every document a client receives passes a blocking pre-send gate, and that is now true.** `render` and `event` route through it as well as `sending` and `previewing` — `tests/test_the_second_door_is_gated.py`, 16 tests including the control that the blocking stub would pass if it were not blocking. Watched on the first real engagement, 5 Oct 2026: `pre-send gate: 11 check(s), nothing blocking`. *(This line has now been wrong in BOTH directions. It read "Every document" until 4 Sep 2026, when the callers were counted and it was false — the delivery letter, organizer cover, extension notice, disengagement letter and the invoice via `render` all shipped unchecked. The gap was then closed, and this line went on warning about it for a month, understating the software to every session that loaded the file. A claim forecloses a look whichever way it points.)*; `docs/OPERATING-PROCEDURES.md` is generated from the software and must not be edited by hand | Python, Flask, YAML registries | `cd client-documents && python -m pytest -q` (**1,434 passed, 2 skipped**, ~8 min — measured 4 Sep 2026 in both checkouts), then `python exercise.py` — 29 real scenarios, **109 documents**, every one opened in a browser, and `python capture.py` — 22 screens, 97 controls, photographed. **Ten of those tests skip until the two harnesses have run**, silently, so a suite that has never seen them reports 1,424 / 12 and looks fine. *(This line said 190 documents until 4 Sep 2026; the run produced 109 and the difference is not explained — recorded rather than quietly corrected.)* `make web` for the browser front door |
| `satc-handoff/` | Brand, the ten client document templates + their FIELDS specs, the authoring contract, the run log and the open-questions list | HTML/CSS/Markdown, no build | Read `satc-handoff/START-HERE.md`; templates render in a browser |
| `canon/` | **The practice brain, and it is a plugin — installed, not imported.** Thirty-six tenets each cited to a real bug, the firm's convictions in their own words, twenty-three standing behaviors for how a session conducts itself, and the firm's own voice (`canon/VOICE.md`, `/canon:voice`): talk to them the way they talk, and draft what they send the way they write. Count Bassy challenges a decision from that record and never from an opinion; `/canon:docket` hands back what is open as a form the firm fills in. Holds no client data and mirrors no project's code, deliberately — it has to lift out whole | Python, stdlib only | `cd canon && pytest -q` (267). Installed with `claude plugin update canon`; `marketplace update` refreshes the listing and does **not** install |
| `desk/` | **⚠ UNDER ACTIVE DESIGN BY ANOTHER SESSION as of 4 Sep 2026 — read it before relying on it, and expect it to have moved.** Expert desks: what an agent consults so a question does not reach the firm. A desk answers only from authority it can cite, says how binding that authority is, and escalates rather than guesses; the citation rule is enforced in `engine.py` rather than asked for in a prompt, because the same policy written as skill prose was obeyed *"100%, 4%, 0% of runs"*. One desk exists so far: `fixed-assets`. Depends on `canon`; canon uses nothing from it. **This row is a pointer, not a specification** — it was written from the README by a session that does not own the design | Python, stdlib only | `cd desk && pytest -q` (174 at the time of writing). Offline by construction — `conftest.py` replaces the socket layer, and a test proves that guard can fail |
| `threshold-engine/` | Candidate risk-rating cutoffs from any continuous signal (a charge-off rate, WAPD, a score): finds the normal level and the stress episodes, tests whether the worst is an outlier, proposes the bounds a separate scoring file uses. Every setting is required and none has a default; it refuses rather than fill a gap. Public data only in the repository — internal metrics are run on site. Design: the *Consumer Risk Thresholds: Design Proposal* doc, section 3a | Python, stdlib only | `cd threshold-engine && python -m pytest -q` (783, ~28 min; the workbook tests need `formulas`). Front door: `threshold-engine workbook OUT.xlsx --series ...` (every product, live lines in Excel) or the window `Thresholds.pyw`; peers (charge-offs, delinquency and nonaccrual) from public FDIC data with `peers pull` / `peers build` or the window's Peers step; `template` for internal data run on site; also `profile`, `evidence`, `backtest`. Start with `threshold-engine/docs/WHAT-IT-DOES.md` |
| `docs/` | Specs and research that govern the above — including `prd-interview-and-field-registry.md`, which the interview is built to | Markdown | — |

**The repo also holds thirteen credit and macro analytics projects** —
`loan-survival/` *(Kaplan-Meier "did underwriting get better?"; handed over 16 Oct 2026, GUI built; log in `BACKLOG.md` §6e)*,
`credit-review-os/`, `portfolio-analysis-pack/` *(v1 built 18–19 Sep 2026; its
PRD is the spec and `BACKLOG.md` §6c the log)*, `pocketbook/` *(PocketBook,
`origination-cube/` until 27 Sep 2026: where the book bleeds, pockets against
the topline; slice 1 built 25 Sep 2026, log in `BACKLOG.md` §6d; its copy follows
`pocketbook/VOICE.md`, not the client-facing copy rules below; **taking it over? `pocketbook/HANDOFF.md` first**)*,
`excel-macros/` *(the firm's own Excel macros, kept in PERSONAL.XLSB; tested in LibreOffice, not Excel)*,
`stock-helper/`, `fdic-peer-monitor/`,
`cfpb-mortgage-monitor/`, `edgar-crit-class-tracker/`,
`fred-credit-risk-dashboard/`, `bureau-credit-risk-dashboard/`,
`macro-early-warning-dashboard/`, `bls-laus-county-monitor/`. They belong to a
separate consulting line, are governed by `PROJECTS.md`, `BACKLOG.md` and
`TEMPLATE_CONTRACT.md`, and are unrelated to the practice-ops work above. Log
work on them to `BACKLOG.md`, not `PLAN.md`.

**Also here, and not SATC:** `forever-guild-bot/` is a Discord bot for the owner's WoW: Forever guild
(roster from the Blizzard API, raid signups from Discord). Its own `CLAUDE.md` governs it and the practice
rules above do not. Merged 10 Nov 2026 from PR #482; **never run live yet**, so start at its
`docs/PROJECT.md` "Phase 0". Tests: `cd forever-guild-bot && pytest -q` (28, offline, in CI).
`service-inviter/` is the owner's WoW addon for selling summons and ports on the same server:
the Lua is the source and `Install-ServiceInviter.bat` is **built** from it by `build.py`, never
hand-edited. Tests: `cd service-inviter && pytest -q` (448, offline, in CI).
**The guild add-ons** (Marketwright, Craftwright, DezzStreak, Service Inviter, and more to come) are
changed and released by the rules in `guild-addons/CLAUDE.md`, on the `addons-release` branch. Read
it before touching any of them. All their tests: `python guild-addons/run_tests.py`.

> **Before starting anything substantial, read `docs/REPO-INVENTORY.md`.** It
> maps what works, what is stranded on the 76 branches, what is blocked on a
> human, and which documents are stale. It exists because this table used to
> list four of sixteen folders and the same facts kept being rediscovered.

## Conventions

- **Match each project's existing style.** The website is hand-edited HTML/CSS
  with content in `website/site-config.js` (the `SATC_CONFIG` block). Invoicer
  follows a Flask module split (`app.py`, `api.py`, `models.py`, `pdf.py`,
  `email_utils.py`, `stripe_utils.py`, `config.py`). `satc_system` is a
  `src/satc/...` package; Drake-adjacent behavior stays config-driven under
  `satc_system/configs/...`.
- **New projects go in their own top-level folder** with their own README,
  dependencies, and tests — mirroring the existing ones.

## Read these first, every session

Three documents define what "right" looks like here. They are short, and they
are binding — read them before building, not after.

| Document | Answers |
|---|---|
| **`docs/DESIGN-PRINCIPLES.md`** | **What any change has to be true of.** The anti-drift doc: never invent a value, facts are recorded not inferred, refuse rather than default, the model proposes and the engine disposes, propose never dispose. Each principle is enforced by a test, not by intention. |
| `docs/LOCAL-LLM-PATTERN.md` | The ten rules for anything touching the local model. Binding wherever a model is involved. |
| `satc_system/ARCHITECTURE.md` | Which of the four layers a change belongs in, and which test guards it. |

**`DESIGN-PRINCIPLES.md` must stay current.** When a decision changes a
principle, update that file **in the same commit** — a principle that lives only
in a commit message is one the next session will not read. When adding anything,
answer its three questions: which principle does this rest on, which does it
strain, and what test makes it stick.

## Client-facing copy is a different register from everything else

**Anything a client reads must sound simpler than how we talk about it.** The
fee schedule's comments, the briefs, the PRDs, the specs and the commit messages
are written to argue a case, and that is correct for them. A website page, an
engagement letter or an estimate is not that.

The failure this exists to stop, from the price page (26 Aug 2026):

> These are prices, not a quote. You get an estimate in writing with your own
> lines on it, and the engagement letter governs the work.

The firm's read: *"i would never expect a client to understand what an
engagement letter is inherently. 'governs the work' come on."*

It was not a style slip. The pricing brief told the builder *"An estimate is not
a quote. The engagement letter governs; the estimate accompanies it"* — and that
sentence was transcribed onto the page. **A requirement written for whoever
builds the thing is not copy.** The requirement says what the page must be true
about; the copy has to say it in words the reader already brought with them.

The rules, in order of how often they catch something:

1. **Never transcribe a spec.** If a sentence exists to satisfy a requirement,
   write what the requirement protects, then delete the requirement's wording.
2. **No term a first-time reader would have to look up** — and no term of art
   from our own process. Say the thing: "nothing begins until you've seen it and
   said yes", not "the engagement letter governs the work".
3. **No contract-desk verbs**: governs, constitutes, accompanies, pursuant, in
   accordance with, at our discretion, deemed, shall be, herein.
4. **Cut any sentence whose only job is to protect us.** If it protects us *and*
   tells the reader something useful, keep the useful half.
5. **Length is the tell.** A client-facing sentence past ~25 words was written to
   be complete rather than to be read.
6. **Read it as if saying it across a desk.** If you would not say it out loud to
   a person, do not publish it.

**Rules 3 and 5 are mechanised. The other four are not, and are broken most
often.** `website/copy.spec.py` runs the contract-word list and the 28-word cap
over *every* published page — the home page, the price page, privacy and the
three guides — and `website/pricing.spec.py` runs them over the price page
alongside its schedule checks. That is the pattern to copy for any other
client-facing surface.

Passing them is necessary and not sufficient. A sentence that cleared all six
rules was still killed by the firm as *"literally AI dribble"*: the checks catch
wording, not a sentence that exists to satisfy a requirement rather than to tell
the reader something.

**Six rules were not enough.** They were written mid-build, and the firm rejected
copy five more times afterwards — one sentence that passed all six drew
*"literally AI dribble, why can't you get that?"*. **`website/TENETS.md` is the
superset: nine tenets, ordered by how often each caught something, covering
layout as well as words. Read it before drafting anything for the website.** The
short version of what these six miss: they ask whether a sentence is *worded*
right and never whether it should exist; they cover sentences that protect us but
not ones that flatter us; and they say nothing about layout, which is what
produces filler copy in the first place.

## Hard constraints (do not cross without explicit sign-off)

- **Client PII is load-bearing.** Names/SSNs/EINs live in an **encrypted identity
  vault** (AES-256), split from the de-identified working data mart. Only
  masked/last-4 values belong in artifacts, logs, and workbooks — **never** real
  taxpayer PII. Validation tests fail the build if legal names / full TINs leak
  into outputs. The SATC MCP is **read-only by default**.
- **The system of record is split, and the split is load-bearing.** The firm,
  26 August 2026: *"we are not copying out of drake — drake is only system of
  record for info. but our interview and such is system of record until proven
  wrong. we should update the data to match what we file if required."*
  - **Drake owns what was FILED** — the calculations, the e-file, the return.
    SATC does not replace any of it.
  - **SATC's interview owns what we were TOLD**, and is authoritative *until
    proven wrong*. Never argue that Drake owns a fact and therefore SATC must
    not hold it; that reading is backwards and has caused work to be dropped.
  - **The proving happens at the end of the cycle.** `cli.py close` records
    what was actually filed, in-house, nothing read out of Drake;
    `cli.py reconcile [--apply]` reports every divergence and moves the record
    when the return is right, logging each move.
- **Money & tax correctness.** Invoice math, Stripe webhooks, withholding math,
  and tax line-sheet logic are correctness-critical — add/keep tests and
  double-check rather than guess. Cite sources for tax parameters.

## Deploy paths (these ship automatically — treat edits as production changes)

- `website/` → GitHub Pages via `.github/workflows/pages.yml` on push to `main`.
- `invoice-generator/` → Render via `render.yaml` (Docker + PostgreSQL, autodeploy).
- `satc_system/` desktop `SATC.exe` → built by a GitHub Actions release workflow
  on a `v*` tag (packaged build is **local-only**).

## Working with agents (the skills pipeline)

Reusable skills live in `.claude/skills/` — see `.claude/skills/README.md`. The
spine for new work is **`grill-me` → `to-prd` → `to-issues` → build**, with
`handoff`, `diagnosing-bugs`, `tdd`, `research`, `domain-modeling`,
`codebase-design`, and `triage` as supporting steps. Use `PRD_TEMPLATE.md` at the
repo root as the PRD shape.

## The line that governs a change here

**Change anything a test can prove; change nothing a client reads or pays.**

Client-facing wording is the firm's. Where a sentence is missing, transcribe
what they have already written elsewhere — the engagement letters are full of
it — or leave `[CONFIRM: ...]`, which makes the document *refuse* rather than
ship a placeholder. `exercise.py` reports those as **waiting on the firm**, not
as failures.

And never claim something works without opening the artifact. `docs/SOFTWARE-TENETS.md`
is 35 tenets on that theme, each cited to a real bug in this repository; the
first one exists because a proof artifact once declared 190 documents fine when
every one of them was unreadable.

## Git workflow

- Develop on a feature branch; commit with clear messages.
- Push and open a **draft PR**. Never push straight to `main`.
- **Then merge it yourself once it is green. Do not stop and wait to be told.**
  The firm, 25 September 2026: *"stop leaving me to merge - i have basically
  never not come back and told you to do it."* That is standing approval, and
  it exists because the approval kept being given in a conversation that then
  ended, so every new session stopped at the PR again. Mark it ready, merge
  with a merge commit (the repo's convention) pinned to the head that went
  green, and confirm `main` carries it — for a plugin, that the marketplace
  version on `main` is the one you shipped.
- **Marking it ready starts a Codex review — wait for it.** This repo runs
  `chatgpt-codex-connector`, and "draft marked ready" is one of its triggers.
  Its summary comment reads *Running*, then *Completed*; findings arrive as
  review threads. Merge only after it reads *Completed*, and treat any thread
  it opens as a bug report to verify and fix first. #395 was merged twenty
  seconds after being marked ready, while this review was still running — it
  came back clean, which was luck, not process.
- **Green must be green against the `main` you are merging into.** `test.yml`
  runs on `pull_request`, which tests the PR merged into whatever `main` was
  *at that moment* — and a later push to `main` does not re-run it. So if
  another PR landed after your CI finished, the merge you are about to make has
  never been tested, and `pages.yml` deploys `main` the instant it moves. Pinning
  the head stops one race and not this one. Before merging, check the branch
  already contains current `main`:
  `git fetch origin main && git merge-base --is-ancestor origin/main HEAD`.
  If it does not, merge `main` into the branch, push, and wait for green again.
  Found by Codex on #396, the PR that added this rule.
- **CI runs only what a PR touches.** `test.yml` asks `.github/ci/select_jobs.py`
  which jobs a diff needs: each project's folder plus what its tests read from
  outside it. **A new project, or a new cross-folder read, goes in that file's
  table, not in the workflow** -- a dependency missing from it means a PR that
  breaks the reader goes green. A change under `.github/` runs everything.
- **Still hold a merge** when the firm has said to, when CI is red, or when the
  PR carries a decision they have not answered yet. "Green" means green on the
  head you are merging, not on an earlier one.
