local _, D = ...
local Theme, W = D.Theme, D.W
local panel, categoryID, launcher
local refreshers = {}

-- Minimap button through LibDataBroker + LibDBIcon, like our other addons.
local function createLauncher()
    if type(D.db.minimap) ~= "table" then
        D.db.minimap = { hide = D.db.minimap == false }
    end
    D.db.angle = nil
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    launcher = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (ldb and launcher) then
        launcher = nil
        return
    end
    local object = ldb:NewDataObject("DaddyPower", {
        type = "launcher",
        text = D.TITLE,
        icon = D.ICON,
        OnClick = function(_, button)
            if button == "RightButton" then D.OpenSettings() else D.ToggleOverview() end
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine(D.TITLE, 1, 1, 1)
            tooltip:AddLine("Left-click: Assignments", 0.75, 0.75, 0.75)
            tooltip:AddLine("Right-click: Settings", 0.75, 0.75, 0.75)
        end,
    })
    launcher:Register("DaddyPower", object, D.db.minimap)
end

local function setMinimap(show)
    D.db.minimap.hide = not show
    if launcher then
        if show then launcher:Show("DaddyPower") else launcher:Hide("DaddyPower") end
    end
end

local function header(text, y)
    local label = W.Text(panel, 12, Theme.accent)
    label:SetPoint("TOPLEFT", 16, -y)
    label:SetText(text)
    local line = W.Line(panel)
    line:SetPoint("TOPLEFT", 16, -y - 18)
    line:SetPoint("TOPRIGHT", -16, -y - 18)
    refreshers[#refreshers + 1] = function() label:SetTextColor(unpack(Theme.accent)) end
end

local function toggle(key, text, y, set)
    local box = W.Toggle(panel, text, function()
        if key == "sim" then return D.sim ~= nil end
        if key == "minimap" then return not D.db.minimap.hide end
        return D.db[key]
    end, set or function(value)
        D.db[key] = value
        D.Refresh()
    end)
    box:SetPoint("TOPLEFT", 14, -y)
    refreshers[#refreshers + 1] = function() box:Update() end
end

local function slider(key, text, y, low, high, step, multiplier, suffix)
    local bar = W.Slider(panel, text, low, high, step, function(value)
        return math.floor(value + 0.5) .. suffix
    end, function(value)
        D.db[key] = value / multiplier
        D.Refresh()
    end)
    bar:SetPoint("TOPLEFT", 18, -y)
    refreshers[#refreshers + 1] = function() bar:SetValue(D.db[key] * multiplier) end
end

local function refresh()
    for i = 1, #refreshers do refreshers[i]() end
end

local function populate()
    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(D.LOGO)
    logo:SetSize(48, 48)
    logo:SetPoint("TOPLEFT", 14, -4)
    local title = W.Text(panel, 18, Theme.accent)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText(D.TITLE)
    refreshers[#refreshers + 1] = function() title:SetTextColor(unpack(Theme.accent)) end
    local version = W.Text(panel, 11, Theme.dim)
    version:SetPoint("LEFT", title, "RIGHT", 8, -2)
    version:SetText("v" .. (C_AddOns and C_AddOns.GetAddOnMetadata("DaddyPower", "Version") or ""))

    header("Blessing card", 56)
    toggle("locked", "Lock position", 84)
    toggle("solo", "Show while solo", 110)
    toggle("minimap", "Show minimap button", 136, setMinimap)
    slider("scale", "Scale", 174, 60, 160, 5, 100, "%")
    slider("early", "Ask for a rebuff before it expires", 220, 0, 120, 5, 1, " sec")

    header("PallyPower sync", 276)
    toggle("free", "Let any group member change my assignments", 304, function(value)
        D.db.free = value
        D.Broadcast()
    end)
    local note = W.Text(panel, 11, Theme.muted)
    note:SetPoint("TOPLEFT", 18, -332)
    note:SetText("Leaders and assistants can always assign you. Blessings and auras sync with PallyPower users.")

    header("Simulation", 364)
    toggle("sim", "Simulate a 40-player raid", 392, function(value)
        if value then D.StartSim() else D.StopSim() end
    end)
    local about = W.Text(panel, 11, Theme.muted)
    about:SetPoint("TOPLEFT", 18, -420)
    about:SetText("Practice with five pretend Paladins. Nothing is cast or sent, and your real plan comes back after.")

    local open = W.Button(panel, "Open assignments", 130, 24, function() D.ToggleOverview() end)
    open:SetPoint("TOPLEFT", 16, -452)
    local reset = W.Button(panel, "Reset card position", 130, 24, function() D.ResetCard() end)
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    local keys = W.Text(panel, 11, Theme.dim)
    keys:SetPoint("TOPLEFT", 18, -488)
    keys:SetText("/dp opens assignments. Key bindings live under Options > Keybindings > DaddyPower.")
end

function D.SettingsInit()
    createLauncher()
    panel = CreateFrame("Frame")
    panel.name = D.TITLE
    panel:Hide()
    panel:SetScript("OnShow", function()
        if populate then
            populate()
            populate = nil
        end
        refresh()
    end)
    panel.OnCommit, panel.OnDefault, panel.OnRefresh = function() end, function() end, function() end
    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
        categoryID = category:GetID()
    else
        InterfaceOptions_AddCategory(panel)
    end
end

function D.OpenSettings()
    if categoryID then
        Settings.OpenToCategory(categoryID)
    else
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
