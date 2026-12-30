local _, ns = ...

-- Addon lifecycle, spell/aura tracking, event coalescing, combat gating, and
-- slash commands (/dp, /daddypower).
local ipairs = ipairs
local max = math.max
local pairs = pairs
local pcall = pcall
local select = select

local COALESCE_DELAY = 0.08
local MIN_ALARM_DELAY = 0.05
local AIM_TIMEOUT = 2
local SECRET_CLICK_TIMEOUT = 1
local MEMO_DURATION = 3600
local MAX_AURAS = ns.MAX_AURAS
local UNKNOWN_NAME = _G.UNKNOWNOBJECT or "Unknown"

-- Forever wire slots: Wisdom(1), Might(2), Kings(3), Salvation(4, unused), Light(5), Sanctuary(6).
local BLESSING_RANKS = {
    { 19742, 19850, 19852, 19853, 19854, 25290, 27142 }, -- Wisdom
    { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 27140 }, -- Might
    { 20217 }, -- Kings
    {}, -- Salvation (stacks separately on Forever)
    { 19977, 19978, 19979, 27144 }, -- Light
    { 20911, 20912, 20913, 20914, 27168 }, -- Sanctuary
}

local GREATER_RANKS = {
    { 25894, 25918, 27143 }, -- Greater Wisdom
    { 25782, 25916, 27141 }, -- Greater Might
    { 25898 }, -- Greater Kings
    {}, -- Greater Salvation
    { 25890, 27145 }, -- Greater Light
    { 25899, 27169 }, -- Greater Sanctuary
}

-- Devotion(1), Retribution(2), Concentration(3), Shadow(4), Frost(5), Fire(6).
local AURA_RANKS = {
    { 465, 10290, 643, 10291, 1032, 10292, 10293, 27149 },
    { 7294, 10298, 10299, 10300, 10301, 27150 },
    { 19746 },
    { 19876, 19895, 19896, 27151 },
    { 19888, 19897, 19898, 27152 },
    { 19891, 19899, 19900, 27153 },
}

local COMBAT_PAUSED_EVENTS = {
    "UNIT_AURA",
    "UNIT_FLAGS",
    "UNIT_CONNECTION",
    "UNIT_PHASE",
}

local ALWAYS_ON_EVENTS = {
    "PLAYER_ENTERING_WORLD",
    "EDIT_MODE_LAYOUTS_UPDATED",
    "GROUP_ROSTER_UPDATE",
    "SPELLS_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_LOGOUT",
    "CHAT_MSG_ADDON",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST",
}

local roster = ns.roster
local byName = ns.byName
local byUnit = {}
local memberPool = {}
local dirty = {}
local queue = {}
local presentScratch = {}

-- Battlegrounds and arenas hide other players' buffs from addons. There the
-- last readable buff and our own casts stand in: memo[name] = { id, expires }.
local memo = {}

local full = false
local pending = false
local spellsDirty = false
local rosterComplete = true
local grouped = false
local inPvP = false
local aurasSecret = false
local combatGated = false
local alarm = nil
local deadline = nil

local aimName, aimAt, aimClick, aimBig

local eventFrame = CreateFrame("Frame")

-- Spell scanning ------------------------------------------------------------

local function findLearnedRank(ids)
    for i = #ids, 1, -1 do
        local ok, known = pcall(C_SpellBook.IsSpellKnown, ids[i])
        if ns.sim or (ok and known) then
            local info = C_Spell.GetSpellInfo(ids[i])
            if info or not ns.sim then
                return info, i
            end
        end
    end
    return nil, nil
end

-- A spell name only resolves once the spell is in the spellbook, covering
-- Forever ranks missing from the static ID lists.
local function findLearnedGreater(ids)
    if not ids[1] then
        return nil, nil
    end
    local baseInfo = C_Spell.GetSpellInfo(ids[1])
    local known = findLearnedRank(ids)
    if not known and baseInfo and baseInfo.name then
        known = C_Spell.GetSpellInfo(baseInfo.name)
    end
    return known, baseInfo and baseInfo.name or nil
