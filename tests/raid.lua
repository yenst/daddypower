-- Lua 5.1. Simulate a full raid, event bursts and protected UI operations.
local writes=0
local D = {peers={}, SettingsInit=function() end, SyncInit=function() end,
    Request=function() end, Broadcast=function() end}
local reads, now, combat, event, timer, alarm = 0, 100, false
local auras, frames = {}, {}
local function noop() end
local methods = {}
local function widget()
    return setmetatable({scripts={},attrs={},shown=true},{__index=function(_,k) return methods[k] or (k:match("^[A-Z]") and noop or nil) end})
end
local buttons,all={},{}
function CreateFrame(kind,name)
    local f = widget()
    all[#all+1]=f
    if kind=="Button" then buttons[#buttons+1]=f end
    if name then frames[name]=f end
    return f
end
function methods:SetScript(k,v)
    self.scripts[k]=v
    if k=="OnEvent" and not event then event=function(...) v(self,...) end end
end
function methods:Show() self.shown=true end
function methods:Hide() self.shown=false end
function methods:SetShown(v) self.shown=v end
function methods:IsShown() return self.shown end
function methods:SetAttribute(k,v) assert(not combat) writes=writes+1 self.attrs[k]=v end
methods.CreateMaskTexture=widget
methods.CreateTexture,methods.CreateFontString,methods.GetHighlightTexture=widget,widget,widget
GameTooltip=widget()
RegisterStateDriver=noop
RAID_CLASS_COLORS=setmetatable({},{__index=function() return {r=1,g=1,b=1} end})
LOCALIZED_CLASS_NAMES_MALE={}
UISpecialFrames={}
SlashCmdList={}
function wipe(t) for k in pairs(t) do t[k]=nil end end
function GetTime() return now end
function InCombatLockdown() return combat end
function UnitClass() return "Paladin","PALADIN" end
function GetUnitName(u) return u=="player" and "raid1" or u end
local instance="none"
function IsInInstance() return instance~="none",instance end
function UnitIsUnit(a,b) return GetUnitName(a)==GetUnitName(b) end
function GetNumGroupMembers() return 40 end
function IsInRaid() return true end
IsInGroup,UnitIsConnected,UnitIsVisible=IsInRaid,IsInRaid,IsInRaid
function UnitIsDeadOrGhost() return false end
C_SpellBook={IsSpellKnown=function(id) return id==465 or id==19740 or id==19742 or id==25782 end}
C_Spell={GetSpellInfo=function(id) return type(id)=="number" and {name=tostring(id),iconID=id} end}
C_UnitAuras={GetAuraDataByIndex=function(u,i)
    reads=reads+1
    return i==1 and auras[u] or nil
end}
-- Same lookup order as SecureButton_GetModifiedAttribute.
local function secure(b,name,mod,button)
    local a=b.attrs
    return a[mod..name..button] or a["*"..name..button] or a[mod..name.."*"] or a["*"..name.."*"] or a[name]
end
function IsShiftKeyDown() return false end
C_Timer={After=function(_,f) assert(not timer) timer=f end,
    NewTimer=function(_,f) alarm=f return {Cancel=function() alarm=nil end} end}
local function flush()
    local f=timer
    timer=nil
    f()
end
DaddyPowerDB={assign={[5]=2}, normal={[5]={raid2=1}}}
assert(loadfile("Theme.lua"))("DaddyPower",D)
assert(loadfile("Widgets.lua"))("DaddyPower",D)
assert(loadfile("Judgements.lua"))("DaddyPower",D)
assert(loadfile("Simulation.lua"))("DaddyPower",D)
assert(loadfile("View.lua"))("DaddyPower",D)
assert(loadfile("Core.lua"))("DaddyPower",D)
event("PLAYER_LOGIN")
flush()
local cast=frames.DaddyPowerNext
assert(reads==40 and not alarm and not timer)
assert(cast.attrs.unit=="raid1" and cast.attrs.spell=="19740")
assert(secure(cast,"type","","1")=="spell" and secure(cast,"spell","","1")=="19740")
assert(secure(cast,"type","shift-","1")=="spell" and secure(cast,"spell","shift-","1")=="25782")
assert(not secure(cast,"type","","2"))
cast.scripts.PostClick(cast,"RightButton",false)
flush()
assert(cast.attrs.unit=="raid2" and cast.attrs.spell=="19742")
auras.raid2={name="19742",expirationTime=150}
reads=0
for i=1,100 do event("UNIT_AURA","raid2") end
flush()
assert(reads==1 and alarm and not timer)
print("40 players, 100 events on one player: "..reads.." aura read")
writes=0
event("UNIT_AURA","raid18")
flush()
assert(writes==0)
combat=true
event("UNIT_AURA","raid1")
assert(not timer)
combat=false
for i=1,40 do if i~=2 then auras["raid"..i]={name="25782",expirationTime=200} end end
event("PLAYER_REGEN_ENABLED")
flush()
assert(not cast.shown and cast.attrs.spell==nil)
now=151
alarm()
flush()
assert(cast.shown and cast.attrs.unit=="raid2")
function D.CanControl() return true end
D.ToggleOverview()
flush()
local n, wisdom, devotion, light=0
for _,b in ipairs(buttons) do
    if b.c and b.id then n=n+1 end
    if b.c==5 and b.id==1 then wisdom=b end
    if b.attrs.spell=="465" then devotion=b end
    if b.player and b.id==1 then light=b end
end
assert(n==27 and not wisdom.selected)
wisdom.scripts.OnClick(wisdom,"LeftButton")
flush()
assert(D.db.assign[5]==1 and wisdom.selected)
function D.SetAura(i) D.db.aura=i D.Schedule() end
devotion.scripts.PostClick(devotion,"LeftButton",false)
flush()
assert(devotion.selected and devotion.attrs["*type1"]=="spell")
function UnitIsGroupLeader() return false end
function UnitIsGroupAssistant() return false end
light.scripts.OnClick(light,"LeftButton")
local item=buttons[#buttons]
assert(item.player=="raid40")
item.scripts.OnClick(item,"LeftButton")
flush()
assert(D.judges[1]=="raid40")
-- Every hover handler and tooltip builder runs without error, peers included.
D.peers.raid7={assign={[5]=1,[1]=2},normal={},aura=1}
D.Refresh()
flush()
assert(wisdom.pipColor==D.Theme.bad and devotion.pipColor==D.Theme.bad)
local hovered=0
for _,f in ipairs(all) do
    if f.scripts.OnEnter then
        f.scripts.OnEnter(f)
        f.scripts.OnLeave(f)
        hovered=hovered+1
    end
end
assert(hovered>=27+9+6+3+2 and #D.auras==6)
-- Editing another Paladin: needs control, sends to them, never casts for you.
local mytab, theirs
local drawn={}
function SetPortraitTexture(_,u) drawn[#drawn+1]=u end
for _,b in ipairs(buttons) do
    if b.paladin==D.me then mytab=b elseif b.paladin=="raid7" then theirs=b end
end
local sentBless, sentAura
function D.AssignPeer(n,c,id) sentBless=n..c..tostring(id) D.peers[n].assign[c]=id D.Schedule() end
function D.AssignPeerAura(n,id) sentAura=n..tostring(id) end
D.peers.raid7.spells={true,true,false}
theirs.scripts.OnClick(theirs)
assert(not devotion.attrs["*type1"] and devotion.selected and wisdom.selected)
local control=false
function D.CanControl(n) return n==D.me or control end
wisdom.scripts.OnClick(wisdom,"RightButton")
assert(not sentBless)
control=true
wisdom.scripts.OnClick(wisdom,"RightButton")
flush()
assert(sentBless=="raid75nil" and not wisdom.selected and D.db.assign[5]==1)
assert(wisdom.pipColor and wisdom.pipColor~=D.Theme.bad)
devotion.scripts.PostClick(devotion,"RightButton",false)
assert(sentAura=="raid7nil")
for _,b in ipairs(buttons) do if b.c==1 and b.id==3 then
    sentBless=nil b.scripts.OnClick(b,"LeftButton") assert(not sentBless and b.disabled) end end
mytab.scripts.OnClick(mytab)
assert(wisdom.selected and devotion.attrs["*type1"]=="spell")
-- Portraits redraw on change or on their own event, not on every refresh.
assert(#drawn==0 and theirs.unit=="raid7" and mytab.unit=="player")
frames.DaddyPowerPlan.scripts.OnEvent(frames.DaddyPowerPlan,"UNIT_PORTRAIT_UPDATE","raid7")
assert(#drawn==1 and drawn[1]=="raid7")
D.peers.raid7=nil
D.Refresh()
flush()
assert(not mytab.shown)
-- The settings canvas builds from the same widgets.
local canvas
Settings={RegisterCanvasLayoutCategory=function(f) canvas=f return {GetID=function() return 1 end} end,
    RegisterAddOnCategory=noop}
assert(loadfile("Settings.lua"))("DaddyPower",D)
D.db.minimap=true
D.SettingsInit()
assert(D.db.minimap.hide==false)
canvas.scripts.OnShow(canvas)
canvas.scripts.OnShow(canvas)
-- Battleground: auras refuse to be read, so casts are remembered instead.
D.db.assign={[5]=2} D.db.normal={}
D.Refresh() flush()
local readable=C_UnitAuras.GetAuraDataByIndex
C_UnitAuras.GetAuraDataByIndex=function() error("secret") end
for k in pairs(auras) do auras[k]=nil end
instance="pvp" now=1000
D.Refresh() flush()
assert(cast.shown and cast.target=="raid1")
cast.scripts.PostClick(cast,"LeftButton",false) flush()
assert(cast.target=="raid1") -- a click alone proves nothing
event("UNIT_SPELLCAST_SUCCEEDED","player","guid",19740) flush()
assert(cast.target=="raid2")
event("UNIT_SPELLCAST_SUCCEEDED","player","guid",19740)
assert(not timer) -- no aim left
C_Spell.IsSpellInRange=function(_,u) return u=="raid9" end
cast.scripts.OnEnter(cast) flush()
assert(cast.target=="raid9")
C_Spell.IsSpellInRange=nil
combat=true
UnitIsDeadOrGhost=function(u) return u=="raid1" or u=="player" end
event("UNIT_HEALTH","raid1")
combat=false
UnitIsDeadOrGhost=function() return false end
event("PLAYER_REGEN_ENABLED") flush()
assert(cast.target=="raid1") -- died, so needs it again
event("UNIT_SPELLCAST_SENT","player","raid3","guid",25782)
event("UNIT_SPELLCAST_SUCCEEDED","player","guid",25782) flush()
assert(not cast.shown) -- Greater covers the class
now=1000+3601 alarm() flush()
assert(cast.shown)
instance="none" C_UnitAuras.GetAuraDataByIndex=readable
-- Simulation: sandboxed plan, no casts, class-wide Greater, full restore.
IsInGroup=function() return true end
D.StartSim()
assert(not D.sim)
IsInGroup=function() return false end
local realAssign,realPeers,realAura,realJudges=D.db.assign,D.peers,D.db.aura,D.judges
D.db.solo=false
canvas.scripts.OnShow(canvas)
D.StartSim()
flush()
local seen,peers={},0
for _,m in ipairs(D.sim.members) do assert(not seen[m.name]) seen[m.name]=true end
for name in pairs(D.peers) do assert(seen[name]) peers=peers+1 end
assert(#D.sim.members==40 and peers==5 and D.spells[3].greater)
for c=1,9 do D.db.assign[c]=2 end
D.Refresh() flush()
assert(cast.shown and cast.big and cast.target and not cast.attrs.unit)
assert(not secure(cast,"spell","","1") and not secure(cast,"spell","shift-","1"))
assert(not devotion.attrs["*type1"] and theirs.shown and theirs.art)
local function left() local n=0 for _,m in ipairs(D.sim.members) do if not m.state and m.buff~=2 then n=n+1 end end return n end
assert(left()==38)
cast.scripts.PostClick(cast,"LeftButton",true)
assert(left()==38)
cast.scripts.PostClick(cast,"LeftButton",false) flush()
assert(left()==37)
IsShiftKeyDown=function() return true end
local function faces() local n=0 for _,a in ipairs(frames.DaddyPowerCard.avatars) do if a.shown then n=n+1 end end return n end
assert(faces()==9)
local clicks=0
while cast.shown do
    cast.scripts.PostClick(cast,"LeftButton",false) flush()
    clicks=clicks+1 assert(clicks<=9 and (not cast.shown or faces()==9-clicks))
end
assert(left()==0)
event("PLAYER_LOGOUT") flush()
assert(not D.sim and D.db.assign==realAssign and D.peers==realPeers and D.db.aura==realAura and D.judges==realJudges)
assert(not D.spells[3])
D.StartSim() flush()
IsInGroup=function() return true end
event("GROUP_ROSTER_UPDATE") flush()
assert(not D.sim and D.db.assign==realAssign)
print("Raid, grid, aura, picker, tooltip, simulation and settings tests passed")
