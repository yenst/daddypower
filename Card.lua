local _, ns = ...

-- Compact floating missing-blessing card (DaddyPowerCard / DaddyPowerNext).
-- Appears only out of combat when someone needs a blessing; hides via
-- RegisterStateDriver during combat.
local Theme = ns.Theme
local W = ns.W
local Card = {}
ns.Card = Card

BINDING_HEADER_DADDYPOWER = "DaddyPower"
BINDING_NAME_DADDYPOWER_OVERVIEW = "Toggle blessing assignments"
_G["BINDING_NAME_CLICK DaddyPowerNext:LeftButton"] = "Cast next missing blessing"

local CARD_W = 190
local CARD_H = 36
local DEFAULT_POS = { "CENTER", "CENTER", 260, 60 }
local MAX_TOOLTIP_ROWS = 12
local AVATAR_SIZE = 20
local AVATAR_RING = 2
local AVATAR_BASE_X = 54
local AVATAR_STEP_X = 15
local AVATAR_OFFSET_Y = 4

local floor = math.floor
local ipairs = ipairs
local max = math.max
local pcall = pcall
local unpack = unpack

local card
local missingQueue = {}
local skippedName
local lastUnit, lastName, lastSpell, lastBig
local lastCount, lastFill, lastScale, lastVisible, lastDueMask
local dueClasses = {}

local function useKeyDown()
    if GetCVarBool then
        return GetCVarBool("ActionButtonUseKeyDown") == true
    end
    return false
end

local function inlineIcon(path)
    return "|T" .. path .. ":14:14:0:0:64:64:5:59:5:59|t"
end

