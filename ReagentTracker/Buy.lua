local _, ns = ...

-- Pure shopping-list logic for poison restock. No WoW globals.
-- Spec: docs/superpowers/specs/2026-12-28-poison-restock-design.md
--
-- Buy.Plan(families, thresholds, recipes, bagCounts, vendor) -> plan
--   families   Data.restock: { key, label, direct?, ranks = { {spell, item}, ... } }, ranks ascending.
--              direct = the item is bought as-is (Flash Powder), not crafted from reagents.
--   thresholds [familyKey] = n (missing or 0 = don't buy)
--   recipes    [productItemID] = { makes = n, reagents = { {itemID, count}, ... } }, KNOWN ranks only
--              (for a direct family any entry marks it known; its reagents are ignored)
--   bagCounts  [itemID] = n
--   vendor     [itemID] = { index, price, stackCount, available } (price is per stackCount items;
--              available -1 = unlimited)
--   plan       { purchases = { {itemID, qty, index, cost} } (vendor order), totalCost,
--                poisons = { {key, itemID, crafts, wanted, direct?} }, skipped = { {key, reason} } }
--              For a direct family crafts/wanted count items bought/needed.
--              reason: "norecipe" (no known rank) | "vendor" (a reagent not sold here) |
--                      "stock" (vendor stock covers no crafts)

local Buy = {}

local function bestKnown(family, recipes)
  for i = #family.ranks, 1, -1 do
    local item = family.ranks[i].item
    if recipes[item] then return item, recipes[item] end
  end
end

local function vendorSellsAll(recipe, vendor)
  for _, r in ipairs(recipe.reagents) do
    if not vendor[r[1]] then return false end
  end
  return true
end

-- Most crafts that limited vendor stock allows, given what earlier families already claimed.
-- Bag stock counts toward supply. Unlimited reagents impose no cap.
local function stockCap(recipe, crafts, required, bagCounts, vendor)
  for _, r in ipairs(recipe.reagents) do
    local id, count = r[1], r[2]
    local available = vendor[id].available
    if available and available >= 0 then
      local supply = available + (bagCounts[id] or 0) - (required[id] or 0)
      crafts = math.min(crafts, math.max(0, math.floor(supply / count)))
    end
  end
  return crafts
end

-- Direct buy: threshold minus bags of the item itself, capped by vendor stock.
local function planDirect(family, item, need, vendor, directQty, plan)
  local v = vendor[item]
  if not v then
    plan.skipped[#plan.skipped + 1] = { key = family.key, reason = "vendor" }
    return
  end
  local n = need
  if v.available and v.available >= 0 then n = math.min(n, v.available - (directQty[item] or 0)) end
  if n <= 0 then
    plan.skipped[#plan.skipped + 1] = { key = family.key, reason = "stock" }
    return
  end
  directQty[item] = (directQty[item] or 0) + n
  plan.poisons[#plan.poisons + 1] = { key = family.key, itemID = item, crafts = n, wanted = need, direct = true }
end

function Buy.Plan(families, thresholds, recipes, bagCounts, vendor)
  local plan = { purchases = {}, totalCost = 0, poisons = {}, skipped = {} }
  local required, directQty = {}, {}

  for _, family in ipairs(families) do
    local threshold = thresholds[family.key] or 0
    if threshold > 0 then
      local item, recipe = bestKnown(family, recipes)
      if not item then
        plan.skipped[#plan.skipped + 1] = { key = family.key, reason = "norecipe" }
      else
        local need = threshold - (bagCounts[item] or 0)
        if need > 0 and family.direct then
          planDirect(family, item, need, vendor, directQty, plan)
        elseif need > 0 then
          local wanted = math.ceil(need / recipe.makes)
          if not vendorSellsAll(recipe, vendor) then
            plan.skipped[#plan.skipped + 1] = { key = family.key, reason = "vendor" }
          else
            local crafts = stockCap(recipe, wanted, required, bagCounts, vendor)
            if crafts == 0 then
              plan.skipped[#plan.skipped + 1] = { key = family.key, reason = "stock" }
            else
              for _, r in ipairs(recipe.reagents) do
                required[r[1]] = (required[r[1]] or 0) + crafts * r[2]
              end
              plan.poisons[#plan.poisons + 1] = { key = family.key, itemID = item, crafts = crafts, wanted = wanted }
            end
          end
        end
      end
    end
  end

  -- Reagents: total needed minus bag stock. Direct buys: already net of bags.
  local buy = {}
  for id, total in pairs(required) do buy[id] = math.max(0, total - (bagCounts[id] or 0)) end
  for id, n in pairs(directQty) do buy[id] = (buy[id] or 0) + n end
  for id, qty in pairs(buy) do
    if qty > 0 then
      local v = vendor[id]
      local cost = math.ceil(qty * v.price / v.stackCount)
      plan.purchases[#plan.purchases + 1] = { itemID = id, qty = qty, index = v.index, cost = cost }
      plan.totalCost = plan.totalCost + cost
    end
  end
  table.sort(plan.purchases, function(a, b) return a.index < b.index end)

  return plan
end

ns.Buy = Buy
