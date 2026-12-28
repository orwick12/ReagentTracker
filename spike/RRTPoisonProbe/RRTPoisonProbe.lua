-- THROWAWAY PROBE for the poison restock feature, round 2
-- (docs/superpowers/specs/2026-12-28-poison-restock-design.md). Round 1 results are recorded in
-- the constraint table of 2026-11-19-reagent-tracker-design.md: merchant + buy work; classic
-- trade-skill API is missing; C_TradeSkillUI returned nothing with the window closed.
-- Round 2 answers:
--   1. Does IsPlayerSpell tell trained poison ranks from UNtrained ones?
--   2. Does C_TradeSkillUI.GetRecipeSchematic(craftSpellID) give reagents + output with no window open?
--   3. What do the craft spells' tooltips say (fallback reagent source)?
--   4. With the Poisons window open (and no vendor), what events fire and does C_TradeSkillUI fill?
-- Every API goes through pcall + describe(), so missing / erroring / secret values are recorded.
--
-- Usage:
--   /rrtp        dump (do once with no windows open, once with the Poisons window open)
--   /rrtp watch  record every event name for 20 seconds — open the Poisons window meanwhile
--   /rrtp clear  forget saved runs
-- Then /reload; output goes to WTF\Account\<account>\SavedVariables\RRTPoisonProbe.lua.

RRTPoisonProbeDB = RRTPoisonProbeDB or {}

