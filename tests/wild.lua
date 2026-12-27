-- Loaded by tests/raid.lua after the normal party, raid and simulation checks.
local ns, api = ...
local flush = api.flush
local card, cast = api.frames.DaddyPowerCard, api.frames.DaddyPowerNext
local secret = {}
local target = { name = "Robin Oak", class = "ROGUE", level = 60 }
local buffs, plate, rangeSpell = {}, nil, nil
local reads, scans, sent = 0, 0, 0
local known = {}
local MIGHT = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }
local WISDOM = { 19742, 19850, 19852, 19853, 19854, 25290 }
local KINGS, GREATER_KINGS = 20217, 25898
local names = { [KINGS] = "Segen der Könige", [GREATER_KINGS] = "Großer Segen der Könige" }
for _, id in ipairs(MIGHT) do names[id] = "Segen der Macht" end
for _, id in ipairs(WISDOM) do names[id] = "Segen der Weisheit" end
for id in pairs(names) do known[id] = true end

-- Dispatch to all listening frames, respecting RegisterUnitEvent filters.
local function fire(event, ...)
    for _, frame in ipairs(api.widgets) do
        local filter = frame.events[event]
        if filter and (filter == true or filter == ...) then
            frame.scripts.OnEvent(frame, event, ...)
        end
    end
end

local function update(event, ...)
    fire(event, ...)
    flush()
end

local function subscribed(event)
    for _, frame in ipairs(api.widgets) do
        if frame.events[event] then return true end
    end
    return false
end

local function findButton(predicate)
    for _, button in ipairs(api.buttons) do
        if predicate(button) then return button end
    end
end

local toggle = assert(findButton(function(button)
    return button._font and button._font.value == "Bless players outside your group"
end))
local function switch()
    toggle.scripts.OnClick(toggle)
    flush()
end

local oldName, oldClass = GetUnitName, UnitClass
function issecretvalue(value) return value == secret end
function GetUnitName(unit, full)
    if unit == "target" or unit == "nameplate5" then return target.name end
    return oldName(unit, full)
end
function UnitClass(unit)
    if unit == "target" then return "Class", target.class end
    return oldClass(unit)
end
function UnitLevel(unit) assert(unit == "target") return target.level end
function UnitIsPlayer(unit) return unit == "target" and not target.npc end
function UnitCanAssist(unit, other)
    assert(unit == "player" and other == "target")
    return not target.hostile
end
function UnitIsDeadOrGhost(unit) return unit == "target" and target.dead end
function UnitIsVisible(unit) return unit ~= "target" or not target.invisible end
function UnitIsConnected(unit) return unit ~= "target" or not target.offline end
function UnitInRaid() return target.raid end
function UnitInParty() return target.party end
function IsInGroup() return false end
function GetNumSubgroupMembers() return 0 end
function C_ChatInfo.SendAddonMessage() sent = sent + 1 end
function C_SpellBook.IsSpellKnown(id)
    scans = scans + 1
    return known[id]
end
function C_Spell.GetSpellInfo(id)
    if type(id) == "number" then return { name = names[id] or tostring(id), iconID = id } end
end
local function readAura(unit, index, filter)
    if unit ~= "target" then return end
    assert(filter == "HELPFUL" and not InCombatLockdown())
    reads = reads + 1
    return buffs[index]
end
C_UnitAuras.GetAuraDataByIndex = readAura
C_NamePlate = {
    GetNamePlateForUnit = function(unit)
        assert(unit == "target" and not InCombatLockdown())
        return plate
    end,
}
function C_Spell.EnableSpellRangeCheck(id, enabled)
    if enabled then
        assert(not rangeSpell)
        rangeSpell = id
    else
        assert(id == rangeSpell)
        rangeSpell = nil
    end
end
function C_Spell.IsSpellInRange(_, unit) return unit ~= "target" or not target.far end