end

local function scanSpells()
    spellsDirty = false
    for i, ids in ipairs(AURA_RANKS) do
        local spell, rank = findLearnedRank(ids)
        local info = spell or C_Spell.GetSpellInfo(ids[1])
        local entry = ns.auras[i]
        if not entry then
            entry = {}
            ns.auras[i] = entry
        end
        entry.name = info and info.name or nil
        entry.icon = info and info.iconID or nil
        entry.rank = rank
    end

    for i, ids in ipairs(BLESSING_RANKS) do
        local spell, rank = findLearnedRank(ids)
        if spell then
            local greaterInfo, greaterName = findLearnedGreater(GREATER_RANKS[i])
            local entry = ns.spells[i]
            if not entry then
                entry = {}
                ns.spells[i] = entry
            end
            entry.name = spell.name
            entry.icon = spell.iconID
            entry.rank = rank
            entry.talent = 0
            entry.greater = greaterInfo and greaterInfo.name or nil
            entry.greaterIcon = greaterInfo and greaterInfo.iconID or nil
            entry.greaterBuff = greaterName
        else
            ns.spells[i] = nil
        end
    end
    ns.Wild.SpellsChanged(BLESSING_RANKS, GREATER_RANKS)
    if ns.sim then ns.WildButton.Pause() end
end

ns.ScanSpells = scanSpells

-- Roster & memo helpers -----------------------------------------------------

local function setMemo(name, id, expires)
    local entry = memo[name]
    if entry then
        entry.id = id
        entry.expires = expires
    else
        memo[name] = { id = id, expires = expires }
    end
end

local function updateInstanceFlags()
    local _, kind = IsInInstance()
    inPvP = (kind == "pvp" or kind == "arena")
    aurasSecret = C_Secrets ~= nil
        and C_Secrets.ShouldAurasBeSecret ~= nil
        and C_Secrets.ShouldAurasBeSecret() == true
end

local function acquireMember(index)
    local member = memberPool[index]
    if not member then
        member = {}
        memberPool[index] = member
    end
    return member
end

local function rebuildRoster()
    ns.Wipe(roster)
    ns.Wipe(byName)
    ns.Wipe(byUnit)
    rosterComplete = true

    if ns.sim then
        for i, fake in ipairs(ns.sim.members) do
            local overrides = ns.db.normal[fake.c]
            local specific = overrides and overrides[fake.name] or nil
            local blessingID = specific or ns.db.assign[fake.c]
            local member = acquireMember(i)
            member.unit = nil
            member.name = fake.name
            member.c = fake.c
            member.id = blessingID
            member.specific = specific
            member.spell = ns.spells[blessingID]
            member.fake = fake
            member.state = nil
            member.due = nil
            roster[i] = member
            byName[fake.name] = member
        end
        return
    end

    local isRaid = IsInRaid()
    local first = isRaid and 1 or 0
    local last = isRaid and GetNumGroupMembers() or GetNumSubgroupMembers()
    local count = 0

    for i = first, last do
        local unit
        if isRaid then
            unit = "raid" .. i
        elseif i == 0 then
            unit = "player"
        else
            unit = "party" .. i
        end
        local name = GetUnitName(unit, true)
        local _, token = UnitClass(unit)
        local classIndex = (not ns.IsSecret(token)) and ns.CLASS_ID[token] or nil
        if classIndex and not ns.IsSecret(name) and name and name ~= "" and name ~= UNKNOWN_NAME then
            count = count + 1
            local overrides = ns.db.normal[classIndex]
            local specific = overrides and overrides[name] or nil
            local blessingID = specific or ns.db.assign[classIndex]
            local member = acquireMember(count)
            member.unit = unit
            member.name = name
            member.c = classIndex
            member.id = blessingID
            member.specific = specific
            member.spell = ns.spells[blessingID]
            member.fake = nil
            member.state = nil
            member.due = nil
            roster[count] = member
            byName[name] = member
            if member.spell then
                byUnit[unit] = member
                if name == ns.me then
                    byUnit.player = member
                end
            end
        else
            rosterComplete = false
        end
    end
