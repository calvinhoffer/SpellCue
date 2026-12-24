local _, addon = ...
local frame = CreateFrame("Frame")
local presets = {
    {2944, "dot", -38, 60}, {589, "dot", 0, 60},
    {17, "buff", -38, -60}, {588, "stacks", 0, -60}, {2652, "present", 38, -60},
    {14914, "dot", 38, 60},
}
local db, editing
local previewStarted, previewExit
local widgets, active = {}, {}
-- Triggered effects can have their own ID outside the class skill lines.
local classSpellIDs = {
    [12536]={MAGE=true}, [400573]={MAGE=true}, [400589]={MAGE=true},
    [-867901]={ROGUE=true}, [-867902]={ROGUE=true},
}
-- Racial spell IDs from Forever's racial skill lines (build 71139).
-- https://thewowdb.com/wow-forever/guides/racials/
local raceSpellIDs = {}
for race,ids in pairs({
    Human={20597,20598,20600,1259718},
    Dwarf={2481,20594,1259719,1259721},
    NightElf={20580,20582,20585,21009,1259799},
    Gnome={20589,20591,20593,1259802,1259803,1259812,1259813,1259817,1259821,1259823},
    Orc={20572,20573,20575,20576,21563,1299026},
    Scourge={5227,7744,20577,1260189,1260201},
    Tauren={20549,20550,20552,1259918},
    Troll={20554,20555,20557,1260270},
    Skyborne={1259416,1259686,1259705,1259707,1259710},
}) do
    for _,id in ipairs(ids) do raceSpellIDs[id]=race end
end
local function knownSpell(id)
    if not id or id<=0 then return false end
    local api=C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    if api then
        local ok,value=pcall(api,id)
        if ok and (not issecretvalue or not issecretvalue(value)) then return value==true end
    end
    return false
end
local blastCasts, wrathCasts, rankFamilyByID = {}, {}, {}
for class, ids in pairs(addon.classSpells) do
    for _, id in ipairs(ids) do
        classSpellIDs[id] = classSpellIDs[id] or {}
        classSpellIDs[id][class] = true
    end
end
for _, family in ipairs(addon.rankFamilies) do
    for _, id in ipairs(family) do rankFamilyByID[id] = family end
    local casts = family[1] == 400574 and blastCasts or family[1] == 1326079 and wrathCasts
    if casts then
        for _, id in ipairs(family) do casts[id] = true end
    end
    local classes = {}
    for _, id in ipairs(family) do
        for class in pairs(classSpellIDs[id] or {}) do classes[class] = true end
    end
    if next(classes) then
        for _, id in ipairs(family) do classSpellIDs[id] = classes end
    end
end
local function copyEntry(entry)
    local result = {}
    for key,value in pairs(entry) do
        result[key] = type(value) == "table" and copyEntry(value) or value
    end
    return result
end
local function importSharedTrackers(templates, tracked, disabled, class, race)
    for id, template in pairs(templates) do
        local owners = classSpellIDs[id]
        local racial = raceSpellIDs[id]
        local eligible = (not owners or owners[class]) and (not racial or racial==race or (racial=="Skyborne" and knownSpell(id)))
            and (not template.requiresKnownSpell or knownSpell(id))
        if eligible then
            if not tracked[id] and not disabled[id] then tracked[id] = copyEntry(template) end
        elseif tracked[id] and tracked[id].scope == "all" then
            -- Older versions already copied this template onto unrelated classes.
            -- Keep its settings available for an intentional character-local restore.
            disabled[id] = tracked[id]
            disabled[id].scope = "character"
            tracked[id] = nil
        end
    end
end
local function defaultScope(id, entry)
    if entry and entry.scope then return entry.scope end
    return id > 0 and not classSpellIDs[id] and not raceSpellIDs[id] and not knownSpell(id) and "all" or "character"
end
local function saveTemplate(id, entry)
    local templates = PriestIndicatorsShared.templates
    if entry.scope == "all" then
        templates.all[id] = copyEntry(entry)
        if not classSpellIDs[id] and not raceSpellIDs[id] and knownSpell(id) then
            templates.all[id].requiresKnownSpell=true
        end
        -- Row membership belongs to this character's layout.
        templates.all[id].row, templates.all[id].rowGap = nil, nil
    end
end
local selectLayoutAura, openLayoutControls, closeLayoutControls, removeTrackedSpell
local activeDrag
local ranks, unknown = {}, {}
local function unitFor(entry)
    return entry.unit or (entry.mode == "dot" and "target" or "player")