-- No target cost by default. It works with no plan, no launcher and no solo card.
ns.db.solo = false
ns.Launcher.SetShown(false)
update("GROUP_ROSTER_UPDATE")
update("SPELLS_CHANGED")
assert(ns.db.wildBlessings == false and not subscribed("PLAYER_TARGET_CHANGED"))
fire("PLAYER_TARGET_CHANGED")
assert(not api.pending() and reads == 0)
local realPlan = ns.db.assign
switch()
assert(ns.db.wildBlessings and subscribed("PLAYER_TARGET_CHANGED"))
local ape = assert(findButton(function(button) return button.attrs.unit == "target" end))
local function expect(id)
    assert(ape:IsShown() == (id ~= nil), "Unexpected ape visibility for " .. tostring(id))
    assert(ape.attrs.spell == id, "Expected " .. tostring(id) .. ", got " .. tostring(ape.attrs.spell))
    if id and C_Spell.EnableSpellRangeCheck then assert(rangeSpell == id) end
end
expect(KINGS)
assert(ape.template == "InsecureActionButtonTemplate" and ape.parent == UIParent)
local hasLogo = false
for _, texture in ipairs(ape._textures) do
    if texture.textureID == ns.LOGO then hasLogo = true end
end
assert(hasLogo and not ape.scripts.OnUpdate)
assert(ape._point[2] == card and card:GetAlpha() == 0 and not cast.shown)
assert(ape.icon.textureID == KINGS)
assert(api.secureAttr(ape, "type", "", "1") == "spell" and not api.secureAttr(ape, "type", "", "2"))
assert(#ns.roster == 1 and not ns.byName[target.name] and not next(realPlan) and sent == 0)
ape.scripts.OnEnter(ape)
assert(GameTooltip.value == target.name)
ape.scripts.OnLeave(ape)

-- The plate can appear, disappear or be recycled without a target change.
plate = api.widget()
plate:SetSize(320, 40)
plate.unitToken = "nameplate5"
function plate:GetUnit() return self.unitToken end
local writes = api.writes()
fire("NAME_PLATE_UNIT_ADDED", "nameplate99")
assert(not api.pending())
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == plate and api.writes() == writes)
assert(ape._point[1] == "TOP" and ape._point[3] == "BOTTOM", "Center the ape below even a wide plate")
assert(ape._point[4] == 0 and ape._point[5] == -2)
fire("NAME_PLATE_UNIT_REMOVED", "nameplate99")
assert(not api.pending() and ape._point[2] == plate)
local originalPlate = plate
plate = nil
fire("NAME_PLATE_UNIT_REMOVED", "nameplate5")
assert(ape._point[2] == card)
assert(ape._point[1] == "LEFT" and ape._point[3] == "RIGHT")
assert(ape._point[4] == 8 and ape._point[5] == 0)
flush()
plate = originalPlate
plate.shown = false
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == card)
plate.shown = true
plate.IsForbidden = function() return true end
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == card)
plate.IsForbidden = nil
plate.unitToken = "nameplate99"
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == card) -- a recycled plate cannot claim the button
plate.unitToken = secret
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == card)
plate.unitToken = "nameplate5"
plate.GetEffectiveAlpha = function() return 0 end
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == card)
plate.GetEffectiveAlpha = nil
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
assert(ape._point[2] == plate and reads == 1)
plate.unitToken, plate.namePlateUnitToken = nil, "nameplate5"
update("NAME_PLATE_UNIT_ADDED", "nameplate5")
fire("NAME_PLATE_UNIT_REMOVED", "nameplate99")
assert(not api.pending() and ape._point[2] == plate)
plate.unitToken, plate.namePlateUnitToken = "nameplate5", nil

-- An aura burst performs one target scan. Group refreshes and health ticks
-- with no death transition do not re-scan spells or rebuild the secure action.
local savedScans = scans
reads = 0
for i = 1, 100 do fire("UNIT_AURA", "target") end
flush()
assert(reads == 1 and scans == savedScans and api.writes() == writes)
fire("UNIT_HEALTH", "target")
assert(not api.pending())
ns.Schedule()
flush()
assert(reads == 1 and api.writes() == writes)
target.far = true
update("SPELL_RANGE_CHECK_UPDATE", KINGS, false, true)
expect(nil)
target.far = false
update("SPELL_RANGE_CHECK_UPDATE", KINGS, true, true)
expect(KINGS)
assert(ape._point[2] == plate)

