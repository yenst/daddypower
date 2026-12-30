local ADDON, ns = ...

-- Optional integration. Use the public API only, and only on a character
-- where DaddyPower is active. Daylight stores our mover keys in its profile.
local Daylight = {}
ns.Daylight = Daylight
local API_MAJOR = 1
local ICON_MIN, ICON_MAX, INSET, ICON_LEVEL = 8, 16, 2, 1
local CARD = "card"
local api, me
local pendingStyle, pendingUnlock
local movers = {}
local units, holders = {}, {}
local watching, active = false, false

-- Appearance and lifecycle --------------------------------------------------

function Daylight.Available()
    local candidate = type(_G.DaylightUI) == "table" and _G.DaylightUI.API
    return type(candidate) == "table" and candidate.major == API_MAJOR
        and type(candidate.For) == "function" and type(candidate.Accent) == "function"
        and type(candidate.Font) == "function"
end

local function restyle()
    if InCombatLockdown() then
        pendingStyle = true
        return
    end
    pendingStyle = nil
    ns.Theme.Load()
end

function Daylight.Connect()
    if api then return api end
    if not Daylight.Available() then return end
    local candidate = _G.DaylightUI.API
    local plugin = candidate.For(ADDON)
    if not plugin or type(plugin.On) ~= "function" then return end
    if not plugin.On("StyleChanged", restyle) then return end
    api, me = candidate, plugin
    me.On("Login", restyle)
    return api
end

-- Movers --------------------------------------------------------------------

-- DaddyPower stores offsets at the standalone frame's scale. Daylight's
-- defaults use UIParent units. Convert back when moving via /dp move.
local function standaloneScale(key)
    if key == CARD then return ns.db.scale end
    return 1
end

local function setDefault(entry, pos)
    local d = entry.default
    local scale = standaloneScale(entry.key)
    d[1], d[2], d[3] = pos.point, UIParent, pos.relPoint or pos.point
    d[4], d[5] = (pos.x or 0) * scale, (pos.y or 0) * scale
end

function Daylight.RegisterMover(key, frame, label, base, position)
    -- Older versions can still style DaddyPower without taking over /dp move.
    if not me or not me.RegisterMover or not me.SaveMover or not me.ResetMover then return false end
    if InCombatLockdown() then return false end
    local entry = { key = key, frame = frame, base = base, default = {} }
    setDefault(entry, position or base)
    if not me.RegisterMover(frame, key, label, entry.default) then return false end
    movers[key] = entry
    return true
end

-- Let the card keep its per-character /dp scale inside Daylight's master
-- and per-piece scales. Neither addon has to overwrite the other's scale.
function Daylight.CardHolder(width, height, base, position)
    if not me or not me.RegisterMover or InCombatLockdown() then return end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(width * ns.db.scale, height * ns.db.scale)
    if Daylight.RegisterMover(CARD, f, ns.TITLE .. " Card", base, position) then return f end
    f:Hide()
end

function Daylight.Save(key, position)
    local entry = movers[key]
    if not entry or InCombatLockdown() then return end
    if position then
        local factor = entry.frame:GetScale() / standaloneScale(key)
        position.x, position.y = position.x * factor, position.y * factor
        setDefault(entry, position)
    end
    -- SaveMover updates existing profile placements. For a first standalone
    -- drag, the stored per-character position remains the default.
    me.SaveMover(key)
end

function Daylight.Reset(key)
    local entry = movers[key]
    if not entry or InCombatLockdown() then return false end
    setDefault(entry, entry.base)
    return me.ResetMover(key)
end

function Daylight.IsUnlocked()
    if not next(movers) or not api.IsUnlocked then return false end
    return api.IsUnlocked() == true
end

local function onUnlock()
    if InCombatLockdown() then
        pendingUnlock = true
        return
    end
    pendingUnlock = nil
    ns.Card.OnSuiteUnlock(Daylight.IsUnlocked())
end

function Daylight.WatchUnlock()
    if not next(movers) or not api.IsUnlocked then return end
    me.On("UnlockChanged", onUnlock)
    if Daylight.IsUnlocked() then onUnlock() end
end

function Daylight.AfterCombat()
    if pendingStyle then restyle() end
    if pendingUnlock then onUnlock() end
end

-- Missing blessings on the real group tiles --------------------------------

local function changed(kind, frame, unit, preview)
    if preview or (kind ~= "party" and kind ~= "raid") then return end
    if ns.IsSecret(unit) then unit = nil end
    units[frame] = unit
    if not active then return end
    if holders[frame] then
        ns.BlessingFrames.Invalidate(holders[frame])
    else
        ns.Schedule()
    end
end

local function removed(kind, frame, _, preview)
    changed(kind, frame, nil, preview)
end

local function watchFrames()
    -- FrameMade replays existing frames. Keep the live bindings so aura
    -- events never allocate a new list or iterate unrelated frame kinds.
    watching = true
    me.On("FrameMade", changed)
    me.On("FrameUnitChanged", changed)
    me.On("FrameRemoved", removed)
    me.On("FrameStyled", changed)
end

local function paint(button, unit, byUnit)
    local member = byUnit[unit]
    if not member or not member.missing or member.state ~= "due" then return end
    local holder = holders[button] or api.Attach(button)
    if not holder then return end
    holders[button] = holder
    local frames = ns.BlessingFrames
    local icon = frames.Paint(holder, unit, byUnit, ICON_LEVEL)
    if not icon then return end
    local size = math.min(ICON_MAX, math.floor(button:GetHeight() / 2))
    frames.Place(icon, holder, "TOPRIGHT", -INSET, -INSET, math.max(ICON_MIN, size), 1)
end

function Daylight.Render(byUnit, wanted)
    active = false
    if not wanted or not api or not api.Attach or InCombatLockdown() then return end
    if not watching then watchFrames() end
    active = true
    for button, unit in pairs(units) do
        paint(button, unit, byUnit)
    end
end
