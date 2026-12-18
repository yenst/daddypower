-- Pure Lua 5.1 protocol tests for Init, Judgements (DPJ1), and Sync (PLPWR).
local ns = {}
local roster = {
    player = "My Name",
    party1 = "Our Lead",
    party2 = "Other Pal",
    party3 = "Tank Guy",
}
local unitClasses = {
    player = "PALADIN",
    party1 = "PALADIN",
    party2 = "PALADIN",
    party3 = "WARRIOR",
}
local sent = {}

C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix)
        assert(prefix == "PLPWR" or prefix == "DPJ1")
    end,
    SendAddonMessage = function(prefix, msg, channel, target)
        assert((prefix == "PLPWR" or prefix == "DPJ1") and #msg <= 255)
        sent[#sent + 1] = { msg, channel, target, prefix }
    end,
}

LE_PARTY_CATEGORY_INSTANCE = 2
function IsInGroup(kind) return not kind end
function IsInRaid() return false end
function GetNumGroupMembers() return 4 end
function GetNumSubgroupMembers() return 3 end
function GetUnitName(unit) return roster[unit] end
function UnitName() return "My" end
function UnitClass(unit) return unitClasses[unit] or "PALADIN", unitClasses[unit] or "PALADIN" end
function UnitIsGroupLeader(unit) return unit == "party1" end
function UnitIsGroupAssistant() return false end
function Ambiguate(name) return name end
function GetItemCount() return 3 end
function GetTime() return 5 end
function wipe(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

assert(loadfile("Init.lua"))("DaddyPower", ns)
assert(loadfile("Judgements.lua"))("DaddyPower", ns)
assert(loadfile("Sync.lua"))("DaddyPower", ns)

ns.me = "My Name"
ns.spells[1] = { rank = 10, talent = 2 }
ns.db = { assign = {}, normal = {} }
ns.Refresh = function() end
ns.Schedule = function() end
for i = 1, 7 do
    ns.auras[i] = {}
end
ns.auras[1].rank = 3

ns.Sync.Init()

local function receive(msg, sender)
    ns.Sync.Receive("PLPWR", msg, "WHISPER", sender or roster.party1)
end

-- Authorization checks
receive("MASSIGN My Name 4", "Stranger")
receive("MASSIGN My Name 4", roster.party2)
assert(not next(ns.db.assign))

-- Bulk and targeted assignments
receive("MASSIGN My Name 4")
assert(ns.db.assign[9] == 4)
receive("PASSIGN My Name@1nnnnnnnn")
assert(ns.db.assign[1] == 1 and not ns.db.assign[9])
receive("ASSIGN My Name 3 2")

-- Individual overrides + empty sub-table cleanup
receive("NASSIGN My_Name 1 Our_Lead 4@My_Name 1 Other_Pal 2")
assert(ns.db.normal[1]["Our Lead"] == 4 and ns.db.normal[1]["Other Pal"] == 2)
receive("NASSIGN My_Name 1 Other_Pal 0")
assert(not ns.db.normal[1]["Other Pal"])

-- Peer SELF / NASSIGN + REQ reply
receive("NASSIGN Our_Lead 1 My_Name 2")
receive("SELF a2nnnnnnnnnn@1nnnnnnnn")
assert(ns.peers["Our Lead"].normal[1][ns.me] == 2)

receive("REQ", roster.party2)
assert(sent[1][1] == "SELF a2nnnnnnnnnn@1n2nnnnnn")
assert(sent[1][2] == "WHISPER" and sent[1][3] == "Other Pal")
assert(sent[2][1] == "ASELF 30nnnnnnnnnnnn@0")
assert(sent[4][1] == "NASSIGN My_Name 1 Our_Lead 4")

ns.Sync.ClearOverrides(1)
assert(sent[5][1] == "NASSIGN My_Name 1 Our_Lead 0")
assert(ns.db.normal[1] == nil)

-- Aura assignment & CLEAR / CLEAR SKIP
receive("AASSIGN My Name 3", roster.party2)
assert(not ns.db.aura)
receive("AASSIGN My Name 3")
receive("ASELF 30nnnnnnnnnnnn@1")
assert(ns.peers["Our Lead"].aura == 1)
receive("CLEAR SKIP")
assert(ns.db.aura == 3)
receive("CLEAR")
assert(not ns.db.aura)
assert(not next(ns.db.assign) and not next(ns.db.normal))

-- Free Assignment on self
ns.db.free = true
receive("ASSIGN My Name 1 4", roster.party2)
assert(ns.db.assign[1] == 4)

-- Non-Paladin group member cannot be added as a Paladin peer
receive("SELF a2nnnnnnnnnn@1nnnnnnnn", roster.party3)
assert(ns.peers["Tank Guy"] == nil)

-- Boss Judgements (DPJ1)
local function plan(msg, sender)
    ns.Sync.Receive("DPJ1", msg, "PARTY", sender or roster.party1)
end

plan("J|Other Pal||Our Lead", roster.party2)
assert(not next(ns.judges))
plan("J|Other Pal||Our Lead")
assert(ns.judges[1] == "Other Pal" and ns.judges[3] == "Our Lead")
plan("J|Stranger||")
plan("J|Our Lead|Our Lead|")
plan("J|Tank Guy||") -- Warrior rejected
assert(ns.judges[1] == "Other Pal")
plan("J|||")
assert(not next(ns.judges))

-- FREEASSIGN arriving before SELF still creates peer and records free=true
receive("FREEASSIGN YES | SYMCOUNT 5", roster.party2)
assert(ns.peers["Other Pal"] and ns.peers["Other Pal"].free == true)
assert(ns.Sync.CanControl("Other Pal"))
receive("FREEASSIGN NO | SYMCOUNT 5", roster.party2)
assert(not ns.Sync.CanControl("Other Pal"))

-- Assigning other Paladins over PLPWR
local isLead = false
function UnitIsGroupLeader(unit)
    return unit == "party1" or (unit == "player" and isLead)
end

receive("SELF a2nn10nnnnnn@1nnnnnnnn", roster.party2)
receive("ASELF 10nnnnnnnnnnnn@7", roster.party2)
local peer = ns.peers["Other Pal"]
assert(peer.spells[1] and not peer.spells[2] and peer.spells[3] and peer.auras[1] and not peer.auras[2])

local before = #sent
ns.Sync.AssignPeer("Other Pal", 4, 3)
assert(#sent == before and not ns.Sync.CanControl("Other Pal"))

-- Calling AssignPeer / AssignPeerAura on self must safely no-op
ns.Sync.AssignPeer(ns.me, 4, 3)
ns.Sync.AssignPeerAura(ns.me, 1)
assert(#sent == before)

receive("FREEASSIGN YES | SYMCOUNT 0", roster.party2)
assert(ns.Sync.CanControl("Other Pal"))
receive("FREEASSIGN NO | SYMCOUNT 0", roster.party2)

before = #sent
ns.Sync.AssignOverride("Other Pal", 4, "My Name", 2)
assert(#sent == before and not peer.normal[4])
ns.Sync.AssignOverride(ns.me, 4, "Other Pal", 2)
assert(sent[#sent][1] == "NASSIGN My_Name 4 Other_Pal 2")
ns.Sync.AssignOverride(ns.me, 4, "Other Pal", nil)
assert(sent[#sent][1] == "NASSIGN My_Name 4 Other_Pal 0" and not ns.db.normal[4])

isLead = true
ns.Sync.AssignPeer("Other Pal", 4, 3)
assert(sent[#sent][1] == "ASSIGN Other Pal 4 3" and sent[#sent][2] == "PARTY" and peer.assign[4] == 3)
ns.Sync.AssignPeerAura("Other Pal", 2)
assert(sent[#sent][1] == "AASSIGN Other Pal 2" and peer.aura == 2)
ns.Sync.AssignOverride("Other Pal", 4, "My Name", 2)
assert(sent[#sent][1] == "NASSIGN Other_Pal 4 My_Name 2" and peer.normal[4]["My Name"] == 2)
ns.Sync.AssignPeer("Other Pal", 4, nil)
assert(sent[#sent - 1][1] == "NASSIGN Other_Pal 4 My_Name 0" and sent[#sent][1] == "ASSIGN Other Pal 4 0")
assert(not peer.assign[4] and not peer.normal[4])
assert(not ns.Sync.CanControl("Stranger"))

-- NASSIGN clearing last override cleans up empty sub-table
receive("NASSIGN My_Name 2 Other_Pal 1")
assert(ns.db.normal[2] and ns.db.normal[2]["Other Pal"] == 1)
receive("NASSIGN My_Name 2 Other_Pal 0")
assert(ns.db.normal[2] == nil)

-- Move Kings off the only Might caster to cover all three blessings.
ns.spells = { nil, { rank = 1 }, { rank = 1 } }
ns.db.assign = {}
ns.db.normal[1] = { Tank = 1 }
ns.db.aura = 2
ns.judges[1] = ns.me
local wisdom = { spells = { true }, assign = {}, aura = 1 }
local kings = { spells = { false, false, true }, assign = {}, normal = { { Tank = 2 } } }
ns.peers = { ["Other Pal"] = wisdom, ["Our Lead"] = kings }
before = #sent
local filled, total = ns.Sync.AutoAssign()
assert(filled == 27 and total == 27)
assert(#sent == before + 3)
assert(sent[before + 1][1]:match("^SELF .+@222222222$"))
assert(sent[before + 2][1] == "PASSIGN Other Pal@111111111")
assert(sent[before + 3][1] == "PASSIGN Our Lead@333333333")
assert(ns.db.normal[1].Tank == 1 and kings.normal[1].Tank == 2)
assert(ns.db.aura == 2 and wisdom.aura == 1 and ns.judges[1] == ns.me)
ns.Sync.AutoAssign()
assert(#sent == before + 3)

-- A locked caster's Kings already covers every class. No duplicate Kings.
isLead = false
ns.peers = { ["Our Lead"] = kings }
ns.spells[1] = { rank = 1 }
ns.Sync.AutoAssign()
assert(ns.db.assign[1] == 2 and ns.db.assign[3] == 1 and kings.assign[1] == 3)
assert(#sent == before + 4)
ns.peers = {}
assert(ns.Sync.AutoAssign() == 9)
for i = 1, #ns.CLASSES do assert(ns.db.assign[i] == 3) end

print("Sync tests passed")
