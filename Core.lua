local _, D = ...
D.classes = {"WARRIOR","ROGUE","PRIEST","DRUID","PALADIN","HUNTER","MAGE","WARLOCK","SHAMAN"}
D.labels = {"Wisdom","Might","Kings","Salvation","Light","Sanctuary","Sacrifice"}
D.spells = {}
local classID = {}
for i, token in ipairs(D.classes) do classID[token] = i end

-- Forever wire slots. Salvation stacks separately and Sacrifice is temporary.
local ranks = {
    {19742,19850,19852,19853,19854,25290,27142},
    {19740,19834,19835,19836,19837,19838,25291,27140},
    {20217}, {}, {19977,19978,19979,27144}, {20911,20912,20913,20914,27168},
}
local greater = {{25894,25918,27143},{25782,25916,27141},{25898},{},{25890,27145},{25899,27169}}
local function learned(ids)
    for i = #ids, 1, -1 do
        local ok, known = pcall(C_SpellBook.IsSpellKnown, ids[i])
        if D.sim or ok and known then
            local info = C_Spell.GetSpellInfo(ids[i])
            if info or not D.sim then return info, i end -- the simulation knows every spell
        end
    end
end

D.auras = {}
local auraRanks = {
    {465,10290,643,10291,1032,10292,10293,27149},
    {7294,10298,10299,10300,10301,27150}, {19746},
    {19876,19895,19896,27151}, {19888,19897,19898,27152},
    {19891,19899,19900,27153},
}
-- A spell name only resolves once the spell is in the spellbook, which covers
-- Forever ranks missing from the ID lists.
local function learnedGreater(ids)
    if not ids[1] then return end
    local info = C_Spell.GetSpellInfo(ids[1])
    local known = learned(ids) or info and info.name and C_Spell.GetSpellInfo(info.name)
    return known, info and info.name
end
local function scanSpells()
    for i, ids in ipairs(auraRanks) do
        local spell, rank = learned(ids)
        local info = spell or C_Spell.GetSpellInfo(ids[1])
        D.auras[i] = {name=info and info.name, icon=info and info.iconID, rank=rank}
    end
    for i, ids in ipairs(ranks) do
        local spell, rank = learned(ids)
        local big, bigName = learnedGreater(greater[i])
        D.spells[i] = spell and {name=spell.name, icon=spell.iconID, rank=rank, talent=0,
            greater=big and big.name, greaterIcon=big and big.iconID, greaterBuff=bigName} or nil
    end
end

D.ScanSpells = scanSpells

local roster, byUnit, dirty, queue = {}, {}, {}, {}
local full, pending, alarm, deadline, grouped
local secret = issecretvalue or function() return false end