end

-- Aura inspection -----------------------------------------------------------

local function renewalLead(member, aura)
    local early = ns.db.early
    if early == 0 or member.unit ~= "player" or IsInGroup() then
        return early
    end
    -- Solo, only renew early when we know we cast this blessing.
    if ns.IsOwnBlessing(aura) then return early end
    return 0
end

local function evaluateAuraMatch(member, aura, now)
    local expiry = aura.expirationTime
    if ns.IsSecret(expiry) or not expiry or expiry == 0 then
        return "ok", nil
    end
    setMemo(member.name, member.id, expiry)
    local dueAt = expiry - renewalLead(member, aura)
    if dueAt > now then
        return "ok", dueAt
    end
    return "due", nil
end

local function scanUnitAurasByName(unit, spell)
    local getByName = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if not getByName then
        return nil, false
    end
    local ok, aura = pcall(getByName, unit, spell.name, "HELPFUL")
    if not ok or ns.IsSecret(aura) then
        return nil, true
    end
    if aura then
        return aura, false
    end
    if spell.greaterBuff then
        ok, aura = pcall(getByName, unit, spell.greaterBuff, "HELPFUL")
        if not ok or ns.IsSecret(aura) then
            return nil, true
        end
        if aura then
            return aura, false
        end
    end
    return false, false
end

local function scanUnitAurasByIndex(unit, spell)
    local getByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not getByIndex then
        return nil, true
    end
    local sawSecret = false
    for i = 1, MAX_AURAS do
        local ok, aura = pcall(getByIndex, unit, i, "HELPFUL")
        if not ok or ns.IsSecret(aura) then
            return nil, true
        end
        if not aura then
            break
        end
        if ns.IsSecret(aura.name) then
            sawSecret = true
        elseif aura.name == spell.name or (spell.greaterBuff and aura.name == spell.greaterBuff) then
            return aura, false
        end
    end
    return nil, sawSecret
end

local function inspectMember(member, now)
    member.missing = false
    if member.fake then
        if member.fake.state then
            return member.fake.state, nil
        end
        return (member.fake.buff == member.id) and "ok" or "due", nil
    end

    local unit = member.unit
    local spell = member.spell
    if ns.Flag(UnitIsDeadOrGhost, unit, false) then
        memo[member.name] = nil
        return "dead", nil
    end
    if not ns.Flag(UnitIsConnected, unit, true) or not ns.Flag(UnitIsVisible, unit, true) then
        return "away", nil
    end

    local hidden = (member.name ~= ns.me and inPvP) or aurasSecret
    local matchedAura = nil

    if not hidden then
        local direct, secretErr = scanUnitAurasByName(unit, spell)
        if secretErr then
            hidden = true
        elseif direct then
            matchedAura = direct
        elseif direct == nil then
            matchedAura, secretErr = scanUnitAurasByIndex(unit, spell)
            if secretErr then
                hidden = true
            end
        end
    else
        local aura, secretErr = scanUnitAurasByIndex(unit, spell)
        if aura then
            matchedAura = aura
        elseif secretErr then
            hidden = true
        end
    end

    if matchedAura then
        return evaluateAuraMatch(member, matchedAura, now)
    end

    local last = memo[member.name]
    if hidden and last and last.id == member.id then
        local dueAt = last.expires - ns.db.early
        if dueAt > now then
            return "ok", dueAt
        end
    end
    -- Hidden with nothing remembered counts as missing so the card stays useful in BGs.
    if not hidden then
        member.missing = true
        memo[member.name] = nil
    end
    return "due", nil
end

-- Cast tracking (PvP / secret aura fallback) --------------------------------

function ns.Aim(name, click, isGreater)
    aimName = name
    aimAt = GetTime()
    aimClick = click
    aimBig = isGreater
end

