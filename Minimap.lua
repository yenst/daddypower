local _, ns = ...

-- Minimap button via LibDataBroker-1.1 + LibDBIcon-1.0, matching BestedXP,
-- Dancouncil, and Marketplace.
local Minimap = {}
ns.Minimap = Minimap

local launcher

function Minimap.Init()
    if type(ns.db.minimap) ~= "table" then
        ns.db.minimap = { hide = ns.db.minimap == false }
    end
    ns.db.angle = nil

    local libStub = _G.LibStub
    local ldb = libStub and libStub("LibDataBroker-1.1", true)
    launcher = libStub and libStub("LibDBIcon-1.0", true)
    if not (ldb and launcher) then
        launcher = nil
        return
    end

    local dataObject = ldb:NewDataObject("DaddyPower", {
        type = "launcher",
        text = ns.TITLE,
        icon = ns.ICON,
        OnClick = function(_, button)
            if button == "RightButton" then
                ns.Settings.Open()
            elseif IsShiftKeyDown and IsShiftKeyDown() then
                if ns.Mover then
                    ns.Mover.Toggle()
                end
            else
                ns.PlanWindow.Toggle()
            end
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine(ns.TITLE, 1, 1, 1)
            tooltip:AddLine("Left-click: Assignments", 0.75, 0.75, 0.75)
            tooltip:AddLine("Shift-click: Move card", 0.75, 0.75, 0.75)
            tooltip:AddLine("Right-click: Settings", 0.75, 0.75, 0.75)
        end,
    })
    launcher:Register("DaddyPower", dataObject, ns.db.minimap)
end

function Minimap.IsShown()
    return not (ns.db and ns.db.minimap and ns.db.minimap.hide == true)
end

function Minimap.SetShown(show)
    if type(ns.db.minimap) ~= "table" then
        ns.db.minimap = {}
    end
    ns.db.minimap.hide = not show
    if launcher then
        if show then
            launcher:Show("DaddyPower")
        else
            launcher:Hide("DaddyPower")
        end
    end
end
