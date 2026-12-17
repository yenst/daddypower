local _, ns = ...

-- Solo 40-player raid sandbox for practicing assignments. Your real plan is
-- preserved while active, nothing is sent over chat, and no spell is cast.
local Sim = {}
ns.Sim = Sim

local CLASS_ID = ns.CLASS_ID
local floor = math.floor
local ipairs = ipairs
local pairs = pairs

local FIRST_NAMES = {
    "Alden", "Brisa", "Corin", "Delwyn", "Edda", "Farrow", "Gethin",
    "Hesta", "Ivo", "Jorun", "Kestrel", "Lorna", "Maddox",
}
local LAST_NAMES = { "Ashdown", "Brightwell", "Coldbrook" }

-- Paladins come first so the five peer profiles attach to them directly.
local CLASS_COUNTS = {
    { CLASS_ID.PALADIN, 5 },
    { CLASS_ID.WARRIOR, 8 },
    { CLASS_ID.ROGUE, 4 },
    { CLASS_ID.PRIEST, 6 },
    { CLASS_ID.DRUID, 3 },
    { CLASS_ID.HUNTER, 4 },
    { CLASS_ID.MAGE, 4 },
    { CLASS_ID.WARLOCK, 3 },
    { CLASS_ID.SHAMAN, 2 },
}

local PEER_PROFILES = {
    { assign = { [CLASS_ID.WARRIOR] = 2, [CLASS_ID.ROGUE] = 2, [CLASS_ID.HUNTER] = 2 }, aura = 1 },
    { assign = { [CLASS_ID.PRIEST] = 1, [CLASS_ID.DRUID] = 1, [CLASS_ID.MAGE] = 1, [CLASS_ID.WARLOCK] = 1 }, aura = 3 },
    { assign = {}, spells = { true, true, false } }, -- has not learned Kings
    { assign = {} },
    { assign = {}, auras = { true, true, true, false, false, false } },
}

local PORTRAIT_FACES = {
    "Male-Human",
    "Female-Human",
    "Male-Dwarf",
    "Female-Dwarf",
    "Male-Scourge",
}

local DEAD_SAMPLE_INDEX = 12
local AWAY_SAMPLE_INDEX = 27
local SHUFFLE_STRIDE = 17 -- coprime with 39 so every simulated member appears once

local function buildSimulatedRaid()
    local members = { { name = ns.me, c = CLASS_ID.PALADIN } }
    local peers = {}
    local portraits = {}
    local generated = {}

    for _, entry in ipairs(CLASS_COUNTS) do
        local classIndex, count = entry[1], entry[2]
        for _ = 1, count do
            local idx = #generated
            local firstName = FIRST_NAMES[(idx % #FIRST_NAMES) + 1]
            local lastName = LAST_NAMES[floor(idx / #FIRST_NAMES) + 1]
            generated[idx + 1] = {
                name = firstName .. " " .. lastName,
                c = classIndex,
            }
        end
    end

    for i, profile in ipairs(PEER_PROFILES) do
        local assign = {}
        for classIndex, blessingID in pairs(profile.assign) do
            assign[classIndex] = blessingID
        end
        local peerName = generated[i].name
        portraits[peerName] = "Interface\\CharacterFrame\\TemporaryPortrait-" .. PORTRAIT_FACES[i]
        peers[peerName] = {
            assign = assign,
            normal = {},
            aura = profile.aura,
            spells = profile.spells or { true, true, true },
            auras = profile.auras,
        }
    end

    -- Mix the classes so the queue looks like a live raid rather than sorted blocks.
    for i = 0, #generated - 1 do
        members[#members + 1] = generated[(i * SHUFFLE_STRIDE) % #generated + 1]
    end
    members[DEAD_SAMPLE_INDEX].state = "dead"
    members[AWAY_SAMPLE_INDEX].state = "away"
    return members, peers, portraits
end

-- Public API ----------------------------------------------------------------

function Sim.Start()
    if ns.sim then
        return
    end
    if IsInGroup() then
        ns.Print("Leave your group to start the simulation.")
        return
    end
    if InCombatLockdown() then
        ns.Print("The simulation can start after combat.")
        return
    end

    local db = ns.db
    local assignCopy = {}
    for classIndex, blessingID in pairs(db.assign) do
        assignCopy[classIndex] = blessingID
    end

    local saved = {
        assign = db.assign,
        normal = db.normal,
        aura = db.aura,
        peers = ns.peers,
        judges = ns.judges,
    }
    saved.members, ns.peers, saved.portraits = buildSimulatedRaid()
    db.assign = assignCopy
    db.normal = {}
    ns.judges = {}
    ns.sim = saved

    ns.ScanSpells()
    ns.Refresh()
    ns.Print("Simulation on: 40 players, you lead. /dp sim ends it and restores your real assignments.")
end

function Sim.Stop(silent)
    local saved = ns.sim
    if not saved then
        return
    end
    ns.sim = nil
    ns.db.assign = saved.assign
    ns.db.normal = saved.normal
    ns.db.aura = saved.aura
    ns.peers = saved.peers
    ns.judges = saved.judges
    if silent then
        return
    end
    ns.ScanSpells()
    ns.Refresh()
    ns.Print("Simulation off. Your real assignments are back.")
end

-- Stands in for a real cast: marks one player, or the whole class for a Greater Blessing.
function Sim.Cast(name, isGreater)
    if not ns.sim then
        return
    end
    local target
    for _, member in ipairs(ns.sim.members) do
        if member.name == name then
            target = member
            break
        end
    end
    if not target then
        return
    end

    local overrides = ns.db.normal[target.c]
    local blessingID = (overrides and overrides[name]) or ns.db.assign[target.c]
    for _, member in ipairs(ns.sim.members) do
        if member == target or (isGreater and member.c == target.c and not member.state) then
            member.buff = blessingID
        end
    end
    ns.Refresh()
end
