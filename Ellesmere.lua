local _, ns = ...

-- Forever Raid Frames exposes its live render proxies through the module registry.
-- Leave the saved profile and the separate Salvation indicator alone.
local Ellesmere = {}
ns.Ellesmere = Ellesmere
local pairs, rawget = pairs, rawget
local DEFAULT_SIZE, INSET = 22, 2
local ASSIGNMENT_LEVEL = 1
local GLOW_LEVEL, GLOW_PREFIX = 2, "missingBuffsGlow"
local NO_SHAPE = { [4] = true } -- Matches Ellesmere's square Missing Buffs slots.
local SALVATION_ID = 1038
local glowSpec = {}
local salvationIcon
local overrides = {}
local Frames = ns.BlessingFrames
local rf
local active, repainting = false, false

-- Native role reminders -----------------------------------------------------

local function onLayout(button)
    if not active or repainting then return end
    Frames.Invalidate(button)
end

local function connect()
    local modules = EllesmereUI and EllesmereUI._ModuleNS
    local frames = modules and modules.EllesmereUIRaidFrames
    if not frames or not frames.RF_FvMissingAnchor or not frames.RF_FvMissingUnit
        or not frames.RF_FvBlessingKey or not frames.RF_FvBlessingExKey
        or not frames.GetFFD or not frames.RF_AnchorHost or not frames.LVL_MARKER
        or not frames._scaledProfile or not frames._scaledPartyProxy then
        return false
    end
    rf = frames
    hooksecurefunc(rf, "RF_FvMissingAnchor", onLayout)
    hooksecurefunc(rf, "RF_FvMissingUnit", onLayout)
    return true
end

-- Override only the live role and exception lists. Some layouts cache
-- choices directly on these proxies, bypassing the profile fallback.
local function maskKeys(proxy, keys)
    if not proxy then return end
    local entries = overrides[proxy]
    if not entries then
        entries = {}
        overrides[proxy] = entries
    end
    for _, key in pairs(keys) do
        local entry = entries[key]
        if not entry then
            entry = { empty = {} }
            entries[key] = entry
        end
        local current = rawget(proxy, key)
        if current ~= entry.empty then
            entry.previous = current
            rawset(proxy, key, entry.empty)
            repainting = true
        elseif next(current) then
            ns.Wipe(current)
            repainting = true
        end
    end
end

local function maskRoles(proxy)
    maskKeys(proxy, rf.RF_FvBlessingKey)
    maskKeys(proxy, rf.RF_FvBlessingExKey)
end

local function restoreRoles()
    for proxy, entries in pairs(overrides) do
        for key, entry in pairs(entries) do
            if rawget(proxy, key) == entry.empty then
                rawset(proxy, key, entry.previous)
            end
        end
    end
    ns.Wipe(overrides)
end

-- Assignment icons ---------------------------------------------------------

local function settings(data)
    if data._isParty then return rf._scaledPartyProxy end
    if data._isExtra then return rf._scaledExtraProxy end
    return rf._scaledProfile
end

-- Only move aside for a visible Salvation reminder. A role blessing uses
-- the same slot as our assignment, even during a native layout refresh.
local function hasSalvation(data)
    local overlay = data.fvMissing
    if not overlay or not overlay:IsShown() then return false end
    local first = overlay.slots and overlay.slots[1]
    if not first or not first.tex or not first.tex:IsShown() then return false end
    salvationIcon = salvationIcon or C_Spell.GetSpellTexture(SALVATION_ID)
    local icon = first.tex:GetTexture()
    return not ns.IsSecret(icon) and icon ~= nil and icon == salvationIcon
end

local function stopGlow(frame)
    frame.stopEffect = nil
    EllesmereUI.Glows.StopGlow(frame.glow)
end

local function applyGlow(frame, profile)
    local glows = EllesmereUI.Glows
    if not glows or not glows.SpecFromPrefix or not glows.StartSpecGlow or not glows.StopGlow then return end
    local spec = glows.SpecFromPrefix(glowSpec, profile, GLOW_PREFIX)
    if not spec then
        if frame.stopEffect then stopGlow(frame) end
        return
    end
    if not frame.glow then
        local glow = CreateFrame("Frame", nil, frame)
        glow:SetAllPoints(frame)
        glow:SetFrameLevel(frame:GetFrameLevel() + GLOW_LEVEL)
        glow:EnableMouse(false)
        frame.glow = glow
    end
    spec.excludes = NO_SHAPE
    glows.StartSpecGlow(frame.glow, spec, frame.size, frame.size, "icon")
    frame.stopEffect = stopGlow
end

local function layout(frame, health, profile)
    local size, edge = profile.missingBuffsSize or DEFAULT_SIZE, 1
    if rf.PixelSnap then
        size = rf.PixelSnap(size)
        edge = rf.PixelSnap(edge)
        if edge <= 0 then edge = 1 end
    end
    local point = string.upper(profile.missingBuffsPosition or "top")
    local x, y = profile.missingBuffsOffsetX or 0, profile.missingBuffsOffsetY or 0
    local right = point:find("RIGHT", 1, true)
    if right then
        x = x - INSET
    elseif point:find("LEFT", 1, true) then
        x = x + INSET
    end
    if point:find("TOP", 1, true) then
        y = y - INSET
    elseif point:find("BOTTOM", 1, true) then
        y = y + INSET
    end
    if frame.occupied then
        if right then x = x - size - edge else x = x + size + edge end
    end
    local host = rf.RF_AnchorHost(health, profile)
    Frames.Place(frame, host, point, x, y, size, edge)
    applyGlow(frame, profile)
end

local function paint(button, data, byUnit)
    local profile = settings(data)
    if not profile or profile.showMissingBuffs == false then return end
    local level = rf.LVL_MARKER + ASSIGNMENT_LEVEL
    local frame = Frames.Paint(button, button:GetAttribute("unit"), byUnit, level, hasSalvation(data))
    if frame then layout(frame, data.health, profile) end
end

local function renderList(list, byUnit)
    if not list then return end
    for i = 1, #list do
        local button = list[i]
        local data = rf.GetFFD(button)
        if data and data.health then
            if repainting then rf.RF_FvMissingAnchor(button, data) end
            if active then paint(button, data, byUnit) end
        end
    end
end

function Ellesmere.Render(byUnit, wanted)
    if not wanted and not active then return end
    if not rf and not connect() then return end
    repainting = wanted ~= active
    active = wanted
    if active then
        maskRoles(rf._scaledProfile)
        maskRoles(rf._scaledPartyProxy)
        maskRoles(rf._scaledExtraProxy)
    else
        restoreRoles()
    end
    renderList(rf._allButtons, byUnit)
    renderList(rf._partyAllButtons, byUnit)
    repainting = false
end
