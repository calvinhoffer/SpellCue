local _, addon = ...

local recorder = {}
addon.quickSetup = recorder
local recording, ordered, seen, notify
local hookedButtons = {}
local hooksInstalled = false
local castEvents

local function readable(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

local function record(id)
    if not recording then return end
    id = readable(id)
    if type(id) ~= "number" or id <= 0 or seen[id] then return end
    seen[id] = true
    ordered[#ordered+1] = id
    if notify then notify(id,#ordered) end
end

local function recordSlot(slot,readMacro)
    if not recording then return end
    slot = readable(slot)
    if type(slot) ~= "number" or slot <= 0 then return end
    local getAction = C_ActionBar and C_ActionBar.GetActionInfo or GetActionInfo
    if not getAction then return end
    local ok, kind, id = pcall(getAction,slot)
    if not ok then return end
    kind,id = readable(kind),readable(id)
    if kind == "spell" then
        record(id)
    elseif readMacro and kind == "macro" and id and GetMacroSpell then
        local success, spellID = pcall(GetMacroSpell,id)
        if success then record(spellID) end
    end
end

local function watchButton(button)
    if not button or not button.HookScript or hookedButtons[button] then return end
    -- Read the action immediately before the click is dispatched. A failed
    -- cast (no target, insufficient resources, cooldown) still has a slot.
    local ok = pcall(button.HookScript,button,"PreClick",function(self)
        if not recording then return end
        local slot = readable(self.action)
        if type(slot) ~= "number" and self.GetAttribute then
            local success, value = pcall(self.GetAttribute,self,"action")
            if success then slot = readable(value) end
        end
        recordSlot(slot,true)
    end)
    if ok then hookedButtons[button] = true end
end

local function installHooks()
    for _,prefix in ipairs({
        "ActionButton","MultiBarBottomLeftButton","MultiBarBottomRightButton",
        "MultiBarRightButton","MultiBarLeftButton","MultiBar5Button",
        "MultiBar6Button","MultiBar7Button","BonusActionButton",
        "OverrideActionBarButton",
    }) do
        for i=1,12 do watchButton(_G[prefix..i]) end
    end
    if not hooksInstalled and hooksecurefunc then
        local function afterUse(slot) recordSlot(slot,false) end
        if UseAction then pcall(hooksecurefunc,"UseAction",afterUse) end
        if C_ActionBar and C_ActionBar.UseAction then
            pcall(hooksecurefunc,C_ActionBar,"UseAction",afterUse)
        end
        if C_SpellBook and C_SpellBook.CastSpellBookItem and C_SpellBook.GetSpellBookItemType then
            pcall(hooksecurefunc,C_SpellBook,"CastSpellBookItem",function(slot,bank)
                if not recording or readable(bank)~=Enum.SpellBookSpellBank.Player then return end
                local ok,kind,_,id=pcall(C_SpellBook.GetSpellBookItemType,slot,bank)
                if ok and readable(kind)==Enum.SpellBookItemType.Spell then record(id) end
            end)
        end
        hooksInstalled = true
    end
    if not castEvents then
        castEvents = CreateFrame("Frame")
        castEvents:SetScript("OnEvent",function(_,event,unit,target,castGUID,spellID)
            if unit == "player" then record(spellID) end
        end)
    end
end

function recorder:Start(onRecord)
    if recording then return false end
    installHooks()
    ordered,seen,notify = {},{},onRecord
    recording = true
    castEvents:RegisterUnitEvent("UNIT_SPELLCAST_SENT","player")
    return true
end

function recorder:IsRecording()
    return recording == true
end

function recorder:Stop()
    if not recording then return {} end
    recording = false
    castEvents:UnregisterAllEvents()
    local spells = ordered
    ordered,seen,notify = nil,nil,nil
    return spells
end
