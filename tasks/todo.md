# Todo

Previous plan: `docs/superpowers/plans/2026-11-19-reagent-tracker.md` — v0.1.0 shipped.

## Current: poison restock (buy ingredients at vendors)

Spec: `docs/superpowers/specs/2026-12-28-poison-restock-design.md` (approved 2026-12-28).
Work top to bottom. Step 1 gates the rest: nothing after it starts until Brian's probe output is in.

### 1. In-game probe (gate)
- [x] Write `spike/RRTPoisonProbe/` (toc `16001` + one Lua file). Slash `/rrtp` prints:
  - trade-skill API present (classic `GetNumTradeSkills`… vs `C_TradeSkillUI`), events seen on
    opening the Poisons window, and for each recipe: product item ID, num made, reagents (ID, count);
  - merchant: each item's index, ID, price, batch qty, numAvailable, max stack;
  - whether `ButtonFrameTemplate`, `BasicFrameTemplateWithInset`, `InputBoxTemplate`,
    `StaticPopupDialogs`, `GetCoinTextureString` exist.
  - `/rrtp buy` shows a StaticPopup whose Yes buys 1 of the cheapest vendor item (proves
    `BuyMerchantItem` from a click), then re-reads the bag count and prints before/after.
- [x] **Brian:** round 1 run 2026-12-28. Merchant + buy work; Poisons window not readable.
  Recipe source switched (approved): `IsPlayerSpell(craftSpellID)` for known ranks.
- [x] Round 2 probe run 2026-12-28: untrained ranks → false; `GetRecipeSchematic` gives reagents and
  product with no window open; all 20 craft spell IDs confirmed.
- [x] Results recorded in the constraint table of `2026-11-19-reagent-tracker-design.md`.

### 2. Pure logic (TDD)
- [x] `Data.poisonFamilies` in `Data.lua`: per family, rank-ordered `{ spell, item }` (confirmed IDs).
- [x] `tests/test_buy.lua` — failing tests for every rule in the spec's Testing section.
- [x] `ReagentTracker/Buy.lua` — `Buy.Plan` until the tests pass. Add to the toc and the test
  harness load list.
- [x] `make check` passes — 52/52 (16 new). Two deliberate code breaks each caught by the tests.

### 3. Game glue (in-game verification only)
- [x] toc: `## SavedVariablesPerCharacter: ReagentTrackerCharDB`; add `PoisonUI.lua`.
- [x] `PoisonUI.lua`: recipe lookup — `IsPlayerSpell` + `GetRecipeSchematic` per family rank.
- [x] `PoisonUI.lua`: settings window (BasicFrameTemplateWithInset, Escape closes, rows per family).
- [x] `Core.lua`: `/rrt poisons` and menu button "Poison thresholds..." (rogue only).
- [x] `PoisonUI.lua`: `MERCHANT_SHOW` → plan → popup; short of gold → Okay-only popup; hide on
  `MERCHANT_CLOSED`.
- [x] `PoisonUI.lua`: buy on Accept (re-plans at click, chunked by max stack), report after 2 s.
- [x] `make check` passes (52/52). Smoke-run of all five files against stubbed WoW API: window,
  thresholds saved, popup text and totals, buy calls, shortfall report, no-gold popup. Stubs only.
- [x] Flash Powder added (direct buy, `Data.restock`); 56/56; smoke-run shows it in window + popup.
- [x] **Brian:** in-game check 2026-12-28 — "it worked and looked good" (which checklist items were
  exercised wasn't itemised; see Review). Checklist (needs a full game restart — the toc changed):
  1. `/rrt poisons` and right-click menu → "Poison thresholds..." both open the window; Escape
     closes it; it drags.
  2. Rows show your best known rank (e.g. "Instant Poison III", not IV); untrained show "(not trained)".
  3. Type thresholds, `/reload`, reopen: values kept. Log an alt: it has its own (empty) values.
  4. Talk to the poison vendor: popup lists reagents, "for Nx <poison>" lines and cost; numbers
     make sense for your bags.
  5. Click Buy: items arrive; chat prints "bought ..." per item and "all poison reagents arrived".
  6. Talk to the vendor again: no popup (nothing needed).
  7. Close the vendor while the popup is up: popup disappears.
  8. A general goods vendor (vials only): no popup for poisons needing dust/essence.
  9. Set a threshold that costs more than you carry (or test on a poor alt): red cost, Okay only.
  10. The existing tracker display looks the same as before.
  11. Flash Powder row: shows your count; threshold buys Flash Powder itself at the poison vendor.

### 4. Wrap up
- [x] Review section below.
- [x] Handoff entry; branch `feat/poison-restock`, commit, pull request.

## Review — poison restock (2026-12-28)

**Shipped (uncommitted):** `/rrt poisons` window (Blizzard frame) with a threshold per row —
Flash Powder plus the five poison families at your best known rank. At a vendor that sells the
ingredients, a Yes/No popup lists items and cost; Buy purchases them and the chat reports what
arrived. Buying only; crafting stays manual.

**How it works:** `PoisonUI.lua` reads known ranks (`IsPlayerSpell` on craft spells), recipes
(`GetRecipeSchematic`, no window needed), bag counts and the vendor list, and hands them to
`Buy.Plan` (`Buy.lua`, pure, 19 tests) which returns the shopping list. 56/56 `make check`.

**Verified:** two in-game probes (API facts in the constraint table); unit tests, with two
deliberate code breaks caught; stubbed smoke-runs of the UI; Brian's in-game run (worked, looked good).

**Not verified / weak spots:**
- Not itemised from the in-game run: not-enough-gold popup, closing the vendor with the popup up,
  a vendor selling only some ingredients, a second character's separate thresholds.
- Limited-stock vendors never met in game (logic unit-tested only).
- The after-buy report waits a fixed 2 s; a slow server could show a false "short".
- If a vendor's item list never loads, that visit silently gets no popup.
- Vanish rank 2 (1857) as the Flash Powder unlock is assumed, not seen.
- Forever-only poisons (Atrophic, Numbing, Sebacious, Occult) not handled.

## Open (carried over)
- [ ] Verify non-rogue class data in game with `/rrt check` (mage, priest, druid, paladin, shaman, warlock).
- [ ] Hunter ammo: confirm whether Forever has an ammo slot (`INVSLOT_AMMO`); drop the entry if not.
- [ ] Weapon enchant IDs other than 323 (Instant Poison I) are unverified — unknown IDs show as "Buff".
