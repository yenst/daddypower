local ADDON, ns = ...

-- Shared addon namespace, constants, defaults, and WoW Forever safe helpers.
-- Kept free of WoW UI/frame dependencies so logic modules stay testable under
-- plain Lua 5.1.
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local select = select
local tostring = tostring
local type = type

ns.ADDON = ADDON
ns.TITLE = "DaddyPower"
ns.ICON = "Interface\\AddOns\\DaddyPower\\Media\\gorilla"
ns.LOGO = "Interface\\AddOns\\DaddyPower\\Media\\gorilla-large"
ns.TAG = "|T" .. ns.ICON .. ":16:16|t |cfff0b846DaddyPower|r  "
ns.MAX_AURAS = 255

ns.CLASSES = {
    "WARRIOR",
    "ROGUE",
    "PRIEST",
    "DRUID",
    "PALADIN",
    "HUNTER",
    "MAGE",
    "WARLOCK",
    "SHAMAN",
}

ns.CLASS_ID = {}
for i, token in ipairs(ns.CLASSES) do
    ns.CLASS_ID[token] = i
end
ns.PALADIN_CLASS_ID = ns.CLASS_ID.PALADIN

-- PallyPower Forever wire order. Salvation stacks separately and Sacrifice is temporary.
ns.BLESSING_LABELS = {
    "Wisdom",
    "Might",
    "Kings",
    "Salvation",
    "Light",
    "Sanctuary",
    "Sacrifice",
}

ns.JUDGE_LABELS = { "Light", "Wisdom", "Crusader" }
ns.JUDGE_SPELLS = { 20165, 20166, 21082 } -- Seal of Light, Wisdom, Crusader

ns.DEFAULTS = {
    daylightBlessings = true,
    ellesmereBlessings = true,
    blizzardBlessings = true,
    launcherEnabled = false,
    wildBlessings = false,
    locked = false,
    scale = 1,
    free = false,
    solo = true,
    early = 0,
}

-- Shared runtime tables populated by Core, Sync, and Judgements.
ns.spells = {}
ns.auras = {}
ns.peers = {}
ns.judges = {}
ns.roster = {}
ns.byName = {}

-- Secret Values & safe unit checks ------------------------------------------

local isSecretValue = _G.issecretvalue

if isSecretValue then
    function ns.IsSecret(value)
        return isSecretValue(value) == true
    end
else
    function ns.IsSecret(value)
        local fn = _G.issecretvalue
        return fn ~= nil and fn(value) == true
    end
end

-- Unit checks can fail or return secret values on Forever. Fall back instead
-- of comparing a secret value directly.
function ns.Flag(check, unit, default, ...)
    local ok, value = pcall(check, unit, ...)
    if not ok or ns.IsSecret(value) then
        return default
    end
    return value and true or false
end

-- Forever sets isFromPlayerOrPlayerPet for any player's aura. Only the
-- caster identifies our blessing. A passing Paladin can lose their token.
function ns.IsOwnBlessing(aura)
    local source = aura.sourceUnit
    if ns.IsSecret(source) then return nil end
    if not source then return false end
    if source == "player" then return true end
    return ns.Flag(UnitIsUnit, source, nil, "player")
end

-- String & chat helpers -----------------------------------------------------

function ns.Trim(text)
    if type(text) ~= "string" then
        return ""
    end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

function ns.FirstName(name)
    if type(name) ~= "string" then
        return ""
    end
    return name:match("^[^%s%-]+") or name
end

function ns.ClassName(classIndex)
    local token = ns.CLASSES[classIndex]
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    if names and token and names[token] then
        return names[token]
    end
    return token or ""
end

function ns.Print(text)
    print(ns.TAG .. tostring(text))
end

-- Group & roster helpers ----------------------------------------------------

function ns.IsInstanceGroup()
    local instanceCategory = _G.LE_PARTY_CATEGORY_INSTANCE
    if not (instanceCategory and _G.IsInGroup and _G.IsInGroup(instanceCategory)) then
        return false
    end
    if _G.IsInInstance then
        return _G.IsInInstance() == true
    end
    return true
end

function ns.IsOfficer(unit)
    if not unit then
        return false
    end
    return (_G.UnitIsGroupLeader and _G.UnitIsGroupLeader(unit) == true)
        or (_G.UnitIsGroupAssistant and _G.UnitIsGroupAssistant(unit) == true)
end

function ns.GetGroupChannel()
    if ns.IsInstanceGroup() then
        return "INSTANCE_CHAT"
    end
    if _G.IsInRaid and _G.IsInRaid() then
        return "RAID"
    end
    return "PARTY"
end

-- Resolves a full player name to a live group unit token, using Core's O(1)
-- roster cache first and falling back to a live roster scan (covers newly
-- joined members before the 80 ms rebuild and standalone unit tests).
function ns.FindGroupUnit(name)
    if not name then
        return nil
    end
    if name == ns.me then
        return "player"
    end
    local cached = ns.byName[name]
    if cached and cached.unit then
        return cached.unit
    end
    if not (_G.GetNumGroupMembers and _G.GetUnitName) then
        return nil
    end
    local isRaid = _G.IsInRaid and _G.IsInRaid()
    local prefix = isRaid and "raid" or "party"
    local count = _G.GetNumGroupMembers() - (isRaid and 0 or 1)
    for i = 1, count do
        local unit = prefix .. i
        local fullName = _G.GetUnitName(unit, true)
        if not ns.IsSecret(fullName) and fullName == name then
            return unit
        end
    end
    return nil
end

function ns.IsUnitPaladin(unit)
    if not unit or not _G.UnitClass then
        return true
    end
    local _, token = _G.UnitClass(unit)
    if ns.IsSecret(token) or not token then
        return false
    end
    return token == "PALADIN"
end

-- Clears a table in place (uses WoW's C-side wipe when available).
function ns.Wipe(tbl)
    if _G.wipe then
        _G.wipe(tbl)
        return
    end
    for k in pairs(tbl) do
        tbl[k] = nil
    end
end
