local addonName, ns = ...

-- Poison restock: WoW glue only (thresholds window, vendor popup, buying). The shopping-list
-- rules live in Buy.lua. Spec: docs/superpowers/specs/2026-12-28-poison-restock-design.md.
-- APIs used here were confirmed on Forever by spike/RRTPoisonProbe (see the constraint table in
-- 2026-11-19-reagent-tracker-design.md). Verified in game only.

local Data, Buy = ns.Data, ns.Buy
local charDB, isRogue

local POPUP_BUY, POPUP_NOGOLD = "REAGENTTRACKER_BUY_POISONS", "REAGENTTRACKER_POISONS_NOGOLD"
local REPORT_DELAY = 2
local GREY, RED, GREEN = "|cff888888", "|cffff5555", "|cff55ff55"

local function say(msg) print("|cff88ccffReagent Tracker:|r " .. msg) end
local function money(copper) return GetMoneyString(copper) end

---------------------------------------------------------------- recipes and counts

-- Known ranks' recipes, keyed by product item: { makes, reagents = { {itemID, count} } }.
local function knownRecipes()
  local recipes = {}
  for _, family in ipairs(Data.restock) do
    for _, rank in ipairs(family.ranks) do
      if family.direct and IsPlayerSpell(rank.spell) then
        recipes[rank.item] = { makes = 1, reagents = {} }
      elseif IsPlayerSpell(rank.spell) then
        local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, rank.spell, false)
        if ok and type(s) == "table" and s.reagentSlotSchematics then
          local reagents = {}
          for _, slot in ipairs(s.reagentSlotSchematics) do
            local first = slot.reagents and slot.reagents[1]
            if first and first.itemID then reagents[#reagents + 1] = { first.itemID, slot.quantityRequired or 1 } end
          end
          if #reagents > 0 then
            recipes[rank.item] = { makes = math.max(s.quantityMin or 1, 1), reagents = reagents }
          end
        end
      end
    end
  end
  return recipes
end

local function bestRank(family)
  for i = #family.ranks, 1, -1 do
    if IsPlayerSpell(family.ranks[i].spell) then return family.ranks[i] end
  end
end

-- Poisons show the rank's craft spell name ("Instant Poison III"); direct buys their own label
-- (Flash Powder's rank spell is Vanish).
local function rankName(family, rank)
  if family.direct then return family.label end
  return C_Spell.GetSpellName(rank.spell) or ("item " .. rank.item)
end

local function familyFor(key)
  for _, family in ipairs(Data.restock) do if family.key == key then return family end end
end

local function rankForItem(family, itemID)
  for _, rank in ipairs(family.ranks) do if rank.item == itemID then return rank end end
end

local function familyLabel(key)
  for _, family in ipairs(Data.restock) do if family.key == key then return family.label end end
  return key
end

-- Bag counts for every product and every reagent the recipes mention.
local function bagCounts(recipes)
  local counts = {}
  local function count(id) if counts[id] == nil then counts[id] = C_Item.GetItemCount(id) end end
  for _, family in ipairs(Data.restock) do
    for _, rank in ipairs(family.ranks) do count(rank.item) end
  end
  for _, recipe in pairs(recipes) do
    for _, r in ipairs(recipe.reagents) do count(r[1]) end
  end
  return counts
end

---------------------------------------------------------------- vendor

-- What the open vendor sells for gold. Returns nil when the item list hasn't loaded yet.
local function readVendor()
  local vendor = {}
  for i = 1, GetMerchantNumItems() do
    local id = GetMerchantItemID(i)
    local info = C_MerchantFrame.GetItemInfo(i)
    if not id or not info then return nil end
    if info.isPurchasable and not info.hasExtendedCost and not vendor[id] then
      vendor[id] = { index = i, price = info.price or 0, stackCount = math.max(info.stackCount or 1, 1),
        available = info.numAvailable or -1, name = info.name }
    end
  end
  return vendor
end

local function currentPlan()
  local recipes = knownRecipes()
  local vendor = readVendor()
  if not vendor then return nil end
  local counts = bagCounts(recipes)
  return Buy.Plan(Data.restock, charDB.thresholds, recipes, counts, vendor), vendor
end

local function itemName(itemID, vendor)
  return (vendor[itemID] and vendor[itemID].name) or C_Item.GetItemNameByID(itemID) or ("item " .. itemID)
end

local function planText(plan, vendor)
  local lines = { "Buy rogue supplies?", "" }
  for _, p in ipairs(plan.purchases) do
    lines[#lines + 1] = p.qty .. "x " .. itemName(p.itemID, vendor)
  end
  lines[#lines + 1] = ""
  for _, p in ipairs(plan.poisons) do
    local family = familyFor(p.key)
    local rank = rankForItem(family, p.itemID)
    local name = rankName(family, rank)
    if not p.direct then lines[#lines + 1] = "for " .. p.crafts .. "x " .. name end
    if p.crafts < p.wanted then
      lines[#lines + 1] = GREY .. name .. ": stock limited, wanted " .. p.wanted .. "|r"
    end
  end
  for _, s in ipairs(plan.skipped) do
    if s.reason == "stock" then lines[#lines + 1] = GREY .. familyLabel(s.key) .. ": vendor is out of stock|r" end
  end
  lines[#lines + 1] = ""
  local short = plan.totalCost > GetMoney()
  lines[#lines + 1] = "Cost: " .. (short and RED or "") .. money(plan.totalCost) .. (short and "|r" or "")
  if short then lines[#lines + 1] = RED .. "Not enough gold.|r" end
  return table.concat(lines, "\n"), short
end

---------------------------------------------------------------- buying

local function report(expected, before, vendor)
  local all = true
  for id, want in pairs(expected) do
    local got = C_Item.GetItemCount(id) - before[id]
    local name = itemName(id, vendor)
    if got >= want then say(GREEN .. "bought|r " .. got .. "x " .. name)
    else
      all = false
      say(RED .. "short|r " .. name .. ": wanted " .. want .. ", got " .. got .. " (bags full or vendor out?)")
    end
  end
  if all then say("everything arrived. Craft poisons in your Poisons window.") end
end

local function buyNow()
  if not (MerchantFrame and MerchantFrame:IsShown()) then say("vendor closed; nothing bought."); return end
  -- Re-plan at the moment of the click so bags/stock/gold are current.
  local plan, vendor = currentPlan()
  if not plan or #plan.purchases == 0 then say("nothing to buy any more."); return end
  if plan.totalCost > GetMoney() then say(RED .. "not enough gold|r; nothing bought."); return end
  local expected, before = {}, {}
  for _, p in ipairs(plan.purchases) do
    expected[p.itemID] = p.qty
    before[p.itemID] = C_Item.GetItemCount(p.itemID)
    local maxStack = math.max(GetMerchantItemMaxStack(p.index) or 1, 1)
    local left = p.qty
    while left > 0 do
      local n = math.min(left, maxStack)
      BuyMerchantItem(p.index, n)
      left = left - n
    end
  end
  -- Report what actually arrived, read back from the bags after the server has answered.
  C_Timer.After(REPORT_DELAY, function() report(expected, before, vendor) end)
end

StaticPopupDialogs[POPUP_BUY] = {
  text = "%s",
  button1 = "Buy",
  button2 = NO,
  OnAccept = buyNow,
  timeout = 0,
  whileDead = false,
  hideOnEscape = true,
  preferredIndex = 3,
}

StaticPopupDialogs[POPUP_NOGOLD] = {
  text = "%s",
  button1 = OKAY,
  timeout = 0,
  whileDead = false,
  hideOnEscape = true,
  preferredIndex = 3,
}

-- Once per vendor visit. The vendor's item list can arrive a moment after MERCHANT_SHOW, so an
-- unreadable list waits for MERCHANT_UPDATE instead of counting as "nothing to buy".
local visit = { open = false, offered = false }

local function offer()
  if not visit.open or visit.offered or not isRogue then return end
  local plan, vendor = currentPlan()
  if not plan then return end
  visit.offered = true
  if #plan.purchases == 0 then return end
  local text, short = planText(plan, vendor)
  StaticPopup_Show(short and POPUP_NOGOLD or POPUP_BUY, text)
end

---------------------------------------------------------------- thresholds window

local window
local ROW_HEIGHT, WIDTH = 28, 340

local function setTitle(frame, text)
  if frame.SetTitle then frame:SetTitle(text); return end
  local fs = frame.TitleText or (frame.TitleContainer and frame.TitleContainer.TitleText)
  if not fs then
    fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOP", frame, "TOP", 0, -5)
  end
  fs:SetText(text)
end

local function refreshWindow()
  if not window then return end
  for _, row in ipairs(window.rows) do
    local best = bestRank(row.family)
    if best then
      row.name:SetText(rankName(row.family, best))
      row.name:SetTextColor(1, 0.82, 0)
      row.have:SetText("have " .. C_Item.GetItemCount(best.item))
      row.box:SetAlpha(1)
    else
      row.name:SetText(row.family.label .. GREY .. " (not trained)|r")
      row.name:SetTextColor(0.5, 0.5, 0.5)
      row.have:SetText("")
      row.box:SetAlpha(0.5)
    end
    if not row.box:HasFocus() then row.box:SetText(tostring(charDB.thresholds[row.family.key] or 0)) end
  end
end

local function buildWindow()
  local f = CreateFrame("Frame", "ReagentTrackerPoisonFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(WIDTH, 70 + #Data.restock * ROW_HEIGHT + 30)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  setTitle(f, "Poison Thresholds")
  table.insert(UISpecialFrames, f:GetName())

  local header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  header:SetPoint("TOPLEFT", 16, -34)
  header:SetText("Keep at least this many (poisons: your best rank):")

  f.rows = {}
  for i, family in ipairs(Data.restock) do
    local y = -56 - (i - 1) * ROW_HEIGHT
    local row = { family = family }
    row.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 16, y)
    row.have = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.have:SetPoint("TOPRIGHT", -80, y - 2)
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(40, 20)
    box:SetPoint("TOPRIGHT", -24, y + 3)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetJustifyH("CENTER")
    box:SetScript("OnTextChanged", function(self, userInput)
      if userInput then charDB.thresholds[family.key] = tonumber(self:GetText()) or 0 end
    end)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEditFocusLost", function(self) self:SetText(tostring(charDB.thresholds[family.key] or 0)) end)
    row.box = box
    f.rows[i] = row
  end

  local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  footer:SetPoint("BOTTOMLEFT", 16, 14)
  footer:SetPoint("BOTTOMRIGHT", -16, 14)
  footer:SetJustifyH("LEFT")
  footer:SetText("0 = don't buy. Poison vendors will offer to buy the reagents.")

  f:SetScript("OnShow", refreshWindow)
  f:Hide()
  return f
end

function ns.OpenPoisonWindow()
  if not isRogue then say("poison thresholds are for rogues."); return end
  window = window or buildWindow()
  if window:IsShown() then window:Hide() else window:Show() end
end

---------------------------------------------------------------- events

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("SPELLS_CHANGED")
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= addonName then return end
    ReagentTrackerCharDB = ReagentTrackerCharDB or {}
    charDB = ReagentTrackerCharDB
    charDB.thresholds = charDB.thresholds or {}
    isRogue = select(2, UnitClass("player")) == "ROGUE"
  elseif event == "MERCHANT_SHOW" then
    visit.open, visit.offered = true, false
    offer()
  elseif event == "MERCHANT_UPDATE" then
    offer()
  elseif event == "MERCHANT_CLOSED" then
    visit.open = false
    StaticPopup_Hide(POPUP_BUY)
    StaticPopup_Hide(POPUP_NOGOLD)
  elseif window and window:IsShown() then
    refreshWindow()
  end
end)
