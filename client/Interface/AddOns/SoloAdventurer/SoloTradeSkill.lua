-- Solo Adventurer: a tidier profession window.
--  - Expansions: recipes are grouped under Northrend, Outland and Azeroth headers (ReforgeRecipes.lua says which;
--    not listed means Azeroth), each holding the profession's usual headers, indented. Every header opens and
--    closes on its own and remembers it.
--  - "Dungeon Forged" and "Reforged": recipes that rework a piece of gear (any recipe that takes a weapon or armor
--    piece as a reagent, listed in ReforgeRecipes.lua; Reforged / Retooled / Restrung by name) are pulled out of
--    their usual headers into these two, at the end of their expansion and closed by default: Dungeon Forged when
--    the piece is a drop, Reforged when a profession makes it.
--  - Categories: Enchanting recipes sit under their slot (Weapon, Bracers, Ring...) or type (Research, Shatter,
--    Oils, Rods...), Alchemy's element transmutes under Elemental Transmutation (SoloAdventurerRecipeCategory in
--    ReforgeRecipes.lua); SoloAdventurerCategoryOrder orders them among the profession's own headers.
--  - "Skill-ups" checkbox: hide grey recipes that can no longer raise the skill.
--  - Click a reagent of the selected recipe to jump to the recipe that makes it (headers open as needed; shift /
--    ctrl clicks still link / dress up). Made by another profession: the tooltip and a chat line name it, from
--    what that profession's window showed the last time it was open.
-- Works by remapping the trade skill list indexes the Blizzard UI asks for, so the stock window draws it. The real
-- headers are kept open (a closed one hides its recipes from the list) and only the virtual ones are shown.

SoloAdventurerSettings = SoloAdventurerSettings or {}

local EXPANSIONS = {   -- newest first, like the stock list puts the highest skill first
    { id = 2, title = "Northrend" },
    { id = 1, title = "Outland" },
    { id = 0, title = "Azeroth" },
}
local GROUPS = {       -- after the usual headers of an expansion
    { key = "dungeon", title = "Dungeon Forged" },
    { key = "reforged", title = "Reforged" },
}
local SUB_INDENT = "   "
local OTHER = "Other"  -- recipes listed before the profession's first header

local Real = {}
for _, name in ipairs({ "GetNumTradeSkills", "GetTradeSkillInfo", "GetFirstTradeSkill", "GetTradeSkillSelectionIndex",
    "SelectTradeSkill", "ExpandTradeSkillSubClass", "CollapseTradeSkillSubClass", "GetTradeSkillIcon",
    "GetTradeSkillItemLink", "GetTradeSkillRecipeLink", "GetTradeSkillNumMade", "GetTradeSkillNumReagents",
    "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink", "GetTradeSkillTools", "GetTradeSkillCooldown",
    "GetTradeSkillDescription", "DoTradeSkill" }) do
    Real[name] = _G[name]
end

local map = {}          -- shown index -> real index, or a virtual header { key, title }
local shown = {}        -- real index -> shown index
local headerKeys = {}   -- every virtual header key of the last build, for "expand / collapse all"
local builtFor = {}     -- profession and real list size the map was built from
local ownerExp = {}     -- real index -> key of the expansion header holding it (open or not)
local ownerSection = {} -- real index -> section holding it (nil: hidden by the Skill-ups filter)

local function Settings()
    return SoloAdventurerSettings
end

-- open/closed per virtual header key; groups start closed, everything else open
local function IsOpen(key, closedByDefault)
    local state = Settings().headerOpen and Settings().headerOpen[key]
    if state == nil then
        return not closedByDefault
    end
    return state
end

local function SetOpen(key, open)
    Settings().headerOpen = Settings().headerOpen or {}
    Settings().headerOpen[key] = open and true or false
end

-------------------------------------------------------------------------------
-- Building the shown list
-------------------------------------------------------------------------------
-- By name only: looking the reagents up (GetItemInfo) would send the server a query for every uncached item on
-- every list refresh, which floods and can crash the client while its item cache is empty.
local function GroupOf(name)
    local listed = SoloAdventurerReforgeRecipes and SoloAdventurerReforgeRecipes[name]
    if listed then
        return listed == "dungeon" and "dungeon" or "reforged"
    end
    if name:find(" Reforged$") or name:find("^Restrung ") or name:find("^Retooled ") or name:find(" Retooled$") then
        return "reforged"
    end