local function matchBlessingSpell(spellID)
    if ns.IsSecret(spellID) then
        return nil, false
    end
    local info = C_Spell and C_Spell.GetSpellInfo(spellID)
    if not info then
        return nil, false
    end
    for i, spell in pairs(ns.spells) do
        if info.name == spell.name then
            return i, false
        end
        if spell.greaterBuff and info.name == spell.greaterBuff then
            return i, true
        end
    end
    return nil, false
end

local function onSpellCastSent(target, spellID)
    if ns.IsSecret(target) or not byName[target] then
        return
    end
    -- Ignore non-blessing casts (heals, cleanses) so they never clobber aim.
    if not ns.IsSecret(spellID) and not matchBlessingSpell(spellID) then
        return
    end
    ns.Aim(target, false, false)
end

local function onSpellCastSucceeded(spellID)
    local now = GetTime()
    if not aimName or (now - aimAt) > AIM_TIMEOUT then
        return
    end
    local target = byName[aimName]
    if not target then
        return
    end

    local blessingID, isGreater = matchBlessingSpell(spellID)
    -- If the client hid which spell landed right after a card click, trust the click.
    if not blessingID and ns.IsSecret(spellID) and aimClick and (now - aimAt) <= SECRET_CLICK_TIMEOUT then
        blessingID = target.id
        isGreater = aimBig
    end
    if not blessingID then
        return
    end

    aimName = nil
    local expires = now + MEMO_DURATION
    for i = 1, #roster do
        local member = roster[i]
        local classCover = isGreater
            and member.c == target.c
            and ns.Flag(UnitIsVisible, member.unit, false)
            and not ns.Flag(UnitIsDeadOrGhost, member.unit, false)
        if member == target or classCover then
            setMemo(member.name, blessingID, expires)
            dirty[member] = true
        end
    end
    ns.Schedule()
end

-- Coalesced refresh & expiry alarm ------------------------------------------

local function onAlarm()
    alarm = nil
    deadline = nil
    ns.Schedule()
end

local function pruneDepartedPeers()
    if not rosterComplete then
        return
    end
    ns.Wipe(presentScratch)
    for i = 1, #roster do
        presentScratch[roster[i].name] = true
    end
    for name in pairs(ns.peers) do
        if not presentScratch[name] then
            ns.peers[name] = nil
        end
    end
    for i = 1, 3 do
        if ns.judges[i] and not presentScratch[ns.judges[i]] then
            ns.judges[i] = nil
        end
    end
end

