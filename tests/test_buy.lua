local ns = load_addon("Data.lua", "Buy.lua")
local B = ns.Buy

-- Small fixed families so the tests don't depend on real data.
-- ip = instant-like (3 ranks), cp = crippling-like (1 rank).
local FAMILIES = {
  { key = "ip", label = "IP", ranks = { { spell = 1, item = 101 }, { spell = 2, item = 102 }, { spell = 3, item = 103 } } },
  { key = "cp", label = "CP", ranks = { { spell = 4, item = 201 } } },
}
local DUST, DUST2, ESS, VIAL, LVIAL = 900, 901, 902, 910, 911

local RECIPES = {
  [101] = { makes = 1, reagents = { { DUST, 1 }, { VIAL, 1 } } },
  [102] = { makes = 1, reagents = { { DUST, 3 }, { LVIAL, 1 } } },
  [103] = { makes = 1, reagents = { { DUST2, 1 }, { LVIAL, 1 } } },
  [201] = { makes = 1, reagents = { { ESS, 1 }, { VIAL, 1 } } },
}

local function vendorAll(over)
  local v = {
    [DUST] = { index = 1, price = 18, stackCount = 1, available = -1 },
    [DUST2] = { index = 2, price = 90, stackCount = 1, available = -1 },
    [ESS] = { index = 3, price = 45, stackCount = 1, available = -1 },
    [VIAL] = { index = 4, price = 18, stackCount = 5, available = -1 },
    [LVIAL] = { index = 5, price = 180, stackCount = 5, available = -1 },
  }
  for k, val in pairs(over or {}) do v[k] = val end
  return v
end

local function only(tbl, keys)
  local out = {}
  for _, k in ipairs(keys) do out[k] = tbl[k] end
  return out
end

local function qty(plan)
  local q = {}
  for _, p in ipairs(plan.purchases) do q[p.itemID] = p.qty end
  return q
end

local function skipped(plan)
  local s = {}
  for _, x in ipairs(plan.skipped) do s[x.key] = x.reason end
  return s
end

test("buy: best known rank only; lower ranks in bags don't count", function()
  local plan = B.Plan(FAMILIES, { ip = 20 }, RECIPES, { [101] = 10, [102] = 10, [103] = 5 }, vendorAll())
  eq(plan.poisons, { { key = "ip", itemID = 103, crafts = 15, wanted = 15 } })
  eq(qty(plan), { [DUST2] = 15, [LVIAL] = 15 })
end)

test("buy: best rank is the highest KNOWN rank, not the highest existing", function()
  local known = only(RECIPES, { 101, 102 })
  local plan = B.Plan(FAMILIES, { ip = 4 }, known, {}, vendorAll())
  eq(plan.poisons[1].itemID, 102)
  eq(qty(plan), { [DUST] = 12, [LVIAL] = 4 })
end)

test("buy: threshold 0 or unset buys nothing and reports nothing", function()
  local plan = B.Plan(FAMILIES, { ip = 0 }, RECIPES, {}, vendorAll())
  eq(plan.purchases, {}); eq(plan.poisons, {}); eq(plan.skipped, {}); eq(plan.totalCost, 0)
end)

test("buy: already at threshold buys nothing", function()
  local plan = B.Plan(FAMILIES, { ip = 5 }, RECIPES, { [103] = 7 }, vendorAll())
  eq(plan.purchases, {}); eq(plan.poisons, {})
end)

test("buy: no known rank is skipped as norecipe", function()
  local plan = B.Plan(FAMILIES, { ip = 5, cp = 5 }, only(RECIPES, { 103 }), {}, vendorAll())
  eq(skipped(plan), { cp = "norecipe" })
end)

test("buy: reagents already in bags are subtracted", function()
  local plan = B.Plan(FAMILIES, { ip = 10 }, RECIPES, { [DUST2] = 4, [LVIAL] = 20 }, vendorAll())
  eq(qty(plan), { [DUST2] = 6 })
end)

test("buy: shared reagents are summed across families, bag stock subtracted once", function()
  local recipes = only(RECIPES, { 101, 201 })
  local plan = B.Plan(FAMILIES, { ip = 5, cp = 3 }, recipes, { [VIAL] = 2 }, vendorAll())
  eq(qty(plan), { [DUST] = 5, [ESS] = 3, [VIAL] = 6 })
end)

test("buy: a family is skipped when the vendor lacks any of its reagents", function()
  local v = vendorAll(); v[DUST2] = nil
  local plan = B.Plan(FAMILIES, { ip = 5, cp = 2 }, RECIPES, {}, v)
  eq(skipped(plan), { ip = "vendor" })
  eq(qty(plan), { [ESS] = 2, [VIAL] = 2 })
end)

