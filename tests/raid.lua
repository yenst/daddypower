-- Lua 5.1 end-to-end tests: 40-player raid, event bursts, combat event gating,
-- protected UI operations, BG secret-aura memo, simulation, and settings.
local ns = {}
local attrWrites = 0
local scaleWrites = 0
local spellScans = 0
local auraReads = 0
local now = 100
local combat = false
local eventDispatch = nil
local pendingTimer = nil
local alarmCallback = nil
local auras = {}
local frames = {}
local buttons = {}
local allWidgets = {}
local registeredEvents = {}
local unitRegistered = {}

local function noop() end
local methods = {}

local function makeWidget()
    return setmetatable(
        { scripts = {}, attrs = {}, shown = true, events = {} },
        {
            __index = function(_, key)
                return methods[key] or (key:match("^[A-Z]") and noop or nil)
            end,
        }
    )
end

function CreateFrame(kind, name, parent, template)
    local f = makeWidget()
    f.parent, f.template = parent, template
    if parent and parent.raidData then parent.indicator = f end
    allWidgets[#allWidgets + 1] = f
    if kind == "Button" then
        buttons[#buttons + 1] = f
    end
    if name then
        frames[name] = f
    end
    return f
end

function methods:SetScript(name, fn)
    self.scripts[name] = fn
    if name == "OnEvent" and not eventDispatch and self.events.PLAYER_LOGIN then
        eventDispatch = function(...)
            fn(self, ...)
        end
    end
end

function methods:RegisterEvent(ev)
    self.events[ev] = true
    registeredEvents[ev] = true
end

function methods:RegisterUnitEvent(ev, unit)
    self.events[ev] = unit
    unitRegistered[ev] = unit
end

function methods:UnregisterEvent(ev)
    self.events[ev] = nil
    registeredEvents[ev] = nil
end

function methods:UnregisterAllEvents()
    wipe(self.events)
end

local function checkLockdown(self)
    assert(not combat or self.template ~= "SecureActionButtonTemplate", "Protected button changed in combat")
end

function methods:Show() checkLockdown(self) self.shown = true end
function methods:Hide() checkLockdown(self) self.shown = false end
function methods:SetShown(v) checkLockdown(self) self.shown = v end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown end
function methods:GetAttribute(key) return self.attrs[key] end
function methods:GetFrameLevel() return 1 end
function methods:SetTexture(value) self.textureID = value end
function methods:SetText(value) self.value = value end
function methods:SetFrameStrata(value) self.strata = value end

function methods:SetAlpha(a) self._alpha = a end
function methods:GetAlpha() return self._alpha or 1 end
function methods:ClearAllPoints() checkLockdown(self) self._point = nil end
function methods:SetPoint(p, rel, rp, x, y)
    checkLockdown(self)
    self._point = { p, rel, rp, x, y }
end
function methods:GetPoint()
    if self._point then
        return self._point[1], self._point[2], self._point[3], self._point[4], self._point[5]
    end
    return "CENTER", UIParent, "CENTER", 0, 0
end
function methods:GetWidth() return self._w or 190 end
function methods:GetHeight() return self._h or 36 end
function methods:SetSize(w, h) self._w, self._h = w, h end
function methods:GetScale() return self._scale or 1 end

function methods:SetScale(s)
    assert(not combat, "Scale changed during combat")
    self._scale = s
    scaleWrites = scaleWrites + 1
end

local dragStops = 0
function methods:StopMovingOrSizing()
    assert(not combat, "Drag stopped during combat")
    dragStops = dragStops + 1
end

function methods:SetAttribute(k, v)
    assert(not combat, "SetAttribute called in combat lockdown")
    attrWrites = attrWrites + 1
    self.attrs[k] = v
end

methods.CreateMaskTexture = makeWidget
function methods:CreateTexture()
    local texture = makeWidget()
    self._textures = self._textures or {}
    self._textures[#self._textures + 1] = texture
    return texture
end
function methods:CreateFontString()
    local font = makeWidget()
    self._font = font
    return font
end
methods.GetHighlightTexture = makeWidget

UIParent = makeWidget()
GameTooltip = makeWidget()
RegisterStateDriver = noop
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end })
LOCALIZED_CLASS_NAMES_MALE = {}
UISpecialFrames = {}
SlashCmdList = {}

function wipe(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

function GetTime() return now end
function InCombatLockdown() return combat end
function UnitClass() return "Paladin", "PALADIN" end

local unknownUnit = nil
function GetUnitName(unit)
    if unknownUnit and unit == unknownUnit then
        return "Unknown"
    end
    return unit == "player" and "raid1" or unit
end

local instance = "none"
function IsInInstance() return instance ~= "none", instance end
function UnitIsUnit(a, b) return GetUnitName(a) == GetUnitName(b) end
function GetNumGroupMembers() return 40 end
function GetNumSubgroupMembers() return 0 end
function IsInRaid() return true end
IsInGroup = IsInRaid
UnitIsConnected = IsInRaid
UnitIsVisible = IsInRaid
function UnitIsDeadOrGhost() return false end
function UnitIsGroupLeader() return false end
function UnitIsGroupAssistant() return false end
function Ambiguate(n) return n end

C_ChatInfo = {
    RegisterAddonMessagePrefix = noop,
    SendAddonMessage = noop,
}
C_SpellBook = {
    IsSpellKnown = function(id)
        spellScans = spellScans + 1
        return id == 465 or id == 19740 or id == 19742 or id == 25782
    end,
}
C_Spell = {
    GetSpellInfo = function(id)
        return type(id) == "number" and { name = tostring(id), iconID = id } or nil
    end,
}
C_UnitAuras = {
    GetAuraDataByIndex = function(unit, idx)
        auraReads = auraReads + 1
        return idx == 1 and auras[unit] or nil
    end,
}

-- Same lookup order as SecureButton_GetModifiedAttribute.
local function secureAttr(btn, name, mod, button)
    local a = btn.attrs
    return a[mod .. name .. button]
        or a["*" .. name .. button]
        or a[mod .. name .. "*"]
        or a["*" .. name .. "*"]
        or a[name]
end

local shiftHeld = false
function IsShiftKeyDown() return shiftHeld end
function IsAltKeyDown() return false end
function IsControlKeyDown() return false end

C_Timer = {
    After = function(_, fn)
        assert(not pendingTimer)
        pendingTimer = fn
    end,
    NewTimer = function(_, fn)
        alarmCallback = fn
        return {
            Cancel = function()
                alarmCallback = nil
            end,
        }
    end,
}

local function flush()
    local fn = pendingTimer
    pendingTimer = nil
    if fn then
        fn()
    end
end

local settingsCanvas
Settings = {
    RegisterCanvasLayoutCategory = function(frame)
        settingsCanvas = frame
        return { GetID = function() return 1 end }
    end,
    RegisterAddOnCategory = noop,
    OpenToCategory = noop,
}

-- Mock EllesmereUI to verify Unlock Mode registration and callbacks.
local euiRegisteredElements = {}
local euiUnlockListeners = {}
local euiSkinCb = nil
EllesmereUI = {
    ELLESMERE_GREEN = { 0.2, 0.9, 0.5 },
    RegisterSkin = function(_, cb)
        euiSkinCb = cb
    end,
    MakeUnlockElement = function(spec)
        return spec
    end,
    RegisterUnlockElements = function(_, elems, group)
        for _, e in ipairs(elems) do
            euiRegisteredElements[e.key] = { elem = e, group = group }
        end
    end,
    RegisterUnlockModeListener = function(_, key, cb)
        euiUnlockListeners[key] = cb
    end,
}

DaddyPowerDB = { assign = { [5] = 2 }, normal = { [5] = { raid2 = 1 } }, position = { "TOPLEFT", "TOPLEFT", 120, -80 } }

-- An extra integration test can set up its own suite before the addon loads.
local setup = ...
local run
if type(setup) == "function" then
    run = setup(ns, {
        buttons = buttons, widget = makeWidget, frames = frames, flush = flush,
        fire = function(...) eventDispatch(...) end,
        combat = function(value) combat = value end,
        canvas = function() return settingsCanvas end,
        pending = function() return pendingTimer ~= nil end,
        writes = function() return attrWrites + scaleWrites end,
        eui = euiRegisteredElements,
    })
end

-- Load the addon's own Lua in manifest order, without embedded libraries.
for file in io.lines("DaddyPower.toc") do
    file = file:match("^([%w_]+%.lua)%s*$")
    if file then assert(loadfile(file))("DaddyPower", ns) end
end
if euiSkinCb then
    euiSkinCb({
        GetAccentColor = function() return 0.2, 0.9, 0.5 end,
    })
end

DaddyPowerDB.showLauncher = true -- automatic 0.9.3 default
eventDispatch("PLAYER_LOGIN")
flush()
if run then return run() end

-- Legacy array position migrated to keyed table and registered with EllesmereUI Unlock Mode.
assert(ns.db.position.point == "TOPLEFT" and ns.db.position.x == 120 and ns.db.position.y == -80)
assert(ns.W.IconPath("settings"):find("EllesmereUI", 1, true) ~= nil)
ns.Theme.ellesmere = false
assert(ns.W.IconPath("settings") == ns.W.ICONS.settings)
ns.Theme.ellesmere = true
local euiEntry = euiRegisteredElements.DaddyPower_Card
assert(euiEntry and euiEntry.group == "DaddyPower")
assert(euiEntry.elem.getFrame() == frames.DaddyPowerCard)
assert(euiEntry.elem.loadPos() == ns.db.position)
euiEntry.elem.savePos(nil, "BOTTOM", "BOTTOM", 15.6, 40.2)
assert(ns.db.position.point == "BOTTOM" and ns.db.position.x == 16 and ns.db.position.y == 40)
euiEntry.elem.clearPos()
assert(ns.db.position == nil)

local launcher = frames.DaddyPowerLauncher
local launcherSpec = euiRegisteredElements.DaddyPower_Launcher.elem
assert(not launcher.shown and launcherSpec.getFrame() == launcher)
assert(ns.db.launcherEnabled == false and ns.db.showLauncher == nil)
ns.Launcher.SetShown(true)
assert(launcher.shown and ns.db.launcherEnabled and launcher.strata == "FULLSCREEN_DIALOG")
launcherSpec.savePos(nil, "CENTER", "CENTER", 51, 72)
launcherSpec.applyPos()
assert(launcher._point[4] == 51 and launcher._point[5] == 72 and ns.db.position == nil)
launcherSpec.clearPos()
assert(not ns.db.launcherPosition)

-- Spellcast events are filtered to "player" via RegisterUnitEvent.
assert(unitRegistered.UNIT_SPELLCAST_SENT == "player")
assert(unitRegistered.UNIT_SPELLCAST_SUCCEEDED == "player")

local cast = frames.DaddyPowerNext
assert(auraReads == 40 and not alarmCallback and not pendingTimer)
assert(cast.attrs.unit == "raid1" and cast.attrs.spell == "19740")
assert(secureAttr(cast, "type", "", "1") == "spell" and secureAttr(cast, "spell", "", "1") == "19740")
assert(secureAttr(cast, "type", "shift-", "1") == "spell" and secureAttr(cast, "spell", "shift-", "1") == "19740")
-- Greater must only try the queued unit, even if the cast fails.
assert(secureAttr(cast, "type", "", "2") == "macro")
assert(secureAttr(cast, "macrotext", "", "2") == "/cast [@raid1,help,nodead] 25782")
assert(not secureAttr(cast, "type", "shift-", "2"))
cast.scripts.PreClick(cast, "RightButton", false)
cast.scripts.PostClick(cast, "RightButton", false)
flush()
assert(cast.target == "raid1")

-- A late-loaded Forever module. Only the render proxies may be masked.
local function groupButton(unit, party)
    local button = makeWidget()
    button.attrs.unit = unit
    button.raidData = { health = makeWidget(), _isParty = party }
    return button
end
local raid, override, party = groupButton("raid1"), groupButton("raid2"), groupButton("player", true)
local saved = { missingBuffsBlessingDPS = { "kings" }, missingBuffsSalvation = true }
local cachedChoices = { PALADIN = { "might" } }
local rf = {
    _scaledProfile = setmetatable({}, { __index = saved }),
    _scaledPartyProxy = setmetatable({}, { __index = saved }),
    _scaledExtraProxy = { missingBuffsBlessingExDPS = cachedChoices },
    _allButtons = { raid, override },
    _partyAllButtons = { party },
    GetFFD = function(button) return button.raidData end,
    RF_FvMissingAnchor = noop,
    RF_FvMissingUnit = noop,
    RF_AnchorHost = function(health) return health end,
    RF_FvBlessingKey = { DAMAGER = "missingBuffsBlessingDPS" },
    RF_FvBlessingExKey = { DAMAGER = "missingBuffsBlessingExDPS" },
    LVL_MARKER = 26,
}
function hooksecurefunc(obj, key, hook)
    local original = obj[key]
    obj[key] = function(...)
        original(...)
        hook(...)
    end
end
-- Blizzard frames work without Ellesmere, including sorted and grouped raids.
local blizz = groupButton("raid1")
CompactRaidFrame1 = blizz
CompactRaidGroup2Member1 = groupButton("raid2")
function CompactUnitFrame_SetUnit(button, unit)
    button.displayedUnit = unit
end
do
    local original = EllesmereUI
    EllesmereUI = nil
    local reads = auraReads
    ns.Schedule()
    flush()
    assert(blizz.indicator.texture.textureID == 19740)
    assert(CompactRaidGroup2Member1.indicator.texture.textureID == 19742)
    CompactUnitFrame_SetUnit(blizz, "raid2")
    flush()
    assert(blizz.indicator.texture.textureID == 19742)
    CompactUnitFrame_SetUnit(blizz, "raid1")
    flush()
    assert(auraReads == reads and blizz.indicator.texture.textureID == 19740)
    ns.db.blizzardBlessings = false
    ns.Schedule()
    flush()
    assert(not blizz.indicator:IsShown())
    ns.db.blizzardBlessings = true
    EllesmereUI = original
end
EllesmereUI._ModuleNS = { EllesmereUIRaidFrames = rf }
EllesmereUI.Glows = {
    SpecFromPrefix = function(spec, profile, prefix)
        assert(prefix == "missingBuffsGlow")
        if profile.missingBuffsGlowType == 0 then return end
        return spec
    end,
    StartSpecGlow = function(glow, spec, width, height, host)
        assert(width == height and host == "icon" and spec.excludes[4])
        glow.active = true
    end,
    StopGlow = function(glow) glow.active = false end,
}
ns.Schedule()
flush()
assert(raid.indicator.texture.textureID == 19740 and override.indicator.texture.textureID == 19742)
do
    local icon = override.indicator
    assert(icon.x == 0 and icon.glow.active and not blizz.indicator.glow)
    local overlay, tex = makeWidget(), makeWidget()
    overlay.slots = { { tex = tex } }
    override.raidData.fvMissing = overlay
    C_Spell.GetSpellTexture = function(id) return id end
    function tex:GetTexture() return self.textureID end
    tex:SetTexture(19740)
    ns.Schedule()
    flush()
    assert(icon.x == 0 and icon.texture.textureID == 19742)
    tex:SetTexture(1038)
    ns.Schedule()
    flush()
    assert(icon.x == icon.size + icon.edge)
    overlay:Hide()
    ns.Schedule()
    flush()
    assert(icon.x == 0)
    saved.missingBuffsGlowType = 0
    rf.RF_FvMissingAnchor(override, override.raidData)
    flush()
    assert(not icon.glow.active)
    saved.missingBuffsGlowType = 2
    rf.RF_FvMissingAnchor(override, override.raidData)
    flush()
    assert(icon.glow.active)
end
assert(party.indicator:IsShown() and #rf._scaledPartyProxy.missingBuffsBlessingDPS == 0)
assert(next(rf._scaledExtraProxy.missingBuffsBlessingExDPS) == nil)
assert(cachedChoices.PALADIN[1] == "might")
-- A layout reload repopulates the party role list while assignments are active.
rf._scaledPartyProxy.missingBuffsBlessingDPS = { "wisdom" }
rf.RF_FvMissingAnchor(party, party.raidData)
flush()
assert(#rf._scaledPartyProxy.missingBuffsBlessingDPS == 0)
assert(saved.missingBuffsBlessingDPS[1] == "kings" and rf._scaledProfile.missingBuffsSalvation)
rf._scaledPartyProxy.showMissingBuffs = false
rf.RF_FvMissingAnchor(party, party.raidData)
flush()
assert(not party.indicator:IsShown())
rf._scaledPartyProxy.showMissingBuffs = true
ns.db.ellesmereBlessings = false
ns.Schedule()
flush()
assert(not raid.indicator:IsShown() and rf._scaledProfile.missingBuffsBlessingDPS == saved.missingBuffsBlessingDPS)
assert(rf._scaledPartyProxy.missingBuffsBlessingDPS[1] == "wisdom")
assert(rf._scaledExtraProxy.missingBuffsBlessingExDPS == cachedChoices)
assert(blizz.indicator:IsShown())
ns.db.ellesmereBlessings = true

-- Shift-right-click skips raid1 -> raid2, which has an individual override.
shiftHeld = true
cast.scripts.PostClick(cast, "RightButton", false)
shiftHeld = false
flush()
assert(cast.attrs.unit == "raid2" and cast.attrs.spell == "19742")
assert(not secureAttr(cast, "type", "", "2") and not cast.attrs.macrotext2)

-- 100 burst events coalesce into 1 aura read
auras.raid2 = { name = "19742", expirationTime = 150 }
auraReads = 0
for _ = 1, 100 do
    eventDispatch("UNIT_AURA", "raid2")
end
flush()
assert(auraReads == 1 and alarmCallback and not pendingTimer)
assert(not override.indicator:IsShown() and raid.indicator:IsShown())
assert(not override.indicator.glow.active)
assert(not CompactRaidGroup2Member1.indicator:IsShown())
party.attrs.unit = "raid2"
rf.RF_FvMissingUnit(party, party.raidData, "raid2")
flush()
assert(not party.indicator:IsShown())
party.attrs.unit = "player"
print("40 players, 100 events on one player: " .. auraReads .. " aura read")

-- Unrelated aura change never rewrites secure attributes
attrWrites = 0
eventDispatch("UNIT_AURA", "raid18")
flush()
assert(attrWrites == 0)

-- Combat event gating (PvE pauses UNIT_AURA/FLAGS/CONNECTION/PHASE/HEALTH)
combat = true
eventDispatch("PLAYER_REGEN_DISABLED")
assert(not raid.indicator:IsShown())
assert(not blizz.indicator:IsShown())
assert(not raid.indicator.glow.active)
assert(not registeredEvents.UNIT_AURA and not registeredEvents.UNIT_HEALTH)
eventDispatch("UNIT_AURA", "raid1")
assert(not pendingTimer)

-- Leaving combat restores events and skips ScanSpells when SPELLS_CHANGED did not fire
spellScans = 0
combat = false
for i = 1, 40 do
    if i ~= 2 then
        auras["raid" .. i] = { name = "25782", expirationTime = 200 }
    end
end
eventDispatch("PLAYER_REGEN_ENABLED")
assert(registeredEvents.UNIT_AURA and registeredEvents.UNIT_HEALTH)
assert(spellScans == 0)
flush()
assert(not cast.shown and cast.attrs.spell == nil)
assert(not raid.indicator:IsShown())

-- EllesmereUI Unlock Mode shows a safe non-casting preview when queue is empty, then hides again.
assert(launcher.shown)
ns.Launcher.SetShown(false)
assert(not launcher.shown)
euiUnlockListeners.DaddyPower_Card(true)
assert(launcher.shown)
assert(frames.DaddyPowerCard:GetAlpha() == 1 and cast.shown and cast.attrs.spell == nil)
euiUnlockListeners.DaddyPower_Card(false)
assert(frames.DaddyPowerCard:GetAlpha() == 0 and not cast.shown)
assert(not launcher.shown)
ns.Launcher.SetShown(true)

-- Standalone Move Mode (/dp move) shows preview + overlay, closes on EUI Unlock or combat.
SlashCmdList.DADDYPOWER("move")
assert(ns.Mover.IsActive() and frames.DaddyPowerCard:GetAlpha() == 1)
assert(ns.Mover.GetOverlay("DaddyPower_Card"):IsShown())
assert(ns.Mover.GetOverlay("DaddyPower_Launcher"):IsShown())
assert(launcher.strata == "MEDIUM")
euiUnlockListeners.DaddyPower_Card(true)
assert(not ns.Mover.IsActive())
euiUnlockListeners.DaddyPower_Card(false)
assert(launcher.shown and launcher.strata == "FULLSCREEN_DIALOG")
SlashCmdList.DADDYPOWER("move")
assert(ns.Mover.IsActive())
local overlay = ns.Mover.GetOverlay("DaddyPower_Card")
overlay.scripts.OnDragStart(overlay)
combat = true
eventDispatch("PLAYER_REGEN_DISABLED")
assert(not ns.Mover.IsActive() and dragStops == 0)
combat = false
eventDispatch("PLAYER_REGEN_ENABLED")
assert(dragStops == 1)
flush()

-- SPELLS_CHANGED during combat marks spellsDirty -> scanned on PLAYER_REGEN_ENABLED
combat = true
eventDispatch("SPELLS_CHANGED")
assert(spellScans == 0)
combat = false
eventDispatch("PLAYER_REGEN_ENABLED")
assert(spellScans > 0)
flush()

-- Single expiry alarm fires at due time
now = 151
alarmCallback()
flush()
assert(cast.shown and cast.attrs.unit == "raid2")

-- Overview grid, aura, picker, hover tooltips, scale caching
local origCanControl = ns.Sync.CanControl
ns.Sync.CanControl = function() return true end
launcher.scripts.OnClick(launcher, "LeftButton")
assert(frames.DaddyPowerPlan.shown)
flush()

scaleWrites = 0
ns.Schedule()
flush()
assert(scaleWrites == 0, "Panel SetScale should not be called when scale is unchanged")

local gridCount, wisdom, devotion, light = 0, nil, nil, nil
for _, btn in ipairs(buttons) do
    if btn.c and btn.id then gridCount = gridCount + 1 end
    if btn.c == 5 and btn.id == 1 then wisdom = btn end
    if btn.attrs.spell == "465" then devotion = btn end
    if btn.player and btn.id == 1 then light = btn end
end
assert(gridCount == 27 and not wisdom.selected)
local auto = frames.DaddyPowerPlan.autoAssign
assert(auto._bare and auto._point[2]._bare and auto._point[3] == "LEFT")
assert(frames.DaddyPowerPlan.sim._point[2] == auto)
combat = true
auto.scripts.OnClick(auto)
wisdom.scripts.OnMouseWheel(wisdom, -1)
assert(ns.db.assign[5] == 2 and not ns.db.assign[1])
combat = false
wisdom.scripts.OnMouseWheel(wisdom, -1)
assert(ns.db.assign[5] == 1)
wisdom.scripts.OnMouseWheel(wisdom, -1)
assert(ns.db.assign[5] == 2) -- skips unknown Kings
wisdom.scripts.OnMouseWheel(wisdom, 1)
assert(ns.db.assign[5] == 1)
flush()

wisdom.scripts.OnClick(wisdom, "LeftButton")
flush()
assert(ns.db.assign[5] == 1 and wisdom.selected)

local classTile, mightChoice, kingsChoice, pageButton
for _, btn in ipairs(buttons) do
    if btn.c == 5 and btn.count then classTile = btn end
end
classTile.scripts.OnClick(classTile, "LeftButton")
for _, btn in ipairs(buttons) do
    if btn.memberName == "raid1" and btn.id == 2 then mightChoice = btn end
    if btn.memberName == "raid1" and btn.id == 3 then kingsChoice = btn end
    if btn.text and btn.text.value == "1/4 >" then pageButton = btn end
end
pageButton.scripts.OnClick(pageButton)
assert(mightChoice.memberName == "raid11")
for i = 1, 3 do pageButton.scripts.OnClick(pageButton) end
assert(mightChoice.memberName == "raid1")
combat = true
mightChoice.scripts.OnClick(mightChoice, "LeftButton")
combat = false
kingsChoice.scripts.OnClick(kingsChoice, "LeftButton")
assert(not ns.db.normal[5].raid1)
mightChoice.scripts.OnClick(mightChoice, "LeftButton")
flush()
assert(ns.byName.raid1.specific == 2 and ns.db.assign[5] == 1 and mightChoice.selected)
mightChoice.scripts.OnClick(mightChoice, "RightButton")
flush()
assert(ns.byName.raid1.id == 1 and not ns.byName.raid1.specific and ns.db.normal[5].raid2 == 1)

local origSetAura = ns.Sync.SetAura
ns.Sync.SetAura = function(id)
    ns.db.aura = id
    ns.Schedule()
end
devotion.scripts.PostClick(devotion, "LeftButton", false)
flush()
assert(devotion.selected and devotion.attrs["*type1"] == "spell")

light.scripts.OnClick(light, "LeftButton")
local pickerItem = buttons[#buttons]
assert(pickerItem.player == "raid40")
pickerItem.scripts.OnClick(pickerItem, "LeftButton")
flush()
assert(ns.judges[1] == "raid40")

-- Partial zone-in roster must NOT wipe synced peers or Boss Judgements
ns.peers.raid7 = { assign = { [5] = 1, [1] = 2 }, normal = {}, aura = 1 }
unknownUnit = "raid7"
eventDispatch("PLAYER_ENTERING_WORLD")
flush()
assert(ns.peers.raid7 ~= nil and ns.judges[1] == "raid40")
unknownUnit = nil

ns.Refresh()
flush()
assert(wisdom.pipColor == ns.Theme.bad and devotion.pipColor == ns.Theme.bad)

-- Every hover handler and tooltip builder runs cleanly
local hovered = 0
for _, f in ipairs(allWidgets) do
    if f.scripts.OnEnter then
        f.scripts.OnEnter(f)
        f.scripts.OnLeave(f)
        hovered = hovered + 1
    end
end
assert(hovered >= 27 + 9 + 6 + 3 + 2 and #ns.auras == 6)

-- Editing another Paladin tab
local myTab, peerTab
local drawnPortraits = {}
function SetPortraitTexture(_, unit)
    drawnPortraits[#drawnPortraits + 1] = unit
end
for _, btn in ipairs(buttons) do
    if btn.paladin == ns.me then
        myTab = btn
    elseif btn.paladin == "raid7" then
        peerTab = btn
    end
end

local sentBless, sentAura
local origAssignPeer = ns.Sync.AssignPeer
local origAssignPeerAura = ns.Sync.AssignPeerAura
ns.Sync.AssignPeer = function(name, c, id)
    sentBless = name .. c .. tostring(id)
    ns.peers[name].assign[c] = id
    ns.Schedule()
end
ns.Sync.AssignPeerAura = function(name, id)
    sentAura = name .. tostring(id)
end

ns.peers.raid7.spells = { true, true, false }
peerTab.scripts.OnClick(peerTab)
assert(not devotion.attrs["*type1"] and devotion.selected and wisdom.selected)

local allowControl = false
ns.Sync.CanControl = function(name) return name == ns.me or allowControl end
classTile.scripts.OnClick(classTile, "LeftButton")
mightChoice.scripts.OnClick(mightChoice, "LeftButton")
assert(not ns.peers.raid7.normal[5])
wisdom.scripts.OnMouseWheel(wisdom, 1)
wisdom.scripts.OnClick(wisdom, "RightButton")
assert(not sentBless)

allowControl = true
mightChoice.scripts.OnClick(mightChoice, "LeftButton")
assert(ns.peers.raid7.normal[5].raid1 == 2 and not ns.db.normal[5].raid1)
mightChoice.scripts.OnClick(mightChoice, "LeftButton")
assert(not ns.peers.raid7.normal[5])
wisdom.scripts.OnMouseWheel(wisdom, -1)
assert(sentBless == "raid752" and ns.db.assign[5] == 1)
wisdom.scripts.OnClick(wisdom, "RightButton")
flush()
assert(sentBless == "raid75nil" and not wisdom.selected and ns.db.assign[5] == 1)
assert(wisdom.pipColor and wisdom.pipColor ~= ns.Theme.bad)

devotion.scripts.PostClick(devotion, "RightButton", false)
assert(sentAura == "raid7nil")

for _, btn in ipairs(buttons) do
    if btn.c == 1 and btn.id == 3 then
        sentBless = nil
        btn.scripts.OnClick(btn, "LeftButton")
        assert(not sentBless and btn.disabled)
    end
end

myTab.scripts.OnClick(myTab)
assert(wisdom.selected and devotion.attrs["*type1"] == "spell")
assert(#drawnPortraits == 0 and peerTab.unit == "raid7" and myTab.unit == "player")
frames.DaddyPowerPlan.scripts.OnEvent(frames.DaddyPowerPlan, "UNIT_PORTRAIT_UPDATE", "raid7")
assert(#drawnPortraits == 1 and drawnPortraits[1] == "raid7")

ns.peers.raid7 = nil
ns.Refresh()
flush()
assert(not myTab.shown)

-- Restore Sync functions
ns.Sync.CanControl = origCanControl
ns.Sync.SetAura = origSetAura
ns.Sync.AssignPeer = origAssignPeer
ns.Sync.AssignPeerAura = origAssignPeerAura

-- Settings canvas + surgical refresh verification
assert(ns.db.minimap.hide == false)
settingsCanvas.scripts.OnShow(settingsCanvas)
settingsCanvas.scripts.OnShow(settingsCanvas)

-- Slash command normalization (case & whitespace)
local openedSettings = false
local origOpenSettings = ns.Settings.Open
ns.Settings.Open = function() openedSettings = true end
SlashCmdList.DADDYPOWER("  SETTINGS ")
assert(openedSettings)
ns.Settings.Open = origOpenSettings

-- Combat starts while the plan is open and being moved.
local plan = frames.DaddyPowerPlan
assert(plan:IsShown())
local settingsOpens = 0
Settings.OpenToCategory = function()
    assert(not combat)
    settingsOpens = settingsOpens + 1
end
plan.bar.scripts.OnDragStart()
combat = true
eventDispatch("PLAYER_REGEN_DISABLED")
plan.bar.scripts.OnDragStop()
plan.close.scripts.OnClick()
SlashCmdList.DADDYPOWER("settings")
ns.Settings.Open()
local previousScale = ns.db.scale
ns.db.scale = previousScale + 0.1
ns.PlanWindow.Render(ns.roster)
ns.Card.Render({}, 0)
ns.db.scale = previousScale
assert(plan:IsShown() and settingsOpens == 0 and dragStops == 1)
combat = false
eventDispatch("PLAYER_REGEN_ENABLED")
flush()
assert(settingsOpens == 1 and dragStops == 2)

-- O(1) GetAuraDataBySpellName fast path
local spellNameCalls = 0
C_UnitAuras.GetAuraDataBySpellName = function(unit, spellName)
    spellNameCalls = spellNameCalls + 1
    local a = auras[unit]
    if a and a.name == spellName then
        return a
    end
    return nil
end
auraReads = 0
ns.Refresh()
flush()
assert(spellNameCalls > 0 and auraReads == 0)
C_UnitAuras.GetAuraDataBySpellName = nil

-- Battleground: auras refuse to be read, so casts are remembered instead
ns.db.assign = { [5] = 2 }
ns.db.normal = {}
ns.Refresh()
flush()

local readableAuras = C_UnitAuras.GetAuraDataByIndex
C_UnitAuras.GetAuraDataByIndex = function() error("secret") end
for k in pairs(auras) do auras[k] = nil end
instance = "pvp"
now = 1000
ns.Refresh()
flush()
assert(not raid.indicator:IsShown() and not override.indicator:IsShown())
assert(cast.shown and cast.target == "raid1")

cast.scripts.PostClick(cast, "LeftButton", false)
flush()
assert(cast.target == "raid1") -- click alone proves nothing

-- Non-blessing cast (e.g. Flash of Light 19750) must NOT overwrite aim
eventDispatch("UNIT_SPELLCAST_SENT", "player", "raid5", "guid", 19750)
eventDispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 19740)
flush()
assert(cast.target == "raid2")

eventDispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 19740)
assert(not pendingTimer) -- no aim left

C_Spell.IsSpellInRange = function(_, unit) return unit == "raid9" end
cast.scripts.OnEnter(cast)
flush()
assert(cast.target == "raid9")
C_Spell.IsSpellInRange = nil

-- In PvP combat, UNIT_HEALTH stays registered to catch deaths
combat = true
eventDispatch("PLAYER_REGEN_DISABLED")
assert(not registeredEvents.UNIT_AURA and registeredEvents.UNIT_HEALTH)
UnitIsDeadOrGhost = function(unit) return unit == "raid1" or unit == "player" end
eventDispatch("UNIT_HEALTH", "raid1")
combat = false
UnitIsDeadOrGhost = function() return false end
eventDispatch("PLAYER_REGEN_ENABLED")
flush()
assert(cast.target == "raid1") -- died, so needs it again

eventDispatch("UNIT_SPELLCAST_SENT", "player", "raid3", "guid", 25782)
eventDispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 25782)
flush()
assert(not cast.shown) -- Greater covers the class

now = 1000 + 3601
alarmCallback()
flush()
assert(cast.shown)
instance = "none"
C_UnitAuras.GetAuraDataByIndex = readableAuras

-- Leaving group wipes peers AND judgements
ns.peers.raid7 = { assign = {}, normal = {} }
ns.judges[1] = ns.me
IsInGroup = function() return false end
IsInRaid = IsInGroup
eventDispatch("GROUP_ROSTER_UPDATE")
flush()
assert(not next(ns.peers) and not next(ns.judges))

-- Simulation: sandboxed plan, no casts, class-wide Greater, full restore
IsInGroup = function() return true end
ns.Sim.Start()
assert(not ns.sim)

IsInGroup = function() return false end
local realAssign, realPeers, realAura, realJudges = ns.db.assign, ns.peers, ns.db.aura, ns.judges
ns.db.solo = false
settingsCanvas.scripts.OnShow(settingsCanvas)
ns.Sim.Start()
flush()

local seen, peerCount = {}, 0
for _, member in ipairs(ns.sim.members) do
    assert(not seen[member.name])
    seen[member.name] = true
end
for name in pairs(ns.peers) do
    assert(seen[name])
    peerCount = peerCount + 1
end
assert(#ns.sim.members == 40 and peerCount == 5 and ns.spells[3].greater)

auto.scripts.OnClick(auto)
flush()
for c = 1, #ns.CLASSES do
    local counts = { 0, 0, 0 }
    if ns.db.assign[c] then counts[ns.db.assign[c]] = 1 end
    for _, peer in pairs(ns.peers) do
        local id = peer.assign[c]
        if id then
            assert(peer.spells[id])
            counts[id] = counts[id] + 1
        end
    end
    assert(counts[1] == 1 and counts[2] == 1 and counts[3] == 1)
end

for c = 1, 9 do
    ns.db.assign[c] = 2
end
ns.Refresh()
flush()
assert(cast.shown and cast.big and cast.target and not cast.attrs.unit)
assert(not cast.attrs.type2 and not cast.attrs.macrotext2)
assert(not secureAttr(cast, "spell", "", "1") and not secureAttr(cast, "spell", "", "2"))
assert(not devotion.attrs["*type1"] and peerTab.shown and peerTab.art)

local function remainingSim()
    local n = 0
    for _, member in ipairs(ns.sim.members) do
        if not member.state and member.buff ~= 2 then
            n = n + 1
        end
    end
    return n
end

assert(remainingSim() == 38)
cast.scripts.PostClick(cast, "LeftButton", true)
assert(remainingSim() == 38)
cast.scripts.PostClick(cast, "LeftButton", false)
flush()
assert(remainingSim() == 37)

local function visibleAvatars()
    local n = 0
    for _, avatar in ipairs(frames.DaddyPowerCard.avatars) do
        if avatar.shown then
            n = n + 1
        end
    end
    return n
end
assert(visibleAvatars() == 9)

local function targetClass()
    for _, member in ipairs(ns.sim.members) do
        if member.name == cast.target then return member.c end
    end
end

local original = cast.target
local avatars = frames.DaddyPowerCard.avatars
local function focus(avatar)
    avatar.scripts.OnEnter(avatar)
    avatar.scripts.OnClick(avatar)
    avatar.scripts.OnLeave(avatar)
    assert(targetClass() == avatar.classIndex and remainingSim() == 37)
end
focus(avatars[1])
focus(avatars[2])
avatars[2].scripts.OnClick(avatars[2])
assert(cast.target == original)
focus(avatars[9])

local clicks = 0
while cast.shown do
    cast.scripts.PostClick(cast, "RightButton", false)
    flush()
    clicks = clicks + 1
    assert(clicks <= 9 and (not cast.shown or visibleAvatars() == 9 - clicks))
end
assert(remainingSim() == 0)
assert(visibleAvatars() == 0 and launcher.shown)

-- PLAYER_LOGOUT silently restores real plan without scheduling a refresh
eventDispatch("PLAYER_LOGOUT")
assert(not pendingTimer)
assert(not ns.sim and ns.db.assign == realAssign and ns.peers == realPeers and ns.db.aura == realAura and ns.judges == realJudges)

ns.Sim.Start()
flush()
IsInGroup = function() return true end
eventDispatch("GROUP_ROSTER_UPDATE")
flush()
assert(not ns.sim and ns.db.assign == realAssign)

-- Solo: a passing paladin's Kings lasts through our own early renewal window.
IsInGroup = function() return false end
IsInRaid = IsInGroup
ns.db.solo = true
ns.db.early = 120
ns.db.assign = { [5] = 3 }
ns.db.normal = {}
C_SpellBook.IsSpellKnown = function(id) return id == 20217 end
ns.ScanSpells()
local expires = now + 60
auras.player = { name = "20217", expirationTime = expires, isFromPlayerOrPlayerPet = true }
eventDispatch("GROUP_ROSTER_UPDATE")
flush()
assert(not cast.shown and ns.roster[1].due == expires and alarmCallback)

auras.player = { name = "25898", expirationTime = expires, sourceUnit = "target", isFromPlayerOrPlayerPet = true }
eventDispatch("UNIT_AURA", "player")
flush()
assert(not cast.shown and ns.roster[1].due == expires)
now = expires
auras.player = nil
alarmCallback()
flush()
assert(cast.shown and cast.attrs.spell == "20217")
assert(party.indicator:IsShown() and party.indicator.texture.textureID == 20217)

auras.player = { name = "20217", expirationTime = now + 60, sourceUnit = "player" }
eventDispatch("UNIT_AURA", "player")
flush()
assert(cast.shown and ns.roster[1].state == "due")
assert(not party.indicator:IsShown())
IsInGroup = function() return true end
auras.player.isFromPlayerOrPlayerPet = false
auras.player.sourceUnit = nil
eventDispatch("GROUP_ROSTER_UPDATE")
flush()
assert(cast.shown and ns.roster[1].state == "due")

-- Standard party members and raid-style party frames resolve the same unit.
do
    local standard = groupButton(nil)
    standard.unit = "party1"
    PartyFrame = { PartyMemberFramePool = {
        EnumerateActive = function() return pairs({ [standard] = true }) end,
    } }
    CompactPartyFrameMember1 = groupButton("party1")
    GetNumSubgroupMembers = function() return 1 end
    eventDispatch("GROUP_ROSTER_UPDATE")
    flush()
    assert(standard.indicator.texture.textureID == 20217)
    assert(CompactPartyFrameMember1.indicator.texture.textureID == 20217)
    standard.shown = false
    eventDispatch("EDIT_MODE_LAYOUTS_UPDATED")
    flush()
    assert(not standard.indicator:IsShown())
end
ns.db.assign = {}
ns.Refresh()
flush()
assert(not CompactPartyFrameMember1.indicator:IsShown())
assert(rf._scaledProfile.missingBuffsBlessingDPS == saved.missingBuffsBlessingDPS)
print("Raid, Ellesmere, grid, aura, picker, tooltip, combat gating, simulation and settings tests passed")

-- Exercise the optional target watcher using the same UI and event loop.
assert(loadfile("tests/wild.lua"))(ns, {
    widgets = allWidgets,
    buttons = buttons,
    widget = makeWidget,
    frames = frames,
    secureAttr = secureAttr,
    combat = function(value) combat = value end,
    instance = function(value) instance = value end,
    advance = function(seconds)
        now = now + seconds
        assert(alarmCallback)()
        flush()
    end,
    flush = flush,
    pending = function() return pendingTimer ~= nil end,
    writes = function() return attrWrites + scaleWrites end,
})
