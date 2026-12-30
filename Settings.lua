local ADDON, ns = ...

-- Native Blizzard Settings canvas panel for DaddyPower.
local Theme = ns.Theme
local W = ns.W
local SettingsUI = {}
ns.Settings = SettingsUI

local floor = math.floor
local unpack = unpack

local panel
local categoryID
local pendingOpen = false
local refreshers = {}
local WILD_X, WILD_Y = 338, 172
local WILD_NOTE_X, WILD_NOTE_Y, WILD_NOTE_WIDTH = 342, 198, 286

local function addHeader(text, y)
    local label = W.Text(panel, 12, Theme.accent)
    label:SetPoint("TOPLEFT", 16, -y)
    label:SetText(text)

    local line = W.Line(panel)
    line:SetPoint("TOPLEFT", 16, -y - 18)
    line:SetPoint("TOPRIGHT", -16, -y - 18)

    refreshers[#refreshers + 1] = function()
        label:SetTextColor(unpack(Theme.accent))
    end
end

local function addToggle(key, text, y, getter, setter, x)
    local box = W.Toggle(panel, text, getter or function()
        return ns.db[key]
    end, setter or function(value)
        ns.db[key] = value
    end)
    box:SetPoint("TOPLEFT", x or 14, -y)
    refreshers[#refreshers + 1] = function()
        box:Update()
    end
end

local function addSlider(key, text, y, low, high, step, multiplier, suffix, onChanged)
    local bar = W.Slider(panel, text, low, high, step, function(value)
        return floor(value + 0.5) .. suffix
    end, function(value)
        ns.db[key] = value / multiplier
        if onChanged then
            onChanged()
        end
    end)
    bar:SetPoint("TOPLEFT", 18, -y)
    refreshers[#refreshers + 1] = function()
        bar:SetValue(ns.db[key] * multiplier)
    end
end

local function refreshControls()
    for i = 1, #refreshers do
        refreshers[i]()
    end
end

local function addWildBlessings()
    addToggle("wildBlessings", "Bless players outside your group", WILD_Y, nil, function(value)
        ns.db.wildBlessings = value
        if not value then ns.WildButton.Pause() end
        ns.Schedule()
    end, WILD_X)
    local note = W.Text(panel, 11, Theme.muted)
    note:SetPoint("TOPLEFT", WILD_NOTE_X, -WILD_NOTE_Y)
    note:SetWidth(WILD_NOTE_WIDTH)
    note:SetWordWrap(true)
    note:SetText("Out of combat, target a friendly player and click the gorilla below their nameplate or beside the card. "
        .. "It picks a missing blessing for their class and level.")
end

local function populate()
    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.LOGO)
    logo:SetSize(48, 48)
    logo:SetPoint("TOPLEFT", 14, -4)

    local title = W.Text(panel, 18, Theme.accent)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText(ns.TITLE)
    refreshers[#refreshers + 1] = function()
        title:SetTextColor(unpack(Theme.accent))
    end

    local version = W.Text(panel, 11, Theme.dim)
    version:SetPoint("LEFT", title, "RIGHT", 8, -2)
    local metaVersion = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or ""
    version:SetText("v" .. metaVersion)

    addHeader("Blessing card", 56)
    addToggle("locked", "Lock position", 84)
    local suiteKey, suiteLabel = "ellesmereBlessings", "Blessings on Ellesmere frames"
    if Theme.daylight then
        suiteKey, suiteLabel = "daylightBlessings", "Blessings on Daylight frames"
    end
    addToggle(suiteKey, suiteLabel, 84, nil, function(value)
        ns.db[suiteKey] = value
        ns.Schedule()
    end, 338)
    addToggle("blizzardBlessings", "Blessings on Blizzard frames", 110, nil, function(value)
        ns.db.blizzardBlessings = value
        ns.Schedule()
    end, 338)
    addToggle("solo", "Show while solo", 110, nil, function(value)
        ns.db.solo = value
        ns.Schedule()
    end)
    addToggle("minimap", "Show minimap button", 136, ns.Minimap.IsShown, ns.Minimap.SetShown)
    addToggle("launcherEnabled", "Show gorilla button", 136, nil, ns.Launcher.SetShown, 338)
    addWildBlessings()
    addSlider("scale", "Scale", 174, 60, 160, 5, 100, "%", ns.Schedule)
    addSlider("early", "Ask for a rebuff before it expires", 220, 0, 120, 5, 1, " sec", ns.Refresh)

    addHeader("PallyPower sync", 276)
    addToggle("free", "Let any group member change my assignments", 304, nil, function(value)
        ns.db.free = value
        ns.Sync.Broadcast()
    end)
    local note = W.Text(panel, 11, Theme.muted)
    note:SetPoint("TOPLEFT", 18, -332)
    note:SetText("Leaders and assistants can always assign you. Blessings and auras sync with PallyPower users.")

    addHeader("Simulation", 364)
    addToggle("sim", "Simulate a 40-player raid", 392, function()
        return ns.sim ~= nil
    end, function(value)
        if value then
            ns.Sim.Start()
        else
            ns.Sim.Stop()
        end
    end)
    local about = W.Text(panel, 11, Theme.muted)
    about:SetPoint("TOPLEFT", 18, -420)
    about:SetText("Practice with five pretend Paladins. Nothing is cast or sent, and your real plan comes back after.")

    local openBtn = W.Button(panel, "Open assignments", 126, 24, function()
        ns.PlanWindow.Toggle()
    end)
    openBtn:SetPoint("TOPLEFT", 16, -452)

    local moveBtn = W.Button(panel, "Move mode", 104, 24, function()
        ns.Mover.Toggle()
    end)
    moveBtn:SetPoint("LEFT", openBtn, "RIGHT", 8, 0)
    refreshers[#refreshers + 1] = function()
        local moving = ns.Mover and ns.Mover.IsActive()
        moveBtn.text:SetText(moving and "Done moving" or "Move mode")
        moveBtn:SetSelected(moving == true)
    end

    local resetBtn = W.Button(panel, "Reset positions", 116, 24, function()
        ns.Mover.ResetAll()
    end)
    resetBtn:SetPoint("LEFT", moveBtn, "RIGHT", 8, 0)

    local keys = W.Text(panel, 11, Theme.dim)
    keys:SetPoint("TOPLEFT", 18, -488)
    refreshers[#refreshers + 1] = function()
        if Theme.daylight then
            keys:SetText("/dp opens assignments · /dp move or /dui unlock moves the card and button.")
        elseif Theme.ellesmere then
            keys:SetText("/dp opens assignments · /dp move or EllesmereUI Unlock Mode moves the card and button.")
        else
            keys:SetText("/dp opens assignments · /dp move repositions the card and button.")
        end
    end

    W.TrackAccent(function()
        if panel:IsShown() then
            refreshControls()
        end
    end)
end

-- Public API ----------------------------------------------------------------

function SettingsUI.Init()
    panel = CreateFrame("Frame")
    panel.name = ns.TITLE
    panel:Hide()
    panel:SetScript("OnShow", function()
        if populate then
            populate()
            populate = nil
        end
        refreshControls()
    end)
    panel.OnCommit = function() end
    panel.OnDefault = function() end
    panel.OnRefresh = function() end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
        categoryID = category:GetID()
    else
        InterfaceOptions_AddCategory(panel)
    end
end

function SettingsUI.Refresh()
    if panel and panel:IsShown() then
        refreshControls()
    end
end

function SettingsUI.Open()
    if InCombatLockdown() then
        if not pendingOpen then ns.Print("Settings will open after combat.") end
        pendingOpen = true
        return
    end
    pendingOpen = false
    if categoryID then
        Settings.OpenToCategory(categoryID)
    else
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

function SettingsUI.FlushPendingOpen()
    if pendingOpen then SettingsUI.Open() end
end