test("buy: makes > 1 rounds crafts up", function()
  local recipes = { [201] = { makes = 3, reagents = { { ESS, 2 }, { VIAL, 1 } } } }
  local plan = B.Plan(FAMILIES, { cp = 7 }, recipes, {}, vendorAll())
  eq(plan.poisons, { { key = "cp", itemID = 201, crafts = 3, wanted = 3 } })
  eq(qty(plan), { [ESS] = 6, [VIAL] = 3 })
end)

test("buy: limited stock reduces crafts to what stock (plus bags) covers", function()
  local v = vendorAll({ [DUST2] = { index = 2, price = 90, stackCount = 1, available = 4 } })
  local plan = B.Plan(FAMILIES, { ip = 10 }, RECIPES, { [DUST2] = 1 }, v)
  eq(plan.poisons, { { key = "ip", itemID = 103, crafts = 5, wanted = 10 } })
  eq(qty(plan), { [DUST2] = 4, [LVIAL] = 5 })
end)

test("buy: limited stock is shared in family order", function()
  local v = vendorAll({ [VIAL] = { index = 4, price = 18, stackCount = 5, available = 3 } })
  local recipes = only(RECIPES, { 101, 201 })
  local plan = B.Plan(FAMILIES, { ip = 2, cp = 5 }, recipes, {}, v)
  eq(plan.poisons, { { key = "ip", itemID = 101, crafts = 2, wanted = 2 },
    { key = "cp", itemID = 201, crafts = 1, wanted = 5 } })
  eq(qty(plan)[VIAL], 3)
end)

test("buy: stock that covers nothing skips the family as stock", function()
  local v = vendorAll({ [ESS] = { index = 3, price = 45, stackCount = 1, available = 0 } })
  local plan = B.Plan(FAMILIES, { cp = 5 }, RECIPES, {}, v)
  eq(skipped(plan), { cp = "stock" }); eq(plan.purchases, {})
end)

test("buy: per-item cost rounds up and purchases are in vendor order", function()
  -- 1 Empty Vial at 18c per 5 cost 4c in game (probe round 1).
  local recipes = { [201] = { makes = 1, reagents = { { ESS, 1 }, { VIAL, 1 } } } }
  local plan = B.Plan(FAMILIES, { cp = 1 }, recipes, {}, vendorAll())
  eq(plan.purchases, { { itemID = ESS, qty = 1, index = 3, cost = 45 }, { itemID = VIAL, qty = 1, index = 4, cost = 4 } })
  eq(plan.totalCost, 49)
end)

test("buy: nothing needed anywhere gives an empty plan", function()
  local plan = B.Plan(FAMILIES, {}, RECIPES, {}, vendorAll())
  eq(plan, { purchases = {}, totalCost = 0, poisons = {}, skipped = {} })
end)

-- Direct buys (Flash Powder): bought as-is, no recipe. Known = a rank's spell is known (Vanish).
local FP = 5140
local DIRECT = { { key = "fp", label = "Flash Powder", direct = true, ranks = { { spell = 1856, item = FP } } } }
local DIRECT_KNOWN = { [FP] = { makes = 1, reagents = {} } }
local function fpVendor(available)
  return { [FP] = { index = 7, price = 23, stackCount = 1, available = available or -1 } }
end

test("buy direct: buys threshold minus bags of the item itself", function()
  local plan = B.Plan(DIRECT, { fp = 20 }, DIRECT_KNOWN, { [FP] = 8 }, fpVendor())
  eq(plan.purchases, { { itemID = FP, qty = 12, index = 7, cost = 276 } })
  eq(plan.poisons, { { key = "fp", itemID = FP, crafts = 12, wanted = 12, direct = true } })
end)

test("buy direct: unknown (no Vanish) is norecipe; not sold is vendor; stock caps", function()
  eq(skipped(B.Plan(DIRECT, { fp = 20 }, {}, {}, fpVendor())), { fp = "norecipe" })
  eq(skipped(B.Plan(DIRECT, { fp = 20 }, DIRECT_KNOWN, {}, {})), { fp = "vendor" })
  eq(qty(B.Plan(DIRECT, { fp = 20 }, DIRECT_KNOWN, {}, fpVendor(5))), { [FP] = 5 })
  eq(skipped(B.Plan(DIRECT, { fp = 20 }, DIRECT_KNOWN, {}, fpVendor(0))), { fp = "stock" })
end)

test("buy direct: mixes with poisons in one plan", function()
  local fams = { DIRECT[1], FAMILIES[2] }
  local recipes = { [FP] = DIRECT_KNOWN[FP], [201] = RECIPES[201] }
  local v = vendorAll(); v[FP] = fpVendor()[FP]
  local plan = B.Plan(fams, { fp = 10, cp = 2 }, recipes, { [FP] = 10 }, v)
  eq(qty(plan), { [ESS] = 2, [VIAL] = 2 })
end)