-- Another Paladin's Kings invites Might. Our own blessing stops the cycle.
local function setBuffs(...)
    buffs = { ... }
    update("UNIT_AURA", "target")
end
-- Forever sets this flag for any player's aura, even after the caster leaves.
local kings = { spellId = KINGS, isFromPlayerOrPlayerPet = true }
local greater = { name = names[GREATER_KINGS], sourceUnit = "party2", isFromPlayerOrPlayerPet = true }
setBuffs(kings)
expect(MIGHT[7])
setBuffs({ spellId = 99999 }, greater)
expect(MIGHT[7])
target.class = "SHAMAN"
setBuffs({ spellId = 2645, sourceUnit = "target" }, -- Ghost Wolf
    { spellId = KINGS, sourceUnit = "nameplate8", isFromPlayerOrPlayerPet = true })
expect(WISDOM[6])
assert(ape._point[2] == plate and ape.icon.textureID == WISDOM[6])
-- A manual cast can land before the coalesced update. Leave our own Kings alone.
buffs = { { spellId = KINGS, sourceUnit = "player", isFromPlayerOrPlayerPet = true } }
fire("UNIT_AURA", "target")
ape.scripts.PreClick(ape, "LeftButton", false)
expect(nil)
flush()
expect(nil)
setBuffs(kings, { spellId = WISDOM[6], isFromPlayerOrPlayerPet = true })
expect(MIGHT[7])
setBuffs(kings, { spellId = WISDOM[6], sourceUnit = "player", isFromPlayerOrPlayerPet = true })
expect(nil)
target.class = "ROGUE"
setBuffs(kings, { spellId = 25782 })
expect(nil)
setBuffs({ name = names[KINGS], sourceUnit = "player", isFromPlayerOrPlayerPet = true })
expect(nil)
setBuffs({ spellId = 1044, sourceUnit = "player" })
expect(nil)
setBuffs({ spellId = 10278, sourceUnit = "player" })
expect(nil)
setBuffs({ spellId = 25890, sourceUnit = "player" })
expect(nil)
setBuffs({ spellId = MIGHT[1], sourceUnit = "raid1", isFromPlayerOrPlayerPet = true }) -- roster alias
expect(nil)
setBuffs({ spellId = KINGS, expirationTime = GetTime() + 10 })
expect(MIGHT[7])
-- An expired aura may still be listed when the alarm fires.
api.advance(10)
expect(KINGS)
setBuffs()

-- Cast only the displayed, still valid suggestion. A click is not success.
ape.scripts.PreClick(ape, "LeftButton", false)
flush()
expect(KINGS)
buffs = { kings }
fire("UNIT_AURA", "target")
ape.scripts.PreClick(ape, "LeftButton", false)
expect(nil)
flush()
expect(MIGHT[7])
ape.scripts.PreClick(ape, "LeftButton", false)
fire("UNIT_SPELLCAST_SENT", "player", target.name, "cast", MIGHT[7])
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", MIGHT[7])
setBuffs(kings, { spellId = MIGHT[7], sourceUnit = "player" })
expect(nil)
assert(ns.db.assign == realPlan and not next(realPlan) and sent == 0)

-- Swap while a refresh is pending. The old action must be gone immediately.
setBuffs(kings)
expect(MIGHT[7])
target.name, target.class = "Kai Sun", "MAGE"
fire("PLAYER_TARGET_CHANGED")
expect(nil)
flush()
expect(WISDOM[6])
ape.scripts.PreClick(ape, "LeftButton", true)
assert(not api.pending())
target.name = "Sky River"
update("PLAYER_TARGET_CHANGED")
expect(WISDOM[6])
ape.scripts.PreClick(ape, "LeftButton", false)
expect(nil) -- released over a different target after the refresh already ran
flush()
expect(WISDOM[6])
function GetCVarBool(key)
    assert(key == "ActionButtonUseKeyDown")
    return true