local function rebuild()
    wipe(roster)
    wipe(byUnit)
    if D.sim then
        for i, fake in ipairs(D.sim.members) do
            local overrides = D.db.normal[fake.c]
            local specific = overrides and overrides[fake.name]
            local id = specific or D.db.assign[fake.c]
            roster[i] = {name=fake.name, c=fake.c, id=id, specific=specific, spell=D.spells[id], fake=fake}
        end
        return
    end
    local raid = IsInRaid()
    for i = raid and 1 or 0, (raid and GetNumGroupMembers() or GetNumSubgroupMembers()) do
        local unit = raid and "raid"..i or i == 0 and "player" or "party"..i
        local name = GetUnitName(unit, true)
        local _, token = UnitClass(unit)
        local c = not secret(token) and classID[token]
        if c and not secret(name) and name then
            local overrides = D.db.normal[c]
            local specific = overrides and overrides[name]
            local id = specific or D.db.assign[c]
            local m = {unit=unit, name=name, c=c, id=id, specific=specific, spell=D.spells[id]}
            roster[#roster+1] = m
            if m.spell then
                byUnit[unit] = m
                if name == D.me then byUnit.player = m end
            end
        end
    end
end

-- Unit checks can fail or return hidden values. Fall back instead of testing one.
function D.Flag(check, unit, default)
    local ok, value = pcall(check, unit)
    if not ok or secret(value) then return default end
    return value and true or false
end

-- Battlegrounds and arenas hide other players' buffs from addons. There the
-- last readable buff and our own casts stand in: memo[name] = {id, expires}.
local memo, LENGTH = {}, 3600
local function pvp()
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end

local function inspect(m)
    if m.fake then return m.fake.state or m.fake.buff == m.id and "ok" or "due" end
    local u, spell, now = m.unit, m.spell, GetTime()
    if D.Flag(UnitIsDeadOrGhost, u, false) then
        memo[m.name] = nil
        return "dead"
    end
    if not D.Flag(UnitIsConnected, u, true) or not D.Flag(UnitIsVisible, u, true) then return "away" end
    local hidden = m.name ~= D.me and pvp()
        or C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() == true
    for i = 1, 255 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, u, i, "HELPFUL")
        if not ok or secret(a) then hidden = true break end
        if not a then break end
        if secret(a.name) then
            hidden = true
        elseif a.name == spell.name or (spell.greaterBuff and a.name == spell.greaterBuff) then
            local expiry = a.expirationTime
            if secret(expiry) or not expiry or expiry == 0 then return "ok" end
            memo[m.name] = {id=m.id, expires=expiry}
            local due = expiry - D.db.early
            if due > now then return "ok", due end
            return "due"
        end
    end
    local last = memo[m.name]
    if hidden and last and last.id == m.id then
        local due = last.expires - D.db.early
        if due > now then return "ok", due end
    end
    -- Hidden and nothing remembered still counts as missing: better to ask
    -- once too often than to show nothing for the whole battleground.
    if not hidden then memo[m.name] = nil end
    return "due"
end

-- Who the next blessing is for, from the card click or the cast itself.
local aim
function D.Aim(name, click, big)
    aim = {name=name, at=GetTime(), click=click, big=big}
end

local function aimed(target, spellID)
    if secret(target) or secret(spellID) then return end
    for _, m in ipairs(roster) do
        if m.name == target then return D.Aim(target) end
    end
end

local function landed(spellID)
    if not aim or GetTime() - aim.at > 2 then return end
    local target
    for _, m in ipairs(roster) do
        if m.name == aim.name then target = m break end
    end
    if not target then return end
    local id, big
    if not secret(spellID) then
        local info = C_Spell.GetSpellInfo(spellID)
        for i, spell in pairs(D.spells) do
            if info and (info.name == spell.name or info.name == spell.greaterBuff) then
                id, big = i, info.name == spell.greaterBuff
            end
        end
    end
    -- The client can hide which spell it was. Right after a card click, trust the click.
    if secret(spellID) and aim.click and GetTime() - aim.at <= 1 then
        id, big = target.id, aim.big
    end
    if not id then return end
    aim = nil
    for _, m in ipairs(roster) do
        if m == target or big and m.c == target.c and D.Flag(UnitIsVisible, m.unit, false)
            and not D.Flag(UnitIsDeadOrGhost, m.unit, false) then
            memo[m.name] = {id=id, expires=GetTime() + LENGTH}
            dirty[m] = true
        end
    end
    D.Schedule()
end