local function showQueueTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    for i, member in ipairs(missingQueue) do
        if i > MAX_TOOLTIP_ROWS then
            GameTooltip:AddLine("+" .. (#missingQueue - MAX_TOOLTIP_ROWS), 0.6, 0.6, 0.6)
            break
        end
        local r, g, b = Theme.ClassColor(ns.CLASSES[member.c])
        GameTooltip:AddDoubleLine(member.name, inlineIcon(member.spell.icon), r, g, b, 1, 1, 1)
    end
    if self == card.cast then
        if self.big then
            GameTooltip:AddDoubleLine("Shift-click", inlineIcon(self.bigIcon), 0.6, 0.6, 0.6, 1, 1, 1)
        end
        GameTooltip:AddLine("Right-click to skip", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine("Click to assign", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function hideTooltip()
    GameTooltip:Hide()
end

-- Holding Shift over the card previews the Greater Blessing it will cast.
local function paintSpellIcon(cast)
    if cast.hot and cast.big and IsShiftKeyDown() then
        cast.icon:SetTexture(cast.bigIcon)
    else
        cast.icon:SetTexture(cast.small)
    end
end

-- Card construction ---------------------------------------------------------

local function buildCastButton(parent)
    local cast = CreateFrame("Button", "DaddyPowerNext", parent, "SecureActionButtonTemplate")
    cast:SetPoint("TOPLEFT", 4, -1)
    cast:SetPoint("BOTTOMRIGHT", -33, 3)
    cast:RegisterForClicks("AnyDown", "AnyUp")
    -- The * matters: with Shift held, WoW never falls back to a plain "type1".
    cast:SetAttribute("*type1", "spell")

    local hover = cast:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(unpack(Theme.hoverWash))

    local tile = CreateFrame("Frame", nil, cast)
    tile:SetSize(28, 28)
    tile:SetPoint("LEFT", 4, 0)
    cast.icon = tile:CreateTexture(nil, "ARTWORK")
    cast.icon:SetPoint("TOPLEFT", 1, -1)
    cast.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    cast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    W.Border(tile, { 0, 0, 0, 1 }, "OVERLAY")

    cast.name = W.Text(cast, 13)
    cast.name:SetPoint("LEFT", tile, "RIGHT", 8, 0)
    cast.name:SetWidth(CARD_W - 81)

    cast:SetScript("OnEnter", function(self)
        self.hot = true
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
        paintSpellIcon(self)
        showQueueTooltip(self)
        ns.Schedule() -- re-check range before the click
    end)
    cast:SetScript("OnLeave", function(self)
        self.hot = false
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        paintSpellIcon(self)
        hideTooltip()
    end)
    cast:SetScript("OnEvent", paintSpellIcon)
    cast:SetScript("PreClick", function(self, mouse, down)
        if not ns.sim and mouse == "LeftButton" and down == useKeyDown() and not InCombatLockdown() then
            self._aimedInPreClick = true
            ns.Aim(self.target, true, self.big and IsShiftKeyDown())
        end
    end)
    cast:SetScript("PostClick", function(self, mouse, down)
        if mouse == "RightButton" and not down and not InCombatLockdown() then
            skippedName = self.target
            ns.Schedule()
        elseif ns.sim and mouse == "LeftButton" and not down then
            ns.Sim.Cast(self.target, self.big and IsShiftKeyDown())
        elseif mouse == "LeftButton" and down == useKeyDown() and not InCombatLockdown() then
            if self._aimedInPreClick then
                self._aimedInPreClick = nil
            else
                ns.Aim(self.target, true, self.big and IsShiftKeyDown())
            end
            ns.Schedule()
        end
    end)
    return cast
end

local function buildCounterButton(parent)
    -- Counter doubles as the drag handle and the entry point into assignments.
    local side = CreateFrame("Button", nil, parent)
    side:SetPoint("TOPRIGHT", -1, -1)
    side:SetPoint("BOTTOMRIGHT", -1, 3)
    side:SetWidth(32)

    local wash = side:CreateTexture(nil, "HIGHLIGHT")
    wash:SetAllPoints()
    wash:SetColorTexture(unpack(Theme.hoverWash))

    side.count = W.Text(side, 17, Theme.accent, "CENTER")
    side.count:SetPoint("CENTER", 0, 0)

    side:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    side:RegisterForDrag("LeftButton")
    side:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            ns.Settings.Open()
        else
            ns.PlanWindow.Toggle()
        end
    end)
    side:SetScript("OnEnter", showQueueTooltip)
    side:SetScript("OnLeave", hideTooltip)
    side:SetScript("OnDragStart", function()
        if not InCombatLockdown() and not ns.db.locked then
            parent:StartMoving()
        end
    end)
    side:SetScript("OnDragStop", function()
        if InCombatLockdown() then
            return
        end
        parent:StopMovingOrSizing()
        local point, _, relative, x, y = parent:GetPoint()
        ns.db.position = { point, relative, x, y }
    end)
    return side
end

local function buildAvatars(parent)
    -- Classes still missing a blessing, stacked along the top border.
    local avatars = {}
    local baseLevel = parent:GetFrameLevel() or 0
    for i = 1, #ns.CLASSES do
        local avatar = W.Avatar(parent, AVATAR_SIZE, AVATAR_RING)
        avatar:SetPoint("CENTER", parent, "TOPLEFT", AVATAR_BASE_X + (i - 1) * AVATAR_STEP_X, AVATAR_OFFSET_Y)
        avatar:SetFrameLevel(baseLevel + 20 - i) -- left sits in front
        avatar:Hide()
        avatars[i] = avatar
    end
    return avatars
end

local function createCard()
    card = CreateFrame("Frame", "DaddyPowerCard", UIParent)
    card:SetSize(CARD_W, CARD_H)
    card:SetClampedToScreen(true)
    card:SetClampRectInsets(0, 0, 16, 0) -- leave room for the stacked class avatars
    card:SetMovable(true)
    W.Backdrop(card, "raised")

    local pos = ns.db.position or DEFAULT_POS
    card:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])

    -- Class-colored edge: who is next, readable without the name.
    card.strip = card:CreateTexture(nil, "ARTWORK")
    card.strip:SetPoint("TOPLEFT", 1, -1)
    card.strip:SetPoint("BOTTOMLEFT", 1, 1)
    card.strip:SetWidth(3)

    -- Coverage bar along the bottom fills as the group gets blessed.
    local track = card:CreateTexture(nil, "ARTWORK")
    track:SetPoint("BOTTOMLEFT", 4, 1)
    track:SetPoint("BOTTOMRIGHT", -1, 1)
    track:SetHeight(2)
    track:SetColorTexture(0, 0, 0, 0.5)

    card.fill = card:CreateTexture(nil, "ARTWORK", nil, 1)
    card.fill:SetPoint("BOTTOMLEFT", 4, 1)
    card.fill:SetHeight(2)
    card.fill:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.9)

    card.cast = buildCastButton(card)
    card.plan = buildCounterButton(card)
    card.avatars = buildAvatars(card)

    W.TrackAccent(function()
        card.plan.count:SetTextColor(unpack(Theme.accent))
        card.fill:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.9)
    end)
    RegisterStateDriver(card, "visibility", "[combat] hide; show")
end

-- Rendering -----------------------------------------------------------------