local function refresh()
    pending = false
    if InCombatLockdown() then
        return
    end
    updateInstanceFlags()
    if full then
        rebuildRoster()
        pruneDepartedPeers()
    end

    ns.Wipe(queue)
    local now = GetTime()
    local nextDue = ns.WildButton.Render(now, full, inPvP or aurasSecret)
    local tracked = 0

    for i = 1, #roster do
        local member = roster[i]
        if member.spell then
            tracked = tracked + 1
            if full or dirty[member] or (member.due and member.due <= now) then
                local ok, state, dueAt = pcall(inspectMember, member, now)
                member.state = ok and state or "unknown"
                member.due = dueAt
            end
            if member.state == "due" then
                queue[#queue + 1] = member
            end
            if member.due and (not nextDue or member.due < nextDue) then
                nextDue = member.due
            end
        end
    end

    ns.Wipe(dirty)
    full = false

    if deadline ~= nextDue then
        if alarm then
            alarm:Cancel()
        end
        deadline = nextDue
        alarm = nil
        if nextDue then
            alarm = C_Timer.NewTimer(max(MIN_ALARM_DELAY, nextDue - now), onAlarm)
        end
    end

    ns.PlanWindow.FlushPendingOpen()
    ns.Card.Render(queue, tracked)
    ns.PlanWindow.Render(roster)
    ns.BlessingFrames.Render(byUnit)
end

function ns.Schedule()
    if pending or InCombatLockdown() then
        return
    end
    pending = true
    C_Timer.After(COALESCE_DELAY, refresh)
end

function ns.Refresh()
    full = true
    ns.Schedule()
end

-- Combat event gating & group lifecycle -------------------------------------

local function registerUnitTrackingEvents()
    for i = 1, #COMBAT_PAUSED_EVENTS do
        eventFrame:RegisterEvent(COMBAT_PAUSED_EVENTS[i])
    end
    eventFrame:RegisterEvent("UNIT_HEALTH")
    combatGated = false
end

local function pauseCombatUnitEvents()
    if combatGated then
        return
    end
    for i = 1, #COMBAT_PAUSED_EVENTS do
        eventFrame:UnregisterEvent(COMBAT_PAUSED_EVENTS[i])
    end
    -- In PvE raids auras are readable after combat, so UNIT_HEALTH isn't needed in combat.
    if not (inPvP or aurasSecret) then
        eventFrame:UnregisterEvent("UNIT_HEALTH")
    end
    combatGated = true
end

local function onGroupChanged()
    local inGroup = IsInGroup()
    if inGroup then
        ns.Sim.Stop()
    end
    if inGroup and not grouped then
        ns.Sync.Request()
        ns.Sync.Broadcast()
    elseif not inGroup and grouped then
        ns.Wipe(ns.peers)
        ns.Judgements.Clear()
        ns.Sync.ClearSession()
        ns.Wipe(memo)
    end
    grouped = inGroup
end

-- Slash commands ------------------------------------------------------------

local function handleSlash(msg)
    local cmd = ns.Trim(msg):lower()
    if cmd == "settings" then
        ns.Settings.Open()
    elseif cmd == "sim" then
        if ns.sim then
            ns.Sim.Stop()
        else
            ns.Sim.Start()
            if ns.sim and not ns.PlanWindow.IsShown() then
                ns.PlanWindow.Toggle()
            end
        end
    elseif cmd == "sync" then
        ns.Sync.Request()
        ns.Sync.Broadcast()
    elseif cmd == "move" or cmd == "unlock" then
        ns.Mover.Toggle()
    elseif cmd == "reset" then
        ns.Mover.ResetAll()
    else
        ns.PlanWindow.Toggle()
    end
end

-- Event handlers ------------------------------------------------------------

local function onUnitStateEvent(event, unit)
    if ns.IsSecret(unit) then
        return
    end
    local member = byUnit[unit]
    if not member then
        return
    end
    if InCombatLockdown() then
        -- In PvP/secret-aura instances a combat death invalidates memoized buffs.
        if event == "UNIT_HEALTH"
            and (inPvP or aurasSecret)
            and memo[member.name]
            and ns.Flag(UnitIsDeadOrGhost, unit, false)
        then
            memo[member.name] = nil
        end
        return
    end
    if event == "UNIT_HEALTH" then
        local isDead = UnitIsDeadOrGhost(unit)
        if ns.IsSecret(isDead) or (isDead and true or false) == (member.state == "dead") then
            return
        end
    end
    dirty[member] = true
    ns.Schedule()
end

local function registerPlayerCastEvent(event)
    if eventFrame.RegisterUnitEvent then
        eventFrame:RegisterUnitEvent(event, "player")
    else
        eventFrame:RegisterEvent(event)
    end
end

local function onPlayerLogin(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local _, class = UnitClass("player")
    if ns.IsSecret(class) or class ~= "PALADIN" then return end
    -- A reload during a fight cannot create secure buttons or place movers.
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("PallyPower") then
        ns.Print("Paused. Disable PallyPower locally and reload to avoid sending two sets of assignments.")
        return
    end
    if not DaddyPowerDB then
        ns.Print("Open /dp to choose your blessings or wait for raid assignments.")
    end

    DaddyPowerDB = DaddyPowerDB or {}
    ns.db = DaddyPowerDB
    ns.db.assign = ns.db.assign or {}
    ns.db.normal = ns.db.normal or {}
    for key, value in pairs(ns.DEFAULTS) do
        if ns.db[key] == nil then
            ns.db[key] = value
        end
    end
    if ns.db.minimap == nil then
        ns.db.minimap = { hide = false }
    end

    ns.me = GetUnitName("player", true) or UnitName("player")
    updateInstanceFlags()
    scanSpells()
    if ns.db.aura and not ns.auras[ns.db.aura] then
        ns.db.aura = nil -- Sanctity Aura is not in Forever
    end

    ns.Theme.Load()
    ns.Card.Init()
    ns.Sync.Init()
    ns.Minimap.Init()
    ns.Settings.Init()

    for i = 1, #ALWAYS_ON_EVENTS do
        self:RegisterEvent(ALWAYS_ON_EVENTS[i])
    end
    registerUnitTrackingEvents()
    registerPlayerCastEvent("UNIT_SPELLCAST_SENT")
    registerPlayerCastEvent("UNIT_SPELLCAST_SUCCEEDED")

    SLASH_DADDYPOWER1 = "/dp"
    SLASH_DADDYPOWER2 = "/daddypower"
    SlashCmdList.DADDYPOWER = handleSlash

    onGroupChanged()
    ns.Refresh()
end

local handlers = {
    EDIT_MODE_LAYOUTS_UPDATED = ns.Schedule,
    PLAYER_LOGIN = function(self)
        onPlayerLogin(self)
    end,
    PLAYER_LOGOUT = function()
        ns.Sim.Stop(true) -- restore real plan before SavedVariables write
    end,
    CHAT_MSG_ADDON = function(_, ...)
        ns.Sync.Receive(...)
    end,
    UNIT_SPELLCAST_SENT = function(_, unit, target, _, spellID)
        if unit == "player" and not ns.sim then
            onSpellCastSent(target, spellID)
        end
    end,
    UNIT_SPELLCAST_SUCCEEDED = function(_, unit, _, spellID)
        if not ns.IsSecret(unit) and unit == "player" and not ns.sim then
            onSpellCastSucceeded(spellID)
        end
    end,
    UNIT_AURA = function(_, unit)
        onUnitStateEvent("UNIT_AURA", unit)
    end,
    UNIT_FLAGS = function(_, unit)
        onUnitStateEvent("UNIT_FLAGS", unit)
    end,
    UNIT_CONNECTION = function(_, unit)
        onUnitStateEvent("UNIT_CONNECTION", unit)
    end,
    UNIT_HEALTH = function(_, unit)
        onUnitStateEvent("UNIT_HEALTH", unit)
    end,
    UNIT_PHASE = function(_, unit)
        onUnitStateEvent("UNIT_PHASE", unit)
    end,
    GROUP_ROSTER_UPDATE = function()
        ns.me = GetUnitName("player", true) or ns.me
        onGroupChanged()
        ns.Refresh()
    end,
    PLAYER_ENTERING_WORLD = function()
        ns.me = GetUnitName("player", true) or ns.me
        updateInstanceFlags()
        onGroupChanged()
        ns.Refresh()
    end,
    SPELLS_CHANGED = function()
        if InCombatLockdown() then
            spellsDirty = true
            return
        end
        scanSpells()
        ns.Refresh()
    end,
    PLAYER_REGEN_DISABLED = function()
        ns.WildButton.Pause()
        ns.BlessingFrames.Hide()
        pauseCombatUnitEvents()
        ns.Mover.OnCombatStart()
    end,
    PLAYER_REGEN_ENABLED = function(self)
        if not ns.db then
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            return onPlayerLogin(self)
        end
        ns.W.StopDrag()
        ns.Daylight.AfterCombat()
        registerUnitTrackingEvents()
        if spellsDirty then
            scanSpells()
        end
        ns.Refresh()
        ns.Settings.FlushPendingOpen()
    end,
    PLAYER_ALIVE = function()
        ns.Refresh()
    end,
    PLAYER_UNGHOST = function()
        ns.Refresh()
    end,
}

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    local handler = handlers[event]
    if handler then
        handler(self, ...)
    end
end)
