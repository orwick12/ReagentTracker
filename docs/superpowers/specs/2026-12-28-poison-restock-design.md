# Poison restock — design

Date: 2026-12-28. Status: approved 2026-12-28; recipe source revised after probe 1 (see Decisions).

## Goal

A rogue sets a minimum number of each poison to carry. At a vendor that sells a poison's
ingredients, the addon asks whether to buy them and, on Yes, buys enough ingredients to craft the
poisons up to those thresholds. **The addon buys only; it never crafts.** The player crafts in the
Poisons window.

## Decisions (from the brainstorm)

| Question | Decision |
|---|---|
| Crafting | Out of scope. Buy ingredients only. |
| Which rank | Highest rank the character knows (`IsPlayerSpell`). Never buy for a lower rank when a higher one is known. |
| Lower ranks in bags | Do **not** count toward the threshold. Only the best rank counts. |
| Ingredients already in bags | Subtracted from the purchase. |
| Shared ingredients (vials) | Summed across poisons, then bag stock subtracted once. |
| Vendor sells some ingredients only | Poison is skipped at that vendor (complete recipes only). |
| Where thresholds are set | Standalone Blizzard-style window, any time: `/rrt poisons` or right-click menu "Poison thresholds…". |
| Recipe source | ~~Learned from the Poisons window~~ — changed 2026-12-28 after probe 1 (window not readable): known ranks via `IsPlayerSpell(craftSpellID)`; reagents and product from `C_TradeSkillUI.GetRecipeSchematic(craftSpellID, false)` — probe 2 confirmed both work with no window open. |
| Confirmation | Standard WoW Yes/No popup listing items and total cost, once per vendor visit. |
| Flash Powder | Added 2026-12-28 at Brian's request: a **direct** row (`Data.restock`, `direct = true`) bought as-is up to its threshold, offered once Vanish 1856/1857 is known. |
| Not enough gold | Popup shows cost in red with a "not enough gold" note and only an Okay button (built as a separate popup instead of disabling Yes — avoids a button API unverified on Forever). No partial orders. |

## Step 0 — in-game probe (gates the build)

Throwaway addon under `spike/`, run once at a poison vendor with the Poisons window open. It must
establish, and its results go into the constraint table of
`2026-11-19-reagent-tracker-design.md`:

1. Trade-skill API on Forever: classic (`GetNumTradeSkills`, `GetTradeSkillInfo`,
   `GetTradeSkillItemLink`, `GetTradeSkillNumMade`, `GetTradeSkillReagentInfo`/`…ReagentItemLink`)
   or modern `C_TradeSkillUI`. Which event fires on open/update. Whether the window can be
   identified as Poisons.
2. Merchant API: `GetMerchantNumItems`, `GetMerchantItemID`, price / batch quantity /
   `numAvailable` (via `GetMerchantItemInfo` or `C_MerchantFrame.GetItemInfo`),
   `GetMerchantItemMaxStack`.
3. `BuyMerchantItem(index, qty)` succeeds when called from a StaticPopup `OnAccept` (a click).
4. Templates exist: `ButtonFrameTemplate` or `BasicFrameTemplateWithInset`, `InputBoxTemplate`,
   `StaticPopupDialogs`, `GetCoinTextureString`.

If (1) is not readable, approach A fails and we return to design (fallback was a hand-written
recipe table). If (3) fails, the feature cannot ship as designed.

## Components

### `Data.lua` (pure)

`Data.poisonFamilies`: ordered list `{ key, label, ranks = { { spell = craftSpellID, item = productItemID }, … } }`,
ranks ascending. IDs confirmed in game (constraint table). The rogue entries' `items` lists are
derived from these so there is one source.

### `Buy.lua` (pure, unit-tested)

`Buy.Plan(families, thresholds, recipes, bagCounts, vendor)` returns
`{ purchases = { {itemID, qty, index, cost} … }, totalCost, poisons = { {key, itemID, crafts} … },
skipped = { {key, reason} … } }`.

Inputs:
- `thresholds[familyKey]` → integer ≥ 0.
- `recipes[itemID]` → `{ makes = n, reagents = { {itemID, count} … } }`, only for **known** ranks
  (built in game from `IsPlayerSpell` + `GetRecipeSchematic`).
- `bagCounts[itemID]` → integer.
- `vendor[itemID]` → `{ index, price, stackCount, available }` (`price` is for `stackCount` items;
  `available` = -1 for unlimited).

Rules:
1. Best rank = highest item in the family's list with an entry in `recipes`. None → skipped
   (`norecipe`).
2. `need = max(0, threshold − bagCounts[best])`. 0 → nothing for this family.
3. `crafts = ceil(need / makes)`.
4. If the vendor lacks any reagent → skipped (`vendor`).
5. Sum reagent needs across families; subtract `bagCounts` per reagent (floor 0).
6. Buy the exact quantity (probe 1: `BuyMerchantItem` quantity is in items, not bundles);
   estimated cost = `ceil(qty × price / stackCount)` (1 vial at 18c/5 cost 4c in game).
7. Limited stock: if `available` cannot cover a family's reagents, reduce that family's crafts to
   what stock covers (0 → skipped `stock`). Applied before summing, in family order.

### `PoisonUI.lua` (WoW glue, verified in game only)

- **Recipes:** for each family rank, `IsPlayerSpell(spell)`; for known ranks,
  `GetRecipeSchematic(spell, false)` → `{makes, reagents}`. Built fresh when needed (vendor open,
  window open); nothing about recipes is saved.
- **Vendor:** on `MERCHANT_SHOW`, build the vendor table, bag counts, and call `Buy.Plan`. Empty
  plan → nothing. Otherwise show `StaticPopupDialogs.REAGENTTRACKER_BUY` with the item list and
  coin string; disable Yes and color the cost red if `totalCost > GetMoney()`. Hide on
  `MERCHANT_CLOSED`. Once per visit.
- **Buying:** on Accept, call `BuyMerchantItem(index, n)` per purchase, chunked by
  `GetMerchantItemMaxStack`. Record expected counts; on the next `BAG_UPDATE_DELAYED` (or after a
  short timeout) re-read bag counts and print what actually arrived and any shortfall.
- **Settings window:** Blizzard-template frame, movable, in `UISpecialFrames` (Escape closes).
  One row per family: best known rank name, current count of that rank, numeric edit box for the
  threshold (0 = off). Families with no known rank are greyed with "not trained". Rogue only. Opened by `/rrt poisons` and a menu button in `Core.lua`.

### Saved variables

New `## SavedVariablesPerCharacter: ReagentTrackerCharDB` → `{ thresholds = { [familyKey] = n } }`.

## Testing

- `tests/` for `Buy.Plan`: best-rank selection; lower ranks ignored; threshold 0; bag
  subtraction; shared reagents summed; incomplete vendor skipped; per-item cost estimate; limited
  stock; `makes > 1`; no recipes; nothing needed → empty plan.
- `make check` must pass.
- In game only: recipe lookup, settings window, popup, gold check, buying, after-purchase report.

## Out of scope

Crafting; Blinding Powder (its Fadeleaf isn't vendor-sold); other classes; buying without a prompt; Forever-only poisons
(Atrophic, Numbing, Sebacious, Occult) — easy to add later as more families.