local function renderAvatars(queue)
    local mask = 0
    ns.Wipe(dueClasses)
    for i = 1, #queue do
        local classIndex = queue[i].c
        if not dueClasses[classIndex] then
            dueClasses[classIndex] = true
            mask = mask + (2 ^ classIndex)
        end
    end
    if mask == lastDueMask then
        return
    end
    lastDueMask = mask

    local shown = 0
    for classIndex, token in ipairs(ns.CLASSES) do
        if dueClasses[classIndex] then
            shown = shown + 1
            card.avatars[shown]:SetClass(token)
            card.avatars[shown]:Show()
        end
    end
    for i = shown + 1, #card.avatars do
        card.avatars[i]:Hide()
    end
end

-- First in line after a skipped player, preferring whoever is in range.
local function pickNextTarget(queue)
    local count = #queue
    if count == 0 then
        skippedName = nil
        return nil
    end

    local start = 0
    if skippedName then
        for i = 1, count do
            if queue[i].name == skippedName then
                start = i
                break
            end
        end
        if start == 0 then
            skippedName = nil
        end
    end

    local isSpellInRange = C_Spell and C_Spell.IsSpellInRange
    if isSpellInRange then
        for offset = 0, count - 1 do
            local member = queue[((start + offset) % count) + 1]
            if not member.unit then
                return member
            end
            local ok, inRange = pcall(isSpellInRange, member.spell.name, member.unit)
            if not ok or ns.IsSecret(inRange) or inRange ~= false then
                return member
            end
        end
    end
    return queue[(start % count) + 1]
end

local function updateCastAttributes(cast, member)
    local unit = member and member.unit or nil
    local name = member and member.name or nil
    -- Simulated players get no spell so a click can never cast for real.
    local spell = nil
    local big = nil
    if member and not ns.sim then
        spell = member.spell.name
    end
    if member and not member.specific then
        big = member.spell.greater
    end

    -- Unrelated aura changes must never rewrite secure attributes.
    if unit == lastUnit and name == lastName and spell == lastSpell and big == lastBig then
        return
    end
    lastUnit, lastName, lastSpell, lastBig = unit, name, spell, big
    cast.target = name
    cast.big = big
    cast.bigIcon = big and member.spell.greaterIcon or nil
    cast:SetAttribute("unit", unit)
    cast:SetAttribute("spell", spell)
    cast:SetAttribute("shift-spell1", spell and (big or spell) or nil)

    if member then
        local r, g, b = Theme.ClassColor(ns.CLASSES[member.c])
        cast.small = member.spell.icon
        paintSpellIcon(cast)
        cast.name:SetText(name)
        cast.name:SetTextColor(r, g, b)
        card.strip:SetColorTexture(r, g, b, 1)
    end
end

-- Public API ----------------------------------------------------------------

function Card.ResetPosition()
    ns.db.position = nil
    if card and not InCombatLockdown() then
        card:ClearAllPoints()
        card:SetPoint(DEFAULT_POS[1], UIParent, DEFAULT_POS[2], DEFAULT_POS[3], DEFAULT_POS[4])
    end
end

function Card.Render(queue, tracked)
    missingQueue = queue
    if not card then
        createCard()
    end

    if lastScale ~= ns.db.scale then
        lastScale = ns.db.scale
        card:SetScale(lastScale)
    end

    local nextMember = pickNextTarget(queue)
    local visible = nextMember ~= nil and (ns.sim ~= nil or ns.db.solo or IsInGroup())
    if not visible then
        nextMember = nil
    end

    if lastVisible ~= visible then
        lastVisible = visible
        card:SetAlpha(visible and 1 or 0)
        card.plan:SetShown(visible)
        card.cast:SetShown(visible)
    end

    updateCastAttributes(card.cast, nextMember)

    if not visible then
        return
    end

    local count = #queue
    renderAvatars(queue)
    if lastCount ~= count then
        lastCount = count
        if card.plan.count.SetFormattedText then
            card.plan.count:SetFormattedText("%d", count)
        else
            card.plan.count:SetText(count)
        end
    end

    local ratio = (tracked and tracked > 0) and ((tracked - count) / tracked) or 0
    local fill = floor((CARD_W - 5) * ratio + 0.5)
    if lastFill ~= fill then
        lastFill = fill
        card.fill:SetShown(fill > 0)
        card.fill:SetWidth(max(fill, 1))
    end

    if GameTooltip:IsOwned(card.cast) then
        showQueueTooltip(card.cast)
    elseif GameTooltip:IsOwned(card.plan) then
        showQueueTooltip(card.plan)
    end
end