local out
local function add(line) out[#out + 1] = line end
local function say(msg) print("|cff88ccff[RRTP2]|r " .. msg) end

local isSecret = issecretvalue or function() return false end

local function describe(v, depth)
  depth = depth or 0
  local ok, secret = pcall(isSecret, v)
  if ok and secret then return "<SECRET>" end
  if type(v) == "table" then
    if depth > 4 then return "{...}" end
    local parts = {}
    for k, val in pairs(v) do
      if type(val) ~= "function" and type(val) ~= "userdata" then
        parts[#parts + 1] = tostring(k) .. "=" .. describe(val, depth + 1)
      end
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
  end
  local ok2, s = pcall(tostring, v)
  return ok2 and s or "<tostring failed>"
end

local function pack(...) return { n = select("#", ...), ... } end

local function g(path)
  local cur = _G
  for part in path:gmatch("[^%.]+") do
    if type(cur) ~= "table" then return nil end
    cur = cur[part]
  end
  return cur
end

local function call(path, ...)
  local fn = g(path)
  local args = {}
  for i = 1, select("#", ...) do args[i] = describe((select(i, ...))) end
  local label = path .. "(" .. table.concat(args, ",") .. ")"
  if type(fn) ~= "function" then add(label .. " -> MISSING"); return nil end
  local res = pack(pcall(fn, ...))
  if not res[1] then add(label .. " -> ERROR " .. tostring(res[2])); return nil end
  local parts = {}
  for i = 2, res.n do parts[#parts + 1] = describe(res[i]) end
  add(label .. " -> " .. (#parts > 0 and table.concat(parts, " | ") or "(no returns)"))
  local r = { n = res.n - 1 }
  for i = 2, res.n do r[i - 1] = res[i] end
  return r
end

local function stripCodes(s)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " "))
end

-- Original-Classic craft spell IDs, ascending rank. Unverified on Forever: the dump prints each
-- name so a wrong ID is visible.
local CRAFT_SPELLS = {
  { "Instant", { 8681, 8687, 8691, 11341, 11342, 11343 } },
  { "Crippling", { 3420, 3421 } },
  { "Mind-numbing", { 5763, 8694, 11400 } },
  { "Deadly", { 2835, 2837, 11357, 11358, 25347 } },
  { "Wound", { 13220, 13228, 13229, 13230 } },
}

---------------------------------------------------------------- 1-3. per craft spell

local function probeCraftSpells()
  add("== CRAFT SPELLS: known / schematic / tooltip")
  local known, schem = 0, 0
  for _, fam in ipairs(CRAFT_SPELLS) do
    for rank, id in ipairs(fam[2]) do
      add("-- " .. fam[1] .. " rank " .. rank .. " spell " .. id)
      local name = call("C_Spell.GetSpellName", id)
      local k = call("IsPlayerSpell", id)
      call("C_SpellBook.IsSpellKnown", id)
      if k and k[1] == true then known = known + 1 end
      local s = call("C_TradeSkillUI.GetRecipeSchematic", id, false)
      local sch = s and s[1]
      if type(sch) == "table" and not isSecret(sch) then
        local reagents = {}
        for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
          local first = slot.reagents and slot.reagents[1]
          reagents[#reagents + 1] = describe(first and first.itemID) .. "x" .. describe(slot.quantityRequired)
        end
        if #reagents > 0 or sch.outputItemID then schem = schem + 1 end
        add("   schematic: output=" .. describe(sch.outputItemID) .. " qty=" .. describe(sch.quantityMin)
          .. "-" .. describe(sch.quantityMax) .. " reagents=" .. table.concat(reagents, ", "))
      end
      call("C_TradeSkillUI.GetRecipeOutputItemData", id)
      local tip = g("C_TooltipInfo.GetSpellByID")
      if type(tip) == "function" then
        local ok, data = pcall(tip, id)
        if ok and type(data) == "table" and type(data.lines) == "table" then
          for _, tl in ipairs(data.lines) do
            if type(tl.leftText) == "string" and not isSecret(tl.leftText) then
              add("   tooltip: " .. stripCodes(tl.leftText))
            end
          end
        else
          add("   tooltip: " .. (ok and "no lines" or ("ERROR " .. tostring(data))))
        end
      end
    end
  end
  return known, schem
end

---------------------------------------------------------------- 4. window

local function probeWindow()
  add("== WINDOW STATE")
  for _, f in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame", "MerchantFrame" }) do
    local frame = _G[f]
    local ok, shown = pcall(function() return frame and frame:IsShown() end)
    add(f .. ": " .. (frame and ("exists, shown=" .. describe(ok and shown)) or "nil"))
  end
  call("C_AddOns.IsAddOnLoaded", "Blizzard_Professions")
  call("C_AddOns.IsAddOnLoaded", "Blizzard_TradeSkillUI")
  call("C_TradeSkillUI.IsTradeSkillReady")
  call("C_TradeSkillUI.GetBaseProfessionInfo")
  call("C_TradeSkillUI.GetChildProfessionInfo")
  call("C_TradeSkillUI.GetTradeSkillLine")
  local ids = call("C_TradeSkillUI.GetAllRecipeIDs")
  local list = ids and ids[1]
  if type(list) == "table" and not isSecret(list) then
    for i = 1, math.min(#list, 40) do
      call("C_TradeSkillUI.GetRecipeInfo", list[i])
    end
  end
end

---------------------------------------------------------------- dump

local function finish(label)
  RRTPoisonProbeDB.runs = RRTPoisonProbeDB.runs or {}
  table.insert(RRTPoisonProbeDB.runs, out)
  say(label .. ": saved run #" .. #RRTPoisonProbeDB.runs .. " (" .. #out .. " lines). /reload to write it to disk.")
end

local function dump(reason)
  out = {}
  add("== RRT POISON PROBE 2 " .. date("%Y-%m-%d %H:%M:%S") .. " (" .. reason .. ")")
  call("GetBuildInfo")
  call("UnitLevel", "player")
  local known, schem = "error", "error"
  local ok, err = pcall(function() known, schem = probeCraftSpells() end)
  if not ok then add("SECTION craft ERROR " .. tostring(err)) end
  ok, err = pcall(probeWindow)
  if not ok then add("SECTION window ERROR " .. tostring(err)) end
  say("known ranks=" .. describe(known) .. " schematics with data=" .. describe(schem))
  finish(reason)
end

---------------------------------------------------------------- events

local frame = CreateFrame("Frame")
local watching = false
local EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
  "TRADE_SKILL_CLOSE" }
for _, e in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, e) end

frame:SetScript("OnEvent", function(_, event)
  if watching then
    RRTPoisonProbeDB.watch = RRTPoisonProbeDB.watch or {}
    RRTPoisonProbeDB.watch[event] = (RRTPoisonProbeDB.watch[event] or 0) + 1
  end
  RRTPoisonProbeDB.eventsSeen2 = RRTPoisonProbeDB.eventsSeen2 or {}
  RRTPoisonProbeDB.eventsSeen2[event] = (RRTPoisonProbeDB.eventsSeen2[event] or 0) + 1
end)

local function watch()
  local ok, err = pcall(frame.RegisterAllEvents, frame)
  if not ok then say("RegisterAllEvents failed: " .. tostring(err)); return end
  RRTPoisonProbeDB.watch = {}
  watching = true
  say("recording every event for 20s — open the Poisons window now")
  C_Timer.After(20, function()
    watching = false
    frame:UnregisterAllEvents()
    for _, e in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, e) end
    local n = 0
    for _ in pairs(RRTPoisonProbeDB.watch) do n = n + 1 end
    say("watch done: " .. n .. " distinct events. Now type /rrtp with the Poisons window still open.")
  end)
end

SLASH_RRTPOISONPROBE1 = "/rrtp"
SlashCmdList.RRTPOISONPROBE = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "watch" then watch()
  elseif msg == "clear" then RRTPoisonProbeDB = {}; say("cleared")
  else dump("manual") end
end
