local _, ns = ...

local Launcher = {}
ns.Launcher = Launcher

local SIZE = 44
local LOGO_SIZE = 34
local STRATA = "FULLSCREEN_DIALOG"
local FRAME_LEVEL = 100
local DEFAULT_POS = { point = "CENTER", relPoint = "CENTER", x = 138, y = 60 }
local KEY = "DaddyPower_Launcher"
local MOVER = "launcher"
local button
local moving = false

-- Position and visibility ---------------------------------------------------

local function loadPosition()
    return ns.db.launcherPosition
end

local function savePosition(_, point, relPoint, x, y)
    if point then
        ns.db.launcherPosition = { point = point, relPoint = relPoint or point, x = x, y = y }
    end
end

local function applyPosition()
    local pos = loadPosition() or DEFAULT_POS
    button:ClearAllPoints()
    button:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
end

local function resetPosition()
    ns.db.launcherPosition = nil
    if not ns.Daylight.Reset(MOVER) then applyPosition() end
end

local function rememberPosition()
    local point, _, relPoint, x, y = button:GetPoint(1)
    savePosition(nil, point, relPoint, x, y)
    ns.Daylight.Save(MOVER, ns.db.launcherPosition)
end

function Launcher.SetShown(show)
    ns.db.launcherEnabled = show
    button:SetShown(show or moving)
end

function Launcher.SetMoving(active)
    moving = active
    -- Let the move overlays receive drag events above the button.
    button:SetFrameStrata(active and "MEDIUM" or STRATA)
    button:EnableMouse(not active)
    button:SetShown(ns.db.launcherEnabled or moving)
end

local function getFrame()
    return button
end

-- EllesmereUI and standalone Move Mode --------------------------------------

function Launcher.UnlockSpec()
    return {
        key = KEY,
        label = ns.TITLE .. " Button",
        group = ns.TITLE,
        order = 921,
        noSpecLayout = true,
        noResize = true,
        getFrame = getFrame,
        getSize = function() return SIZE, SIZE end,
        savePos = savePosition,
        loadPos = loadPosition,
        clearPos = resetPosition,
        applyPos = applyPosition,
        savePosition = savePosition,
        loadPosition = loadPosition,
        clearPosition = resetPosition,
        applyPosition = applyPosition,
    }
end

local function onClick(_, mouse)
    if moving then return end
    if mouse == "RightButton" then
        ns.Settings.Open()
    else
        ns.PlanWindow.Toggle()
    end
end

local function addLogo()
    local disc = ns.W.Disc(button, 0, 0, 0)
    if disc then disc:SetAllPoints() end
    local logo = button:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.LOGO)
    logo:SetSize(LOGO_SIZE, LOGO_SIZE)
    logo:SetPoint("CENTER")
    local highlight = ns.W.Disc(button, 1, 1, 1)
    if highlight then
        highlight:SetAllPoints()
        highlight:SetDrawLayer("HIGHLIGHT")
        highlight:SetAlpha(0.15)
    end
end

function Launcher.Init()
    -- 0.9.3 persisted true on login, even without an explicit opt-in.
    ns.db.showLauncher = nil
    button = CreateFrame("Button", "DaddyPowerLauncher", UIParent)
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata(STRATA)
    button:SetFrameLevel(FRAME_LEVEL)
    button:SetMovable(true)
    button:SetClampedToScreen(true)
    addLogo()
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.TITLE)
        GameTooltip:AddLine("Left-click for assignments")
        GameTooltip:AddLine("Right-click for settings")
        GameTooltip:AddLine("/dp move to reposition")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if not ns.Daylight.RegisterMover(MOVER, button, ns.TITLE .. " Button", DEFAULT_POS, loadPosition()) then
        applyPosition()
    end
    button:SetShown(ns.db.launcherEnabled)
    ns.Mover.Register({
        key = KEY,
        label = "Assignments",
        resetHint = "Right-click to reset position",
        getFrame = getFrame,
        setUnlock = Launcher.SetMoving,
        onDragStop = rememberPosition,
        onReset = resetPosition,
    })
end
