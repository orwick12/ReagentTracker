local ns = load_addon("Data.lua")
local D = ns.Data

local CLASSES = { "ROGUE", "MAGE", "PRIEST", "DRUID", "PALADIN", "SHAMAN", "WARLOCK", "HUNTER", "WARRIOR" }

local function find(class, key)
  for _, e in ipairs(D.classes[class].entries) do if e.key == key then return e end end
end

local function contains(list, v)
  for _, x in ipairs(list or {}) do if x == v then return true end end
  return false
end

test("all nine classes present", function()
  for _, c in ipairs(CLASSES) do ok(D.classes[c], c .. " missing") end
end)

test("every entry has key, label, and a way to unlock", function()
  for _, c in ipairs(CLASSES) do
    for i, e in ipairs(D.classes[c].entries) do
      local where = c .. " entry " .. i
      ok(type(e.key) == "string", where .. " key")
      ok(type(e.label) == "string", where .. " label")
      if e.kind ~= "weapon" then
        local ways = (e.spells and 1 or 0) + (e.level and 1 or 0) + (e.tiers and 1 or 0) + (e.kind == "ammo" and 1 or 0)
        eq(ways, 1, where .. " (" .. e.key .. ") unlock ways")
      end
    end
  end
end)

test("every class starts with MH and OH weapon entries", function()
  for _, c in ipairs(CLASSES) do
    local e = D.classes[c].entries
    eq({ e[1].key, e[1].kind, e[1].slot, e[1].label }, { "weapon_mh", "weapon", "mh", "MH" }, c)
    eq({ e[2].key, e[2].kind, e[2].slot, e[2].label }, { "weapon_oh", "weapon", "oh", "OH" }, c)
  end
end)

test("keys are unique within a class", function()
  for _, c in ipairs(CLASSES) do
    local seen = {}
    for _, e in ipairs(D.classes[c].entries) do
      ok(not seen[e.key], c .. " duplicate key " .. e.key)
      seen[e.key] = true
    end
  end
end)

test("item entries have at least one item id", function()
  for _, c in ipairs(CLASSES) do
    for _, e in ipairs(D.classes[c].entries) do
      if e.kind ~= "weapon" and e.kind ~= "ammo" and not e.tiers then
        ok(type(e.items) == "table" and #e.items > 0, c .. " " .. e.key .. " items")
      end
      if e.tiers then
        for i, t in ipairs(e.tiers) do
          ok(#t.items > 0 and #t.spells > 0 and type(t.label) == "string", c .. " " .. e.key .. " tier " .. i)
        end
      end
    end
  end
end)

test("verified rogue data", function()
  local fp = find("ROGUE", "flash_powder")
  eq(fp.items, { 5140 })
  ok(contains(fp.spells, 1856), "Vanish 1856")
  local ip = find("ROGUE", "instant_poison")
  eq(ip.level, 20); ok(contains(ip.items, 6947), "6947")
  local cp = find("ROGUE", "crippling_poison")
  eq(cp.level, 20); ok(contains(cp.items, 3775), "3775")
  eq(D.enchantNames[323], "Instant Poison")
end)

test("warrior has only weapon entries", function()
  eq(#D.classes.WARRIOR.entries, 2)
end)

test("weapon lines default on for rogue and shaman only", function()
  eq(D.weaponDefaultOn, { ROGUE = true, SHAMAN = true })
end)

test("spec values spot-check", function()
  eq(find("ROGUE", "deadly_poison").level, 30)
  eq(find("ROGUE", "wound_poison").level, 32)
  eq(find("ROGUE", "mind_numbing_poison").level, 24)
  eq(find("WARLOCK", "soul_shard").low, 3)
  eq(find("HUNTER", "ammo").low, 200)
  eq(find("HUNTER", "ammo").kind, "ammo")
  eq(find("SHAMAN", "earth_totem").low, 0)
  eq(find("DRUID", "rebirth_seed").tiers[2].label, "Stranglethorn Seed")
  eq(find("DRUID", "rebirth_seed").low, 2)
  eq(find("PALADIN", "symbol_of_kings").low, 20)
  eq(find("MAGE", "rune_of_teleportation").low, 2)
end)

test("poison families: confirmed craft spell -> product IDs, ascending rank", function()
  local byKey = {}
  for _, f in ipairs(D.poisonFamilies) do byKey[f.key] = f end
  local function pairsOf(key)
    local out = {}
    for _, r in ipairs(byKey[key].ranks) do out[#out + 1] = { r.spell, r.item } end
    return out
  end
  -- Confirmed in game 2026-12-28 (probe round 2, GetRecipeSchematic outputItemID).
  eq(pairsOf("instant_poison"), { { 8681, 6947 }, { 8687, 6949 }, { 8691, 6950 }, { 11341, 8926 }, { 11342, 8927 }, { 11343, 8928 } })
  eq(pairsOf("crippling_poison"), { { 3420, 3775 }, { 3421, 3776 } })
  eq(pairsOf("mind_numbing_poison"), { { 5763, 5237 }, { 8694, 6951 }, { 11400, 9186 } })
  eq(pairsOf("deadly_poison"), { { 2835, 2892 }, { 2837, 2893 }, { 11357, 8984 }, { 11358, 8985 }, { 25347, 20844 } })
  eq(pairsOf("wound_poison"), { { 13220, 10918 }, { 13228, 10920 }, { 13229, 10921 }, { 13230, 10922 } })
  eq(#D.poisonFamilies, 5)
end)

test("rogue poison entries count exactly the family's products", function()
  for _, f in ipairs(D.poisonFamilies) do
    local items = {}
    for _, r in ipairs(f.ranks) do items[#items + 1] = r.item end
    local e = find("ROGUE", f.key)
    ok(e, f.key .. " has no rogue entry")
    eq(e.items, items, f.key)
    eq(e.label, f.label, f.key .. " label")
  end
end)

test("restock list: Flash Powder (direct, Vanish ranks) then the poison families", function()
  local fp = D.restock[1]
  eq({ fp.key, fp.label, fp.direct }, { "flash_powder", "Flash Powder", true })
  eq(fp.ranks, { { spell = 1856, item = 5140 }, { spell = 1857, item = 5140 } })
  for i, f in ipairs(D.poisonFamilies) do ok(D.restock[i + 1] == f, "poison family " .. f.key) end
  eq(#D.restock, #D.poisonFamilies + 1)
end)