local function refresh()
    pending = false
    if InCombatLockdown() then return end
    if full then
        rebuild()
        local present = {}
        for _, m in ipairs(roster) do present[m.name] = true end
        for name in pairs(D.peers) do
            if not present[name] then D.peers[name] = nil end
        end
        for i=1,3 do
            if not present[D.judges[i]] then D.judges[i]=nil end
        end
    end
    wipe(queue)
    local nextDue, now, tracked = nil, GetTime(), 0
    for _, m in ipairs(roster) do
        if m.spell then
            tracked = tracked + 1
            if full or dirty[m] or (m.due and m.due <= now) then
                local ok, state, due = pcall(inspect, m)
                m.state, m.due = ok and state or "unknown", due
            end
            if m.state == "due" then queue[#queue+1] = m end
            if m.due and (not nextDue or m.due < nextDue) then nextDue = m.due end
        end
    end
    wipe(dirty)
    full = false
    if deadline ~= nextDue then
        if alarm then alarm:Cancel() end
        deadline, alarm = nextDue, nil
        if nextDue then
            alarm = C_Timer.NewTimer(math.max(.05, nextDue-now), function()
                alarm, deadline = nil, nil
                D.Schedule()
            end)
        end
    end
    D.Render(queue, roster, tracked)
end

function D.Schedule()
    if pending or InCombatLockdown() then return end
    pending = true
    C_Timer.After(.08, refresh)
end

function D.Refresh()
    full = true
    D.Schedule()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
local function groupChanged()
    local inGroup = IsInGroup()
    if inGroup then D.StopSim() end
    if inGroup and not grouped then
        D.Request()
        D.Broadcast()
    elseif not inGroup and grouped then
        wipe(D.peers)
    end
    grouped = inGroup
end

frame:SetScript("OnEvent", function(self, event, unit, ...)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent(event)
        if select(2, UnitClass("player")) ~= "PALADIN" then return end
        if C_AddOns and C_AddOns.IsAddOnLoaded("PallyPower") then
            print(D.TAG.."Paused. Disable PallyPower locally and reload to avoid sending two sets of assignments.")
            return
        end
        if not DaddyPowerDB then
            print(D.TAG.."Open /dp to choose your blessings or wait for raid assignments.")
        end
        DaddyPowerDB = DaddyPowerDB or {}
        D.db = DaddyPowerDB
        for key, value in pairs({assign={},normal={},locked=false,scale=1,minimap=true,
            free=false,solo=true,early=0}) do
            if D.db[key] == nil then D.db[key] = value end
        end
        D.me = GetUnitName("player",true) or UnitName("player")
        scanSpells()
        if not D.auras[D.db.aura] then D.db.aura = nil end -- Sanctity Aura is not in Forever
        D.Theme.Load()
        D.SyncInit()
        D.SettingsInit()
        for _, name in ipairs({"PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","SPELLS_CHANGED",
            "PLAYER_REGEN_ENABLED","PLAYER_LOGOUT","CHAT_MSG_ADDON","UNIT_AURA","UNIT_FLAGS","UNIT_CONNECTION",
            "UNIT_HEALTH","UNIT_SPELLCAST_SENT","UNIT_SPELLCAST_SUCCEEDED","PLAYER_ALIVE","PLAYER_UNGHOST","UNIT_PHASE"}) do self:RegisterEvent(name) end
        SLASH_DADDYPOWER1, SLASH_DADDYPOWER2 = "/dp", "/daddypower"
        SlashCmdList.DADDYPOWER = function(msg)
            if msg == "settings" then D.OpenSettings()
            elseif msg == "sim" then
                if D.sim then D.StopSim() else
                    D.StartSim()
                    if D.sim and not D.OverviewShown() then D.ToggleOverview() end
                end
            elseif msg == "sync" then D.Request() D.Broadcast()
            else D.ToggleOverview() end
        end
        groupChanged()
    elseif event == "PLAYER_LOGOUT" then
        return D.StopSim() -- before saved variables are written
    elseif event == "CHAT_MSG_ADDON" then
        return D.Receive(unit, ...)
    elseif event == "UNIT_SPELLCAST_SENT" then
        local target, _, spellID = ...
        if unit == "player" and not D.sim then aimed(target, spellID) end
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not secret(unit) and unit == "player" and not D.sim then landed((select(2, ...))) end
        return
    elseif event:sub(1,5) == "UNIT_" then
        if secret(unit) then return end
        local m = byUnit[unit]
        if not m then return end
        if InCombatLockdown() then
            -- A death we cannot read back later still costs the blessing.
            if event == "UNIT_HEALTH" and memo[m.name] and D.Flag(UnitIsDeadOrGhost, unit, false) then
                memo[m.name] = nil
            end
            return
        end
        if event == "UNIT_HEALTH" then
            local dead = UnitIsDeadOrGhost(unit)
            if secret(dead) or dead == (m.state == "dead") then return end
        end
        dirty[m] = true
        return D.Schedule()
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        D.me = GetUnitName("player",true) or D.me
        groupChanged()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_REGEN_ENABLED" then
        if not InCombatLockdown() then scanSpells() end
    end
    D.Refresh()
end)
