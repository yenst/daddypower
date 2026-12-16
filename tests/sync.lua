local D = {
    me="My Name", classes={1,2,3,4,5,6,7,8,9}, spells={{rank=10,talent=2}},
    db={assign={},normal={}}, Refresh=function() end,
}
local roster = { player=D.me, party1="Our Lead", party2="Other Pal" }
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix=function(p) assert(p=="PLPWR" or p=="DPJ1") end,
    SendAddonMessage=function(p,m,c,t)
        assert(p=="PLPWR" and #m<=255)
        sent[#sent+1] = {m,c,t}
    end,
}
LE_PARTY_CATEGORY_INSTANCE=2
function IsInGroup(kind) return not kind end
function IsInRaid() return false end
function GetNumGroupMembers() return 3 end
function GetUnitName(unit) return roster[unit] end
function UnitName() return "My" end
function UnitIsGroupLeader(unit) return unit=="party1" end
function UnitIsGroupAssistant() return false end
function Ambiguate(n) return n end
function GetItemCount() return 3 end
function GetTime() return 5 end
function wipe(t) for k in pairs(t) do t[k]=nil end end
assert(loadfile("Judgements.lua"))("DaddyPower",D)
assert(loadfile("Sync.lua"))("DaddyPower",D)
D.auras = {}
for i=1,7 do D.auras[i]={} end
D.auras[1].rank=3
D.SyncInit()
local function receive(msg,sender)
    D.Receive("PLPWR",msg,"WHISPER",sender or roster.party1)
end
receive("MASSIGN My Name 4","Stranger")
receive("MASSIGN My Name 4",roster.party2)
assert(not next(D.db.assign))
receive("MASSIGN My Name 4")
assert(D.db.assign[9]==4)
receive("PASSIGN My Name@1nnnnnnnn")
assert(D.db.assign[1]==1 and not D.db.assign[9])
receive("ASSIGN My Name 3 2")
receive("NASSIGN My_Name 1 Our_Lead 4@My_Name 1 Other_Pal 2")
assert(D.db.normal[1]["Our Lead"]==4 and D.db.normal[1]["Other Pal"]==2)
receive("NASSIGN My_Name 1 Other_Pal 0")
assert(not D.db.normal[1]["Other Pal"])
receive("NASSIGN Our_Lead 1 My_Name 2")
receive("SELF a2nnnnnnnnnn@1nnnnnnnn")
assert(D.peers["Our Lead"].normal[1][D.me]==2)
receive("REQ",roster.party2)
assert(sent[1][1]=="SELF a2nnnnnnnnnn@1n2nnnnnn")
assert(sent[1][2]=="WHISPER" and sent[1][3]=="Other Pal")
assert(sent[4][1]=="NASSIGN My_Name 1 Our_Lead 4")
D.ClearOverrides(1)
assert(sent[5][1]=="NASSIGN My_Name 1 Our_Lead 0")
assert(sent[2][1]=="ASELF 30nnnnnnnnnnnn@0")
receive("AASSIGN My Name 3",roster.party2)
assert(not D.db.aura)
receive("AASSIGN My Name 3")
receive("ASELF 30nnnnnnnnnnnn@1")
assert(D.peers["Our Lead"].aura==1)
receive("CLEAR SKIP")
assert(D.db.aura==3)
receive("CLEAR")
assert(not D.db.aura)
assert(not next(D.db.assign) and not next(D.db.normal))
D.db.free=true
receive("ASSIGN My Name 1 4",roster.party2)
assert(D.db.assign[1]==4)
function D.Schedule() end
function GetNumSubgroupMembers() return 2 end
function UnitClass() return "Paladin","PALADIN" end
local function plan(s,sender) D.Receive("DPJ1",s,"PARTY",sender or roster.party1) end
plan("J|Other Pal||Our Lead",roster.party2)
assert(not next(D.judges))
plan("J|Other Pal||Our Lead")
assert(D.judges[1]=="Other Pal" and D.judges[3]=="Our Lead")
plan("J|Stranger||")
plan("J|Our Lead|Our Lead|")
assert(D.judges[1]=="Other Pal")
plan("J|||")
assert(not next(D.judges))
-- Assigning other Paladins over the PallyPower routes.
local lead=false
function UnitIsGroupLeader(u) return u=="party1" or u=="player" and lead end
D.Schedule=function() end
receive("SELF a2nn10nnnnnn@1nnnnnnnn",roster.party2)
receive("ASELF 10nnnnnnnnnnnn@7",roster.party2)
local peer=D.peers["Other Pal"]
assert(peer.spells[1] and not peer.spells[2] and peer.spells[3] and peer.auras[1] and not peer.auras[2])
local n=#sent
D.AssignPeer("Other Pal",4,3)
assert(#sent==n and not D.CanControl("Other Pal"))
receive("FREEASSIGN YES | SYMCOUNT 0",roster.party2)
assert(D.CanControl("Other Pal"))
receive("FREEASSIGN NO | SYMCOUNT 0",roster.party2)
lead=true
D.AssignPeer("Other Pal",4,3)
assert(sent[#sent][1]=="ASSIGN Other Pal 4 3" and sent[#sent][2]=="PARTY" and peer.assign[4]==3)
D.AssignPeerAura("Other Pal",2)
assert(sent[#sent][1]=="AASSIGN Other Pal 2" and peer.aura==2)
peer.normal[4]={["My Name"]=2}
D.AssignPeer("Other Pal",4,nil)
assert(sent[#sent-1][1]=="NASSIGN Other_Pal 4 My_Name 0" and sent[#sent][1]=="ASSIGN Other Pal 4 0")
assert(not peer.assign[4] and not peer.normal[4])
assert(not D.CanControl("Stranger"))
print("Sync tests passed")