end
ape.scripts.PreClick(ape, "LeftButton", true)
assert(api.pending())
flush()
ape.scripts.PreClick(ape, "LeftButton", false)
assert(not api.pending())
GetCVarBool = nil
target.name = "Noah Moon"
ape.scripts.PreClick(ape, "LeftButton", false)
expect(nil)
flush()
expect(WISDOM[6])
for _, token in ipairs(ns.CLASSES) do
    target.class = token
    update("PLAYER_TARGET_CHANGED")
    if token == "WARRIOR" or token == "ROGUE" or token == "HUNTER" then
        expect(MIGHT[7])
    else
        expect(WISDOM[6])
    end
end
setBuffs(kings, { spellId = 25894 })
expect(MIGHT[7]) -- hybrid with both Kings and Wisdom
target.class = "PRIEST"
update("PLAYER_TARGET_CHANGED")
expect(nil)

-- Check both sides of each leveling boundary with all Forever ranks learned.
local function checkLevels(token, minimum, ranks)
    target.class = token
    for level = 1, 60 do
        target.level = level
        update("UNIT_LEVEL", "target")
        local expected
        for i, threshold in ipairs(minimum) do
            if level >= threshold then expected = ranks[i] end
        end
        expect(expected)
    end
end
setBuffs(greater)
checkLevels("ROGUE", { 1, 4, 12, 22, 32, 42, 50 }, MIGHT)
checkLevels("MAGE", { 4, 14, 24, 34, 44, 50 }, WISDOM)
setBuffs()
target.level = 9
update("UNIT_LEVEL", "target")
expect(WISDOM[1])
local lines = {}
function GameTooltip:AddLine(text) lines[#lines + 1] = text end
ape.scripts.OnEnter(ape)
assert(lines[1] == names[WISDOM[1]] .. " (Rank 1)")
ape.scripts.OnLeave(ape)
GameTooltip.AddLine = nil
target.level = 10
update("UNIT_LEVEL", "target")
expect(KINGS)
known[KINGS], known[WISDOM[2]] = nil, nil
target.level = 15
update("SPELLS_CHANGED")
expect(WISDOM[1]) -- a gap in the spellbook
known[WISDOM[1]] = nil
update("SPELLS_CHANGED")
expect(nil)
known[KINGS], known[WISDOM[1]], known[WISDOM[2]] = true, true, true
update("SPELLS_CHANGED")
expect(KINGS)

-- No guesses for NPCs, enemies, group members or restricted data.
local function reject(field, value, event)
    local old = target[field]
    target[field] = value
    update(event or "UNIT_FLAGS", "target")
    expect(nil)
    target[field] = old
    update(event or "UNIT_FLAGS", "target")
    expect(KINGS)
end
reject("npc", true)
reject("hostile", true, "UNIT_FACTION")
reject("invisible", true, "UNIT_PHASE")
reject("offline", true, "UNIT_CONNECTION")
reject("dead", true, "UNIT_HEALTH")
reject("name", ns.me)
reject("name", "Unknown")
reject("name", nil)
reject("class", "UNKNOWN")
reject("party", true)
reject("raid", 7)
reject("level", -1)
for _, field in ipairs({ "level", "class", "name", "party", "raid", "dead" }) do
    reject(field, secret)
end
setBuffs({ spellId = KINGS, sourceUnit = "party2", isFromPlayerOrPlayerPet = secret })
expect(WISDOM[2])
for _, aura in ipairs({
    secret, { name = secret }, { spellId = secret }, { spellId = KINGS, sourceUnit = secret },
    { spellId = KINGS, expirationTime = secret },
}) do
    setBuffs(aura)
    expect(nil)
end
C_UnitAuras.GetAuraDataByIndex = function() error("unreadable") end
setBuffs()
expect(nil)
C_UnitAuras.GetAuraDataByIndex = readAura
setBuffs()
expect(KINGS)

-- A real party can have work queued at the same time. Neither action takes
-- over the other button or changes the assigned blessing.
function IsInGroup() return true end
function GetNumSubgroupMembers() return 1 end
ns.db.normal[ns.PALADIN_CLASS_ID] = { party1 = 2 }
update("GROUP_ROSTER_UPDATE")
assert(cast.target == "party1" and cast.attrs.unit == "party1" and cast.attrs.spell == names[MIGHT[7]])
local previousSent = sent
expect(KINGS)
reject("name", "party1")
target.party = true
fire("GROUP_ROSTER_UPDATE")
ape.scripts.PreClick(ape, "LeftButton", false)
expect(nil)
flush()
expect(nil)
target.party = false
update("GROUP_ROSTER_UPDATE")
expect(KINGS)
setBuffs(kings)
expect(WISDOM[2])
assert(cast.target == "party1" and cast.attrs.spell == names[MIGHT[7]])
assert(#ns.roster == 2 and ns.byName.party1.id == 2 and not ns.byName[target.name] and sent == previousSent)
function IsInGroup() return false end
function GetNumSubgroupMembers() return 0 end
ns.db.normal = {}
update("GROUP_ROSTER_UPDATE")

-- A pending refresh cannot move or rewrite a secure button during combat.
local function enterCombat()
    api.combat(true)
    fire("PLAYER_REGEN_DISABLED")
    -- No manual state driver simulation. The button must detach immediately.
    assert(not ape.shown and not ape._point)
    assert(not subscribed("PLAYER_TARGET_CHANGED") and not rangeSpell)
    flush()
end
local function leaveCombat()
    api.combat(false)
    update("PLAYER_REGEN_ENABLED")
end
fire("UNIT_AURA", "target")
local before = api.writes()
enterCombat()
target.class, target.level = "WARRIOR", 1
fire("PLAYER_TARGET_CHANGED")
fire("UNIT_AURA", "target")
fire("NAME_PLATE_UNIT_REMOVED", "nameplate5")
assert(not api.pending() and api.writes() == before)
leaveCombat()
expect(MIGHT[1])
assert(subscribed("PLAYER_TARGET_CHANGED") and ape._point[2] == plate)
enterCombat()
switch() -- a settings panel left open at combat start
assert(not ns.db.wildBlessings)
leaveCombat()
expect(nil)
assert(not subscribed("PLAYER_TARGET_CHANGED"))
switch()
expect(MIGHT[1])

api.instance("pvp")
update("PLAYER_ENTERING_WORLD")
expect(nil)
assert(not subscribed("PLAYER_TARGET_CHANGED"))
api.instance("none")
update("PLAYER_ENTERING_WORLD")
expect(MIGHT[1])
C_Secrets = { ShouldAurasBeSecret = function() return true end }
ns.Refresh()
flush()
expect(nil)
C_Secrets = nil
ns.Refresh()
flush()
expect(MIGHT[1])

SlashCmdList.DADDYPOWER("move")
expect(nil)
flush()
SlashCmdList.DADDYPOWER("move")
flush()
expect(MIGHT[1])
ns.Sim.Start()
expect(nil)
flush()
assert(not subscribed("PLAYER_TARGET_CHANGED"))
ns.Sim.Stop()
flush()
expect(MIGHT[1])
switch()
expect(nil)
assert(not rangeSpell and not subscribed("PLAYER_TARGET_CHANGED") and not ns.db.wildBlessings)
fire("PLAYER_TARGET_CHANGED")
fire("UNIT_AURA", "target")
assert(not api.pending())

-- Older API surfaces still have a usable fallback. Toggling reuses the same
-- button and target event frame, with no new frames on subsequent targets.
local count = #api.widgets
C_NamePlate, C_Spell.EnableSpellRangeCheck = nil, nil
switch()
expect(MIGHT[1])
assert(ape._point[2] == card)
for i = 1, 100 do
    target.name = "Stranger " .. i
    update("PLAYER_TARGET_CHANGED")
    expect(MIGHT[1])
end
assert(#api.widgets == count)
switch()
expect(nil)
print("Wild blessings, nameplate fallback, class choices, rank boundaries and secure clicks passed")
