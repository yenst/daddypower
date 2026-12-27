local _, ns = ...

-- Single-target blessings for a friendly player outside the roster. Nothing
-- here changes the plan or remembers a stranger as a group member.
local Wild = {}
ns.Wild = Wild
local ipairs = ipairs
local pcall = pcall
local type = type
local WISDOM, MIGHT, KINGS = 1, 2, 3
local MELEE = { KINGS, MIGHT }
local CASTER = { KINGS, WISDOM }
local HYBRID = { KINGS, WISDOM, MIGHT }
local PRIORITY = {
    WARRIOR = MELEE, ROGUE = MELEE, HUNTER = { KINGS, MIGHT, WISDOM },
    PRIEST = CASTER, MAGE = CASTER, WARLOCK = CASTER,
    DRUID = HYBRID, PALADIN = HYBRID, SHAMAN = HYBRID,
}

-- Minimum recipient levels in Core's ascending rank order (PallyPower
-- Forever NormalBuffs). Never assume learning one rank implies the others.
local MIN_LEVEL = {
    [WISDOM] = { 4, 14, 24, 34, 44, 50, 55 },
    [MIGHT] = { 1, 4, 12, 22, 32, 42, 50, 60 },
    [KINGS] = { 10 },
}
local TEMPORARY = {
    { 1022, 5599, 10278 }, -- Protection
    { 1044 }, -- Freedom
    { 6940, 20729, 27147, 27148 }, -- Sacrifice
}
local UNKNOWN_NAME = _G.UNKNOWNOBJECT or "Unknown"
local normalRanks, greaterRanks
local spellbookDirty = true
local byAura, learned, covered = {}, {}, {}

-- Spellbook ----------------------------------------------------------------

function Wild.SpellsChanged(normal, greater)
    normalRanks, greaterRanks = normal, greater
    spellbookDirty = true
end

-- Localized names also catch ranks missing from our static lists.
local function indexName(id, spellID)
    local info = C_Spell.GetSpellInfo(spellID)
    if not ns.IsSecret(info) and info and not ns.IsSecret(info.name) and info.name then
        byAura[info.name] = id
    end
end

local function indexAuras(id, ids)
    if not ids[1] then return end
    indexName(id, ids[1])
    for _, spellID in ipairs(ids) do byAura[spellID] = id end
end

local function indexRanks(id, ids)
    local spell = ns.spells[id]
    if not spell or not MIN_LEVEL[id] then return end
    if ns.IsSecret(spell.name) or ns.IsSecret(spell.icon) or not spell.name then return end
    for rank = 1, spell.rank do
        local spellID = ids[rank]
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and not ns.IsSecret(known) and known then
            local label = spell.name
            if id ~= KINGS then label = label .. " (Rank " .. rank .. ")" end
            learned[spellID] = { spellID = spellID, label = label, icon = spell.icon }
        end
    end
end

local function scanSpells()
    ns.Wipe(byAura)
    ns.Wipe(learned)
    for id, ids in ipairs(normalRanks) do
        indexAuras(id, ids)
        indexAuras(id, greaterRanks[id])
        indexRanks(id, ids)
    end
    for _, ids in ipairs(TEMPORARY) do
        indexAuras("temporary", ids)
    end
    spellbookDirty = false
end

local function chooseRank(id, level)
    if covered[id] then return end
    local ids, levels = normalRanks[id], MIN_LEVEL[id]
    for rank = #ids, 1, -1 do
        local candidate = learned[ids[rank]]
        if candidate and levels[rank] and level >= levels[rank] then
            return candidate
        end
    end
end

-- Target inspection --------------------------------------------------------

local function eligible()
    return ns.Flag(UnitIsPlayer, "target", false)
        and ns.Flag(UnitCanAssist, "player", false, "target")
        and not ns.Flag(UnitIsUnit, "player", true, "target")
        and not ns.Flag(UnitInParty, "target", true)
        and not ns.Flag(UnitInRaid, "target", true)
        and ns.Flag(UnitIsConnected, "target", false)
        and ns.Flag(UnitIsVisible, "target", false)
        and not ns.Flag(UnitIsDeadOrGhost, "target", true)
        and not ns.Flag(UnitIsDeadOrGhost, "player", true)
end

local function inspectAura(aura, now)
    if ns.IsSecret(aura.spellId) or ns.IsSecret(aura.name) then return end
    local id = byAura[aura.spellId] or byAura[aura.name]
    if not id then return true end
    local expires = aura.expirationTime
    if ns.IsSecret(expires) then return end
    if expires == 0 then expires = nil end
    if expires and expires <= now then return true end
    -- One blessing per Paladin. Never offer to replace our own.
    local mine = ns.IsOwnBlessing(aura)
    if mine == nil then return end
    if mine then return false, expires end
    covered[id] = true
    return true, expires
end

local function inspectBlessings(now)
    ns.Wipe(covered)
    local nextExpiry
    local read = C_UnitAuras.GetAuraDataByIndex
    for index = 1, ns.MAX_AURAS do
        local aura = read("target", index, "HELPFUL")
        if ns.IsSecret(aura) then return end
        if not aura then return true, nextExpiry end
        local available, expires = inspectAura(aura, now)
        if not available then return false, expires end
        if expires and (not nextExpiry or expires < nextExpiry) then nextExpiry = expires end
    end
end

local function choose(now)
    if not eligible() then return end
    local name = GetUnitName("target", true)
    local _, class = UnitClass("target")
    local level = UnitLevel("target")
    if ns.IsSecret(name) or ns.IsSecret(class) or ns.IsSecret(level) then return end
    if not name or name == "" or name == UNKNOWN_NAME or name == ns.me or ns.byName[name] then return end
    if not PRIORITY[class] or type(level) ~= "number" or level < 1 then return end
    if spellbookDirty then scanSpells() end
    if not next(learned) then return end
    local available, expires = inspectBlessings(now)
    if available then
        for _, id in ipairs(PRIORITY[class]) do
            local rank = chooseRank(id, level)
            if rank then return rank, name, class, expires end
        end
    end
    return nil, nil, nil, expires
end

function Wild.Choose(now)
    -- Restricted unit and aura calls can throw even out of combat.
    local ok, rank, name, class, expires = pcall(choose, now)
    if ok then return rank, name, class, expires end
end
