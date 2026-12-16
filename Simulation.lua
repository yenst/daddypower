local _, D = ...

-- A pretend 40-player raid for trying out assignments alone. Your real plan is
-- set aside while it runs, nothing is sent, and no spell is ever cast.
local first = {"Alden","Brisa","Corin","Delwyn","Edda","Farrow","Gethin","Hesta","Ivo","Jorun","Kestrel","Lorna","Maddox"}
local last = {"Ashdown","Brightwell","Coldbrook"}
-- Paladins come first and are the ones you can assign.
local counts = {{5,5},{1,8},{2,4},{3,6},{4,3},{6,4},{7,4},{8,3},{9,2}}
local paladins = {
    {assign={2,2,[6]=2}, aura=1},
    {assign={[3]=1,[4]=1,[7]=1,[8]=1}, aura=3},
    {assign={}, spells={true,true,false}}, -- has not learned Kings
    {assign={}},
    {assign={}, auras={true,true,true,false,false,false}},
}

local faces = {"Male-Human","Female-Human","Male-Dwarf","Female-Dwarf","Male-Scourge"}

local function raid()
    local list, peers, portraits = {{name=D.me, c=5}}, {}, {}
    local made = {}
    for _, entry in ipairs(counts) do
        for _ = 1, entry[2] do
            local i = #made
            made[i+1] = {name=first[i % #first + 1].." "..last[math.floor(i / #first) + 1], c=entry[1]}
        end
    end
    for i, p in ipairs(paladins) do
        local assign = {}
        for class, id in pairs(p.assign) do assign[class] = id end
        portraits[made[i].name] = "Interface\\CharacterFrame\\TemporaryPortrait-"..faces[i]
        peers[made[i].name] = {assign=assign, normal={}, aura=p.aura, spells=p.spells, auras=p.auras}
    end
    -- Mix the classes so the queue looks like a raid instead of a sorted list.
    for i = 0, #made - 1 do list[#list+1] = made[i * 17 % #made + 1] end
    list[12].state, list[27].state = "dead", "away"
    return list, peers, portraits
end

local function say(text)
    print(D.TAG..text)
end

function D.StartSim()
    if D.sim then return end
    if IsInGroup() then return say("Leave your group to start the simulation.") end
    if InCombatLockdown() then return say("The simulation can start after combat.") end
    local db, assign = D.db, {}
    for class, id in pairs(db.assign) do assign[class] = id end
    local sim = {assign=db.assign, normal=db.normal, aura=db.aura, peers=D.peers, judges=D.judges}
    sim.members, D.peers, sim.portraits = raid()
    db.assign, db.normal, D.judges = assign, {}, {}
    D.sim = sim
    D.ScanSpells()
    D.Refresh()
    say("Simulation on: 40 players, you lead. /dp sim ends it and restores your real assignments.")
end

function D.StopSim()
    local sim = D.sim
    if not sim then return end
    D.sim = nil
    D.db.assign, D.db.normal, D.db.aura = sim.assign, sim.normal, sim.aura
    D.peers, D.judges = sim.peers, sim.judges
    D.ScanSpells()
    D.Refresh()
    say("Simulation off. Your real assignments are back.")
end

-- Stands in for the cast: one player, or the whole class with a Greater Blessing.
function D.SimCast(name, big)
    local target
    for _, m in ipairs(D.sim.members) do
        if m.name == name then target = m break end
    end
    if not target then return end
    local overrides = D.db.normal[target.c]
    local id = overrides and overrides[name] or D.db.assign[target.c]
    for _, m in ipairs(D.sim.members) do
        if m == target or big and m.c == target.c and not m.state then m.buff = id end
    end
    D.Refresh()
end