end
local function readable(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end
local elapsed = 0
local weaponTrackers = {
    [-867901] = {name="Instant Poison - Main hand", hand="main"},
    [-867902] = {name="Instant Poison - Off hand", hand="off"},
}
local instantPoisonIDs = {[323]=true,[324]=true,[325]=true,[623]=true,[624]=true,[625]=true}

local function spell(id)
    if weaponTrackers[id] then
        local info=C_Spell.GetSpellInfo(8679)
        return weaponTrackers[id].name, info and info.iconID or 136016
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        if info then
            local icon = info.iconID
            if not icon or icon==0 or icon==134400 or icon==136235 then
                local texture, original = C_Spell.GetSpellTexture(id)
                for _,candidate in ipairs({texture or 0,original or 0,info.originalIconID or 0}) do
                    if candidate~=0 and candidate~=134400 and candidate~=136235 then
                        icon=candidate
                        break
                    end
                end
            end
            return info.name, icon
        end
    end
    if GetSpellInfo then
        local name, _, icon = GetSpellInfo(id)
        return name, icon
    end
end

local function roundIcon(icon, owner, radius)
    if not radius or radius == 0 then
        if icon.maskApplied then icon:RemoveMaskTexture(icon.cornerMask); icon.maskApplied = false end
        return
    end
    local mask = icon.cornerMask
    if not mask then
        mask = owner:CreateMaskTexture()
        mask:SetAllPoints(icon)
        icon.cornerMask = mask
    end
    if not icon.maskApplied then icon:AddMaskTexture(mask); icon.maskApplied = true end
    mask:SetTexture("Interface\\AddOns\\SpellCue\\Masks\\round"..radius, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
end

local function fitIcon(icon, owner, entry, size)
    local inset = size * 0.075
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT",owner,"TOPLEFT",inset,-inset)
    icon:SetPoint("BOTTOMRIGHT",owner,"BOTTOMRIGHT",-inset,inset)
    roundIcon(icon,owner,entry.radius or 0)
end

local function frameArt(owner, entry)
    if not owner.actionBorder then
        owner.actionBorder = owner:CreateTexture(nil,"OVERLAY")
        owner.actionBorder:SetAtlas("UI-HUD-ActionBar-IconFrame")
        owner.actionBorder:SetAllPoints(owner)
    end
    if not owner.edgeShade then
        owner.edgeShade = owner:CreateTexture(nil,"OVERLAY")
        owner.edgeShade:SetTexture("Interface\\AddOns\\SpellCue\\Shade")
        owner.edgeShade:SetAllPoints(owner)
    end
    roundIcon(owner.actionBorder,owner,entry.radius or 0)
    roundIcon(owner.edgeShade,owner,entry.radius or 0)
    owner.actionBorder:SetShown(entry.style ~= "Shaded")
    owner.edgeShade:SetShown(entry.style == "Shaded")
end

local function selectionGlow(owner)
    local glow=owner:CreateTexture(nil,"OVERLAY",nil,5)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("spellbook-item-unassigned-glow") then
        glow:SetAtlas("spellbook-item-unassigned-glow")
        glow:SetPoint("TOPLEFT",-4,4)
        glow:SetPoint("BOTTOMRIGHT",4,-4)
    else
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        glow:SetVertexColor(1,.82,.22)
        glow:SetPoint("TOPLEFT",-10,10)
        glow:SetPoint("BOTTOMRIGHT",10,-10)
    end
    glow:SetBlendMode("ADD")
    glow:Hide()
    return glow
end
local function styleNumber(text, height)
    local font = text:GetFont()
    text:SetFont(font or STANDARD_TEXT_FONT, height, "OUTLINE")
    text:SetTextColor(1,1,1)
    text:SetShadowColor(0,0,0,1)
    text:SetShadowOffset(1,-1)
end

local function styleCountdown(timer, entry)
    local text=timer.GetCountdownFontString and timer:GetCountdownFontString()
    if text then
        -- Native timers can display minutes and seconds ("1:41"), which
        -- need more horizontal room than a stack count or seconds alone.
        styleNumber(text,(entry.textSize or 17)*entry.size/32*.75)
    end
end

local durationOptions
local function secondsOnly()
    if not durationOptions then
        local formatter = C_StringUtil.CreateNumericRuleFormatter()
        formatter:SetBreakpoints({
            {threshold=0, format=""},
            {threshold=2^-1074, step=1, rounding=Enum.NumericRuleFormatRounding.Up, format="%d"},
        })
        durationOptions = {textFormat={formatString="{}", components={{
            property=Enum.DurationTextBindingProperty.RemainingDuration, formatter=formatter,
        }}}}
    end
    return durationOptions
end

local function positionAura(w, entry)
    w.viewport:ClearAllPoints()
    w.viewport:SetPoint("CENTER", UIParent, "CENTER", entry.x, entry.y)
end

-- The action-bar atlas has transparent margins. The gold border spans
-- about 85 of 91 pixels (72 of 78 on the smaller icon). Shade.tga is full bleed.
local function frameSize(entry)
    return entry.style == "Shaded" and entry.size or entry.size * .93
end

local function tintAura(w, joining)
    local overlay = w.editHighlight
    if joining then
        overlay:SetBackdropColor(1,.73,.16,.46)
        overlay:SetBackdropBorderColor(1,.89,.45,1)
    else
        overlay:SetBackdropColor(.39,.73,.95,.48)
        overlay:SetBackdropBorderColor(.61,.91,1,1)
    end
end

local function layout(w, entry)
    positionAura(w, entry)
    w:SetSize(entry.size, entry.size)
    fitIcon(w.icon,w,entry,entry.size)
    local visible = frameSize(entry)
    w.viewport:SetSize(visible,visible)
    w.editHighlight:SetSize(visible,visible)
    if not w.reminder or editing then frameArt(w,entry)
    else
        if w.actionBorder then w.actionBorder:Hide() end
        if w.edgeShade then w.edgeShade:Hide() end
    end
    styleNumber(w.label,(entry.textSize or 17)*entry.size/32)
    styleCountdown(w.timer,entry)
    w:SetAlpha(editing and 1 or entry.alpha)
    tintAura(w)
    w.editHighlight:SetShown(editing == true)
    if w.removeCross then
        local side=math.min(15,visible*.6)
        w.removeCross:SetSize(side,side)
        if not editing then w.removeCross:Hide() end
    end
    w:EnableMouse(editing == true)
    w.viewport:SetFrameStrata(editing and "DIALOG" or "MEDIUM")
end

-- A row has one shared key (the leftmost spell ID). Store real positions as
-- usual so hiding an aura during play never shifts the other icons around.
local function rowOf(id)
    local key = db[id].row
    if not key then return {id} end
    local row = {}
    for k,e in pairs(db) do
        if e.row == key then row[#row+1] = k end
    end
    table.sort(row,function(a,b) return db[a].x < db[b].x end)
    return row
end

local function recoverOffscreenRow(row)
    if not UIParent then return end
    local halfWidth,halfHeight=UIParent:GetWidth()/2,UIParent:GetHeight()/2
    if halfWidth<=0 or halfHeight<=0 then return end
    local left,right,bottom,top=math.huge,-math.huge,math.huge,-math.huge
    local offscreen=false
    for _,id in ipairs(row) do
        local e=db[id]
        local half=frameSize(e)/2
        left,right=math.min(left,e.x-half),math.max(right,e.x+half)
        bottom,top=math.min(bottom,e.y-half),math.max(top,e.y+half)
        if math.abs(e.x)>halfWidth or math.abs(e.y)>halfHeight then offscreen=true end
    end
    if not offscreen then return end
    local function shift(low,high,edge)
        local minOffset,maxOffset=-edge+12-low,edge-12-high
        if minOffset>maxOffset then return -(low+high)/2 end
        return math.max(minOffset,math.min(0,maxOffset))
    end
    local dx,dy=shift(left,right,halfWidth),shift(bottom,top,halfHeight)
    for _,id in ipairs(row) do
        local e=db[id]
        e.x,e.y=e.x+dx,e.y+dy
        positionAura(widgets[id],e)
    end
end

local function recoverOffscreenAuras()
    local seen={}
    for id,e in pairs(db) do
        local key=e.row or id
        if not seen[key] then
            seen[key]=true
            recoverOffscreenRow(rowOf(id))
        end
    end
    local rested=db[429959]
    if rested and not rested.row and UIParent then
        local height=UIParent:GetHeight()
        local previousRecoveryY=-height/2+12+frameSize(rested)/2
        -- The previous off-screen recovery could put this reminder behind
        -- the bottom action bars. Relocate its exact recovery position.
        if height > 0 and math.abs(rested.y-previousRecoveryY)<.01 then
            rested.y=-height*.32
            positionAura(widgets[429959],rested)
        end
    end
end

local function arrangeRow(row, anchor, gap)
    if not anchor then return end
    local origin = db[anchor]
    local left = origin.x - frameSize(origin)/2
    local top = origin.y + frameSize(origin)/2
    for _,k in ipairs(row) do
        if k == anchor then break end
        left = left - frameSize(db[k]) - gap
    end
    for _,k in ipairs(row) do
        local e = db[k]
        e.row = #row > 1 and row[1] or nil
        e.rowGap = e.row and gap or nil
        local side = frameSize(e)
        e.x, e.y = left + side/2, top - side/2
        left = left + side + gap
        positionAura(widgets[k],e)
        tintAura(widgets[k])
    end
end

local function detachAura(id)
    local e = db[id]
    if not e.row then return end
    local row, gap = rowOf(id), e.rowGap or 0
    for i,k in ipairs(row) do
        if k == id then table.remove(row,i); break end
    end
    e.row, e.rowGap = nil, nil
    tintAura(widgets[id])
    arrangeRow(row,row[1],gap)
end

local function resizeRow(id)
    local e = db[id]
    if e.row then
        local row = rowOf(id)
        -- Keep a neighbor fixed so changing size doesn't drag the row vertically.
        arrangeRow(row,row[1]==id and row[2] or row[1],e.rowGap or 0)
    end
end

-- Snapshot visible HUD rectangles once per drag. Only numbers are kept:
-- moving a Blizzard frame later must never move a saved aura.
local function hudRect(frame, scale, cx, cy)
    if frame:IsForbidden() or not readable(frame:IsVisible()) then return end
    local x,y,width,height = frame:GetRect()
    local nativeScale = readable(frame:GetEffectiveScale())
    if not (readable(x) and readable(y) and readable(width) and readable(height) and nativeScale)
        or width <= 0 or height <= 0 then return end
    local ratio = nativeScale/scale
    return {left=x*ratio-cx, right=(x+width)*ratio-cx,
        bottom=y*ratio-cy, top=(y+height)*ratio-cy}
end

local function hudTargets()
    local manager = EditModeManagerFrame
    if manager and manager.IsEditModeActive and manager:IsEditModeActive()
        and manager.IsSnapEnabled and manager:IsSnapEnabled() == false then return end
    local targets, seen = {}, {}
    local cx,cy = UIParent:GetCenter()
    local scale = UIParent:GetEffectiveScale()
    local function add(frame)
        if not frame or seen[frame] then return end
        seen[frame] = true
        -- Some protected frames don't expose geometry to add-ons.
        local ok,rect = pcall(hudRect,frame,scale,cx,cy)
        if ok and rect then
            -- The resource display's visible lower border extends below its
            -- reported rectangle. Leave three screen pixels below that edge.
            if frame == PersonalResourceDisplayFrame then
                rect.bottom = rect.bottom - 3 / scale
            end
            targets[#targets+1] = rect
        end
    end
    for _,name in ipairs({"PersonalResourceDisplayFrame","MainActionBar","MultiBarBottomLeft",
        "MultiBarBottomRight","MultiBarLeft","MultiBarRight","MultiBar5","MultiBar6","MultiBar7",
        "PetActionBar","StanceBar"}) do
        add(_G[name])
    end
    local systems = manager and manager.registeredSystemFrames
    if type(systems) == "table" then
        for _,system in ipairs(systems) do add(system) end
    end
    return targets
end

-- Along a touching edge, optionally align the two starts, centers or ends.
local function alignAlong(a,b,c,d,range)
    local offset = (c+d-a-b)/2
    if math.abs(c-a) < math.abs(offset) then offset = c-a end
    if math.abs(d-b) < math.abs(offset) then offset = d-b end
    return math.abs(offset) <= range and offset or 0
end

local function snapHUD(drag,dx,dy,scale)
    local left,right = drag.left+dx,drag.right+dx
    local top,bottom = drag.top+dy,drag.top+dy-drag.height
    local range = 9/scale
    local best,mx,my = range,nil,nil
    for _,r in ipairs(drag.targets) do
        if right >= r.left and left <= r.right then
            local v = r.top-bottom
            if math.abs(r.bottom-top) < math.abs(v) then v = r.bottom-top end
            if math.abs(v) <= best then
                best,mx,my = math.abs(v),alignAlong(left,right,r.left,r.right,range),v
            end
        end
        if top >= r.bottom and bottom <= r.top then
            local h = r.right-left
            if math.abs(r.left-right) < math.abs(h) then h = r.left-right end
            if math.abs(h) <= best then
                -- Match the top alignment of adjacent aura icons, particularly
                -- when the health/mana bar is almost the same height.
                best,mx = math.abs(h),h
                my = math.abs(r.top-top) <= range and r.top-top
                    or alignAlong(bottom,top,r.bottom,r.top,range)
            end
        end
    end
    if mx then return dx+mx,dy+my,nil,nil,true end
    return dx,dy
end

-- Snap outer edges in UI coordinates. Only the capture distance is in
-- screen pixels. Rounding each center would separate odd/even sized icons.
local function snapRow(drag, dx, dy, scale)
    local left, right, top = drag.left+dx, drag.right+dx, drag.top+dy
    local best, target, moveX, moveY, before
    local verticalX, verticalY, verticalScore
    for id,e in pairs(db) do
        if not drag.members[id] then
            local x, half = e.x, frameSize(e)/2
            local v = e.y + half - top
            local h = x - half - right
            local isLeft = math.abs(h) < math.abs(x + half - left)
            if not isLeft then h = x + half - left end
            local score = h*h + v*v
            if math.abs(h)*scale <= 9 and math.abs(v)*scale <= 12 and (not best or score < best) then
                local other = rowOf(id)
                if id == other[isLeft and 1 or #other] then
                    best, target, moveX, moveY, before = score, id, h, v, isLeft
                end
            end
            -- Above and below are alignment only. Persistent groups are rows.
            if #drag.row == 1 then
                local center = x - (left+right)/2
                local edge = v > 0 and v - 2*half or v + drag.size
                local distance = center*center + edge*edge
                if math.abs(center)*scale <= 12 and math.abs(edge)*scale <= 9
                    and (not verticalScore or distance < verticalScore) then
                    verticalX,verticalY,verticalScore = center,edge,distance
                end
            end
        end
    end
    if verticalScore and (not best or verticalScore < best) then return dx+verticalX,dy+verticalY end
    if target then return dx+moveX, dy+moveY, target, before end
    if drag.targets then return snapHUD(drag,dx,dy,scale) end
    return dx,dy
end

local function setUpDrag(w,id)
    local drag, downX, downY, didDrag
    local function highlight(target)
        if drag.highlight == target then return end
        local old = drag.highlight
        if old and db[old] then tintAura(widgets[old]) end
        drag.highlight = target
        if target then tintAura(widgets[target],true) end
    end
    local function move()
        if not editing or not drag then return end
        local x,y = GetCursorPosition()
        local scale = w:GetEffectiveScale()
        local dx,dy = (x-downX)/scale, (y-downY)/scale
        local target,before,hud
        dx,dy,target,before,hud = snapRow(drag,dx,dy,scale)
        highlight(target)
        drag.before = before
        for k,start in pairs(drag.members) do
            local e = db[k]
            if drag.hud ~= hud then tintAura(widgets[k],hud) end
            e.x,e.y = start.x+dx,start.y+dy
            positionAura(widgets[k],e)
        end
        drag.hud = hud
    end
    w:SetScript("OnMouseDown",function(_,button)
        if button ~= "LeftButton" then return end
        downX,downY = GetCursorPosition()
        didDrag = false
    end)
    w:SetScript("OnDragStart",function()
        if not editing then return end
        didDrag = true
        if not downX then downX,downY = GetCursorPosition() end
        GameTooltip:Hide()
        if selectLayoutAura then selectLayoutAura(nil) end
        local row = rowOf(id)
        local first,last = db[row[1]],db[row[#row]]
        drag = {row=row, members={}, size=frameSize(first), height=0, targets=hudTargets(),
            left=first.x-frameSize(first)/2, right=last.x+frameSize(last)/2,
            top=first.y+frameSize(first)/2}
        for _,k in ipairs(row) do
            drag.members[k]={x=db[k].x,y=db[k].y}
            drag.height=math.max(drag.height,frameSize(db[k]))
        end
        activeDrag=w
        w:SetScript("OnUpdate",move)
    end)
    local function finishDrag()
        w:SetScript("OnUpdate",nil)
        if not drag then return end
        activeDrag=nil
        move()
        local target = drag.highlight
        highlight(nil)
        if drag.hud then
            for k in pairs(drag.members) do tintAura(widgets[k]) end
        end
        if editing and target and db[target] then
            local other = rowOf(target)
            local row,tail = drag.row,other
            if not drag.before then row,tail = other,drag.row end
            for _,k in ipairs(tail) do row[#row+1]=k end
            arrangeRow(row,target,0)
        end
        recoverOffscreenRow(rowOf(id))
        drag,downX,downY = nil,nil,nil
    end
    w.finishDrag=finishDrag
    w:SetScript("OnDragStop",finishDrag)
    w:SetScript("OnMouseUp",function(_,button)
        if editing and button == "LeftButton" and not didDrag and selectLayoutAura then
            GameTooltip:Hide()
            selectLayoutAura(id)
        end
    end)
end

local function setAnchor()
    local needsMigration = false
    for _, entry in pairs(db) do
        if not entry.screenAnchored then needsMigration = true; break end
    end
    if not needsMigration then return end

    local offsetX, offsetY = 0, -100
    local bar = PersonalResourceDisplayFrame
    if not (bar and not bar:IsForbidden() and bar:IsVisible()) then
        bar = C_NamePlate and C_NamePlate.GetNamePlateForUnit("player")
    end
    if bar and not bar:IsForbidden() and bar:IsVisible() then
        local ok, x, y = pcall(bar.GetCenter, bar)
        local centerX, centerY = UIParent:GetCenter()
        if ok and readable(x) and readable(y) and centerX and centerY then
            local scale = bar:GetEffectiveScale() / UIParent:GetEffectiveScale()
            offsetX, offsetY = x * scale - centerX, y * scale - centerY
        end
    end
    for id, entry in pairs(db) do
        if not entry.screenAnchored then
            entry.x, entry.y = entry.x + offsetX, entry.y + offsetY
            entry.screenAnchored = true
            if widgets[id] then layout(widgets[id], entry) end
        end
    end
end
local function createRemoveCross(parent,onClick)
    local cross=CreateFrame("Button",nil,parent)
    cross:SetSize(15,15)
    cross:SetPoint("TOPRIGHT",2,2)
    cross:SetNormalTexture("Interface\\AddOns\\SpellCue\\Remove")
    cross:SetHighlightTexture("Interface\\AddOns\\SpellCue\\Remove","ADD")
    cross:SetScript("OnClick",onClick)
    cross:Hide()
    return cross
end

local function make(id, entry)
    -- Clip the entire render tree (including native slots and cooldowns)
    -- to the visible rectangle used by row layout and HUD snapping.
    local viewport = CreateFrame("Frame", nil, UIParent)
    viewport:SetClipsChildren(true)
    viewport:EnableMouse(false)
    local w = CreateFrame("Frame", nil, viewport)
    w.viewport = viewport
    w:SetPoint("CENTER",viewport,"CENTER")
    widgets[id] = w
    w:SetMovable(true)
    w:RegisterForDrag("LeftButton")
    w.icon = w:CreateTexture(nil, "ARTWORK")
    w.icon:SetAllPoints()
    w.icon:SetTexCoord(.07, .93, .07, .93)
    -- Place the tint above the frame art. Both the stroke and fill stay
    -- inside the same visible bounds that the snap calculation uses.
    w.editHighlight = CreateFrame("Frame",nil,w,"BackdropTemplate")
    w.editHighlight:SetPoint("CENTER",w,"CENTER")
    w.editHighlight:SetFrameLevel(w:GetFrameLevel()+8)
    w.editHighlight:EnableMouse(false)
    if w.editHighlight.SetIgnoreParentAlpha then w.editHighlight:SetIgnoreParentAlpha(true) end
    w.editHighlight:SetBackdrop({
        bgFile="Interface\\Buttons\\WHITE8X8",
        edgeFile="Interface\\Buttons\\WHITE8X8",
        edgeSize=1.5,
    })
    w.editHighlight:Hide()
    w.timer = CreateFrame("Cooldown", nil, w, "CooldownFrameTemplate")
    w.timer:SetAllPoints(w.icon)
    w.timer:EnableMouse(false)
    w.timer:Hide()
    -- A child Cooldown draws above its parent's font strings. Keep stacks on top.
    local foreground = CreateFrame("Frame", nil, w)
    foreground:SetAllPoints()
    foreground:SetFrameLevel(w.timer:GetFrameLevel()+1)
    foreground:EnableMouse(false)
    w.label = foreground:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.label:SetPoint("CENTER")
    setUpDrag(w,id)
    w:SetScript("OnEnter", function()
        if editing and not activeDrag and not IsMouseButtonDown("LeftButton") then
            if not w.removeCross then
                local cross=createRemoveCross(w.editHighlight,function()
                    if editing and not activeDrag and removeTrackedSpell then removeTrackedSpell(id) end
                end)
                cross:SetPoint("TOPRIGHT",0,0)
                local atlasInfo=C_Texture and C_Texture.GetAtlasInfo
                if atlasInfo and atlasInfo("RedButton-Exit") then
                    cross:SetNormalAtlas("RedButton-Exit")
                    cross:SetPushedAtlas(atlasInfo("RedButton-exit-pressed") and "RedButton-exit-pressed" or "RedButton-Exit")
                    if atlasInfo("RedButton-Highlight") then cross:SetHighlightAtlas("RedButton-Highlight","ADD") end
                end
                cross:SetScript("OnUpdate",function(self)
                    if not editing or activeDrag or not (w:IsMouseOver() or self:IsMouseOver()) then
                        self:Hide()
                    end
                end)
                w.removeCross=cross
            end
            local side=math.min(15,frameSize(db[id])*.6)
            w.removeCross:SetSize(side,side)
            w.removeCross:Show()
            GameTooltip:SetOwner(w, "ANCHOR_RIGHT")
            GameTooltip:SetText((spell(id) or "Spell") .. " (" .. id .. ")")
            GameTooltip:Show()
        end
    end)
    w:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    layout(w, entry)
end

-- Forever hides player debuffs in combat. Count only successful player casts,
-- never the separate triggered spell that applies the debuff (400573).
local BLAST_DURATION, WRATH_COOLDOWN = 18, 6
local blast, wrathEnd, lastCastGUID, lastBlastAt, lastIncreaseAt
local lastWandShot
local function arcaneCast(guid, id)
    id, guid = readable(id), readable(guid)
    if not id or not (blastCasts[id] or wrathCasts[id]) then return false end
    if guid and guid == lastCastGUID then return false end
    lastCastGUID = guid
    local now = GetTime()
    if wrathCasts[id] then
        wrathEnd = now + WRATH_COOLDOWN
    else
        -- All stacks expire together, even if a fifth cast lands just before expiry.
        if not blast or blast.expirationTime <= now then
            blast = {applications=1, duration=BLAST_DURATION, expirationTime=now+BLAST_DURATION}
        elseif not lastIncreaseAt or now - lastIncreaseAt > .3 then
            -- UNIT_AURA can arrive before SUCCEEDED on the opening cast.
            blast.applications = math.min(4, blast.applications + 1)
        end
        lastIncreaseAt = nil
        lastBlastAt = now
    end
    return true
end

local function blastAura(aura, restricted)
    local now = GetTime()
    if UnitIsDeadOrGhost("player") then
        blast, lastIncreaseAt, lastBlastAt = nil, nil, nil
        return nil
    end
    if blast and blast.expirationTime <= now then blast = nil end
    local stacks = aura and readable(aura.applications)
    local expires = aura and readable(aura.expirationTime)
    if stacks and expires and expires > now then
        stacks = math.max(1, stacks)
        if not blast or stacks > blast.applications then lastIncreaseAt = now end
        if not blast or stacks >= blast.applications or not lastBlastAt or now-lastBlastAt > .5 then
            blast = {applications=stacks, expirationTime=expires, duration=readable(aura.duration) or BLAST_DURATION}
            return aura
        end
    elseif not aura and not restricted and not UnitAffectingCombat("player")
        and (not lastBlastAt or now-lastBlastAt > .5) then
        -- Wait through the short gap between a successful cast and aura delivery.
        blast, lastIncreaseAt = nil, nil
    end
    return blast
end

local function arcaneBlastSelf(id, entry)
    if unitFor(entry) ~= "player" or entry.mode == "cd" or entry.mode == "weapon" then return false end
    if blastCasts[id] or id == 400573 then return true end
    local name = spell(id)
    local castName = spell(400574)
    return name and castName and name == castName
end
local function scan(unit, filter)
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if not ok or (issecretvalue and issecretvalue(aura)) then return false end
        if not aura then return true end
        local name, spellID = readable(aura.name), readable(aura.spellId)
        local caster = readable(aura.sourceUnit)
        local owned = caster == "player" or readable(aura.isFromPlayerOrPlayerPet)
        for id, entry in pairs(db) do
            local dot = entry.mode == "dot" or arcaneBlastSelf(id, entry)
            if entry.mode ~= "cd" and entry.mode ~= "weapon" and unitFor(entry) == unit
                and dot == (filter ~= "HELPFUL")
                and (entry.mode ~= "dot" or unit == "player" or owned or filter == "HARMFUL|PLAYER")
                and (spellID == id or (arcaneBlastSelf(id, entry) and spellID == 400573) or (name and name == widgets[id].spellName)) then
                if spellID then ranks[id] = spellID end
                active[id] = aura
            end
        end
    end
    return true
end

local function wellRestedTracker(id, entry)
    return id == 429959 and entry.mode == "buff" and unitFor(entry) == "player"
end

local function refresh()
    wipe(active)
    wipe(unknown)
    local restricted = C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret()
    for id, w in pairs(widgets) do w.spellName, w.texture = spell(id) end
    local scanned = {}
    if not restricted then
        scanned.playerHelpful = scan("player", "HELPFUL")
        scanned.playerHarmful = scan("player", "HARMFUL")
        if UnitExists("target") then
            scanned.targetHelpful = scan("target", "HELPFUL")
            scanned.targetOwned = scan("target", "HARMFUL|PLAYER")
            scanned.targetHarmful = scan("target", "HARMFUL")
        end
    end
    for id, entry in pairs(db) do
        local unit = unitFor(entry)
        local exactResult = false
        if wellRestedTracker(id, entry) and not active[id] and C_UnitAuras.GetPlayerAuraBySpellID then
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            if ok and readable(aura) then
                active[id] = aura
                exactResult = true
            elseif ok and not (issecretvalue and issecretvalue(aura)) and aura == nil
                and (not restricted or (C_Secrets.ShouldSpellAuraBeSecret
                    and readable(C_Secrets.ShouldSpellAuraBeSecret(id)) == false)) then
                -- Well Rested is a single aura ID. A readable empty exact-ID
                -- lookup is enough to confirm absence without resolving a rank.
                exactResult = true
            end
        end
        if exactResult then
            unknown[id] = false
        elseif entry.mode ~= "cd" and entry.mode ~= "weapon" and not active[id] and not UnitExists(unit) then
            unknown[id] = true
        elseif entry.mode ~= "cd" and entry.mode ~= "weapon" and not active[id] then
            local name = widgets[id].spellName
            local known = name and C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name)
            local rank = ranks[id] or (known and known.spellID) or id
            if arcaneBlastSelf(id, entry) then rank = 400573 end
            local hidden = restricted and C_Secrets.ShouldSpellAuraBeSecret and C_Secrets.ShouldSpellAuraBeSecret(rank)
            local dot = entry.mode == "dot" or arcaneBlastSelf(id, entry)
            local scanOK
            if unit == "player" then
                if dot then scanOK=scanned.playerHarmful else scanOK=scanned.playerHelpful end
            elseif unit == "target" then
                if dot then scanOK=scanned.targetHarmful and scanned.targetOwned else scanOK=scanned.targetHelpful end
            end
            unknown[id] = restricted or not scanOK
            if not hidden then
                local dot = entry.mode == "dot" or arcaneBlastSelf(id, entry)
                local filter = dot and (unit == "target" and "HARMFUL|PLAYER" or "HARMFUL") or "HELPFUL"
                if name and C_UnitAuras.GetAuraDataBySpellName then
                    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, filter)
                    if ok then active[id] = readable(aura) end
                end
                if not active[id] then
                    local ok, aura
                    if unit == "player" and C_UnitAuras.GetPlayerAuraBySpellID then
                        ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, rank)
                    elseif C_UnitAuras.GetUnitAuraBySpellID then
                        ok, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, rank)
                    end
                    if ok and readable(aura) then
                        local matches = dot and readable(aura.isHarmful) or (not dot and readable(aura.isHelpful))
                        if matches and (not dot or unit == "player" or readable(aura.sourceUnit) == "player") then
                            active[id] = aura
                        end
                    elseif ok and (not issecretvalue or not issecretvalue(aura)) and aura == nil
                        and C_Secrets and C_Secrets.ShouldSpellAuraBeSecret and not hidden
                        and ((arcaneBlastSelf(id, entry) and rank == 400573) or (known and known.spellID == rank)) then
                        unknown[id] = false
                    end
                end
            end
        end
        if arcaneBlastSelf(id, entry) then
            active[id] = blastAura(active[id], restricted)
            unknown[id] = restricted and not active[id] or false
        end
    end
end
local function cooldown(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = readable(C_Spell.GetSpellCooldown(id))
        if info then return readable(info.startTime), readable(info.duration) end
    elseif GetSpellCooldown then
        local start, duration = GetSpellCooldown(id)
        return readable(start), readable(duration)
    end
end

-- Shoot can appear even on a GCD-filtered timer. Only suppress a readable
-- timer if its start and total duration match the shared lockout exactly.
local function sharedCooldown(id,start,duration)
    if not start or not duration then return nil end
    if duration <= 0 then return false end
    local gcdStart,gcdDuration = cooldown(61304)
    if start == gcdStart and duration == gcdDuration then return true end
    if id ~= 5019 then
        local shotStart,shotDuration = cooldown(5019)
        if start == shotStart and duration == shotDuration then return true end
    end
    if not gcdStart or not gcdDuration then return nil end
    return false
end

local priestRanks = {
    -- Missile Barrage's passive talent and the temporary proc have distinct IDs.
    [400588]={400589},
    [1248406]={19705,19706,19708,19709,19710,19711,24799,24870,25694,25941,
        1225778,1225779,1225780,1225782,1248420,1248421,1248422,1248688,
        1249519,1249520,1249521,1249523,1249907,1249926,1249927,
        1283082,1294007,1302064,1319310},
    [1243]={1244,1245,2791,10937,10938,25389},
    [17]={592,600,3747,6065,6066,10898,10899,10900,10901,25217,25218},
    [588]={7128,602,1006,10951,10952,25431},
    [2652]={19261,19262,19264,19265,19266,25461},
    [2944]={19276,19277,19278,19279,19280,25467},
    [589]={594,970,992,2767,10892,10893,10894,25367,25368},
    [14914]={15262,15263,15264,15265,15266,15267,15261,25384},
    [34914]={34916,34917},
}

local function numberMode(entry)
    if entry.number then return entry.number end
    if entry.mode == "stacks" then return "Stacks" end
    if entry.mode == "present" then return "None" end
    return "Duration"
end

-- Effects with useful defaults even before the character has applied them.
local upkeep = {
    [1243]=true,[21562]=true,[1459]=true,[23028]=true,[1126]=true,[21849]=true,
    [19740]=true,[19742]=true,[20217]=true,[20911]=true,[1038]=true,[19977]=true,
    [25782]=true,[25894]=true,[25898]=true,[25899]=true,[25895]=true,[25890]=true,
    [429959]=true,[1248406]=true,
}
local timedDots = {[703]=true,[1943]=true,[589]=true,[2944]=true,[14914]=true,[34914]=true}
for base, variants in pairs(priestRanks) do
    local category = upkeep[base] and upkeep or timedDots[base] and timedDots
    if category then for _,id in ipairs(variants) do category[id]=true end end
end
local function trackingDefaults(id)
    local family = rankFamilyByID[id]
    local base = family and family[1] or id
    if id==13750 then return "combo","player","Applied","Duration" end -- Adrenaline Rush
    if upkeep[id] or upkeep[base] then return "buff","player","Missing","None" end
    if timedDots[id] or timedDots[base] then return "dot","target","Applied","Duration" end
    if blastCasts[id] or id==400573 then return "dot","player","Applied","Stacks + swipe" end
    if wrathCasts[id] then return "cd","player","Applied","Duration" end
    if id and id>0 then
        local lookup = C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
        for _,unit in ipairs({"player","target"}) do
            if lookup then
                local ok,a = pcall(lookup,unit,id)
                if ok and readable(a) then
                    local harmful,helpful = readable(a.isHarmful),readable(a.isHelpful)
                    local duration,count = readable(a.duration),readable(a.applications)
                    if helpful and unit=="player" and duration and duration>=1800 then
                        return "buff","player","Missing","None"
                    elseif harmful or (helpful and unit=="player") then
                        return harmful and "dot" or "buff",unit,"Applied",
                            count and count>1 and "Stacks + swipe" or "Duration"
                    end
                end
            end
        end
        local harmful = C_Spell and C_Spell.IsSpellHarmful or IsHarmfulSpell
        if harmful then
            local ok,result = pcall(harmful,id)
            if ok and readable(result) then return "dot","target","Applied","Duration" end
        end
    end
    return "buff","player","Both","Duration"
end

local function missingClip(group,host,filter,ids,size)
    group:AddAuraGroup("Missing",filter,{
        candidateFilters={includeSpellIDs=ids}, maxFrameCount=1,
        layout={elementWidth=size+1,elementHeight=size},
        initializeFrame=function(button) button:SetSize(size+1,size); button:EnableMouse(false) end,
    })
    local clip=CreateFrame("Frame",nil,host,"DisableUntrustedLayoutScriptsTemplate")
    clip:EnableMouse(false)
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT",group,"TOPRIGHT",-1,0)
    clip:SetPoint("BOTTOMRIGHT",host,"BOTTOMRIGHT")
    return clip
end

local function buildAuraWidget(host, id, entry, learned)
    local size = entry.size
    -- Only the outer edit frame handles input. Native aura buttons can still
    -- show tooltips when their artwork is clipped or clicks alone are disabled.
    host:EnableMouse(false)
    host:SetAllPoints(host:GetParent())
    local unit = unitFor(entry)
    local filter = "HELPFUL"
    if entry.mode == "dot" or arcaneBlastSelf(id, entry) then filter = unit == "target" and "HARMFUL|PLAYER" or "HARMFUL" end
    local ids = {[id]=true}
    for _, rank in ipairs(rankFamilyByID[id] or {}) do ids[rank] = true end
    if arcaneBlastSelf(id, entry) then ids[400573] = true end
    for _, rank in ipairs(priestRanks[id] or {}) do ids[rank] = true end
    if learned then ids[learned] = true end
    if ranks[id] then ids[ranks[id]] = true end

    local group = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
    group:EnableMouse(false)
    host.auraContainer = group
    group:SetPoint("TOPLEFT", host, "TOPLEFT")
    if entry.mode=="combo" or entry.whenShown ~= "Missing" then
        local slot = group:AddAuraSlot("Active", filter, {
            candidateFilters = {includeSpellIDs = ids},
            initializeFrame = function(button)
                button:ClearAllPoints()
                button:SetAllPoints(host)
                button:EnableMouse(false)
                if entry.mode=="combo" and entry.showBuff==false then return end
                local icon = button:CreateTexture(nil, "ARTWORK")
                icon:SetAllPoints(button)
                icon:SetTexCoord(.07,.93,.07,.93)
                button:SetIcon(icon)
                -- The native slot can have its own layout bounds. Anchor the
                -- visible artwork to the same host as the custom indicators.
                fitIcon(icon,host,entry,size)
                frameArt(button,entry)
                button.actionBorder:SetAllPoints(host)
                button.edgeShade:SetAllPoints(host)
                if (numberMode(entry) == "Stacks + swipe" or (entry.mode=="combo" and entry.showSwipe~=false)) and button.SetDurationCooldown then
                    local swipe = CreateFrame("Cooldown",nil,button,"CooldownFrameTemplate")
                    swipe:SetAllPoints(icon)
                    swipe:SetHideCountdownNumbers(true)
                    swipe:SetDrawEdge(false)
                    swipe:EnableMouse(false)
                    button:SetDurationCooldown(swipe)
                end
                if numberMode(entry) ~= "None" then
                    local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                    text:SetPoint("CENTER",host,"CENTER")
                    styleNumber(text,(entry.textSize or 17)*size/32)
                    if numberMode(entry) == "Stacks" or numberMode(entry) == "Stacks + swipe" then button:SetApplicationCount(text,nil)
                    else button:SetDurationText(text,secondsOnly()) end
                end
            end,
        })
        assert(slot, "Forever did not create an aura slot")
        if entry.mode=="combo" then
            local absent=CreateFrame("AuraContainer",nil,host,"CustomAuraContainerTemplate")
            absent:EnableMouse(false)
            absent:SetPoint("TOPLEFT",host,"TOPLEFT")
            local clip=missingClip(absent,host,filter,ids,size)
            for _,state in ipairs({"ready","cooling"}) do
                local layer=CreateFrame("Frame",nil,clip)
                layer:EnableMouse(false)
                layer:SetAllPoints(host)
                layer.icon=layer:CreateTexture(nil,"ARTWORK")
                fitIcon(layer.icon,layer,entry,size)
                layer.icon:SetTexCoord(.07,.93,.07,.93)
                layer.icon:SetTexture(select(2,spell(id)) or 134400)
                frameArt(layer,entry)
                host[state]=layer
                layer:Hide()
            end
            local layer=host.cooling
            layer.label=layer:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
            layer.label:SetPoint("CENTER")
            styleNumber(layer.label,(entry.textSize or 17)*size/32)
            layer.timer=CreateFrame("Cooldown",nil,layer,"CooldownFrameTemplate")
            layer.timer:SetAllPoints(layer.icon)
            layer.timer:EnableMouse(false)
            layer.timer:SetHideCountdownNumbers(false)
            layer.timer:SetDrawSwipe(entry.showSwipe~=false)
            layer.timer:SetDrawEdge(false)
            layer.timer:SetDrawBling(false)
            styleCountdown(layer.timer,entry)
            absent:SetUnit(unit)
        elseif entry.whenShown ~= "Applied" then
            local idle = host:CreateTexture(nil,"BACKGROUND")
            idle:SetAllPoints(host)
            fitIcon(idle,host,entry,size)
            idle:SetTexture(select(2,spell(id)) or 134400)
            idle:SetTexCoord(.07,.93,.07,.93)
            idle:SetDesaturated(true)
            idle:SetAlpha(.45)
            frameArt(host,entry)
        end
        group:SetUnit(unit)
        return
    end
    local clip=missingClip(group,host,filter,ids,size)
    local icon = clip:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(host)
    fitIcon(icon,host,entry,size)
    icon:SetTexture(select(2, spell(id)) or 134400)
    icon:SetTexCoord(.07,.93,.07,.93)
    icon:SetDesaturated(true)
    frameArt(clip,entry)
    clip.actionBorder:SetAllPoints(host)
    clip.edgeShade:SetAllPoints(host)
    group:SetUnit(unit)
end

local function configureWidget(id,w,entry)
    if InCombatLockdown() then return end
    local learned = w.spellName and C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(w.spellName)
    local rank = learned and learned.spellID
    local key = table.concat({entry.mode,unitFor(entry),entry.whenShown or "Both",rank or 0,ranks[id] or 0,entry.radius or 0,entry.textSize or 17,numberMode(entry),entry.style or "Action bar",entry.size},":")
    if entry.mode=="combo" then key=key..tostring(entry.showBuff)..tostring(entry.showSwipe) end
    if w.engineKey == key then return end
    w.engineKey = key
    if w.reminder then w.reminder:Hide(); w.reminder = nil end
    -- Spell-ID filters cannot reliably detect secret harmful auras on the
    -- player. A native missing slot would incorrectly claim they are absent.
    if entry.mode == "cd" or entry.mode == "weapon" or arcaneBlastSelf(id, entry)
        or (entry.mode == "dot" and unitFor(entry) == "player" and entry.whenShown ~= "Applied") then return end
    local host = CreateFrame("Frame", nil, w, "DisableUntrustedLayoutScriptsTemplate")
    local ok, err = pcall(buildAuraWidget,host,id,entry,rank)
    if ok then w.reminder = host
    else
        host:Hide()
        print("SpellCue: aura widget setup failed for " .. id, tostring(err))
    end
end

local function poisonTooltip(hand)
    if not C_TooltipInfo or not C_TooltipInfo.GetInventoryItem then return nil end
    local inventorySlot = hand=="main" and 16 or 17
    local ok, tooltip = pcall(C_TooltipInfo.GetInventoryItem,"player",inventorySlot)
    if not ok or not readable(tooltip) then return nil end
    local lines = readable(tooltip.lines)
    if type(lines) ~= "table" then return nil end
    local info = C_Spell.GetSpellInfo(8679)
    local poisonName = info and readable(info.name)
    if not poisonName then return nil end
    for _,line in ipairs(lines) do
        if not readable(line) then return nil end
        local text = readable(line.leftText)
        if text and text:lower():find(poisonName:lower(),1,true) and text:find("%(") then
            return true
        end
    end
    return false
end

local function weaponPoison(id)
    local tracker=weaponTrackers[id]
    if not tracker then return nil end
    if C_Item and C_Item.GetWeaponEnchantInfo and Enum.WeaponSlot and Enum.ItemEnchantType then
        local slot=tracker.hand=="main" and Enum.WeaponSlot.MainHand or Enum.WeaponSlot.OffHand
        local ok, list=pcall(C_Item.GetWeaponEnchantInfo,slot)
        if not ok or not readable(list) or type(list)~="table" then return nil end
        local temporary
        local count=0
        for _,enchant in ipairs(list) do
            if not readable(enchant) then return nil end
            local present=readable(enchant.hasEnchant)
            local kind=readable(enchant.enchantType)
            local enchantID=readable(enchant.enchantID)
            if present==nil or kind==nil or (present and enchantID==nil) then return nil end
            if present and (kind==Enum.ItemEnchantType.Temporary or kind==Enum.ItemEnchantType.Imbue) then
                if instantPoisonIDs[enchantID] then
                    local milliseconds=readable(enchant.timeLeft)
                    return true, milliseconds and milliseconds/1000, readable(enchant.charges)
                end
                temporary=enchant
                count=count+1
            end
        end
        if count==0 then return false end
        local tooltipMatches=poisonTooltip(tracker.hand)
        if tooltipMatches==nil or (tooltipMatches and count>1) then return nil end
        if tooltipMatches then
            local milliseconds=readable(temporary.timeLeft)
            return true, milliseconds and milliseconds/1000, readable(temporary.charges)
        end
        return false
    end
    if not GetWeaponEnchantInfo then return nil end
    local ok, main, mainTime, mainCharges, mainID, off, offTime, offCharges, offID=pcall(GetWeaponEnchantInfo)
    if not ok then return nil end
    local present, milliseconds, charges, enchantID
    if tracker.hand=="main" then
        present, milliseconds, charges, enchantID=readable(main),readable(mainTime),readable(mainCharges),readable(mainID)
    else
        present, milliseconds, charges, enchantID=readable(off),readable(offTime),readable(offCharges),readable(offID)
    end
    if present==nil or (present and enchantID==nil) then return nil end
    if present then
        local matches = instantPoisonIDs[enchantID] or poisonTooltip(tracker.hand)
        if matches==nil then return nil end
        if matches then return true, milliseconds and milliseconds/1000, charges end
    end
    return false
end
local cooldownVisibilityCurves = {}
local function cooldownGate(duration, alpha)
    if not C_CurveUtil or not C_CurveUtil.CreateCurve then return nil end
    local curve = cooldownVisibilityCurves[alpha]
    if not curve then
        curve = C_CurveUtil.CreateCurve()
        curve:AddPoint(0,0)
        curve:AddPoint(0.001,alpha)
        cooldownVisibilityCurves[alpha] = curve
    end
    local ok, value = pcall(duration.EvaluateRemainingDuration,duration,curve)
    if ok then return true, value end
    return false
end

-- A wand shot can supply a secret shared lockout as a spell's cooldown.
-- Let the client evaluate its total length without exposing the secret value.
local lockoutCurves = {}
local function wandCooldownGate(duration, alpha, zero, inverse)
    if not (lastWandShot and GetTime()-lastWandShot < 3 and duration.EvaluateTotalDuration
        and C_CurveUtil and C_CurveUtil.CreateCurve and C_CurveUtil.EvaluateColorValueFromBoolean
        and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step) then return nil end
    local speed = UnitRangedDamage and readable(UnitRangedDamage("player"))
    local haste = UnitSpellHaste and readable(UnitSpellHaste("player")) or 0
    if type(speed) ~= "number" or speed <= 0 or speed >= 5
        or type(haste) ~= "number" or haste <= -100 then return nil end
    local threshold = math.max(speed, math.max(.75,1.5/(1+haste/100)))+.15
    local key = math.floor(threshold*20+.5)/20
    lockoutCurves[key] = lockoutCurves[key] or {}
    local index=inverse and -alpha or alpha
    local curve = lockoutCurves[key][index]
    if not curve then
        curve=C_CurveUtil.CreateCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0,inverse and alpha or 0)
        curve:AddPoint(key,inverse and 0 or alpha)
        lockoutCurves[key][index]=curve
    end
    local ok, total = pcall(duration.EvaluateTotalDuration,duration,curve,0)
    if not ok then return nil end
    local success, result=pcall(C_CurveUtil.EvaluateColorValueFromBoolean,zero,inverse and alpha or 0,total)
    if success then return result end
end

local function combatVisibility(entry)
    return entry.combatVisibility or (entry.combatOnly and "Combat only" or "Always")
end

local defaultTint = {.45,.75,1}
local function cooldownColor(id, entry)
    return (entry and entry.cdColor) or (wrathCasts[id] and "Grayscale" or "Original")
end

-- Tint a grayscale image so the original spell hue doesn't muddy a custom color.
-- Reset both properties when the icon is ready or the tracking mode changes.
local function colorIcon(icon,id,entry,onCooldown,missing)
    local style = onCooldown and cooldownColor(id,entry) or "Original"
    icon:SetDesaturated(style ~= "Original" or missing == true)
    if style == "Custom" then
        local tint = entry.cdTint or defaultTint
        icon:SetVertexColor(tint[1],tint[2],tint[3])
    else
        icon:SetVertexColor(1,1,1)
    end
end

-- In Both mode, a restricted timer can drive the colored layer's opacity
-- directly, leaving the full-color ready icon beneath it.
local function colorRestrictedCooldown(w,id,entry,duration)
    if cooldownColor(id,entry) == "Original" then return end
    local ok,alpha = cooldownGate(duration,1)
    if not ok then return end
    if not w.cooldownLayer then
        local layer = w:CreateTexture(nil,"ARTWORK",nil,1)
        layer:SetAllPoints(w.icon)
        layer:SetTexCoord(.07,.93,.07,.93)
        w.cooldownLayer = layer
    end
    local layer = w.cooldownLayer
    layer:SetTexture(w.texture or 134400)
    roundIcon(layer,w,entry.radius or 0)
    colorIcon(layer,id,entry,true)
    if pcall(layer.SetAlpha,layer,alpha) then layer:Show() end
end

-- These layers sit inside the native absent-buff clip. The active slot
-- therefore takes precedence even when aura data is restricted in combat.
local function drawCombo(host,id,entry,now)
    local ready,cooling=host.ready,host.cooling
    ready:Hide()
    cooling:Hide()
    cooling.timer:Hide()
    cooling.label:SetText("")
    local start,length=cooldown(id)
    local shared=sharedCooldown(id,start,length)
    colorIcon(cooling.icon,id,entry,true)
    if shared~=nil then
        local remaining=shared and 0 or math.max(0,start+length-now)
        if remaining>0 and entry.showCooling~=false then
            cooling.label:SetText(tostring(math.ceil(remaining)))
            if entry.showSwipe~=false then
                cooling.timer:SetHideCountdownNumbers(true)
                cooling.timer:SetCooldown(start,length)
                cooling.timer:Show()
            end
            cooling:SetAlpha(1)
            cooling:Show()
        elseif remaining==0 and entry.showReady then
            ready:SetAlpha(1)
            ready:Show()
        end
        return
    end
    local getDuration=C_Spell and C_Spell.GetSpellCooldownDuration
    if not getDuration then return end
    local ok,d=pcall(getDuration,id,true)
    if not ok or not readable(d) then return end
    local success,zero=pcall(d.IsZero,d)
    if not success then return end
    for _,state in ipairs({"ready","cooling"}) do
        local isReady=state=="ready"
        if (isReady and entry.showReady) or (not isReady and entry.showCooling~=false) then
            local alpha=wandCooldownGate(d,1,zero,isReady)
            if not (issecretvalue and issecretvalue(alpha)) and alpha==nil then
                if readable(zero)~=nil then alpha=(zero==isReady) and 1 or 0
                elseif C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean then
                    local valid,value=pcall(C_CurveUtil.EvaluateColorValueFromBoolean,zero,isReady and 1 or 0,isReady and 0 or 1)
                    if valid then alpha=value end
                end
            end
            if (issecretvalue and issecretvalue(alpha)) or alpha~=nil then
                local layer=host[state]
                layer:SetAlpha(alpha)
                layer:Show()
                if not isReady then
                    cooling.timer:SetHideCountdownNumbers(false)
                    if pcall(cooling.timer.SetCooldownFromDurationObject,cooling.timer,d) then cooling.timer:Show() end
                end
            end
        end
    end
end

local function drawPreview(w,id,entry,now)
    if w.reminder then w.reminder:Hide() end
    frameArt(w,entry)
    local mode=entry.mode
    local missing=entry.whenShown=="Missing" and mode~="cd" and mode~="combo"
    local timed=not missing and not (mode=="cd" and entry.whenShown=="Missing")
    local cooling=mode=="cd" and timed
    if mode=="combo" then
        cooling=entry.showBuff==false and entry.showCooling~=false
        timed=entry.showBuff~=false or cooling
    end
    local number=numberMode(entry)
    local start=now-(now-previewStarted)%12
    local label=""
    if timed then
        if number=="Stacks" or number=="Stacks + swipe" then label="3"
        elseif number=="Duration" then label=tostring(math.ceil(start+12-now)) end
    end
    w.icon:SetTexture(w.texture or 134400)
    colorIcon(w.icon,id,entry,cooling,missing)
    w.icon:Show()
    w.label:SetText(label)
    w:SetAlpha(entry.alpha*(missing and .45 or 1))
    local swipe=timed and (number=="Stacks + swipe" or mode=="combo" and entry.showSwipe~=false)
    if swipe then
        if not w.previewSwipe then
            w.previewSwipe=CreateFrame("Cooldown",nil,w,"CooldownFrameTemplate")
            w.previewSwipe:SetAllPoints(w.icon)
            w.previewSwipe:EnableMouse(false)
            w.previewSwipe:SetFrameLevel(w.timer:GetFrameLevel())
            w.previewSwipe:SetHideCountdownNumbers(true)
            w.previewSwipe:SetDrawEdge(false)
            w.previewSwipe:SetDrawBling(false)
        end
        if w.previewCycle~=start then
            w.previewSwipe:SetCooldown(start,12)
            w.previewCycle=start
        end
        w.previewSwipe:Show()
    elseif w.previewSwipe then
        w.previewSwipe:Hide()
    end
    w:Show()
end

local function targetUnavailable(entry)
    if unitFor(entry)~="target" or entry.mode=="cd" or entry.mode=="weapon" then return false end
    if not UnitExists("target") then return true end
    if entry.mode=="dot" then
        if UnitCanAttack and readable(UnitCanAttack("player","target"))==false then return true end
        if UnitIsDeadOrGhost and readable(UnitIsDeadOrGhost("target"))==true then return true end
    end
    return false
end

local function draw()
    setAnchor()
    local now = GetTime()
    for id, w in pairs(widgets) do
        local entry, aura = db[id], active[id]
        w.timer:Hide()
        if not previewStarted and w.previewSwipe then w.previewSwipe:Hide() end
        if w.cooldownLayer then w.cooldownLayer:Hide() end
        local visibility = combatVisibility(entry)
        local inCombat = UnitAffectingCombat("player")
        -- Well Rested uses the readable state in every display mode.
        local useDirect = (aura or not unknown[id]) and (wellRestedTracker(id, entry)
            or (entry.mode == "buff" and unitFor(entry) == "player" and entry.whenShown == "Missing"))
        if editing then
            if w.reminder then w.reminder:Hide() end
            frameArt(w,entry)
            w.icon:SetTexture(w.texture or 134400)
            colorIcon(w.icon,id,entry,false)
            w.icon:Show()
            w.label:SetText("")
            w:SetAlpha(math.max(.3,entry.alpha))
            w:Show()
        elseif previewStarted then
            drawPreview(w,id,entry,now)
        elseif targetUnavailable(entry)
            or ((visibility == "Combat only" and not inCombat)
            or (visibility == "Out of combat" and inCombat)) then
            w:Hide()
        elseif w.reminder and not useDirect then
            if w.actionBorder then w.actionBorder:Hide() end
            if w.edgeShade then w.edgeShade:Hide() end
            w.reminder:Show()
            if entry.mode=="combo" and w.reminder.cooling then drawCombo(w.reminder,id,entry,now) end
            w.icon:Hide()
            w.label:SetText("")
            w:SetAlpha(entry.alpha)
            w:Show()
        else
            if w.reminder then w.reminder:Hide() end
            frameArt(w,entry)
            w.icon:Show()
            local remaining, label, show = nil, "", false
            local nativeCooldownGate, restrictedBoth, nativeZero
            if entry.mode == "cd" then unknown[id] = false end
            if entry.mode == "weapon" then
                local present, timeLeft, charges = weaponPoison(id)
                unknown[id] = present == nil
                show = present == true
                remaining = timeLeft
                if show and numberMode(entry) == "Stacks" and charges then
                    label = tostring(charges)
                end
            elseif entry.mode == "cd" and wrathCasts[id] then
                -- Stay on the cast timer even when ready. Falling through to
                -- the native timer here shows Shoot's lockout on every shot.
                if wrathEnd and wrathEnd > now then
                    show, remaining = true, wrathEnd - now
                end
            elseif entry.mode == "cd" then
                local start, duration = cooldown(id)
                local shared = sharedCooldown(id,start,duration)
                local durationObject
                if not shared and C_Spell and C_Spell.GetSpellCooldownDuration then
                    local ok, value = pcall(C_Spell.GetSpellCooldownDuration,id,true)
                    if ok then durationObject=readable(value) end
                end
                local zero
                if durationObject then
                    local ok, value=pcall(durationObject.IsZero,durationObject)
                    if ok then nativeZero=value; zero=readable(value) end
                end
                if zero == nil and durationObject and entry.whenShown ~= "Missing" then
                    if entry.whenShown == "Applied" then nativeCooldownGate = durationObject
                    else restrictedBoth = durationObject end
                    if numberMode(entry) == "Duration" and w.timer.SetCooldownFromDurationObject then
                        w.timer:SetHideCountdownNumbers(false)
                        if pcall(w.timer.SetCooldownFromDurationObject,w.timer,durationObject) then w.timer:Show() end
                    end
                elseif zero ~= nil then
                    show = not zero
                    if show then
                        local ok, value=pcall(durationObject.GetRemainingDuration,durationObject)
                        if ok then remaining=readable(value) end
                        if numberMode(entry) == "Duration" and not remaining and w.timer.SetCooldownFromDurationObject then
                            w.timer:SetHideCountdownNumbers(false)
                            if pcall(w.timer.SetCooldownFromDurationObject,w.timer,durationObject) then w.timer:Show() end
                        end
                    end
                elseif not shared then
                    unknown[id] = shared == nil
                    if not unknown[id] and duration > 0 then
                        remaining = start + duration - now
                        show = remaining > 0
                    end
                end
            elseif aura then
                show = true
                local expires = readable(aura.expirationTime)
                if expires and expires > 0 then
                    remaining = expires - now
                    show = remaining > 0
                end
                if numberMode(entry) == "Stacks + swipe" then
                    local duration = readable(aura.duration)
                    if show and expires and duration and duration > 0 then
                        w.timer:SetHideCountdownNumbers(true)
                        w.timer:SetDrawSwipe(true)
                        w.timer:SetCooldown(expires-duration,duration)
                        w.timer:Show()
                    end
                end
                local instance = readable(aura.auraInstanceID)
                if not expires and instance and numberMode(entry) == "Duration"
                    and C_UnitAuras.GetAuraDuration and w.timer.SetCooldownFromDurationObject then
                    local duration = C_UnitAuras.GetAuraDuration(unitFor(entry), instance)
                    if duration then
                        w.timer:SetCooldownFromDurationObject(duration)
                        w.timer:Show()
                    end
                end
                local stacks = readable(aura.applications)
                if (numberMode(entry) == "Stacks" or numberMode(entry) == "Stacks + swipe") and not stacks and instance and C_UnitAuras.GetAuraApplicationDisplayCount then
                    local ok,value = pcall(C_UnitAuras.GetAuraApplicationDisplayCount,unitFor(entry),instance,1,999)
                    if ok then label=value else label="?" end
                end
                if (numberMode(entry) == "Stacks" or numberMode(entry) == "Stacks + swipe") and stacks then label = tostring(math.max(1, stacks)) end
                if (numberMode(entry) == "Stacks" or numberMode(entry) == "Stacks + swipe")
                    and not stacks and (not instance or not C_UnitAuras.GetAuraApplicationDisplayCount) then label = "?" end
            end
            if remaining and numberMode(entry) == "Duration" then
                label = tostring(math.max(0, math.ceil(remaining)))
            end
            w.icon:SetTexture((aura and readable(aura.icon)) or w.texture or 134400)
            local missing = entry.mode ~= "cd" and not show
            colorIcon(w.icon,id,entry,entry.mode == "cd" and (show or nativeCooldownGate ~= nil),missing)
            w:SetAlpha(entry.alpha * (missing and .45 or 1))
            if restrictedBoth then colorRestrictedCooldown(w,id,entry,restrictedBoth) end
            if nativeCooldownGate then
                local gate = wandCooldownGate(nativeCooldownGate,entry.alpha,nativeZero)
                local ok = (issecretvalue and issecretvalue(gate)) or gate ~= nil
                if not ok then ok,gate = cooldownGate(nativeCooldownGate, entry.alpha) end
                if ok and (issecretvalue and issecretvalue(gate) or gate ~= nil) then w:SetAlpha(gate) end
            end
            if show then w.label:SetText(label) elseif unknown[id] and entry.mode ~= "cd" then w.label:SetText("?") else w.label:SetText("") end
            if editing or nativeCooldownGate or (entry.mode == "weapon" and unknown[id])
                or ((not entry.whenShown or entry.whenShown == "Both") and (show or not unknown[id]))
                or (show and entry.whenShown == "Applied") or (not show and not unknown[id] and entry.whenShown == "Missing") then
                w:Show()
            else w:Hide() end
        end
    end
end

local function insert(id, mode, x, y)
    db[id] = {mode = mode, x = x, y = y - 100, size = 32, alpha = 1, screenAnchored = true}
    local inferred,unit,whenShown,number = trackingDefaults(id)
    if inferred==mode then
        db[id].unit,db[id].whenShown,db[id].number=unit,whenShown,number
    end
    make(id, db[id])
end

local function help()
    print("/pi edit (drag icons), /pi lock, /pi list")
    print("/pi diagnose <tracked spell ID>")
    print("/pi size <ID or all> <8-128>, /pi opacity <ID or all> <0-100>")
    print("/pi add <spell ID> <dot|buff|stacks|present|cd>, /pi remove <ID>")
end

SLASH_PRIESTINDICATORS1 = "/pi"
SlashCmdList.PRIESTINDICATORS = function(input)
    local cmd, key, value = input:lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)%s*$")
    local id = tonumber(key)
    if cmd == "diagnose" then
        local entry = id and db and db[id]
        if not entry then
            if id and PriestIndicatorsDisabled and PriestIndicatorsDisabled[id] then
                print("SpellCue diagnostic: ID", id, "is disabled on this character. Add it from the spell library to restore its settings.")
                return
            end
            print("SpellCue: use /pi list to find a tracked ID, then /pi diagnose <ID>.")
            return
        end
        refresh()
        local w, aura = widgets[id], active[id]
        print("SpellCue diagnostic:", w.spellName or id, "ID", id)
        print("  Settings:", entry.mode, unitFor(entry), entry.whenShown or "Both",
            numberMode(entry), combatVisibility(entry))
        print("  Layout:", math.floor(entry.x+.5), math.floor(entry.y+.5), "size:", entry.size,
            "frame:", w:IsShown() and "shown" or "hidden",
            "native:", w.reminder and w.reminder:IsShown() and "shown" or "hidden")
        local restricted = C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret()
        print("  Combat:", UnitAffectingCombat("player") and "yes" or "no",
            "aura restrictions:", readable(restricted) == nil and "unavailable"
                or restricted and "active" or "inactive")
        if entry.mode == "weapon" then
            local present, seconds, charges = weaponPoison(id)
            print("  Weapon enchant:", present == nil and "unavailable" or present and "applied" or "missing",
                "seconds:", seconds or "unavailable", "charges:", charges or "unavailable")
        elseif entry.mode == "cd" then
            local start, duration = cooldown(id)
            local shared = sharedCooldown(id,start,duration)
            print("  Cooldown API:", (start == nil or duration == nil) and "unavailable"
                or duration > 0 and "active" or "ready", "shared lockout:",
                shared == nil and "unavailable" or shared and "yes" or "no")
            if wrathCasts[id] then
                print("  Cast-based remaining:", wrathEnd and math.max(0,math.ceil(wrathEnd-GetTime())) or 0)
            end
        else
            print("  Direct aura:", not UnitExists(unitFor(entry)) and "unit unavailable"
                or aura and "applied" or unknown[id] and "unavailable" or "not found",
                "native display:", w.reminder and "configured; live state may be hidden" or "not configured")
            if aura then
                local spellID, count = readable(aura.spellId), readable(aura.applications)
                print("  Aura ID:", spellID or "unavailable", "stacks:", count or "unavailable")
            end
        end
        return
    elseif cmd == "arcane" then
        refresh()
        local now = GetTime()
        print("SpellCue: Arcane Blast", blast and blast.applications or 0, "stacks,",
            blast and math.max(0,math.ceil(blast.expirationTime-now)) or 0, "sec.",
            "Arcane Wrath cast timer:", math.max(0,math.ceil((wrathEnd or 0)-now)), "sec.")
        for k, e in pairs(db) do
            if arcaneBlastSelf(k,e) or wrathCasts[k] or blastCasts[k] then
                print(k, e.mode, unitFor(e), e.whenShown or "Both", numberMode(e), combatVisibility(e))
            end
        end
        return
    elseif cmd == "poison" then
        for id, tracker in pairs(weaponTrackers) do
            local present, seconds, charges = weaponPoison(id)
            local configured=db[id]
            print("SpellCue:",tracker.name,
                configured and ("tracked, show " .. (configured.whenShown or "Both")) or "not tracked")
            print("  Detection:",present==nil and "unavailable" or present and "applied" or "missing",
                "seconds:",seconds or "unavailable","charges:",charges or "unavailable")
            if C_Item and C_Item.GetWeaponEnchantInfo and Enum.WeaponSlot then
                local slot=tracker.hand=="main" and Enum.WeaponSlot.MainHand or Enum.WeaponSlot.OffHand
                local ok,list=pcall(C_Item.GetWeaponEnchantInfo,slot)
                if ok and readable(list) and type(list)=="table" then
                    print("  Enchant entries:",#list)
                    for _,enchant in ipairs(list) do
                        if readable(enchant) then
                            local function field(value)
                                value=readable(value)
                                if value==nil then return "unavailable" end
                                return tostring(value)
                            end
                            print("  ID:",field(enchant.enchantID),"type:",field(enchant.enchantType),
                                "present:",field(enchant.hasEnchant),"time:",field(enchant.timeLeft))
                        else print("  Enchant entry: unavailable") end
                    end
                else print("  Weapon API: unavailable") end
            end
            local tooltip=poisonTooltip(tracker.hand)
            print("  Tooltip:",tooltip==nil and "unavailable" or tooltip and "Instant Poison" or "no match")
        end
        return
    elseif cmd == "catalog" then
        local api, categories = C_CooldownViewer, Enum and Enum.CooldownViewerCategory
        if not (api and api.GetCooldownViewerCategorySet and api.GetCooldownViewerCooldownInfo and categories) then
            print("SpellCue: the Cooldown Manager catalog API is unavailable."); return
        end
        if InCombatLockdown() then print("Run /pi catalog outside combat."); return end
        local found, checked = {}, false
        for _, key in ipairs({"TrackedBuff", "TrackedBar", "HiddenAura"}) do
            if categories[key] then
                local ids = api.GetCooldownViewerCategorySet(categories[key], true)
                if ids then checked = true end
                for _, nativeID in ipairs(ids or {}) do
                    local info = api.GetCooldownViewerCooldownInfo(nativeID)
                    if info then
                        local function match(candidate)
                            if not candidate then return end
                            local name = spell(candidate)
                            for id, w in pairs(widgets) do
                                if id == candidate or (name and name == w.spellName) then found[id] = key end
                            end
                        end
                        match(info.spellID)
                        match(info.overrideSpellID)
                        for _, linked in ipairs(info.linkedSpellIDs or {}) do match(linked) end
                    end
                end
            end
        end
        if not checked then print("SpellCue: no aura catalog was available."); return end
        for id, entry in pairs(db) do
            if entry.mode ~= "cd" then print(widgets[id].spellName or id, found[id] or "no matching catalog entry") end
        end
        return
    elseif cmd == "status" then
        refresh()
        for k, e in pairs(db) do
            if e.mode ~= "cd" then
                local state = active[k] and "applied" or (unknown[k] and "unavailable" or "missing")
                if widgets[k].reminder then
                    state = "native " .. (e.whenShown or "Both") .. " widget configured"
                end
                print(widgets[k].spellName or k, unitFor(e), state)
            end
        end
        return
    elseif cmd == "edit" or cmd == "lock" then
        if previewStarted and previewExit then previewExit:Hide() end
        if cmd == "lock" and activeDrag then activeDrag.finishDrag() end
        editing = cmd == "edit"
        if editing and openLayoutControls then openLayoutControls()
        elseif not editing and closeLayoutControls then closeLayoutControls() end
        for k, w in pairs(widgets) do
            if not editing and GameTooltip:IsOwned(w) then GameTooltip:Hide() end
            layout(w, db[k])
        end
        print(editing and "Drag icons side by side to group. Click an icon to edit or ungroup. Press Esc to finish." or "SpellCue locked.")
    elseif cmd == "list" then
        for k, e in pairs(db) do print(k, spell(k) or "?", e.mode, e.size .. "px", math.floor(e.alpha * 100 + .5) .. "%") end
    elseif cmd == "size" or cmd == "opacity" then
        local n = tonumber(value)
        local size = cmd == "size"
        if not n or n < (size and 8 or 0) or n > (size and 128 or 100) or (key ~= "all" and not db[id]) then return help() end
        for k, e in pairs(db) do
            if key == "all" or k == id then
                if size then e.size = n; resizeRow(k) else e.alpha = n / 100 end
                layout(widgets[k], e)
            end
        end
    elseif cmd == "add" and id and id > 0 and id == math.floor(id)
        and ({dot=true, buff=true, stacks=true, present=true, cd=true})[value] then
        if db[id] then db[id].mode = value else insert(id, value, 0, 64) end
    elseif cmd == "remove" and db[id] then
        detachAura(id)
        if editing and selectLayoutAura then selectLayoutAura(nil) end
        widgets[id]:Hide()
        PriestIndicatorsDisabled[id] = db[id]
        widgets[id], db[id] = nil, nil
    else return help() end
    refresh()
    draw()
end

local function seedLibrary(add)
    local classIDs = addon.classSpells[select(2,UnitClass("player"))] or {}
    local classSet = {}
    for _,id in ipairs(classIDs) do classSet[id]=true end
    if select(2,UnitClass("player"))=="ROGUE" then
        for id,tracker in pairs(weaponTrackers) do add(id,tracker.name,1) end
    end
    -- Item and world buffs are not in the player's spellbook.
    add(429959)
    add(1248406)
    local book = C_SpellBook
    local bank = Enum.SpellBookSpellBank.Player
    for tab=1,book.GetNumSpellBookSkillLines() do
        local line = book.GetSpellBookSkillLineInfo(tab)
        if line then
            for slot=line.itemIndexOffset+1,line.itemIndexOffset+line.numSpellBookItems do
                local info = book.GetSpellBookItemInfo(slot,bank)
                if info and (info.itemType == Enum.SpellBookItemType.Spell or info.itemType == Enum.SpellBookItemType.FutureSpell) then
                    local id=info.spellID or info.actionID
                    add(id,nil,(classSet[id] or tab>1 and not line.isGuild) and 1 or 3,info.itemType==Enum.SpellBookItemType.Spell and not info.isOffSpec)
                elseif info and info.itemType == Enum.SpellBookItemType.Flyout and GetFlyoutInfo then
                    local _,_,count = GetFlyoutInfo(info.actionID)
                    for i=1,count or 0 do
                        local id, override, known = GetFlyoutSlotInfo(info.actionID,i)
                        if known then add(override and override > 0 and override or id,nil,tab>1 and 1 or 3,true) end
                    end
                end
            end
        end
    end
    for _,id in ipairs(classIDs) do add(id,nil,2) end
    for id in pairs(db) do add(id) end
    for id in pairs(PriestIndicatorsDisabled) do add(id,nil,0) end
end

local function trackedGridPage(total,page,capacity)
    local pages=math.max(1,math.ceil(total/capacity))
    page=math.max(1,math.min(page,pages))
    return page,pages,math.min(capacity,total-(page-1)*capacity)
end

local function trackedGridPosition(index,columns)
    columns=columns or 7
    return 8+(index%columns)*44,-8-math.floor(index/columns)*44
end

local function trackedGridColumns(width)
    return math.max(1,math.min(14,math.floor((width-10)/44)))
end

local function registerOptions()
    local canvas = CreateFrame("Frame")
    canvas.name = "SpellCue"
    local scroll = CreateFrame("ScrollFrame",nil,canvas,"ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT",-26,4)
    local panel = CreateFrame("Frame",nil,scroll)
    panel:SetSize(510,588)
    scroll:SetScrollChild(panel)
    scroll:HookScript("OnSizeChanged",function(_,width) panel:SetWidth(math.max(1,width)) end)
    local leftColumn=CreateFrame("Frame",nil,panel)
    leftColumn:SetPoint("TOPLEFT",panel,"TOPLEFT",20,0)
    leftColumn:SetPoint("BOTTOMRIGHT",panel,"BOTTOM",-16,0)
    local rightColumn=CreateFrame("Frame",nil,panel)
    rightColumn:SetPoint("TOPLEFT",panel,"TOP",16,0)
    rightColumn:SetPoint("BOTTOMRIGHT",panel,"BOTTOMRIGHT",-20,0)
    local function caption(text,x,y,parent)
        local f = (parent or panel):CreateFontString(nil,"OVERLAY","GameFontNormal")
        f:SetPoint("TOPLEFT",x,y)
        f:SetText(text)
        return f
    end
    local function button(text,x,y,width,click,parent)
        local b = CreateFrame("Button",nil,parent or panel,"UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT",x,y)
        b:SetSize(width,25)
        b:SetText(text)
        b:SetScript("OnClick",click)
        return b
    end
    local applyLive
    local function choice(label,column,y,values,displayLabel,tooltipText)
        local heading=caption(label,0,y,column)
        local control = CreateFrame("Frame",nil,panel,"SettingsDropdownWithButtonsTemplate")
        function control:ShowChoice(visible)
            heading:SetShown(visible)
            self:SetShown(visible)
        end
        control:SetPoint("TOPLEFT",column,"TOPLEFT",0,y-18)
        control:SetPoint("TOPRIGHT",column,"TOPRIGHT",0,y-18)
        control:SetHeight(24)
        function control:SetRightInset(inset)
            self:SetPoint("TOPRIGHT",column,"TOPRIGHT",-inset,y-18)
        end
        local dropdown = control.Dropdown
        dropdown:ClearAllPoints()
        dropdown:SetPoint("TOPLEFT",control,"TOPLEFT",23,0)
        dropdown:SetPoint("TOPRIGHT",control,"TOPRIGHT",-23,0)
        dropdown:SetHeight(24)
        local current = values[1]
        function control:SetChoice(value)
            current = value
            dropdown:GenerateMenu()
        end
        function control:GetChoice()
            return current
        end
        function control:RefreshLabels()
            dropdown:GenerateMenu()
        end
        local function selectValue(value)
            current = value
            if applyLive then applyLive(false) end
        end
        dropdown:SetupMenu(function(_,root)
            for _,value in ipairs(values) do
                root:CreateRadio(displayLabel and displayLabel(value) or value,
                    function(option) return current == option end,selectValue,value)
            end
        end)
        control:SetSteppersShown(true)
        local function step(direction)
            for index,value in ipairs(values) do
                if current == value then
                    selectValue(values[(index-1+direction)%#values+1])
                    dropdown:GenerateMenu()
                    return
                end
            end
        end
        for _,item in ipairs({{control.DecrementButton,-1,"LEFT"},{control.IncrementButton,1,"RIGHT"}}) do
            local arrow,direction,side = unpack(item)
            arrow:ClearAllPoints()
            arrow:SetPoint(side,control,side)
            arrow:SetSize(21,24)
            arrow:SetScript("OnClick",function() step(direction) end)
        end
        local descriptions = {
            ["Combat visibility"]="Choose when this indicator can appear.",
            Scope="Choose whether this aura is tracked by this character or all characters.",
            Style="Choose an action bar frame or shaded edges.",
            Track="Track a helpful buff, harmful debuff, or spell cooldown.",
            ["Watch on"]="Check the aura on yourself or your current target.",
            ["Cooldown color"]="Change the icon while the spell is on cooldown. For Custom, click the color square.",
            ["Show when"]="Show the indicator while applied, while absent, or in both states.",
            ["Show number"]="Show remaining time, stack count, or no number.",
        }
        dropdown:HookScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(label)
            GameTooltip:AddLine(tooltipText and tooltipText() or descriptions[label],1,.82,0,true)
            GameTooltip:Show()
        end)
        dropdown:HookScript("OnLeave",function() GameTooltip:Hide() end)
        return control
    end
    local nativeEditing = false
    local function numericSlider(parent,title,minValue,maxValue,onChange)
        local popup = parent ~= panel
        local control = CreateFrame("Frame",nil,parent,"MinimalSliderWithSteppersTemplate")
        control:SetPoint("TOPLEFT",title,"BOTTOMLEFT",0,popup and -6 or -9)
        control:SetSize(popup and 190 or 192,popup and 18 or 20)
        control:SetScale(popup and .85 or .75)
        control:Init(minValue,minValue,maxValue,maxValue-minValue,{})
        control.Slider:SetObeyStepOnDrag(true)

        -- Keep the field at the parent scale, independent of slider scaling.
        local input=CreateFrame("EditBox",nil,parent,"InputBoxTemplate")
        input:SetPoint("LEFT",control,"RIGHT",11,0)
        input:SetSize(34,21)
        input:SetAutoFocus(false)
        input:SetNumeric(true)
        input:SetMaxLetters(3)
        input:SetFontObject(GameFontNormal)
        input:SetJustifyH("CENTER")
        local original,syncing
        local function display(value)
            input:SetText(tostring(math.floor(value+.5)))
        end
        local function validNumber()
            local n=tonumber(input:GetText())
            if n and n>=minValue and n<=maxValue and n==math.floor(n) then return n end
        end
        local function applyNumber(n)
            if not n or n==control.Slider:GetValue() then return end
            -- Programmatic changes can fire the slider callback. Apply once
            -- without rewriting the edit box while the user is still typing.
            syncing=true
            control:SetValue(n)
            syncing=false
            if onChange then onChange(n) end
        end
        function control:LoadNumber(value)
            -- A selection change must not submit the old field to the new aura.
            original=nil
            input:ClearFocus()
            syncing=true
            self:SetValue(value)
            syncing=false
            display(value)
        end
        function control:ShowNumber(visible)
            self:SetShown(visible)
            input:SetShown(visible)
        end
        control:RegisterCallback("OnValueChanged",function(_,value)
            if syncing then return end
            display(value)
            if onChange then onChange(value) end
        end)
        input:SetScript("OnEditFocusGained",function(self)
            original=control.Slider:GetValue()
            self:HighlightText()
        end)
        input:SetScript("OnTextChanged",function(_,userInput)
            if userInput then applyNumber(validNumber()) end
        end)
        input:SetScript("OnEditFocusLost",function(self)
            if original then
                local n=validNumber() or original
                original=nil
                applyNumber(n)
                display(n)
            end
            self:HighlightText(0,0)
        end)
        input:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        input:SetScript("OnEscapePressed",function(self)
            -- The layout editor saves valid input on Esc. Regular settings
            -- retain the usual cancel behavior for an individual field.
            if not popup and original then display(original) end
            self:ClearFocus()
            if popup and editing and not nativeEditing then SlashCmdList.PRIESTINDICATORS("lock") end
        end)
        input:SetScript("OnHide",function(self) self:ClearFocus() end)
        display(minValue)
        return control
    end
    local function slider(label,column,y,minValue,maxValue)
        local control=numericSlider(panel,caption(label,0,y,column),minValue,maxValue,function()
            if applyLive then applyLive(false) end
        end)
        local function resize(_,width)
            control:SetWidth(math.max(80,(width-45)/.75))
        end
        column:HookScript("OnSizeChanged",resize)
        resize(column,column:GetWidth())
        return control
    end
    local trackedHeading=caption("Tracked spells",0,-62,leftColumn)
    trackedHeading:SetFontObject(GameFontNormalLarge)
    local category
    previewExit=CreateFrame("Button","SpellCueFinishPreview",UIParent,"UIPanelButtonTemplate")
    previewExit:SetFrameStrata("FULLSCREEN_DIALOG")
    previewExit:SetSize(170,30)
    previewExit:SetPoint("TOP",UIParent,"TOP",0,-64)
    previewExit:SetText("End preview (Esc)")
    previewExit:Hide()
    table.insert(UISpecialFrames,"SpellCueFinishPreview")
    previewExit:SetScript("OnClick",function(self) self:Hide() end)
    previewExit:SetScript("OnHide",function()
        previewStarted=nil
        draw()
    end)
    local done=CreateFrame("Button","PriestIndicatorsFinishLayout",UIParent,"UIPanelButtonTemplate")
    done:SetFrameStrata("FULLSCREEN_DIALOG")
    done:SetSize(155,30)
    done:SetPoint("TOP",UIParent,"TOP",0,-64)
    done:SetText("Finish layout (Esc)")
    done:Hide()
    -- Let WoW handle Escape without rebinding a key or capturing chat input.
    table.insert(UISpecialFrames,"PriestIndicatorsFinishLayout")
    done:SetScript("OnHide",function(self)
        if editing and not nativeEditing and not self:IsShown() then
            SlashCmdList.PRIESTINDICATORS("lock")
        end
    end)
    local editHint=UIParent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    editHint:SetPoint("TOP",UIParent,"TOP",0,-100)
    editHint:SetTextColor(.65,.88,1)
    editHint:Hide()
    local function showEditHint()
        editHint:SetText(next(db) and "Drag to a HUD edge to snap   •   Drop side by side to group   •   Click to edit or ungroup" or "No tracked auras. Add a spell in SpellCue settings.")
        editHint:Show()
    end
    local openSpellSettings
    local editor = CreateFrame("Frame",nil,UIParent,"BackdropTemplate")
    editor:SetSize(250,260)
    editor:SetClampedToScreen(true)
    editor:EnableMouse(true)
    editor:SetFrameStrata("FULLSCREEN_DIALOG")
    editor:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",edgeSize=24,
        insets={left=5,right=5,top=5,bottom=5}})
    editor:Hide()
    local dismiss=CreateFrame("Button",nil,editor,"UIPanelCloseButton")
    dismiss:SetPoint("TOPRIGHT",-3,-3)
    dismiss:SetScript("OnClick",function() selectLayoutAura(nil) end)
    local editorTitle=editor:CreateFontString(nil,"OVERLAY","GameFontNormal")
    editorTitle:SetPoint("TOP",0,-18)
    editorTitle:SetWidth(188)
    editorTitle:SetWordWrap(false)
    local editorID, loadingEditor
    local controls={}
    local function layoutSlider(label,key,minValue,maxValue,y)
        local title=editor:CreateFontString(nil,"OVERLAY","GameFontNormal")
        title:SetPoint("TOPLEFT",20,y)
        title:SetText(label)
        controls[key]=numericSlider(editor,title,minValue,maxValue,function(value)
            if loadingEditor or not editorID or not db[editorID] then return end
            local entry=db[editorID]
            entry[key]=key=="alpha" and value/100 or value
            if key=="size" then resizeRow(editorID) end
            layout(widgets[editorID],entry)
            if not InCombatLockdown() then configureWidget(editorID,widgets[editorID],entry) end
            draw()
        end)
    end
    layoutSlider("Size","size",8,128,-44)
    layoutSlider("Opacity %","alpha",0,100,-91)
    layoutSlider("Corner radius","radius",0,16,-138)
    layoutSlider("Number size","textSize",8,28,-185)
    local editorGapTitle=editor:CreateFontString(nil,"OVERLAY","GameFontNormal")
    editorGapTitle:SetPoint("TOPLEFT",20,-232)
    editorGapTitle:SetText("Row gap")
    local editorGap=numericSlider(editor,editorGapTitle,0,128,function(value)
        if loadingEditor or not editorID or not db[editorID] or not db[editorID].row then return end
        local row=rowOf(editorID)
        arrangeRow(row,row[1],value)
        draw()
    end)
    local fullSettings=CreateFrame("Button",nil,editor,"UIPanelButtonTemplate")
    fullSettings:SetSize(110,25)
    fullSettings:SetPoint("BOTTOMRIGHT",-12,18)
    fullSettings:SetText("Full settings")
    local settingsArrow=fullSettings:CreateTexture(nil,"OVERLAY")
    settingsArrow:SetSize(9,12)
    settingsArrow:SetPoint("RIGHT",-8,0)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-icon-forwardarrow") then
        settingsArrow:SetAtlas("common-icon-forwardarrow")
    else
        settingsArrow:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    end
    local settingsText=fullSettings:GetFontString()
    settingsText:ClearAllPoints()
    settingsText:SetPoint("CENTER",fullSettings,"CENTER",-5,0)
    fullSettings:SetScript("OnClick",function()
        if editorID and openSpellSettings then openSpellSettings(editorID) end
    end)
    local ungroup=CreateFrame("Button",nil,editor,"UIPanelButtonTemplate")
    ungroup:SetSize(110,25)
    ungroup:SetPoint("BOTTOMLEFT",12,18)
    ungroup:SetText("Ungroup row")
    ungroup:SetScript("OnClick",function()
        if not editorID or not db[editorID] then return end
        -- Splitting the row leaves every icon exactly where it is.
        for _,id in ipairs(rowOf(editorID)) do
            db[id].row,db[id].rowGap=nil,nil
        end
        selectLayoutAura(nil)
    end)
    local function placeEditor(entry)
        -- Try the four sides, preferring a clear view of other editable icons.
        -- Anchor to the screen so the size slider stays under the cursor.
        local x,y=entry.x,entry.y
        local margin=entry.size/2+12
        if entry.row then
            for _,e in pairs(db) do
                if e.row==entry.row then margin=math.max(margin,e.size/2+12) end
            end
        end
        local hw,hh=editor:GetWidth()/2,editor:GetHeight()/2
        local maxX,maxY=UIParent:GetWidth()/2-hw,UIParent:GetHeight()/2-hh
        local bestX,bestY,bestCount
        local function candidate(dx,dy)
            local px,py=x+dx,y+dy
            if (dx~=0 and math.abs(px)>maxX) or (dy~=0 and math.abs(py)>maxY) then return end
            px=math.max(-maxX,math.min(maxX,px))
            py=math.max(-maxY,math.min(maxY,py))
            local count=0
            for _,other in pairs(db) do
                if math.abs(other.x-px)<hw+other.size/2 and math.abs(other.y-py)<hh+other.size/2 then
                    count=count+1
                end
            end
            if not bestCount or count<bestCount then
                bestX,bestY,bestCount=px,py,count
            end
        end
        if not entry.row then candidate(hw+margin,0); candidate(-hw-margin,0) end
        candidate(0,-hh-margin)
        candidate(0,hh+margin)
        if entry.row then candidate(hw+margin,0); candidate(-hw-margin,0) end
        editor:ClearAllPoints()
        editor:SetPoint("CENTER",UIParent,"CENTER",bestX or x,bestY or y)
    end
    selectLayoutAura=function(id)
        if not id or not db[id] then editorID=nil; editor:Hide(); return end
        editorID=id
        local entry=db[id]
        ungroup:SetShown(entry.row~=nil)
        editor:SetHeight(entry.row and 330 or 286)
        placeEditor(entry)
        editorTitle:SetText(spell(id) or tostring(id))
        loadingEditor=true
        controls.size:LoadNumber(entry.size)
        controls.alpha:LoadNumber(math.floor(entry.alpha*100+.5))
        controls.radius:LoadNumber(entry.radius or 0)
        controls.textSize:LoadNumber(entry.textSize or 17)
        editorGap:LoadNumber(entry.rowGap or 0)
        editorGap:ShowNumber(entry.row~=nil)
        editorGapTitle:SetShown(entry.row~=nil)
        loadingEditor=false
        editor:Show()
    end
    openLayoutControls=function()
        done:SetShown(not nativeEditing)
        showEditHint()
    end
    closeLayoutControls=function()
        editor:Hide()
        editorID=nil
        done:Hide()
        editHint:Hide()
    end
    local function finish()
        SlashCmdList.PRIESTINDICATORS("lock")
        if category then Settings.OpenToCategory(category:GetID()) end
    end
    done:SetScript("OnClick",finish)
    local function startLayout()
        if SettingsPanel then HideUIPanel(SettingsPanel) end
        SlashCmdList.PRIESTINDICATORS("edit")
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter",function()
            nativeEditing=true
            SlashCmdList.PRIESTINDICATORS("edit")
        end,frame)
        EventRegistry:RegisterCallback("EditMode.Exit",function()
            nativeEditing=false
            if editing then SlashCmdList.PRIESTINDICATORS("lock") end
        end,frame)
    end

    local selected, entries, libraryRow = nil, {}, 0
    local updating = false
    local preview = CreateFrame("Frame",nil,panel)
    preview:SetSize(32,32)
    preview.icon=preview:CreateTexture(nil,"ARTWORK")
    preview.icon:SetAllPoints()
    preview.icon:SetTexCoord(.07,.93,.07,.93)
    preview.text=preview:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    preview.text:SetPoint("CENTER")
    local title=caption("Preview",350,-62)
    title:SetFontObject(GameFontNormalLarge)
    title:SetJustifyH("LEFT")
    local function updatePreview(id, entry)
        if not id then preview:Hide(); return end
        entry = entry or {size=32,alpha=1,radius=0,textSize=17}
        local previewSize = math.min(entry.size,80)
        preview:SetSize(previewSize,previewSize)
        preview:SetAlpha(entry.alpha)
        preview.icon:SetTexture(select(2,spell(id)) or 134400)
        colorIcon(preview.icon,id,entry,entry.mode=="cd")
        fitIcon(preview.icon,preview,entry,previewSize)
        frameArt(preview,entry)
        styleNumber(preview.text,(entry.textSize or 17)*previewSize/32)
        preview.text:SetText(numberMode(entry) == "None" and "" or (numberMode(entry) == "Stacks" or numberMode(entry) == "Stacks + swipe") and "3" or "12")
        preview:Show()
    end
    local cells, libraryColumns, libraryRows, trackedPageSize = {}, 10, 8, 13
    local trackedColumns=7
    local pageSize=libraryColumns*libraryRows
    local libraryPopup=CreateFrame("Frame","SpellCueLibraryPopup",canvas,"BackdropTemplate")
    libraryPopup:SetSize(560,526)
    libraryPopup:SetFrameStrata("FULLSCREEN_DIALOG")
    libraryPopup:SetClampedToScreen(true)
    libraryPopup:EnableMouse(true)
    libraryPopup:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile="Interface\\DialogFrame\\UI-DialogBox-Gold-Border",edgeSize=24,
        insets={left=6,right=6,top=6,bottom=6}})
    libraryPopup:SetBackdropColor(1,1,1,1)
    libraryPopup:Hide()
    table.insert(UISpecialFrames,"SpellCueLibraryPopup")
    caption("Spell library",16,-14,libraryPopup)
    local libraryInset=CreateFrame("Frame",nil,libraryPopup,"InsetFrameTemplate")
    libraryInset:SetPoint("TOPLEFT",8,-64)
    libraryInset:SetPoint("BOTTOMRIGHT",-8,40)
    local libraryScroll=CreateFrame("EventFrame",nil,libraryInset,"MinimalScrollBar")
    libraryScroll:SetPoint("TOPRIGHT",-12,-10)
    libraryScroll:SetPoint("BOTTOMRIGHT",-12,10)
    local closeLibrary=CreateFrame("Button",nil,libraryPopup,"UIPanelButtonTemplate")
    closeLibrary:SetPoint("BOTTOMRIGHT",-12,9)
    closeLibrary:SetSize(100,25)
    closeLibrary:SetText("Close")
    closeLibrary:SetScript("OnClick",function() libraryPopup:Hide() end)
    preview:SetPoint("TOPLEFT",title,"BOTTOMLEFT",0,-6)
    local kind=choice("Track",leftColumn,-294,{"Buff","Debuff","Cooldown","Buff + cooldown"})
    local unit=choice("Watch on",rightColumn,-294,{"Self","Target"})
    local cdStyle=choice("Cooldown color",rightColumn,-294,{"Original","Grayscale","Custom"})
    local swatch=CreateFrame("Button",nil,panel,"BackdropTemplate")
    swatch:SetPoint("LEFT",cdStyle,"RIGHT",8,0)
    swatch:SetSize(22,22)
    swatch:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    swatch:SetBackdropBorderColor(.85,.72,.45,1)
    swatch:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square","ADD")
    local rule=choice("Show when",leftColumn,-347,{"Applied","Absent","Both"},
        function(value)
            if kind:GetChoice()=="Cooldown" then
                if value=="Applied" then return "On cooldown" end
                if value=="Absent" then return "Ready" end
            end
            return value
        end,
        function()
            if kind:GetChoice()=="Cooldown" then
                return "Show the indicator when the spell is on cooldown, ready to use, or in both states."
            end
            return "Show the indicator while applied, while absent, or in both states."
        end)
    local numbers=choice("Show number",rightColumn,-347,{"Duration","Stacks","Stacks + swipe","None"})
    local states={}
    for i,option in ipairs({
        {"showBuff","Buff active","Show the icon and the time left on your buff while it is active."},
        {"showCooling","On cooldown","After the buff ends, show how long you must wait before you can use the ability again."},
        {"showReady","Ready","Show the icon without a timer when the buff is inactive and the ability is ready to use."},
        {"showSwipe","Show swipe","Draw a radial sweep across the icon as the buff or cooldown counts down. Turn this off to keep just the countdown number."},
    }) do
        local check=CreateFrame("CheckButton",nil,panel,"UICheckButtonTemplate")
        check:SetSize(24,24)
        check:SetPoint("TOPLEFT",i%2==1 and leftColumn or rightColumn,"TOPLEFT",0,-346-math.floor((i-1)/2)*27)
        local label=check:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        label:SetPoint("LEFT",check,"RIGHT",2,0)
        label:SetText(option[2])
        check:SetHitRectInsets(0,-math.ceil(label:GetStringWidth())-4,0,0)
        local title,description=option[2],option[3]
        check:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(title)
            GameTooltip:AddLine(description,1,1,1,true)
            GameTooltip:Show()
        end)
        check:SetScript("OnLeave",function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        check:SetChecked(i~=3)
        check:SetScript("OnClick",function() if applyLive then applyLive(false) end end)
        states[option[1]]=check
    end
    local previousCooldownRule
    local function showColorControls(entry)
        local combo=kind:GetChoice()=="Buff + cooldown"
        local cd=combo or kind:GetChoice()=="Cooldown"
        local cooldownRule=kind:GetChoice()=="Cooldown"
        if cooldownRule~=previousCooldownRule then
            previousCooldownRule=cooldownRule
            rule:RefreshLabels()
        end
        rule:ShowChoice(not combo)
        numbers:ShowChoice(not combo)
        for _,check in pairs(states) do check:SetShown(combo) end
        unit:ShowChoice(not cd)
        cdStyle:ShowChoice(cd)
        local custom=cd and cdStyle:GetChoice()=="Custom"
        cdStyle:SetRightInset(custom and 30 or 0)
        swatch:SetShown(custom)
        local rgb=entry and entry.cdTint or defaultTint
        swatch:SetBackdropColor(rgb[1],rgb[2],rgb[3],1)
    end
    swatch:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText("Choose cooldown color")
        GameTooltip:Show()
    end)
    swatch:SetScript("OnLeave",function() GameTooltip:Hide() end)
    swatch:SetScript("OnClick",function()
        local id,entry=selected,db[selected]
        if not entry or (entry.mode~="cd" and entry.mode~="combo") or not ColorPickerFrame or not ColorPickerFrame.SetupColorPickerAndShow then return end
        GameTooltip:Hide()
        local previous=entry.cdTint
        local rgb=previous or defaultTint
        local function setTint(value)
            if db[id]~=entry then return end
            entry.cdTint=value
            if selected==id then
                showColorControls(entry)
                updatePreview(id,entry)
            end
            draw()
        end
        ColorPickerFrame:SetupColorPickerAndShow({
            r=rgb[1],g=rgb[2],b=rgb[3],hasOpacity=false,
            swatchFunc=function() setTint({ColorPickerFrame:GetColorRGB()}) end,
            cancelFunc=function() setTint(previous) end,
        })
    end)
    showColorControls(nil)
    local size=slider("Size",leftColumn,-406,8,128)
    local alpha=slider("Opacity %",rightColumn,-406,0,100)
    local radius=slider("Radius",leftColumn,-458,0,16)
    local font=slider("Text",rightColumn,-458,8,28)
    local appearance=choice("Style",leftColumn,-510,{"Action bar","Shaded"})
    caption("Characters",0,-234,leftColumn)
    local scopeValue="This character"
    local scopeButtons={}
    local scope={}
    function scope:SetChoice(value)
        scopeValue=value
        for label,button in pairs(scopeButtons) do button:SetChecked(label==value) end
    end
    function scope:GetChoice() return scopeValue end
    for index,label in ipairs({"This character","All characters"}) do
        local radio=CreateFrame("CheckButton",nil,panel)
        radio:SetSize(22,22)
        radio:SetPoint("TOPLEFT",index==1 and leftColumn or rightColumn,"TOPLEFT",0,-253)
        radio:SetNormalTexture("Interface\\Buttons\\UI-RadioButton")
        radio:SetCheckedTexture("Interface\\Buttons\\UI-RadioButton")
        radio:GetNormalTexture():SetTexCoord(0,.25,0,1)
        radio:GetCheckedTexture():SetTexCoord(.25,.5,0,1)
        local text=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        text:SetPoint("LEFT",radio,"RIGHT",3,0)
        text:SetText(label)
        radio:SetScript("OnClick",function()
            scope:SetChoice(label)
            if applyLive then applyLive(false) end
        end)
        scopeButtons[label]=radio
    end
    local combatMode=choice("Combat visibility",rightColumn,-510,{"Always","Combat only","Out of combat"})
    local status=caption("",0,-565,leftColumn)
    local function selectSpell(id)
        updating=true
        selected=id
        local e=db[id] or PriestIndicatorsDisabled[id]
        local mode,watch,whenShown,number
        if e then
            mode,watch,whenShown,number=e.mode,unitFor(e),e.whenShown or "Both",numberMode(e)
        else
            mode,watch,whenShown,number=trackingDefaults(id)
        end
        kind:SetChoice(mode=="combo" and "Buff + cooldown" or mode=="dot" and "Debuff" or mode=="cd" and "Cooldown" or "Buff")
        unit:SetChoice(watch=="target" and "Target" or "Self")
        rule:SetChoice(whenShown=="Missing" and "Absent" or whenShown)
        numbers:SetChoice(number)
        size:LoadNumber(e and e.size or 32)
        alpha:LoadNumber(math.floor((e and e.alpha or 1)*100+.5))
        radius:LoadNumber(e and e.radius or 0)
        font:LoadNumber(e and e.textSize or 17)
        combatMode:SetChoice(e and combatVisibility(e) or "Always")
        appearance:SetChoice(e and e.style or "Action bar")
        states.showBuff:SetChecked(not e or e.showBuff~=false)
        states.showCooling:SetChecked(not e or e.showCooling~=false)
        states.showReady:SetChecked(e and e.showReady or false)
        states.showSwipe:SetChecked(not e or e.showSwipe~=false)
        cdStyle:SetChoice(mode=="combo" and not (e and e.cdColor) and "Grayscale" or cooldownColor(id,e))
        showColorControls(e)
        local selectedScope = id and defaultScope(id,e) or "character"
        scope:SetChoice(selectedScope=="all" and "All characters" or "This character")
        updatePreview(id,e)
        status:SetText("")
        for _,cell in ipairs(cells) do cell.marker:SetShown(id~=nil and cell.id==id) end
        updating=false
    end
    local search = CreateFrame("EditBox",nil,libraryPopup,"InputBoxTemplate")
    search:SetPoint("TOPLEFT",18,-32)
    search:SetSize(520,25)
    search:SetAutoFocus(false)
    search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    local hint = caption("Search by name",24,-38,libraryPopup)
    local trackedPage, trackedIDs = 1, {}
    local trackedCounter = caption("",150,-197)
    local drop = CreateFrame("Frame",nil,panel,"BackdropTemplate")
    drop:SetPoint("TOPLEFT",leftColumn,"TOPLEFT",0,-83)
    drop:SetPoint("TOPRIGHT",leftColumn,"TOPRIGHT",0,-83)
    drop:SetHeight(104)
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT",rightColumn,"TOPLEFT",0,-62)
    title:SetPoint("TOPRIGHT",rightColumn,"TOPRIGHT",0,-62)
    trackedCounter:ClearAllPoints()
    trackedCounter:SetPoint("TOP",drop,"BOTTOM",0,-10)
    libraryPopup:SetPoint("TOPLEFT",drop,"TOPRIGHT",10,0)
    drop:SetBackdrop({
        bgFile="Interface\\QuestFrame\\UI-QuestLog-BookPanel",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
        tile=true,tileSize=256,edgeSize=14,
        insets={left=5,right=5,top=5,bottom=5},
    })
    drop:SetBackdropColor(.48,.39,.27,.9)
    drop:SetBackdropBorderColor(.65,.52,.34,1)
    local empty = drop:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    empty:SetPoint("CENTER",drop,"CENTER",-10,5)
    empty:SetWidth(190)
    empty:SetJustifyH("CENTER")
    empty:SetText("Press + to add spells")
    local addButton=CreateFrame("Button",nil,drop)
    addButton:SetSize(38,38)
    -- Prefer the same modern red-button atlas family as the settings close
    -- button (RedButton-Exit), with Blizzard's own plus glyph.
    local atlasInfo=C_Texture and C_Texture.GetAtlasInfo
    local redPlus=atlasInfo and (atlasInfo("128-RedButton-Plus") and "128-RedButton-Plus"
        or atlasInfo("RedButton-Plus") and "RedButton-Plus")
    if redPlus then
        addButton:SetNormalAtlas(redPlus)
        addButton:SetPushedAtlas(atlasInfo(redPlus.."-pressed") and redPlus.."-pressed" or redPlus)
        local highlight=atlasInfo("128-RedButton-Highlight") and "128-RedButton-Highlight" or "RedButton-Highlight"
        if atlasInfo(highlight) then addButton:SetHighlightAtlas(highlight,"ADD") end
    else
        addButton:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
        addButton:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
        addButton:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight","ADD")
    end
    addButton:SetScript("OnClick",function()
        libraryPopup:SetShown(not libraryPopup:IsShown())
    end)
    local library, seen, query = {}, {}, ""
    local scanID, limit = 1, 1500000
    local progress = caption("",16,-496,libraryPopup)
    local familyOf, rankOf, best, trackedFamily = {}, {}, {}, {}
    local bestName, trackedName = {}, {}
    local function nameKey(name)
        return name:lower():gsub("%s+[ivx]+$", "")
    end
    for _,family in ipairs(addon.rankFamilies) do
        for rank,id in ipairs(family) do
            familyOf[id]=family
            rankOf[id]=rank
        end
    end
    for base,variants in pairs(priestRanks) do
        if not familyOf[base] then
            local family={base}
            familyOf[base],rankOf[base]=family,1
            for _,id in ipairs(variants) do
                if not familyOf[id] then
                    familyOf[id],rankOf[id]=family,#family+1
                    family[#family+1]=id
                end
            end
        end
    end
    local function matches(item)
        return not db[item.id] and not trackedFamily[item.family]
            and not trackedName[item.nameKey] and bestName[item.nameKey]==item
            and (not item.family or best[item.family]==item)
            and (query=="" or item.key:find(query,1,true) or tostring(item.id)==query)
    end
    local function prefer(item,old)
        if not old then return true end
        local restored=PriestIndicatorsDisabled[item.id]~=nil
        local oldRestored=PriestIndicatorsDisabled[old.id]~=nil
        if restored~=oldRestored then return restored end
        if item.learned~=old.learned then return item.learned end
        if item.learned then return rankOf[item.id]>rankOf[old.id] end
        return rankOf[item.id]<rankOf[old.id]
    end
    local function add(id,name,priority,learned)
        if not id then return end
        local item=seen[id]
        if not item then
            name=name or C_Spell.GetSpellName(id)
            if not name or name=="" then return end
            local key=name:lower()
            if key:find("[dnt]",1,true) or key:find("[nyi]",1,true)
                or key:find("[ph]",1,true) or id==1236306 then return end
            local _,icon=spell(id)
            item={id=id,key=key,nameKey=nameKey(name),priority=4,family=familyOf[id],
                placeholder=not icon or icon==0 or icon==134400 or icon==136235}
            seen[id]=item
            library[#library+1]=item
        end
        item.priority=math.min(item.priority,priority or 4)
        if learned then item.learned=true end
        if item.family and prefer(item,best[item.family]) then best[item.family]=item end
    end
    local function orderLibrary()
        table.sort(library,function(a,b)
            if a.priority~=b.priority then return a.priority<b.priority end
            if a.placeholder~=b.placeholder then return not a.placeholder end
            if a.key~=b.key then return a.key<b.key end
            return a.id<b.id
        end)
    end
    local function refreshTrackedKeys()
        wipe(trackedFamily)
        wipe(trackedName)
        for id in pairs(db) do
            if familyOf[id] then trackedFamily[familyOf[id]]=true end
            local ok,name=pcall(spell,id)
            name=ok and readable(name)
            if name then trackedName[nameKey(name)]=true end
        end
    end
    local function isTrackedSpell(id,name)
        return db[id]~=nil or trackedFamily[familyOf[id]]==true
            or (name~=nil and trackedName[nameKey(name)]==true)
    end
    local function filterLibrary()
        refreshTrackedKeys()
        wipe(bestName)
        for _,item in ipairs(library) do
            if not item.family or best[item.family]==item then
                local previous=bestName[item.nameKey]
                if not previous
                    or (item.learned and not previous.learned)
                    or (item.learned==previous.learned and item.priority<previous.priority)
                    or (item.learned==previous.learned and item.priority==previous.priority
                        and item.id<previous.id) then
                    bestName[item.nameKey]=item
                end
            end
        end
        wipe(entries)
        for _,item in ipairs(library) do
            if matches(item) then entries[#entries+1]=item end
        end
    end
    local previousTracked,nextTracked
    local updatingLibraryScroll=false
    local function render(fromScroll)
        local totalRows=math.ceil(#entries/libraryColumns)
        local maxRow=math.max(0,totalRows-libraryRows)
        libraryRow=math.max(0,math.min(libraryRow,maxRow))
        if not fromScroll then
            updatingLibraryScroll=true
            libraryScroll:SetVisibleExtentPercentage(totalRows>0 and math.min(1,libraryRows/totalRows) or 1)
            libraryScroll:SetPanExtentPercentage(maxRow>0 and 1/maxRow or 0)
            libraryScroll:SetScrollAllowed(maxRow>0)
            libraryScroll:SetScrollPercentage(maxRow>0 and libraryRow/maxRow or 0,true)
            updatingLibraryScroll=false
        end
        wipe(trackedIDs)
        for id in pairs(db) do trackedIDs[#trackedIDs+1]=id end
        table.sort(trackedIDs)
        local columns=trackedGridColumns(drop:GetWidth())
        local columnsChanged=columns~=trackedColumns
        if columnsChanged then
            trackedColumns=columns
            trackedPageSize=2*columns-1
            for index,id in ipairs(trackedIDs) do
                if id==selected then trackedPage=math.ceil(index/trackedPageSize); break end
            end
        end
        local trackedPages,visibleCount
        trackedPage,trackedPages,visibleCount=trackedGridPage(#trackedIDs,trackedPage,trackedPageSize)
        trackedCounter:SetText(trackedPage.." / "..trackedPages)
        trackedCounter:SetShown(trackedPages>1)
        previousTracked:SetShown(trackedPages>1)
        nextTracked:SetShown(trackedPages>1)
        previousTracked:SetEnabled(trackedPage>1)
        nextTracked:SetEnabled(trackedPage<trackedPages)
        empty:SetShown(#trackedIDs==0)
        local addX,addY=trackedGridPosition(visibleCount,trackedColumns)
        addButton:ClearAllPoints()
        addButton:SetPoint("CENTER",drop,"TOPLEFT",addX+19,addY-19)
        for i,cell in ipairs(cells) do
            local item=entries[libraryRow*libraryColumns+i]
            local id
            if i<=pageSize then id=item and item.id
            elseif i-pageSize<=trackedPageSize then id=trackedIDs[(trackedPage-1)*trackedPageSize+i-pageSize] end
            if i>pageSize and columnsChanged then
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT",trackedGridPosition(i-pageSize-1,trackedColumns))
            end
            cell.id=id
            if id then
                cell.icon:SetTexture(select(2,spell(id)) or 134400)
                cell.icon:SetDesaturated(false)
                if i>pageSize then
                    fitIcon(cell.icon,cell,db[id],38)
                    frameArt(cell,db[id])
                end
                cell.marker:SetShown(id==selected)
            end
            cell:SetShown(id~=nil)
        end
        progress:SetText(scanID<=limit and ("Indexing spells  "..math.floor(100*(scanID-1)/limit).."%") or (#entries.." results"))
    end
    libraryScroll:RegisterCallback(libraryScroll.Event.OnScroll,function(_,percentage)
        if updatingLibraryScroll then return end
        local maxRow=math.max(0,math.ceil(#entries/libraryColumns)-libraryRows)
        libraryRow=math.floor(percentage*maxRow+.5)
        render(true)
    end,libraryPopup)
    libraryPopup:EnableMouseWheel(true)
    libraryPopup:SetScript("OnMouseWheel",function(_,delta)
        libraryScroll:ScrollStepInDirection(-delta)
    end)
    libraryPopup:SetScript("OnShow",function() render() end)
    search:SetScript("OnTextChanged",function(self)
        query=self:GetText():lower()
        local exactID=tonumber(query:match("^%d+$"))
        if exactID and exactID>0 and exactID<=2147483647 then add(exactID) end
        hint:SetShown(query=="")
        filterLibrary()
        libraryRow=0
        render()
    end)
    local ghost=CreateFrame("Frame",nil,UIParent)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:SetSize(32,32)
    ghost.icon=ghost:CreateTexture(nil,"ARTWORK")
    ghost.icon:SetAllPoints()
    ghost:Hide()
    local dragging
    local function followCursor()
        local x,y=GetCursorPosition()
        local scale=UIParent:GetEffectiveScale()
        ghost:ClearAllPoints()
        ghost:SetPoint("CENTER",UIParent,"BOTTOMLEFT",x/scale,y/scale)
    end
    ghost:SetScript("OnUpdate",followCursor)
    local function cancelDrag()
        dragging=nil
        ghost:Hide()
        drop:SetBackdropColor(.48,.39,.27,.9)
    end
    libraryPopup:SetScript("OnHide",function()
        search:ClearFocus()
        cancelDrag()
        GameTooltip:Hide()
    end)
    panel:SetScript("OnHide",function() libraryPopup:Hide(); cancelDrag() end)
    local function trackSpell(id)
        if not id then return end
        search:ClearFocus()
        GameTooltip:Hide()
        if PriestIndicatorsDisabled[id] then
            db[id]=PriestIndicatorsDisabled[id]
            PriestIndicatorsDisabled[id]=nil
            make(id,db[id])
            refresh()
            configureWidget(id,widgets[id],db[id])
            draw()
            filterLibrary()
            render()
            selectSpell(id)
        else
            selectSpell(id)
            if not db[id] then applyLive(true) end
        end
        for index,value in ipairs(trackedIDs) do
            if value==id then trackedPage=math.ceil(index/trackedPageSize); break end
        end
        render()
    end
    removeTrackedSpell=function(id)
        if not id or not db[id] then return end
        GameTooltip:Hide()
        SlashCmdList.PRIESTINDICATORS("remove "..id)
        add(id,nil,0)
        orderLibrary()
        if selected==id then selectSpell(next(db)) end
        filterLibrary()
        render()
    end
    for i=1,pageSize+27 do
        local tracked=i>pageSize
        local pos=tracked and i-pageSize-1 or i-1
        local cell=CreateFrame("Button",nil,tracked and drop or libraryInset)
        cell:Hide()
        if tracked then
            cell:SetSize(38,38)
            cell:SetPoint("TOPLEFT",trackedGridPosition(pos,trackedColumns))
        else
            cell:SetSize(44,44)
            cell:SetPoint("TOPLEFT",12+(pos%libraryColumns)*50,-12-math.floor(pos/libraryColumns)*50)
        end
        cell.icon=cell:CreateTexture(nil,"ARTWORK")
        cell.icon:SetAllPoints()
        cell.icon:SetTexCoord(.07,.93,.07,.93)
        cell.marker=selectionGlow(cell)
        if tracked then
            local cross=createRemoveCross(cell,function() removeTrackedSpell(cell.id) end)
            -- Keep the button visible while the pointer moves from icon to cross.
            cell:SetScript("OnUpdate",function(self)
                cross:SetShown(self:IsMouseOver() or cross:IsMouseOver() and cross:IsShown())
            end)
            cell:SetScript("OnClick",function(self) selectSpell(self.id) end)
        else
            -- The icon picker uses the silver quickslot art rather than the
            -- gold action-bar frame used by an aura in the tracked grid.
            cell.icon:ClearAllPoints()
            cell.icon:SetPoint("TOPLEFT",4,-4)
            cell.icon:SetPoint("BOTTOMRIGHT",-4,4)
            local border=cell:CreateTexture(nil,"OVERLAY")
            border:SetAllPoints()
            border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
            border:SetTexCoord(.2,.8,.2,.8)
            cell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square","ADD")
            cell:RegisterForDrag("LeftButton")
            cell:SetScript("OnMouseDown",function(self) self.didDrag=false end)
            cell:SetScript("OnClick",function(self)
                if not self.didDrag then trackSpell(self.id) end
            end)
            cell:SetScript("OnDragStart",function(self)
                self.didDrag=true
                dragging=self.id
                search:ClearFocus()
                GameTooltip:Hide()
                ghost.icon:SetTexture(self.icon:GetTexture())
                followCursor()
                ghost:Show()
                drop:SetBackdropColor(.7,.57,.35,1)
            end)
            cell:SetScript("OnDragStop",function()
                local id=dragging
                cancelDrag()
                if not id or not drop:IsMouseOver() then return end
                trackSpell(id)
            end)
        end
        cell:SetScript("OnEnter",function(self)
            if dragging then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            if weaponTrackers[self.id] then
                GameTooltip:SetText(weaponTrackers[self.id].name)
                GameTooltip:AddLine("Tracks Instant Poison on this weapon.",1,1,1,true)
            else GameTooltip:SetSpellByID(self.id) end
            if not weaponTrackers[self.id] then GameTooltip:AddLine("Spell ID "..self.id) end
            if not tracked then
                GameTooltip:AddLine(PriestIndicatorsDisabled[self.id] and "Click or drag to restore settings." or "Click or drag to track.",1,.82,0)
            end
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave",function() GameTooltip:Hide() end)
        cells[i]=cell
    end
    previousTracked=button("<",16,-191,34,function() trackedPage=trackedPage-1;render() end)
    previousTracked:ClearAllPoints()
    previousTracked:SetPoint("TOPLEFT",drop,"BOTTOMLEFT",0,-4)
    nextTracked=button(">",304,-191,34,function() trackedPage=trackedPage+1;render() end)
    nextTracked:ClearAllPoints()
    nextTracked:SetPoint("TOPRIGHT",drop,"BOTTOMRIGHT",0,-4)
    applyLive=function(create)
        if updating or not selected or (not create and not db[selected]) then return end
        if not selected then return end
        local s,a,r,f=size.Slider:GetValue(),alpha.Slider:GetValue(),radius.Slider:GetValue(),font.Slider:GetValue()
        if not s or s<8 or s>128 or not a or a<0 or a>100 or not r or r<0 or r>16 or r~=math.floor(r) or not f or f<8 or f>28 then
            status:SetText("Check the size, opacity, radius and text ranges."); return
        end
        local mode=weaponTrackers[selected] and "weapon" or kind:GetChoice()=="Buff + cooldown" and "combo" or kind:GetChoice()=="Debuff" and "dot" or kind:GetChoice()=="Cooldown" and "cd" or "buff"
        local creating = not db[selected]
        if creating then
            local y=unit:GetChoice()=="Target" and 60 or -60
            local right
            for _,e in pairs(db) do
                if e.y==y-100 then right=math.max(right or -math.huge,e.x+e.size/2) end
            end
            insert(selected,mode,right and right+6+s/2 or 0,y)
        end
        local e=db[selected]
        if mode=="combo" and e.mode~="combo" and not e.cdColor then cdStyle:SetChoice("Grayscale") end
        e.mode,e.unit=mode,unit:GetChoice()=="Target" and "target" or "player"
        e.whenShown=rule:GetChoice()=="Absent" and "Missing" or rule:GetChoice()
        e.number=numbers:GetChoice()
        e.combatVisibility=combatMode:GetChoice()
        e.combatOnly=nil
        e.style=appearance:GetChoice()
        if mode=="combo" then
            e.unit,e.whenShown,e.number="player","Applied","Duration"
            for key,check in pairs(states) do e[key]=not not check:GetChecked() end
        end
        if mode=="cd" or mode=="combo" then e.cdColor=cdStyle:GetChoice() end
        showColorControls(e)
        local previousScope=defaultScope(selected,e)
        e.scope=scope:GetChoice()=="All characters" and "all" or "character"
        e.size,e.alpha,e.radius,e.textSize=s,a/100,r,f
        if e.row then resizeRow(selected) end
        if e.scope~="character" and (creating or e.scope~=previousScope) then saveTemplate(selected,e) end
        updatePreview(selected,e)
        layout(widgets[selected],e)
        refresh()
        configureWidget(selected,widgets[selected],e)
        draw()
        render()
        if create then filterLibrary(); render(); selectSpell(selected) end
        status:SetText(InCombatLockdown() and "Some changes apply after combat." or "")
    end
    local editButton=button("Edit aura layout",0,-12,188,startLayout,rightColumn)
    -- The red button artwork has transparent edge padding. Extend the
    -- button bounds so its painted edges align with the controls below.
    editButton:SetPoint("TOPLEFT",rightColumn,"TOPLEFT",-4,-12)
    editButton:SetPoint("TOPRIGHT",rightColumn,"TOPRIGHT",4,-12)
    editButton:SetHeight(32)
    local function addRecordedSpells(ids)
        local added=0
        for _,id in ipairs(ids) do
            local name=spell(id)
            if name then
                refreshTrackedKeys()
                if not isTrackedSpell(id,name) then
                    local restored
                    for old in pairs(PriestIndicatorsDisabled) do
                        local oldName=spell(old)
                        if old==id or (familyOf[id] and familyOf[old]==familyOf[id])
                            or (oldName and nameKey(oldName)==nameKey(name)) then
                            restored=old
                            break
                        end
                    end
                    trackSpell(restored or id)
                    added=added+1
                end
            end
        end
        print("SpellCue: Quick Setup added "..added.." tracker(s).")
    end
    local recordingPanel=CreateFrame("Frame","SpellCueQuickSetupPanel",UIParent,"BackdropTemplate")
    recordingPanel:SetSize(380,258)
    recordingPanel:SetPoint("CENTER",UIParent,"CENTER")
    recordingPanel:SetFrameStrata("FULLSCREEN_DIALOG")
    recordingPanel:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",edgeSize=24,
        insets={left=5,right=5,top=5,bottom=5}})
    recordingPanel:EnableMouse(true)
    recordingPanel:Hide()
    table.insert(UISpecialFrames,"SpellCueQuickSetupPanel")
    local recordingTitle=recordingPanel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    recordingTitle:SetPoint("TOP",0,-14)
    recordingTitle:SetText("Press the spells you want to track")
    local recordingCount=recordingPanel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    recordingCount:SetPoint("TOP",recordingTitle,"BOTTOM",0,-8)
    local recordingHelp=recordingPanel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    recordingHelp:SetText("No target needed.")
    local recordedIDs, recordedCells, recordedPage = {}, {}, 1
    local recordedExisting={}
    local recordedDirty=false
    local recordingGrid=CreateFrame("Frame",nil,recordingPanel,"BackdropTemplate")
    recordingGrid:SetSize(322,104)
    recordingGrid:SetPoint("TOP",recordingPanel,"TOP",0,-58)
    recordingHelp:SetPoint("TOP",recordingGrid,"BOTTOM",0,-8)
    recordingGrid:SetBackdrop(drop:GetBackdrop())
    recordingGrid:SetBackdropColor(.48,.39,.27,.9)
    recordingGrid:SetBackdropBorderColor(.65,.52,.34,1)
    local recordingEmpty=recordingGrid:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    recordingEmpty:SetPoint("CENTER")
    recordingEmpty:SetText("Recorded spells appear here")
    local recordingPageText=recordingPanel:CreateFontString(nil,"OVERLAY","GameFontNormal")
    recordingPageText:SetPoint("TOP",recordingHelp,"BOTTOM",0,-8)
    local recordedPrevious,recordedNext
    local recordedIconStyle={style="Action bar",radius=0}
    for i=1,14 do
        local cell=CreateFrame("Button",nil,recordingGrid)
        cell:SetSize(38,38)
        cell:SetPoint("TOPLEFT",trackedGridPosition(i-1))
        cell.icon=cell:CreateTexture(nil,"ARTWORK")
        cell.icon:SetTexCoord(.07,.93,.07,.93)
        fitIcon(cell.icon,cell,recordedIconStyle,38)
        frameArt(cell,recordedIconStyle)
        cell.marker=selectionGlow(cell)
        cell.check=cell:CreateTexture(nil,"OVERLAY",nil,5)
        cell.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        cell.check:SetSize(20,20)
        cell.check:SetPoint("BOTTOMRIGHT",2,-2)
        cell.check:Hide()
        cell:SetScript("OnEnter",function(self)
            if not self.id then return end
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(self.id)
            if recordedExisting[self.id] then
                GameTooltip:AddLine("Already tracked. Your settings will be kept.",.25,1,.25,true)
            end
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave",function() GameTooltip:Hide() end)
        cell:Hide()
        recordedCells[i]=cell
    end
    local function updateRecordingGrid()
        refreshTrackedKeys()
        wipe(recordedExisting)
        local existingCount=0
        for _,id in ipairs(recordedIDs) do
            local ok,name=pcall(spell,id)
            name=ok and readable(name) or nil
            if isTrackedSpell(id,name) then
                recordedExisting[id]=true
                existingCount=existingCount+1
            end
        end
        local pages=math.max(1,math.ceil(#recordedIDs/#recordedCells))
        recordedPage=math.max(1,math.min(recordedPage,pages))
        recordingCount:SetText((#recordedIDs-existingCount).." new  ·  "..existingCount.." already tracked")
        recordingEmpty:SetShown(#recordedIDs==0)
        recordingPageText:SetText(recordedPage.." / "..pages)
        recordingPageText:SetShown(pages>1)
        recordedPrevious:SetShown(pages>1)
        recordedNext:SetShown(pages>1)
        recordedPrevious:SetEnabled(recordedPage>1)
        recordedNext:SetEnabled(recordedPage<pages)
        for i,cell in ipairs(recordedCells) do
            local id=recordedIDs[(recordedPage-1)*#recordedCells+i]
            cell.id=id
            if id then
                local ok,_,texture=pcall(spell,id)
                cell.icon:SetTexture(ok and readable(texture) or 134400)
            end
            cell.check:SetShown(id~=nil and recordedExisting[id]==true)
            cell.marker:SetShown(id~=nil and not recordedExisting[id])
            cell:SetShown(id~=nil)
        end
        recordedDirty=false
    end
    recordedPrevious=button("<",29,-185,34,function()
        recordedPage=recordedPage-1
        updateRecordingGrid()
    end,recordingPanel)
    recordedNext=button(">",317,-185,34,function()
        recordedPage=recordedPage+1
        updateRecordingGrid()
    end,recordingPanel)
    recordingPanel:SetScript("OnUpdate",function()
        -- The secure action hook only queues IDs. Paint them after the input
        -- event has returned to the game, including during combat.
        if recordedDirty then updateRecordingGrid() end
    end)
    local finish=CreateFrame("Button",nil,recordingPanel,"UIPanelButtonTemplate")
    finish:SetSize(170,25)
    finish:SetPoint("BOTTOMLEFT",16,13)
    finish:SetText("Finish (Esc)")
    finish:SetScript("OnClick",function() recordingPanel:Hide() end)
    local cancel=CreateFrame("Button",nil,recordingPanel,"UIPanelButtonTemplate")
    cancel:SetSize(115,25)
    cancel:SetPoint("BOTTOMRIGHT",-16,13)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick",function()
        addon.quickSetup:Stop()
        recordingPanel:Hide()
    end)
    local pendingRecording
    recordingPanel:SetScript("OnEvent",function(self)
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        local ids=pendingRecording
        pendingRecording=nil
        if ids then addRecordedSpells(ids) end
    end)
    recordingPanel:SetScript("OnHide",function(self)
        for _,cell in ipairs(recordedCells) do
            if GameTooltip:IsOwned(cell) then GameTooltip:Hide(); break end
        end
        if not addon.quickSetup:IsRecording() then return end
        local ids=addon.quickSetup:Stop()
        if InCombatLockdown() then
            pendingRecording=ids
            self:RegisterEvent("PLAYER_REGEN_ENABLED")
            print("SpellCue: Recorded spells will be added after combat.")
        else
            addRecordedSpells(ids)
        end
    end)
    local quickButton=button("Quick Setup",0,-12,188,function()
        if InCombatLockdown() then print("SpellCue: Start Quick Setup out of combat."); return end
        if nativeEditing then print("SpellCue: Finish editing your layout first."); return end
        if editing then SlashCmdList.PRIESTINDICATORS("lock") end
        if previewStarted then previewExit:Hide() end
        if addon.quickSetup:IsRecording() then return end
        wipe(recordedIDs)
        recordedPage=1
        updateRecordingGrid()
        addon.quickSetup:Start(function(id,count)
            recordedIDs[count]=id
            recordedPage=math.ceil(count/#recordedCells)
            recordedDirty=true
        end)
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel)
        elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then HideUIPanel(InterfaceOptionsFrame) end
        recordingPanel:Show()
    end,leftColumn)
    quickButton:SetPoint("TOPLEFT",leftColumn,"TOPLEFT",-4,-12)
    quickButton:SetPoint("TOPRIGHT",leftColumn,"TOPRIGHT",4,-12)
    quickButton:SetHeight(32)
    local function refreshBook()
        wipe(best)
        for _,item in ipairs(library) do
            item.learned=nil
            if item.family and prefer(item,best[item.family]) then best[item.family]=item end
        end
        seedLibrary(add)
    end
    panel:SetScript("OnShow",function()
        if scroll:GetWidth()>0 then panel:SetWidth(scroll:GetWidth()) end
        refreshBook()
        orderLibrary()
        filterLibrary()
        selectSpell(selected and db[selected] and selected or next(db))
        render()
    end)
    drop:HookScript("OnSizeChanged",function() if panel:IsVisible() then render() end end)
    local sinceRender=0
    libraryPopup:SetScript("OnUpdate",function(self,delta)
        if dragging or InCombatLockdown() then return end
        local start=debugprofilestop()
        repeat
            local last=math.min(scanID+127,limit)
            for id=scanID,last do add(id) end
            scanID=last+1
        until scanID>limit or debugprofilestop()-start>=2
        sinceRender=sinceRender+delta
        if sinceRender>=.35 and scanID<=limit then
            sinceRender=0
            filterLibrary()
            render()
        end
        if scanID>limit then
            orderLibrary()
            filterLibrary()
            render()
            self:SetScript("OnUpdate",nil)
        end
    end)
    panel:RegisterEvent("SPELLS_CHANGED")
    panel:SetScript("OnEvent",function() if panel:IsVisible() then refreshBook();orderLibrary();filterLibrary();render() end end)
    if Settings and Settings.RegisterCanvasLayoutCategory then
        category=Settings.RegisterCanvasLayoutCategory(canvas,canvas.name)
        Settings.RegisterAddOnCategory(category)
    else InterfaceOptions_AddCategory(canvas) end
    local minimap = CreateFrame("Button", "PriestIndicatorsMinimapButton", Minimap)
    minimap:SetSize(32,32)
    minimap:RegisterForClicks("LeftButtonUp","RightButtonUp")
    minimap:RegisterForDrag("LeftButton")
    minimap:SetFrameStrata("MEDIUM")
    minimap:SetFrameLevel(Minimap:GetFrameLevel()+8)
    local background = minimap:CreateTexture(nil,"BACKGROUND")
    background:SetSize(24,24)
    background:SetPoint("CENTER")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetVertexColor(.65,.65,.65)
    local icon = minimap:CreateTexture(nil,"ARTWORK")
    icon:SetSize(22,22)
    icon:SetPoint("CENTER")
    local spellbookAtlas = "UI-HUD-MicroMenu-SpellbookAbilities-Up"
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(spellbookAtlas) then
        icon:SetAtlas(spellbookAtlas)
        icon:SetSize(24,30)
    else
        icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    end
    local border = minimap:CreateTexture(nil,"OVERLAY")
    border:SetSize(50,50)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    minimap:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local function openOptions()
        if previewStarted then previewExit:Hide() end
        if category and Settings and Settings.OpenToCategory then Settings.OpenToCategory(category:GetID())
        elseif InterfaceOptionsFrame_OpenToCategory then InterfaceOptionsFrame_OpenToCategory(canvas) end
    end
    openSpellSettings=function(id)
        if not db[id] then return end
        if editing then SlashCmdList.PRIESTINDICATORS("lock") end
        selected=id
        openOptions()
        selectSpell(id)
        for index,value in ipairs(trackedIDs) do
            if value==id then trackedPage=math.ceil(index/trackedPageSize); break end
        end
        render()
    end
    local function position()
        local angle = math.rad(PriestIndicatorsMinimapAngle or 45)
        minimap:ClearAllPoints()
        minimap:SetPoint("CENTER",Minimap,"CENTER",
            math.cos(angle)*(Minimap:GetWidth()/2+5),
            math.sin(angle)*(Minimap:GetHeight()/2+5))
    end
    position()
    minimap:SetScript("OnDragStart",function(self)
        self.dragging = true
        self:SetScript("OnUpdate",function()
            local x,y=GetCursorPosition()
            local mx,my=Minimap:GetCenter()
            local scale=Minimap:GetEffectiveScale()
            PriestIndicatorsMinimapAngle=math.deg(math.atan2(y/scale-my,x/scale-mx))
            position()
        end)
    end)
    minimap:SetScript("OnDragStop",function(self)
        self:SetScript("OnUpdate",nil)
        self.dragging = false
    end)
    minimap:SetScript("OnClick",function(self,button)
        if self.dragging then return end
        if button == "RightButton" and MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self,function(_,root)
                root:CreateButton("Open options",openOptions)
                root:CreateButton("Edit layout",startLayout)
                root:CreateButton(previewStarted and "End preview" or "Preview layout",function()
                    if previewStarted then previewExit:Hide(); return end
                    if editing then SlashCmdList.PRIESTINDICATORS("lock") end
                    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
                    previewStarted=GetTime()
                    previewExit:Show()
                    draw()
                end):SetEnabled(not nativeEditing)
            end)
        else
            openOptions()
        end
    end)
    minimap:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText("SpellCue")
        GameTooltip:AddLine("Left-click to open options",1,1,1)
        GameTooltip:AddLine("Right-click for menu · Drag to move",1,1,1)
        GameTooltip:Show()
    end)
    minimap:SetScript("OnLeave",function() GameTooltip:Hide() end)
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
    if event == "PLAYER_LOGOUT" then
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if readable(spellID)==5019 then lastWandShot=GetTime(); return end
        if not arcaneCast(castGUID, spellID) then return end
    elseif event == "PLAYER_DEAD" then
        blast, lastIncreaseAt, lastBlastAt = nil, nil, nil
    elseif event == "PLAYER_LOGIN" then
        local class = select(2,UnitClass("player"))
        local priest = class == "PRIEST"
        PriestIndicatorsShared = PriestIndicatorsShared or {}
        if not PriestIndicatorsShared.initialized then
            if not next(PriestIndicatorsShared) then
                for id, entry in pairs(addon.initialSharedAuras) do
                    PriestIndicatorsShared[id] = copyEntry(entry)
                end
            end
            PriestIndicatorsShared.initialized = true
        end
        if not PriestIndicatorsShared.templates then
            local templates = {all={}, classes={}}
            for id,entry in pairs(PriestIndicatorsShared) do
                if type(id)=="number" and type(entry)=="table" then
                    templates.all[id]=copyEntry(entry)
                    templates.all[id].scope="all"
                    PriestIndicatorsShared[id]=nil
                end
            end
            PriestIndicatorsShared.templates=templates
        end
        local templates=PriestIndicatorsShared.templates
        templates.all=templates.all or {}
        templates.classes=templates.classes or {}
        db = PriestIndicatorsDB
        local newCharacter = not db
        if not db then db = {}; PriestIndicatorsDB = db end
        PriestIndicatorsDisabled=PriestIndicatorsDisabled or {}
        importSharedTrackers(templates.all, db, PriestIndicatorsDisabled, class, UnitRace and select(2,UnitRace("player")))

        if newCharacter then
            for id, entry in pairs(db) do make(id, entry) end
            if priest then for _, p in ipairs(presets) do if not db[p[1]] and not PriestIndicatorsDisabled[p[1]] then insert(unpack(p)) end end end
        else
            if (PriestIndicatorsLayoutVersion or 0) < 5 then
                db[34914] = nil
                local fire = db[14914]
                if fire and fire.x == 76 and fire.y == 60 then fire.x = 38 end
            end
            if not PriestIndicatorsLayoutVersion then
                for _, p in ipairs(presets) do
                    local entry = db[p[1]]
                    local oldY = p[4] > 0 and 26 or -26
                    if entry and entry.x == p[3] and entry.y == oldY then entry.y = p[4] end
                end
            end
            for id, entry in pairs(db) do make(id, entry) end
            if priest and (PriestIndicatorsLayoutVersion or 0) < 3 and not db[14914] then insert(14914,"dot",76,60) end
        end
        if priest and (PriestIndicatorsLayoutVersion or 0) < 4 then
            if not db[1243] then insert(1243, "buff", 92, -60) end
            db[1243].mode, db[1243].unit, db[1243].whenShown = "buff", "player", "Missing"
        end
        if (PriestIndicatorsLayoutVersion or 0) < 8 then
            for _,entry in pairs(db) do
                if entry.shape == "Circle" then entry.radius = 16
                elseif entry.shape == "Square" then entry.radius = 0 end
                entry.shape,entry.frameStyle = nil,nil
            end
        end
        if class == "MAGE" and (PriestIndicatorsLayoutVersion or 0) < 9 then
            for id, entry in pairs(db) do
                if arcaneBlastSelf(id, entry) and numberMode(entry) == "Stacks" then
                    entry.number = "Stacks + swipe"
                end
            end
        end
        -- Reflow only explicit groups from the center-aligned layout.
        if (PriestIndicatorsLayoutVersion or 0) < 10 then
            for id,entry in pairs(db) do
                if entry.row == id then arrangeRow(rowOf(id),id,entry.rowGap or 0) end
            end
        end
        PriestIndicatorsLayoutVersion = 10
        local wrath = db[1326079]
        if wrath and wrath.mode == "cd" and not wrath.cooldownVisibilityMigrated then
            if wrath.whenShown == "Missing" then wrath.whenShown = "Applied" end
            wrath.cooldownVisibilityMigrated = true
        end

        frame:RegisterEvent("PLAYER_LOGOUT")
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        frame:RegisterEvent("PLAYER_REGEN_DISABLED")
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        if class == "MAGE" then
            frame:RegisterEvent("PLAYER_DEAD")
        end
        registerOptions()
        frame:RegisterEvent("PLAYER_TARGET_CHANGED")
        frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
        frame:RegisterEvent("UI_SCALE_CHANGED")
        frame:RegisterUnitEvent("UNIT_AURA", "player", "target")
        local scanElapsed = 0
        frame:SetScript("OnUpdate", function(_, delta)
            scanElapsed = scanElapsed + delta
            if scanElapsed >= .5 then
                scanElapsed = 0
                refresh()
                for id, w in pairs(widgets) do configureWidget(id, w, db[id]) end
            end
            elapsed = elapsed + delta
            if elapsed >= .1 then elapsed = 0; draw() end
        end)
    end
    if event == "PLAYER_ENTERING_WORLD" and not wrathEnd then
        -- A UI reload can lose the cast event. Only restore a confirmed
        -- six-second Wrath timer, never a short or unreadable shared one.
        local now = GetTime()
        for id,entry in pairs(db) do
            if entry.mode == "cd" and wrathCasts[id] then
                local start,duration = cooldown(id)
                if start and duration == WRATH_COOLDOWN and start <= now and start+duration > now then
                    wrathEnd = start+duration
                    break
                end
            end
        end
    end
    if event == "PLAYER_TARGET_CHANGED" then
        for id, w in pairs(widgets) do
            if unitFor(db[id]) == "target" and w.reminder and w.reminder.auraContainer then
                pcall(w.reminder.auraContainer.UpdateAllAuras, w.reminder.auraContainer)
            end
        end
    end
    if event=="PLAYER_LOGIN" or event=="PLAYER_ENTERING_WORLD"
        or event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" then
        setAnchor()
        recoverOffscreenAuras()
    end
    refresh()
    if event == "PLAYER_LOGIN" or event == "PLAYER_REGEN_ENABLED" then
        for id, w in pairs(widgets) do configureWidget(id, w, db[id]) end
    end
    draw()
end)








