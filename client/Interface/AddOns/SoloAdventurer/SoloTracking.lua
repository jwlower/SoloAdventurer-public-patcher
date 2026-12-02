-- Solo Adventurer: selective resource tracking. The minimap tracking menu (the magnifying glass) gets a "Show on
-- minimap" section with one checkbox per resource kind (minerals, herbs, fish, treasure, woodcutting trees); each turns
-- on or off on its own and several can be on together, with or without a tracker picked above. The server
-- (src/SoloTracking.cpp) keeps the toggles and talks to this file through addon whispers to self with the prefix "STK":
-- we send HELLO^<mask> after login / reload and SET^<mask>; it sends ST^<available>^<mask>. The choice is saved per
-- character. Picking Find Herbs etc. in the menu also turns that kind on. Slash command: /sotrack [kind].

local PREFIX = "STK"
local KINDS = {
    { key = "minerals", spell = 2580 },
    { key = "herbs",    spell = 2383 },
    { key = "fish",     spell = 43308 },
    { key = "treasure", spell = 2481 },
    { key = "wood",     name = "Woodcutting Trees", icon = "Interface\\Icons\\INV_Axe_01" },
}

local available, kinds = 0, nil     -- kinds = nil until the server answered

local function Bit(i) return 2 ^ (i - 1) end
local function Has(mask, i) return mask % (2 * Bit(i)) >= Bit(i) end

local function KindName(kind)
    if kind.name then return kind.name, kind.icon end
    local name, _, icon = GetSpellInfo(kind.spell)
    return name or kind.key, icon
end

local function Send(body)
    SendAddonMessage(PREFIX, body, "WHISPER", UnitName("player"))
end

local function Toggle(i)
    local mask = kinds or 0
    if Has(mask, i) then mask = mask - Bit(i) else mask = mask + Bit(i) end
    kinds = mask
    SoloTrackingKinds = mask
    Send("SET^" .. mask)
end

-- the stock menu, with our checkboxes added below its tracker list
if MiniMapTrackingDropDown and MiniMapTrackingDropDown.initialize then
    local stock = MiniMapTrackingDropDown.initialize
    MiniMapTrackingDropDown.initialize = function(self, level, ...)
        stock(self, level, ...)
        if (level and level > 1) or not kinds then return end

        local info = UIDropDownMenu_CreateInfo()
        info.text = "Show on minimap"
        info.isTitle = 1
        info.notCheckable = 1
        UIDropDownMenu_AddButton(info)

        for i, kind in ipairs(KINDS) do
            if Has(available, i) then
                local name, icon = KindName(kind)
                info = UIDropDownMenu_CreateInfo()
                info.text = name
                info.icon = icon
                info.tCoordLeft, info.tCoordRight, info.tCoordTop, info.tCoordBottom = 0.0625, 0.9, 0.0625, 0.9
                info.checked = Has(kinds, i) and 1 or nil
                info.keepShownOnClick = 1
                info.arg1 = i
                info.func = function(_, index) Toggle(index) end
                UIDropDownMenu_AddButton(info)
            end
        end
    end
end

SLASH_SOLOTRACK1 = "/sotrack"
SlashCmdList["SOLOTRACK"] = function(msg)
    msg = strlower(strtrim(msg or ""))
    for i, kind in ipairs(KINDS) do
        if msg ~= "" and (kind.key == msg or strlower(KindName(kind)) == msg) and Has(available, i) then
            Toggle(i)
            return
        end
    end
    local list = {}
    for i, kind in ipairs(KINDS) do
        if Has(available, i) then
            list[#list + 1] = kind.key .. (kinds and Has(kinds, i) and " (on)" or " (off)")
        end
    end
    DEFAULT_CHAT_FRAME:AddMessage("Solo tracking: " .. table.concat(list, ", ") ..
        ". /sotrack <kind> toggles one; also in the minimap tracking menu.")
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, prefix, message)
    if event == "CHAT_MSG_ADDON" then
        if prefix ~= PREFIX or not message then return end
        local tag, avail, mask = strsplit("^", message)
        if tag == "ST" then
            available = tonumber(avail) or 0
            kinds = tonumber(mask) or 0
            SoloTrackingKinds = kinds
        end
    else
        Send(SoloTrackingKinds and ("HELLO^" .. SoloTrackingKinds) or "HELLO")
    end
end)
