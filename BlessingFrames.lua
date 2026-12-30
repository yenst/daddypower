local _, ns = ...

local Frames = {}
ns.BlessingFrames = Frames
local pairs = pairs
local CROP = 0.08
local DEFAULT_LEVEL, DEFAULT_SIZE, INSET = 10, 16, 2
local GROUP_SIZE, RAID_SIZE = 5, 40
local icons = {}

-- Shared assignment icons --------------------------------------------------

local function createIcon(button, level)
    local frame = CreateFrame("Frame", nil, button)
    frame:SetFrameLevel(button:GetFrameLevel() + level)
    frame:EnableMouse(false)
    local border = frame:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0, 0, 0, 1)
    local texture = frame:CreateTexture(nil, "ARTWORK")
    texture:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
    frame.texture = texture
    icons[button] = frame
    return frame
end

function Frames.Place(frame, host, point, x, y, size, edge)
    if frame.host == host and frame.point == point and frame.x == x and frame.y == y
        and frame.size == size and frame.edge == edge then return end
    frame.host, frame.point, frame.x, frame.y, frame.size, frame.edge = host, point, x, y, size, edge
    frame:SetSize(size, size)
    frame:ClearAllPoints()
    frame:SetPoint(point, host, point, x, y)
    frame.texture:ClearAllPoints()
    frame.texture:SetPoint("TOPLEFT", frame, "TOPLEFT", edge, -edge)
    frame.texture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -edge, edge)
end

function Frames.Invalidate(button)
    local frame = icons[button]
    if frame then frame.layoutDirty = true end
    ns.Schedule()
end

-- Return the icon only when its owner needs to position it.
function Frames.Paint(button, unit, byUnit, level, occupied)
    if ns.IsSecret(unit) or not unit then return end
    local member = byUnit[unit]
    if not member or not member.missing or member.state ~= "due" then return end
    local frame = icons[button] or createIcon(button, level)
    local shown = frame:IsShown()
    local layout = frame.layoutDirty or not frame.host or not shown or frame.occupied ~= occupied
    frame.layoutDirty = false
    frame.occupied = occupied
    if frame.icon ~= member.spell.icon then
        frame.icon = member.spell.icon
        frame.texture:SetTexture(frame.icon)
    end
    frame.wanted = true
    if not shown then frame:Show() end
    if layout then return frame end
end

-- Blizzard party and raid frames -------------------------------------------

local raidNames, partyNames = {}, {}
for i = 1, RAID_SIZE do
    raidNames[i] = "CompactRaidFrame" .. i
    local group = math.ceil(i / GROUP_SIZE)
    local slot = (i - 1) % GROUP_SIZE + 1
    raidNames[RAID_SIZE + i] = "CompactRaidGroup" .. group .. "Member" .. slot
end
for i = 1, GROUP_SIZE do
    partyNames[i] = "CompactPartyFrameMember" .. i
end

local function paintDefault(button, byUnit)
    if not button or not button:IsVisible() then return end
    local unit = button.displayedUnit
    if ns.IsSecret(unit) then return end
    if not unit then unit = button.unit end
    if ns.IsSecret(unit) then return end
    if not unit then unit = button:GetAttribute("unit") end
    local frame = Frames.Paint(button, unit, byUnit, DEFAULT_LEVEL)
    if frame then Frames.Place(frame, button, "TOP", 0, -INSET, DEFAULT_SIZE, 1) end
end

local function renderDefault(byUnit)
    local names = partyNames
    if IsInRaid() then names = raidNames end
    for i = 1, #names do
        paintDefault(_G[names[i]], byUnit)
    end
    if IsInRaid() then return end
    local pool = PartyFrame and PartyFrame.PartyMemberFramePool
    if pool and pool.EnumerateActive then
        for button in pool:EnumerateActive() do
            paintDefault(button, byUnit)
        end
    end
end

-- Compact frames are recycled when sorted, even without a roster change.
local hookedUnits, hookedParty, hookedManager
local trackedUnits
local function onLayoutChanged()
    if trackedUnits then ns.Schedule() end
end

local function onUnitChanged(button, unit)
    if not trackedUnits or ns.IsSecret(unit) then return end
    if icons[button] or trackedUnits[unit] then
        ns.Schedule()
    end
end

local function hookLayouts()
    if not hookedUnits and CompactUnitFrame_SetUnit then
        hooksecurefunc(_G, "CompactUnitFrame_SetUnit", onUnitChanged)
        hookedUnits = true
    end
    if not hookedParty and PartyFrame and PartyFrame.InitializePartyMemberFrames then
        hooksecurefunc(PartyFrame, "InitializePartyMemberFrames", onLayoutChanged)
        hookedParty = true
    end
    if not hookedManager and CompactRaidFrameManager_UpdateShown then
        hooksecurefunc(_G, "CompactRaidFrameManager_UpdateShown", onLayoutChanged)
        hookedManager = true
    end
end

-- Lifecycle ----------------------------------------------------------------

local function hideIcon(frame)
    if frame.stopEffect then frame.stopEffect(frame) end
    if frame:IsShown() then frame:Hide() end
end

function Frames.Hide()
    for _, frame in pairs(icons) do
        hideIcon(frame)
    end
end

function Frames.Render(byUnit)
    if InCombatLockdown() then return end
    local db = ns.db
    local planned = not ns.sim and (next(db.assign) ~= nil or next(db.normal) ~= nil)
    trackedUnits = nil
    if planned and db.blizzardBlessings and IsInGroup() then
        trackedUnits = byUnit
        hookLayouts()
        renderDefault(byUnit)
    end
    ns.Daylight.Render(byUnit, planned and db.daylightBlessings and IsInGroup())
    ns.Ellesmere.Render(byUnit, planned and not ns.Theme.daylight and db.ellesmereBlessings)
    for _, frame in pairs(icons) do
        if not frame.wanted then hideIcon(frame) end
        frame.wanted = nil
    end
end
