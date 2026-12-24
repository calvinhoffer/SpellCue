-- Run from the addon root with Lua 5.1. These mocks are not the WoW client.
local function up(fn, name, replacement)
    for i=1,100 do
        local key,value=debug.getupvalue(fn,i)
        if key==name then
            if replacement then debug.setupvalue(fn,i,replacement) end
            return value
        end
    end
    error("Missing upvalue "..name)
end
local now, combat, target, secret = 100, false, true, {}
local auraData, cooldownData, messages = {}, {}, {}
local function noop() end
function GetTime() return now end
function UnitClass() return "Mage","MAGE" end
function UnitExists(unit) return unit~="target" or target end
function UnitAffectingCombat() return combat end
function InCombatLockdown() return combat end
function UnitIsDeadOrGhost() return false end
function issecretvalue(value) return value==secret end
function wipe(t) for k in pairs(t) do t[k]=nil end end
local realPrint=print
function print(...) local values={} for i=1,select("#",...) do values[i]=tostring(select(i,...)) end messages[#messages+1]=table.concat(values," ") end
C_Secrets={ShouldAurasBeSecret=function() return combat end,ShouldSpellAuraBeSecret=function() return combat end}
C_Spell={
    GetSpellInfo=function(id)
        local names={[400574]="Arcane Blast",[400573]="Arcane Blast",[400588]="Missile Barrage",[400589]="Missile Barrage",[1326079]="Arcane Wrath",[589]="Shadow Word: Pain",[1243]="Power Word: Fortitude"}
        local name=names[id] or (type(id)=="string" and id) or ("Spell "..id)
        return {name=name,iconID=1,spellID=id}
    end,
    GetSpellCooldown=function(id) return cooldownData[id] or {startTime=0,duration=0} end,
}
C_UnitAuras={
    GetAuraDataByIndex=function(unit,index,filter)
        local a=auraData[unit] and auraData[unit][filter]
        return a and a[index]
    end,
    GetPlayerAuraBySpellID=function() return nil end,
    GetUnitAuraBySpellID=function() return nil end,
}
Enum={WeaponSlot={MainHand=1,OffHand=2},ItemEnchantType={Temporary=1,Imbue=3}}
local enchants={[1]={},[2]={}}
C_Item={GetWeaponEnchantInfo=function(slot) return enchants[slot] end}
local first
local methods={
    GetFrameLevel=function() return 1 end, GetFont=function() return "font" end,
    SetScript=function(self,key,fn) self[key]=fn end,
    Show=function(self) self.shown=true end, Hide=function(self) self.shown=false end,
    IsShown=function(self) return self.shown end,
    SetText=function(self,text) self.text=text end,
    SetCooldown=function(self,start,duration) self.start,self.duration=start,duration end,
    SetAlpha=function(self,value) self.alpha=value end,
    SetDesaturated=function(self,value) self.gray=value end,
    RegisterUnitEvent=noop,UnregisterAllEvents=noop,CreateTexture=function() return CreateFrame() end,
    CreateFontString=function() return CreateFrame() end,
}
for name in ("RegisterEvent SetFrameStrata SetMovable RegisterForDrag SetPoint SetFrameLevel EnableMouse SetBackdrop SetBackdropColor SetBackdropBorderColor SetAllPoints SetTexCoord ClearAllPoints SetSize SetAtlas SetTexture SetShown SetFont SetTextColor SetShadowColor SetShadowOffset SetAlpha SetDrawSwipe SetHideCountdownNumbers SetVertexColor"):gmatch("%S+") do methods[name]=noop end
function methods:SetAlpha(value) self.alpha=value end
function methods:SetFont(_,height) self.fontHeight=height end
function methods:GetCountdownFontString()
    if not self.countdownText then self.countdownText=CreateFrame() end
    return self.countdownText
end
function methods:SetDrawSwipe(value) self.swipe=value end
methods.SetDrawEdge=noop
methods.SetDrawBling=noop
function methods:SetClipsChildren(value) self.clipsChildren=value end
function methods:SetSize(width,height) self.width,self.height=width,height end
function methods:SetPoint(...) self.point={...} end
function methods:SetAllPoints(region) self.fill=region end
function CreateFrame(kind,name,parent)
    local result=setmetatable({}, {__index=methods})
    result.parent=parent
    first=first or result
    return result
end
SlashCmdList={}
local addon={}
for _,name in ipairs({"ClassSpells","SharedMigration","QuickSetup","Indicators"}) do
    local file=name..".lua"
    local mutation=os.getenv("SPELLCUE_TEST_MUTATION")
    if name=="Indicators" and mutation and mutation~="" then
        local stream=assert(io.open(file,"rb"))
        local source=stream:read("*a")
        stream:close()
        local before,after
        if mutation=="wand" then
            before='elseif entry.mode == "cd" and wrathCasts[id] then'
            after='elseif entry.mode == "cd" and wrathCasts[id] and wrathEnd and wrathEnd > now then'
        elseif mutation=="stacks" then
            before='blast.applications = math.min(4, blast.applications + 1)'
            after='blast.applications = 1'
        elseif mutation=="weapon" then
            before='kind==Enum.ItemEnchantType.Imbue'
            after='kind==Enum.ItemEnchantType.Temporary'
        else error("Unknown mutation: "..mutation) end
        local start,stop=source:find(before,1,true)
        assert(start,"Mutation target not found: "..mutation)
        source=source:sub(1,start-1)..after..source:sub(stop+1)
        assert(loadstring(source,"@Indicators.lua"))("SpellCue",addon)
    else
        assert(loadfile(file))("SpellCue",addon)
    end
end
local event=first.OnEvent
local registerOptions=up(event,"registerOptions",noop)
PriestIndicatorsShared={initialized=true,templates={all={}}}
PriestIndicatorsLayoutVersion=10
local function entry(mode,unit,show)
    return {mode=mode,unit=unit,whenShown=show or "Applied",number="Duration",alpha=1,size=32,screenAnchored=true,x=0,y=0}
end
PriestIndicatorsDB={
    [400574]=entry("dot","player"), [1326079]=entry("cd","player"),
    [589]=entry("dot","target"), [1243]=entry("buff","player"),
    [400588]=entry("buff","player"), [-867901]=entry("weapon","player"), [-867902]=entry("weapon","player"),
    [2136]=entry("cd","player"), [120]=entry("cd","player"), [11958]=entry("cd","player"),
    [900001]=entry("dot","player"), [900002]=entry("dot","player"),
    [429959]=entry("buff","player","Missing"),
}
PriestIndicatorsDB[400574].number="Stacks + swipe"
PriestIndicatorsDB[900001].number="Stacks"
PriestIndicatorsDB[900002].number="Stacks"
PriestIndicatorsDB[429959].number="None"
event(first,"PLAYER_LOGIN")
local widgets=up(event,"widgets")
local refresh=up(event,"refresh")
local active=up(refresh,"active")
local weaponPoison=up(SlashCmdList.PRIESTINDICATORS,"weaponPoison")
local function tick(value) now=value; first:OnUpdate(.6) end
local function cast(guid,id) event(first,"UNIT_SPELLCAST_SUCCEEDED","player",guid,id) end
local function test(name,fn)
    local ok,err=pcall(fn)
    if not ok then error(name..": "..tostring(err)) end
    realPrint("PASS "..name)
end
test("quick setup captures attempted action presses without a target and deduplicates them",function()
    local recorder=addon.quickSetup
    local oldAction,oldMacro=GetActionInfo,GetMacroSpell
    local oldButton=ActionButton1
    local button={action=1}
    function button:HookScript(event,fn) self[event]=fn end
    ActionButton1=button
    local actions={{"spell",1943},{"spell",1243},{"macro",1},{"item",99}}
    function GetActionInfo(slot) return unpack(actions[slot]) end
    function GetMacroSpell() return 703 end
    local counts={}
    target=false
    assert(recorder:Start(function(id,count) counts[#counts+1]=count end))
    button:PreClick()
    button:PreClick()
    for slot=2,4 do button.action=slot; button:PreClick() end
    local castEvents=up(recorder.Start,"castEvents")
    castEvents:OnEvent("UNIT_SPELLCAST_SENT","target","",nil,999)
    castEvents:OnEvent("UNIT_SPELLCAST_SENT","player","",nil,703)
    local ids=recorder:Stop()
    assert(#ids==3 and ids[1]==1943 and ids[2]==1243 and ids[3]==703)
    assert(#counts==3 and counts[3]==3)
    button.action=1
    button:PreClick()
    assert(#recorder:Stop()==0)
    assert(recorder:Start())
    button:PreClick()
    castEvents:OnEvent("UNIT_SPELLCAST_SENT","player","",nil,1459)
    local second=recorder:Stop()
    assert(#second==2 and second[1]==1943 and second[2]==1459)
    target=true
    GetActionInfo,GetMacroSpell,ActionButton1=oldAction,oldMacro,oldButton
end)
test("native buff and custom stack artwork share the snapped row bounds",function()
    local make=up(event,"make")
    local layout=up(make,"layout")
    local a,b=widgets[400588],widgets[400574]
    for i,w in ipairs({a,b}) do
        local e=entry("buff","player")
        e.size,e.x,e.y=37,i*37*.93,-260.995
        layout(w,e)
        local v=w.viewport
        assert(w.parent==v and v.clipsChildren and w.point[2]==v)
        assert(v.point[5]==e.y and v.height==37*.93 and v.width==v.height)
        assert(w.timer.fill==w.icon)
    end
    for _,id in ipairs({400588,400574}) do layout(widgets[id],PriestIndicatorsDB[id]) end
end)
test("off-screen aura recovery moves grouped trackers together",function()
    local originalParent=UIParent
    UIParent={GetWidth=function() return 2000 end,GetHeight=function() return 1200 end}
    local a,b=PriestIndicatorsDB[1243],PriestIndicatorsDB[400588]
    local ax,ay,ar,bx,by,br=a.x,a.y,a.row,b.x,b.y,b.row
    a.x,a.y,a.row=468,-649.5,1243
    b.x,b.y,b.row=510,-649.5,1243
    event(first,"DISPLAY_SIZE_CHANGED")
    assert(a.x==468 and a.y>-600 and b.y==a.y and b.x-a.x==42)
    assert(widgets[1243].viewport.point[5]==a.y)
    a.x,a.y,a.row,b.x,b.y,b.row=ax,ay,ar,bx,by,br
    local layout=up(up(event,"make"),"layout")
    layout(widgets[1243],a)
    layout(widgets[400588],b)
    UIParent=originalParent
end)
test("Well Rested recovers from its old position near the bottom action bars",function()
    local parent=UIParent
    UIParent={GetWidth=function() return 2133 end,GetHeight=function() return 1200 end}
    local e=PriestIndicatorsDB[429959]
    e.x,e.y=468,-573.12
    event(first,"DISPLAY_SIZE_CHANGED")
    assert(e.x==468 and e.y==-384 and widgets[429959].viewport.point[5]==e.y)
    e.x,e.y=0,0
    event(first,"DISPLAY_SIZE_CHANGED")
    assert(e.y==0)
    UIParent=parent
end)
test("native cooldown digits scale on resize and follow the number-size setting",function()
    local layout=up(up(event,"make"),"layout")
    local w=widgets[2136]
    local e=entry("cd","player")
    layout(w,e)
    local text=w.timer:GetCountdownFontString()
    local height=assert(text.fontHeight)
    e.size=64
    layout(w,e)
    assert(text.fontHeight==height*2)
    e.textSize=12
    layout(w,e)
    assert(text.fontHeight==height*2*12/17)
    layout(w,PriestIndicatorsDB[2136])
end)
test("layout preview displays hidden trackers with examples and restores live visibility",function()
    local draw=up(event,"draw")
    local w=widgets[400574]
    local e=PriestIndicatorsDB[400574]
    local visibility=e.combatVisibility
    e.combatVisibility="Combat only"
    draw()
    assert(not w.shown)
    local slot
    for i=1,100 do
        if debug.getupvalue(draw,i)=="previewStarted" then slot=i; break end
    end
    debug.setupvalue(draw,assert(slot),now-2)
    draw()
    assert(w.shown and w.label.text=="3" and w.previewSwipe.shown)
    assert(widgets[2136].shown and widgets[2136].label.text=="10")
    now=now+1
    draw()
    assert(widgets[2136].label.text=="9")
    debug.setupvalue(draw,slot,nil)
    draw()
    assert(not w.shown and not w.previewSwipe.shown)
    now=now-1
    e.combatVisibility=visibility
end)
test("shared trackers respect class ownership and preserve character choices",function()
    local import=up(event,"importSharedTrackers")
    local shared={[12536]={scope="all",size=32},[1248406]={scope="all"},[1459]={scope="all"}}
    local tracked,disabled={[12536]={scope="all",size=47}},{}
    import(shared,tracked,disabled,"ROGUE")
    assert(not tracked[12536] and not tracked[1459] and tracked[1248406])
    assert(disabled[12536].size==47 and disabled[12536].scope=="character")
    tracked[12536],disabled[12536]=disabled[12536],nil
    import(shared,tracked,disabled,"ROGUE")
    assert(tracked[12536].size==47)
    tracked,disabled={},{}
    import(shared,tracked,disabled,"ROGUE")
    assert(not tracked[12536] and tracked[1248406])
    tracked,disabled={},{[1459]={scope="character"}}
    import(shared,tracked,disabled,"MAGE")
    assert(tracked[12536] and tracked[12536]~=shared[12536] and not tracked[1459])
end)
test("tracked grid reserves the next slot for adding a spell and clamps page navigation",function()
    local pageInfo=up(registerOptions,"trackedGridPage")
    local position=up(registerOptions,"trackedGridPosition")
    local columns=up(registerOptions,"trackedGridColumns")
    assert(columns(322)==7 and columns(480)==10 and columns(650)==14)
    local wideX,wideY=position(10,columns(480))
    assert(wideX==8 and wideY==-52)
    local widePage,widePages,wideCount=pageInfo(14,2,2*columns(480)-1)
    assert(widePage==1 and widePages==1 and wideCount==14)
    local page,pages,count=pageInfo(7,1,13)
    assert(page==1 and pages==1 and count==7)
    local x,y=position(count)
    assert(x==8 and y==-52) -- First slot on the second row.
    page,pages,count=pageInfo(13,1,13)
    assert(page==1 and pages==1 and count==13)
    x,y=position(count)
    assert(x==272 and y==-52) -- The reserved final slot.
    page,pages,count=pageInfo(14,2,13)
    assert(page==2 and pages==2 and count==1)
    page,pages,count=pageInfo(0,2,13)
    assert(page==1 and pages==1 and count==0)
end)
test("racial and otherwise unknown learned spells are shared only with eligible characters",function()
    local import=up(event,"importSharedTrackers")
    local defaultScope=up(registerOptions,"defaultScope")
    local oldKnown=IsPlayerSpell
    IsPlayerSpell=function(id) return id==900100 end
    assert(defaultScope(20549)=="character")
    assert(defaultScope(1259718)=="character")
    assert(defaultScope(900100)=="character")
    assert(defaultScope(1248406)=="all")
    local shared={[20549]={scope="all",size=46},[1259718]={scope="all"},
        [900100]={scope="all",requiresKnownSpell=true},[1248406]={scope="all"}}
    local tracked,disabled={[20549]={scope="all",size=55}},{}
    import(shared,tracked,disabled,"MAGE","Human")
    assert(not tracked[20549] and disabled[20549].size==55)
    assert(tracked[1259718] and tracked[900100] and tracked[1248406])
    IsPlayerSpell=function() return false end
    tracked,disabled={},{}
    import(shared,tracked,disabled,"DRUID","Tauren")
    assert(tracked[20549] and not tracked[1259718] and not tracked[900100] and tracked[1248406])
    IsPlayerSpell=oldKnown
end)
test("first-time tracker defaults use effect families and observed aura data",function()
    local defaults=up(up(SlashCmdList.PRIESTINDICATORS,"insert"),"trackingDefaults")
    local function expect(id,expected)
        assert(table.concat({defaults(id)},"/")==expected,tostring(id))
    end
    expect(13750,"combo/player/Applied/Duration")
    for _,id in ipairs({1243,10938,1460,19854,1248406,429959,19705}) do
        expect(id,"buff/player/Missing/None")
    end
    for _,id in ipairs({703,11290,1943,11275,589,25368}) do
        expect(id,"dot/target/Applied/Duration")
    end
    local lookup=C_UnitAuras.GetUnitAuraBySpellID
    C_UnitAuras.GetUnitAuraBySpellID=function(unit)
        if unit=="player" then return {isHelpful=true,duration=3600} end
    end
    expect(900101,"buff/player/Missing/None")
    C_UnitAuras.GetUnitAuraBySpellID=function(unit)
        if unit=="player" then return {isHarmful=true,applications=3} end
    end
    expect(900101,"dot/player/Applied/Stacks + swipe")
    C_UnitAuras.GetUnitAuraBySpellID=function() return secret end
    expect(900101,"buff/player/Both/Duration")
    C_UnitAuras.GetUnitAuraBySpellID=lookup
end)
test("combined tracker gates cooldown and ready behind the native self-buff slot",function()
    local build=up(up(event,"configureWidget"),"buildAuraWidget")
    local drawCombo=up(up(event,"draw"),"drawCombo")
    local original=CreateFrame
    local activeSlot,missingGroup
    function CreateFrame(kind,name,parent,...)
        local f=original(kind,name,parent,...)
        if kind=="AuraContainer" then
            function f:AddAuraSlot(_,filter,opts)
                assert(filter=="HELPFUL" and opts.candidateFilters.includeSpellIDs[13750])
                activeSlot=opts
                return true
            end
            function f:AddAuraGroup(_,filter,opts)
                assert(filter=="HELPFUL" and opts.candidateFilters.includeSpellIDs[13750])
                missingGroup=self
            end
            function f:SetUnit(unit) assert(unit=="player") end
        end
        return f
    end
    local e=entry("combo","player")
    local h=CreateFrame()
    function h:GetParent() return original() end
    build(h,13750,e)
    local clip=h.cooling.parent
    local initialHeight=assert(h.cooling.timer:GetCountdownFontString().fontHeight)
    assert(activeSlot and missingGroup and clip.clipsChildren and clip==h.ready.parent)
    cooldownData[13750]={startTime=95,duration=60}
    drawCombo(h,13750,e,100)
    assert(h.cooling.shown and h.cooling.label.text=="55" and not h.ready.shown)
    assert(h.cooling.timer.shown and h.cooling.timer.swipe)
    e.showSwipe=false
    e.size=e.size*2
    build(h,13750,e)
    assert(h.cooling.timer:GetCountdownFontString().fontHeight==2*initialHeight)
    CreateFrame=original
    drawCombo(h,13750,e,100)
    assert(not h.cooling.timer.shown and h.cooling.timer.swipe==false and h.cooling.label.text=="55")
    e.showCooling=false
    e.showReady=true
    drawCombo(h,13750,e,100)
    assert(not h.cooling.shown and not h.ready.shown)
    drawCombo(h,13750,e,155)
    assert(h.ready.shown and not h.cooling.shown)
    cooldownData[61304]={startTime=99,duration=1.5}
    cooldownData[13750]=cooldownData[61304]
    drawCombo(h,13750,e,100)
    assert(h.ready.shown and not h.cooling.shown)
    e.showBuff=false
    activeSlot.initializeFrame(original())
    cooldownData[61304],cooldownData[13750]=nil,nil
end)
test("buff applied and missing",function()
    auraData.player={HELPFUL={{name="Power Word: Fortitude",spellId=1243,sourceUnit="player"}}}
    refresh(); assert(active[1243])
    auraData.player.HELPFUL={}; refresh(); assert(not active[1243])
end)
test("Well Rested shows a gray reminder only when missing",function()
    local w=widgets[429959]
    local e=PriestIndicatorsDB[429959]
    local native=w.reminder
    w.reminder=CreateFrame()
    local draw=up(event,"draw")
    auraData.player.HELPFUL={}
    refresh(); draw()
    assert(w.shown and w.icon.gray and w.label.text=="" and not w.reminder.shown)
    auraData.player.HELPFUL={{spellId=429959,applications=3}}
    refresh(); draw()
    assert(not w.shown and not w.reminder.shown)
    auraData.player.HELPFUL={}
    refresh(); draw()
    assert(w.shown and w.icon.gray)
    e.whenShown="Both"
    refresh(); draw()
    assert(w.shown and w.icon.gray and not w.reminder.shown)
    local lookup=C_UnitAuras.GetPlayerAuraBySpellID
    local secrecy=C_Secrets.ShouldSpellAuraBeSecret
    local exact={spellId=429959,applications=3}
    C_Secrets.ShouldSpellAuraBeSecret=function(id) return id~=429959 end
    C_UnitAuras.GetPlayerAuraBySpellID=function(id) if id==429959 then return exact end end
    combat=true
    refresh(); draw()
    assert(w.shown and not w.icon.gray and not w.reminder.shown)
    exact=nil
    refresh(); draw()
    assert(w.shown and w.icon.gray and not w.reminder.shown)
    exact=secret
    refresh(); draw()
    assert(w.reminder.shown, "restricted aura state should use the native widget")
    C_UnitAuras.GetPlayerAuraBySpellID=lookup
    C_Secrets.ShouldSpellAuraBeSecret=secrecy
    combat=false
    e.whenShown="Missing"
    w.reminder=native
    refresh(); draw()
end)
test("target changes clear old debuffs",function()
    auraData.target={["HARMFUL|PLAYER"]={{name="Shadow Word: Pain",spellId=589,sourceUnit="player"}}}
    refresh(); assert(active[589])
    auraData.target={["HARMFUL|PLAYER"]={}}; event(first,"PLAYER_TARGET_CHANGED"); assert(not active[589])
    target=false; refresh(); assert(not active[589]); target=true
end)
test("target debuff reminders require a living hostile target in every display mode",function()
    local draw=up(event,"draw")
    local e,w=PriestIndicatorsDB[589],widgets[589]
    local previousMode,previousReminder=e.whenShown,w.reminder
    local canAttack,dead=UnitCanAttack,UnitIsDeadOrGhost
    local hostile,corpse=true,false
    UnitCanAttack=function() return hostile end
    UnitIsDeadOrGhost=function(unit) return unit=="target" and corpse end
    for _,mode in ipairs({"Both","Missing","Applied"}) do
        e.whenShown=mode
        w.reminder=CreateFrame()
        target=true
        refresh(); draw()
        assert(w.shown)
        target=false
        refresh(); draw()
        assert(not w.shown)
        target=true; hostile=false
        refresh(); draw()
        assert(not w.shown)
        hostile=true; corpse=true
        refresh(); draw()
        assert(not w.shown)
        corpse=false
        refresh(); draw()
        assert(w.shown)
    end
    w.reminder=nil
    e.whenShown="Both"
    local selfEntry=PriestIndicatorsDB[1243]
    local selfMode=selfEntry.whenShown
    selfEntry.whenShown="Both"
    refresh(); draw()
    assert(w.shown and w.icon.gray)
    target=false
    refresh(); draw()
    assert(not w.shown)
    assert(widgets[1243].shown)
    selfEntry.whenShown=selfMode
    w.reminder=CreateFrame()
    combat=true
    refresh(); draw()
    assert(not w.shown)
    combat=false
    target=true
    e.whenShown,w.reminder=previousMode,previousReminder
    UnitCanAttack,UnitIsDeadOrGhost=canAttack,dead
    refresh(); draw()
end)
test("generic self-debuff stacks update and expiry hides applied indicators",function()
    auraData.player.HARMFUL={{name="Spell 900001",spellId=900001,applications=1,expirationTime=115,duration=15}}
    refresh(); up(event,"draw")()
    assert(widgets[900001].shown and widgets[900001].label.text=="1")
    auraData.player.HARMFUL[1].applications=3
    refresh(); up(event,"draw")(); assert(widgets[900001].label.text=="3")
    auraData.player.HARMFUL[1].applications=2
    refresh(); up(event,"draw")(); assert(widgets[900001].label.text=="2")
    auraData.player.HARMFUL={}
    refresh(); up(event,"draw")(); assert(not widgets[900001].shown)
end)
test("unreadable stack count is not presented as one",function()
    auraData.player.HARMFUL={{name="Spell 900001",spellId=900001,applications=secret}}
    refresh(); up(event,"draw")()
    assert(widgets[900001].shown and widgets[900001].label.text=="?")
    auraData.player.HARMFUL={}
end)
test("self-debuff missing and both modes remain unknown when restricted",function()
    local missing,both=PriestIndicatorsDB[900001],PriestIndicatorsDB[900002]
    missing.whenShown="Missing"; both.whenShown="Both"
    combat=false; auraData.player.HARMFUL={}
    refresh(); up(event,"draw")()
    assert(widgets[900001].shown and widgets[900002].shown)
    combat=true; event(first,"PLAYER_REGEN_DISABLED")
    assert(not widgets[900001].shown and not widgets[900002].shown)
    messages={}; SlashCmdList.PRIESTINDICATORS("diagnose 900001")
    assert(table.concat(messages,"\n"):find("Direct aura: unavailable",1,true))
    combat=false; event(first,"PLAYER_REGEN_ENABLED")
    assert(widgets[900001].shown and widgets[900002].shown)
    missing.whenShown="Applied"; both.whenShown="Applied"
end)
test("self-debuff absence modes do not use unsafe native missing filters",function()
    local configure=up(event,"configureWidget")
    local e=PriestIndicatorsDB[900001]
    combat=false
    for _,mode in ipairs({"Missing","Both"}) do
        e.whenShown=mode
        widgets[900001].engineKey=nil
        configure(900001,widgets[900001],e)
        assert(not widgets[900001].reminder)
    end
    e.whenShown="Applied"
end)
test("Arcane Blast absent mode stays unknown after combat reload",function()
    local e=PriestIndicatorsDB[400574]
    e.whenShown="Missing"
    combat=true; refresh(); up(event,"draw")()
    assert(not widgets[400574].shown)
    e.whenShown="Applied"
    combat=false
end)
test("failed scan does not assert self-debuff is absent",function()
    local missing=PriestIndicatorsDB[900001]
    missing.whenShown="Missing"
    local original=C_UnitAuras.GetAuraDataByIndex
    C_UnitAuras.GetAuraDataByIndex=function(unit,index,filter)
        if unit=="player" and filter=="HARMFUL" then error("unavailable") end
        return original(unit,index,filter)
    end
    refresh(); up(event,"draw")()
    assert(not widgets[900001].shown)
    C_UnitAuras.GetAuraDataByIndex=original
    missing.whenShown="Applied"
end)
test("Missile Barrage passive maps to proc ID",function()
    local build=up(up(event,"configureWidget"),"buildAuraWidget")
    local originalCreate=CreateFrame
    local candidateIDs
    function CreateFrame(kind,...)
        local object=originalCreate(kind,...)
        if kind=="AuraContainer" then
            function object:AddAuraSlot(_,_,options) candidateIDs=options.candidateFilters.includeSpellIDs; return true end
            function object:SetUnit() end
        end
        return object
    end
    local host=originalCreate()
    function host:GetParent() return originalCreate() end
    build(host,400588,PriestIndicatorsDB[400588])
    CreateFrame=originalCreate
    assert(candidateIDs[400588] and candidateIDs[400589])
end)
test("Arcane Intellect absent reminder matches every rank",function()
    local build=up(up(event,"configureWidget"),"buildAuraWidget")
    local originalCreate=CreateFrame
    local candidates
    function CreateFrame(kind,...)
        local object=originalCreate(kind,...)
        if kind=="AuraContainer" then
            function object:AddAuraGroup(_,_,options) candidates=options.candidateFilters.includeSpellIDs end
            function object:SetUnit() end
        end
        function object:GetParent() return originalCreate() end
        function object:SetClipsChildren() end
        return object
    end
    local e=entry("buff","player","Missing")
    build(CreateFrame(),1460,e)
    CreateFrame=originalCreate
    for _,id in ipairs({1459,1460,1461,10156,10157}) do assert(candidates[id],"missing rank "..id) end
end)
test("class spell IDs are included in native aura filters",function()
    local build=up(up(event,"configureWidget"),"buildAuraWidget")
    local originalCreate=CreateFrame
    local candidateIDs,count,classes=nil,0,0
    function CreateFrame(kind,...)
        local object=originalCreate(kind,...)
        if kind=="AuraContainer" then
            function object:AddAuraSlot(_,_,options) candidateIDs=options.candidateFilters.includeSpellIDs; return true end
            function object:SetUnit() end
        end
        return object
    end
    for class,ids in pairs(addon.classSpells) do
        classes=classes+1
        for _,id in ipairs(ids) do
            local host=originalCreate()
            function host:GetParent() return originalCreate() end
            candidateIDs=nil
            build(host,id,entry("buff","player"))
            assert(candidateIDs and candidateIDs[id],class.." spell "..id.." missing")
            count=count+1
        end
    end
    CreateFrame=originalCreate
    realPrint("Checked "..count.." class spell entries across "..classes.." classes for filter inclusion.")
end)
test("combat Arcane Blast stacks and fixed expiry",function()
    combat=true; event(first,"PLAYER_REGEN_DISABLED")
    for i,id in ipairs({400574,1239696,1239697,1239699,1239700}) do
        tick(100+i); cast("blast"..i,id)
        assert(widgets[400574].label.text==tostring(math.min(i,4)))
    end
    assert(widgets[400574].label.text=="4")
    assert(widgets[400574].timer.start==101 and widgets[400574].timer.duration==18)
    tick(119); assert(not widgets[400574].shown)
end)
test("Arcane Wrath ignores wand lockout",function()
    C_Spell.GetSpellCooldownDuration=function()
        return {IsZero=function() return secret end, EvaluateRemainingDuration=function() return 1 end}
    end
    C_CurveUtil={CreateCurve=function() return {AddPoint=noop} end}
    function methods:SetCooldownFromDurationObject() end
    cast("shot",5019); tick(120); assert(not widgets[1326079].shown)
    cast("wrath",1326079); assert(widgets[1326079].label.text=="6")
    cast("shot2",5019); tick(123); assert(widgets[1326079].label.text=="3")
    tick(126); cast("shot3",5019); assert(not widgets[1326079].shown)
    C_Spell.GetSpellCooldownDuration=nil
end)
test("shared cooldown and real cooldown are distinguished",function()
    local check=up(up(event,"draw"),"sharedCooldown")
    cooldownData[61304]={startTime=125,duration=1.5}
    cooldownData[5019]={startTime=126,duration=1.8}
    assert(check(2136,125,1.5)==true)
    assert(check(2136,126,1.8)==true)
    assert(check(2136,126,8)==false)
    assert(check(2136,nil,nil)==nil)
end)
test("wand lockout does not show unrelated cooldown-only spells",function()
    local ids={2136,120,11958}
    cooldownData[5019]={startTime=125,duration=1.8}
    cooldownData[61304]={startTime=125,duration=1.5}
    for _,id in ipairs(ids) do cooldownData[id]={startTime=125,duration=1.8} end
    C_Spell.GetSpellCooldownDuration=function()
        return {IsZero=function() return false end,GetRemainingDuration=function() return 1.8 end}
    end
    tick(125.1)
    for _,id in ipairs(ids) do
        assert(not widgets[id].shown and not widgets[id].timer.shown,"wand lockout displayed for "..id)
    end
    cooldownData[2136]={startTime=125,duration=8}
    C_Spell.GetSpellCooldownDuration=function(id)
        return {IsZero=function() return false end,GetRemainingDuration=function() return id==2136 and 7.9 or 1.8 end}
    end
    tick(125.2)
    assert(widgets[2136].shown and widgets[2136].label.text=="8","real cooldown suppressed")
    assert(not widgets[120].shown and not widgets[11958].shown)
    C_Spell.GetSpellCooldownDuration=nil
end)
test("restricted wand lockout does not show unrelated cooldown-only spells",function()
    local ids={2136,120,11958}
    cooldownData[5019]={startTime=secret,duration=secret}
    cooldownData[61304]={startTime=secret,duration=secret}
    for _,id in ipairs(ids) do cooldownData[id]={startTime=secret,duration=secret} end
    Enum.LuaCurveType={Step=1}
    UnitRangedDamage=function() return 1.8 end
    UnitSpellHaste=function() return 0 end
    C_CurveUtil={
        CreateCurve=function()
            local curve={points={}}
            function curve:SetType() end
            function curve:AddPoint(x,y) self.points[#self.points+1]={x,y} end
            return curve
        end,
        EvaluateColorValueFromBoolean=function(zero,yes,no) return zero and yes or no end,
    }
    local totals={[2136]=1.8,[120]=1.8,[11958]=1.8}
    C_Spell.GetSpellCooldownDuration=function(id)
        return {IsZero=function() return false end, EvaluateTotalDuration=function(_,curve)
            return totals[id]>=curve.points[2][1] and curve.points[2][2] or 0
        end}
    end
    -- Simulate secret IsZero separately: false is made unreadable by the mock.
    local oldReadable=issecretvalue
    issecretvalue=function(value) return value==false or oldReadable(value) end
    cast("restricted shot",5019)
    tick(126)
    for _,id in ipairs(ids) do
        assert(widgets[id].alpha==0,"restricted wand lockout displayed for "..id)
    end
    totals[2136]=8
    tick(127)
    assert(widgets[2136].alpha==1,"real cooldown hidden while shooting")
    assert(widgets[120].alpha==0 and widgets[11958].alpha==0)
    cast("another shot",5019)
    tick(128)
    assert(widgets[2136].alpha==1 and widgets[120].alpha==0)
    issecretvalue=oldReadable
    C_Spell.GetSpellCooldownDuration=nil
end)
test("combat visibility hides and restores the indicator",function()
    local e=PriestIndicatorsDB[400574]
    tick(130); cast("new blast",400574)
    assert(widgets[400574].shown)
    e.combatVisibility="Out of combat"; tick(131); assert(not widgets[400574].shown)
    e.combatVisibility="Always"; tick(132); assert(widgets[400574].shown)
end)
test("both weapon slots and unknown enchant",function()
    enchants[1]={{hasEnchant=true,enchantType=3,enchantID=323,timeLeft=20000,charges=60}}
    enchants[2]={{hasEnchant=true,enchantType=3,enchantID=323,timeLeft=15000,charges=40}}
    local main,secs,charges=weaponPoison(-867901)
    local off,offSecs,offCharges=weaponPoison(-867902)
    assert(main and secs==20 and charges==60 and off and offSecs==15 and offCharges==40)
    enchants[2]={}
    assert(weaponPoison(-867902)==false)
    enchants[2]={{hasEnchant=true,enchantType=3,enchantID=secret}}
    assert(weaponPoison(-867902)==nil)
end)
test("diagnostic reports restricted aura without guessing",function()
    messages={}; SlashCmdList.PRIESTINDICATORS("diagnose 1243")
    local output=table.concat(messages,"\n")
    assert(output:find("aura restrictions: active",1,true))
    assert(output:find("Direct aura: unavailable",1,true))
end)
test("cooldown diagnostic handles unavailable values",function()
    cooldownData[1326079]={startTime=secret,duration=secret}
    messages={}; SlashCmdList.PRIESTINDICATORS("diagnose 1326079")
    assert(table.concat(messages,"\n"):find("Cooldown API: unavailable",1,true))
end)
realPrint("All SpellCue tests passed.")