end

local function CategoryOf(name)
    return SoloAdventurerRecipeCategory and SoloAdventurerRecipeCategory[name]
end

local function CategoryOrder(title, position)
    local order = SoloAdventurerCategoryOrder and SoloAdventurerCategoryOrder[title]
    return order or (100 + position)
end

local function ExpansionOf(name)
    return SoloAdventurerRecipeExpansion and SoloAdventurerRecipeExpansion[name] or 0
end

-- true when a real header is closed: open them all, since a closed one hides its recipes
local function OpenRealHeaders()
    for i = 1, Real.GetNumTradeSkills() do
        local _, kind, _, expanded = Real.GetTradeSkillInfo(i)
        if kind == "header" and not expanded then
            Real.ExpandTradeSkillSubClass(0)
            return true
        end
    end
end

local function Rebuild()
    OpenRealHeaders()
    wipe(map)
    wipe(shown)
    wipe(headerKeys)
    wipe(ownerExp)
    wipe(ownerSection)
    builtFor.line = GetTradeSkillLine()
    builtFor.count = Real.GetNumTradeSkills()

    local skillUpsOnly = Settings().skillUpsOnly
    -- sections[expansion id] = ordered list of { key, title, closedByDefault, recipes = { real indexes } }
    local sections, byKey = {}, {}
    local header = OTHER

    local function Section(exp, subKey, title, closedByDefault)
        local key = exp .. ":" .. subKey
        local section = byKey[key]
        if not section then
            section = { key = key, title = title, closedByDefault = closedByDefault, recipes = {} }
            byKey[key] = section
            sections[exp] = sections[exp] or {}
            table.insert(sections[exp], section)
        end
        return section
    end

    for i = 1, Real.GetNumTradeSkills() do
        local name, kind = Real.GetTradeSkillInfo(i)
        if kind == "header" then
            header = name or OTHER
        elseif name and not (skillUpsOnly and kind == "trivial") then
            local exp = ExpansionOf(name)
            local group = GroupOf(name)
            local category = CategoryOf(name)
            local section = group and Section(exp, group, group == "dungeon" and GROUPS[1].title or GROUPS[2].title, true)
                or category and Section(exp, "c:" .. category, category)
                or Section(exp, "h:" .. header, header)
            section.categorized = section.categorized or (not group and category ~= nil)
            table.insert(section.recipes, i)
        end
    end

    for _, expansion in ipairs(EXPANSIONS) do
        local list = sections[expansion.id]
        if list then
            -- the profession's own headers first, then Dungeon Forged and Reforged
            local ordered = {}
            for position, section in ipairs(list) do
                if not section.closedByDefault then
                    section.order = section.categorized and CategoryOrder(section.title, position) or (100 + position)
                    table.insert(ordered, section)
                end
            end
            table.sort(ordered, function(a, b) return a.order < b.order end)
            for _, group in ipairs(GROUPS) do
                local section = byKey[expansion.id .. ":" .. group.key]
                if section then
                    table.insert(ordered, section)
                end
            end

            local expKey = "exp:" .. expansion.id
            headerKeys[#headerKeys + 1] = expKey
            map[#map + 1] = { key = expKey, title = expansion.title }
            local expOpen = IsOpen(expKey)
            for _, section in ipairs(ordered) do
                headerKeys[#headerKeys + 1] = section.key
                for _, real in ipairs(section.recipes) do
                    ownerExp[real] = expKey
                    ownerSection[real] = section
                end
                if expOpen then
                    map[#map + 1] = { key = section.key, title = SUB_INDENT .. section.title, closedByDefault = section.closedByDefault }
                    if IsOpen(section.key, section.closedByDefault) then
                        for _, real in ipairs(section.recipes) do
                            map[#map + 1] = real
                        end
                    end
                end
            end
        end
    end

    for index, real in ipairs(map) do
        if type(real) == "number" then
            shown[real] = index
        end
    end
end

-- A different profession opened, or the real list changed (filters, search, learned recipes), since the last build.
local function EnsureFresh()
    if builtFor.line ~= GetTradeSkillLine() or builtFor.count ~= Real.GetNumTradeSkills() then
        Rebuild()
    end
end

local function RealIndex(index)
    EnsureFresh()
    local real = map[index]
    if type(real) == "number" then
        return real
    end
end

-- the virtual header at this shown index, if it is one
local function HeaderAt(index)
    local entry = map[index]
    if type(entry) == "table" then
        return entry
    end
end

-------------------------------------------------------------------------------
-- Remapped trade skill API (used by the Blizzard trade skill window)
-------------------------------------------------------------------------------
function GetNumTradeSkills()
    Rebuild()
    return #map
end

function GetTradeSkillInfo(index)
    EnsureFresh()
    local header = HeaderAt(index)
    if header then
        return header.title, "header", 0, IsOpen(header.key, header.closedByDefault) and 1 or nil
    end
    local real = RealIndex(index)
    if real then
        return Real.GetTradeSkillInfo(real)
    end
end

function GetFirstTradeSkill()
    Rebuild()
    for index, real in ipairs(map) do
        if type(real) == "number" then
            return index
        end
    end
    return 0
end

function GetTradeSkillSelectionIndex()
    EnsureFresh()
    return shown[Real.GetTradeSkillSelectionIndex()] or 0
end

-- The window redraws itself after a real header changes (TRADE_SKILL_UPDATE); a virtual one needs asking.
local function Redraw()
    if TradeSkillFrame and TradeSkillFrame:IsShown() then
        TradeSkillFrame_Update()
    end
end

-- index 0 is the window's "expand / collapse all" button
local function SetAll(open)
    for _, key in ipairs(headerKeys) do
        SetOpen(key, open)
    end
end

function ExpandTradeSkillSubClass(index)
    EnsureFresh()
    if index == 0 then
        SetAll(true)
    elseif HeaderAt(index) then
        SetOpen(HeaderAt(index).key, true)
    end
    Rebuild()
    Redraw()
end

function CollapseTradeSkillSubClass(index)
    EnsureFresh()
    if index == 0 then
        SetAll(false)
    elseif HeaderAt(index) then
        SetOpen(HeaderAt(index).key, false)
    end
    Rebuild()
    Redraw()
end

-- Everything else that takes a list index just gets the real one.
for _, name in ipairs({ "SelectTradeSkill", "GetTradeSkillIcon", "GetTradeSkillItemLink", "GetTradeSkillRecipeLink",
    "GetTradeSkillNumMade", "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink",
    "GetTradeSkillTools", "GetTradeSkillCooldown", "GetTradeSkillDescription", "DoTradeSkill" }) do
    local real = Real[name]
    _G[name] = function(index, ...)
        local realIndex = RealIndex(index)
        if realIndex then
            return real(realIndex, ...)
        end
    end
end

local tooltipSetTradeSkillItem = GameTooltip.SetTradeSkillItem
GameTooltip.SetTradeSkillItem = function(self, index, ...)
    local realIndex = RealIndex(index)
    if realIndex then
        return tooltipSetTradeSkillItem(self, realIndex, ...)
    end
end

-------------------------------------------------------------------------------
-- Click a reagent: jump to the recipe that makes it
-------------------------------------------------------------------------------
-- Recipes are matched by the item id in GetTradeSkillItemLink (never GetItemInfo). The client only has one trade
-- skill list at a time, so other professions are remembered from the last time their window was open
-- (SoloAdventurerSettings.recipeMakers[character][profession][item id] = recipe name; only ever added to).
local producers = {}     -- item id -> real indexes of the recipes that make it, in the open profession
local producersFor = {}  -- profession and real list size producers was scanned from

local function Say(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Profession window:|r " .. text)
end

local function ItemIdOf(link)
    return link and tonumber(link:match("item:(%d+)"))
end

-- the open profession's own name, or nil for a linked (someone else's) list
local function OwnProfession()
    local name = GetTradeSkillLine()
    if name and name ~= "UNKNOWN" and not (IsTradeSkillLinked and IsTradeSkillLinked()) then
        return name
    end
end

local function Makers()
    local all = Settings().recipeMakers
    if not all then
        all = {}
        Settings().recipeMakers = all
    end
    local key = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
    all[key] = all[key] or {}
    return all[key]
end

local function ScanProducers(force)
    OpenRealHeaders()
    local count = Real.GetNumTradeSkills()
    if not force and producersFor.line == GetTradeSkillLine() and producersFor.count == count then
        return
    end
    wipe(producers)
    producersFor.line = GetTradeSkillLine()
    producersFor.count = count
    local profession = OwnProfession()
    local remembered
    if profession then
        remembered = Makers()[profession] or {}
        Makers()[profession] = remembered
    end
    for i = 1, count do
        local name, kind = Real.GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            local id = ItemIdOf(Real.GetTradeSkillItemLink(i))
            if id then
                producers[id] = producers[id] or {}
                table.insert(producers[id], i)
                if remembered then
                    remembered[id] = name
                end
            end
        end
    end
end

-- What making reagent N of the selected recipe takes: { reagent, real (shown in some section), hidden (only
-- behind the Skill-ups filter), filtered (recipe name: known here but out of the list), others = { {profession,
-- recipe} } }, or nil when the player knows no recipe for it.
local function Lookup(reagentIndex)
    EnsureFresh()
    local selected = Real.GetTradeSkillSelectionIndex()
    if not selected or selected == 0 then
        return
    end
    local itemId = ItemIdOf(Real.GetTradeSkillReagentItemLink(selected, reagentIndex))
    if not itemId then
        return
    end
    ScanProducers()
    EnsureFresh()   -- the scan may have opened a real header
    local found = { reagent = Real.GetTradeSkillReagentInfo(selected, reagentIndex) or "That reagent", others = {} }
    for _, real in ipairs(producers[itemId] or {}) do
        if real ~= selected then
            if ownerSection[real] then
                found.real = real
                break
            end
            found.hidden = found.hidden or real
        end
    end
    local profession = OwnProfession()
    if not found.real and not found.hidden and profession then
        local recipe = Makers()[profession] and Makers()[profession][itemId]
        if recipe and recipe ~= Real.GetTradeSkillInfo(selected) then
            found.filtered = recipe
        end
    end
    for other, items in pairs(Makers()) do
        if other ~= GetTradeSkillLine() and items[itemId] then
            table.insert(found.others, { other, items[itemId] })
        end
    end
    table.sort(found.others, function(a, b) return a[1] < b[1] end)
    if found.real or found.hidden or found.filtered or #found.others > 0 then
        return found
    end
end

-- open the headers holding a real recipe, select it and scroll it into view
local function ShowRecipe(real)
    local section = ownerSection[real]
    if not IsOpen(ownerExp[real]) then
        SetOpen(ownerExp[real], true)
    end
    if not IsOpen(section.key, section.closedByDefault) then
        SetOpen(section.key, true)
    end
    Rebuild()
    local index = shown[real]
    if not index then
        return false
    end
    TradeSkillFrame_SetSelection(index)
    TradeSkillFrame_Update()
    local rows = TRADE_SKILLS_DISPLAYED or 8
    local offset = FauxScrollFrame_GetOffset(TradeSkillListScrollFrame)
    if index <= offset or index > offset + rows then
        offset = math.max(0, math.min(index - math.ceil(rows / 2), #map - rows))
        FauxScrollFrame_SetOffset(TradeSkillListScrollFrame, offset)
        TradeSkillListScrollFrameScrollBar:SetValue(offset * (TRADE_SKILL_HEIGHT or 16))
        TradeSkillFrame_Update()
    end
    return true
end

local function OthersText(others)
    local parts = {}
    for _, entry in ipairs(others) do
        table.insert(parts, entry[1] .. " (" .. entry[2] .. ")")
    end
    return table.concat(parts, ", ")
end

-- true when the click was handled here
local function ReagentClick(button)
    local found = Lookup(button:GetID())
    if not found then
        return false
    end
    if found.real then
        if not ShowRecipe(found.real) then
            return false
        end
        GameTooltip:Hide()
        local onEnter = button:IsVisible() and button:GetScript("OnEnter")
        if onEnter then
            onEnter(button)
        end
        return true
    end
    if found.hidden then
        Say(found.reagent .. ": its recipe " .. (Real.GetTradeSkillInfo(found.hidden) or "")
            .. " is hidden by the Skill-ups filter.")
    elseif found.filtered then
        Say(found.reagent .. ": its recipe " .. found.filtered .. " is hidden by the search or filters.")
    else
        Say(found.reagent .. " is made with " .. OthersText(found.others) .. ". Open that profession to craft it.")
    end
    return true
end

local function ReagentTooltip(button)
    local found = Lookup(button:GetID())
    if not found or GameTooltip:GetOwner() ~= button then
        return
    end
    if found.real then
        GameTooltip:AddLine("Click: show its recipe", 0.1, 1, 0.1)
    elseif found.hidden then
        GameTooltip:AddLine("Its recipe is hidden by the Skill-ups filter", 1, 0.5, 0.25)
    elseif found.filtered then
        GameTooltip:AddLine("Its recipe is hidden by the search or filters", 1, 0.5, 0.25)
    end
    for _, entry in ipairs(found.others) do
        GameTooltip:AddLine("Made with " .. entry[1] .. ": " .. entry[2], 1, 0.82, 0, 1)
    end
    GameTooltip:Show()
end

local function HookReagentButtons()
    for i = 1, (MAX_TRADE_SKILL_REAGENTS or 8) do
        local button = _G["TradeSkillReagent" .. i]
        if button and not button.soloReagentJump then
            button.soloReagentJump = true
            local original = button:GetScript("OnClick")
            -- plain left click jumps; any modifier (shift = link, ctrl = dress up) keeps the stock behaviour
            button:SetScript("OnClick", function(self, mouseButton, ...)
                if mouseButton == "LeftButton" and not (IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown()) then
                    local ok, handled = pcall(ReagentClick, self)
                    if ok and handled then
                        return
                    end
                end
                if original then
                    return original(self, mouseButton, ...)
                end
            end)
            button:HookScript("OnEnter", function(self)
                pcall(ReagentTooltip, self)
            end)
        end
    end
end

-- remember each profession's recipes when its window opens, for the "made with" hints in the others
local recorder = CreateFrame("Frame")
recorder:RegisterEvent("TRADE_SKILL_SHOW")
recorder:SetScript("OnEvent", function(self)
    self:SetScript("OnUpdate", function(frame)
        frame:SetScript("OnUpdate", nil)
        pcall(ScanProducers, true)
    end)
end)

-------------------------------------------------------------------------------
-- "Skill-ups" checkbox
-------------------------------------------------------------------------------
local function Refresh()
    if TradeSkillFrame and TradeSkillFrame:IsShown() then
        TradeSkillFrame_SetSelection(GetFirstTradeSkill())
        FauxScrollFrame_SetOffset(TradeSkillListScrollFrame, 0)
        TradeSkillListScrollFrameScrollBar:SetValue(0)
        TradeSkillFrame_Update()
    end
end

local function CreateSkillUpCheckButton()
    local check = CreateFrame("CheckButton", "SoloAdvSkillUpCheckButton", TradeSkillFrame, "UICheckButtonTemplate")
    check:SetWidth(24)
    check:SetHeight(24)
    check:SetPoint("LEFT", TradeSkillFrameAvailableFilterCheckButtonText, "RIGHT", 4, 0)
    SoloAdvSkillUpCheckButtonText:SetText("Skill-ups")
    check:SetHitRectInsets(0, -50, 0, 0)
    check:SetChecked(Settings().skillUpsOnly)
    check:SetScript("OnClick", function(self)
        Settings().skillUpsOnly = self:GetChecked() and true or nil
        Refresh()
    end)
    check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Only show recipes that can still raise your skill (hide grey ones).", nil, nil, nil, nil, 1)
    end)
    check:SetScript("OnLeave", GameTooltip_Hide)

    -- make room: the search box sits right of "Have Materials"
    TradeSkillFrameEditBox:SetWidth(90)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, addon)
    if addon == "Blizzard_TradeSkillUI" then
        CreateSkillUpCheckButton()
        HookReagentButtons()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)
if IsAddOnLoaded("Blizzard_TradeSkillUI") then
    CreateSkillUpCheckButton()
    HookReagentButtons()
    loader:UnregisterEvent("ADDON_LOADED")
end
