local _, ns = ...

-- Compact floating missing-blessing card (DaddyPowerCard / DaddyPowerNext).
-- Appears only out of combat when someone needs a blessing (or while in
-- EllesmereUI Unlock Mode / Move Mode for positioning); hides via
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
local DEFAULT_POS = { point = "CENTER", relPoint = "CENTER", x = 260, y = 60 }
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
local type = type
local unpack = unpack

local card
local missingQueue = {}
local lastTracked = 0
local skippedName
local lastUnit, lastName, lastSpell, lastBig
local lastCount, lastFill, lastScale, lastVisible, lastDueMask
local dueClasses = {}

local euiUnlockActive = false
local moveUnlockActive = false
local unlockActive = false
local previewShown = false
local ellesmereRegistered = false
local moverRegistered = false

-- Position helpers ----------------------------------------------------------

local function loadPosition()
    local pos = ns.db and ns.db.position
    if type(pos) ~= "table" then
        return nil
    end
    -- Migrate legacy array format { point, relPoint, x, y } to keyed table for EllesmereUI.
    if not pos.point and pos[1] then
        pos = {
            point = pos[1],
            relPoint = pos[2] or pos[1],
            x = pos[3] or 0,
            y = pos[4] or 0,
        }
        ns.db.position = pos
    end
    if not pos.point then
        return nil
    end
    return pos
end

local function savePosition(point, relPoint, x, y)
    if not (ns.db and point) then
        return
    end
    ns.db.position = {
        point = point,
        relPoint = relPoint or point,
        x = floor((x or 0) + 0.5),
        y = floor((y or 0) + 0.5),
    }
end

local function applyPosition()
    if not card or InCombatLockdown() then
        return
    end
    local pos = loadPosition() or DEFAULT_POS
    card:ClearAllPoints()
    card:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
end

-- Tooltip & icon helpers ----------------------------------------------------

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
    if unlockActive then
        return
    end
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
        if unlockActive then
            return
        end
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
        if not unlockActive and not ns.sim and mouse == "LeftButton" and down == useKeyDown() and not InCombatLockdown() then
            self._aimedInPreClick = true
            ns.Aim(self.target, true, self.big and IsShiftKeyDown())
        end
    end)
    cast:SetScript("PostClick", function(self, mouse, down)
        if unlockActive then
            return
        end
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
        if unlockActive then
            return
        end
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
        local point, _, relPoint, x, y = parent:GetPoint(1)
        savePosition(point, relPoint, x, y)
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

-- EllesmereUI Unlock Mode & Standalone Mover --------------------------------

local function syncUnlockState()
    local nextActive = euiUnlockActive or moveUnlockActive
    if nextActive == unlockActive then
        return
    end
    unlockActive = nextActive
    if card and not InCombatLockdown() then
        Card.Render(missingQueue, lastTracked)
    end
end

local function onEllesmereUnlockChanged(active)
    euiUnlockActive = active == true
    if euiUnlockActive and ns.Mover then
        ns.Mover.OnEllesmereUnlock(true)
    end
    syncUnlockState()
end

local function registerWithMover()
    if moverRegistered or not (ns.Mover and ns.Mover.Register) then
        return
    end
    moverRegistered = true
    ns.Mover.Register({
        key = "DaddyPower_Card",
        label = "Blessing Card",
        resetHint = "Right-click to reset position",
        getFrame = function()
            return card
        end,
        setUnlock = function(on)
            moveUnlockActive = on == true
            syncUnlockState()
        end,
        onDragStop = function(target)
            if target and target.GetPoint then
                local point, _, relPoint, x, y = target:GetPoint(1)
                savePosition(point, relPoint, x, y)
            end
        end,
        onReset = function()
            Card.ResetPosition()
        end,
    })
end

local function registerWithEllesmere()
    if ellesmereRegistered or not card then
        return
    end
    local eui = _G.EllesmereUI
    if not (Theme.ellesmere and type(eui) == "table" and type(eui.RegisterUnlockElements) == "function") then
        return
    end
    ellesmereRegistered = true

    local function savePos(_, point, relPoint, x, y)
        savePosition(point, relPoint, x, y)
    end
    local function clearPos()
        Card.ResetPosition()
    end
    local spec = {
        key = "DaddyPower_Card",
        label = ns.TITLE .. " Card",
        group = ns.TITLE,
        order = 920,
        noSpecLayout = true,
        getFrame = function()
            return card
        end,
        getSize = function()
            return CARD_W, CARD_H
        end,
        savePos = savePos,
        loadPos = loadPosition,
        clearPos = clearPos,
        applyPos = applyPosition,
        savePosition = savePos,
        loadPosition = loadPosition,
        clearPosition = clearPos,
        applyPosition = applyPosition,
    }
    local elem = (type(eui.MakeUnlockElement) == "function") and eui.MakeUnlockElement(spec) or spec
    pcall(eui.RegisterUnlockElements, eui, { elem }, ns.TITLE)
    if type(eui.RegisterUnlockModeListener) == "function" then
        pcall(eui.RegisterUnlockModeListener, eui, "DaddyPower_Card", onEllesmereUnlockChanged)
    end
end

local function createCard()
    card = CreateFrame("Frame", "DaddyPowerCard", UIParent)
    card:SetSize(CARD_W, CARD_H)
    card:SetClampedToScreen(true)
    card:SetClampRectInsets(0, 0, 16, 0) -- leave room for the stacked class avatars
    card:SetMovable(true)
    W.Backdrop(card, "raised")
    applyPosition()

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

    registerWithMover()
    registerWithEllesmere()
    Theme.OnChange(registerWithEllesmere)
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
    -- Simulated players and unlock previews get no spell so clicks cannot cast.
    local spell = nil
    local big = nil
    if member and not ns.sim and not unlockActive then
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

local function renderUnlockPreview()
    previewShown = true
    updateCastAttributes(card.cast, nil)

    local sampleSpell = ns.spells[2] or ns.spells[1] or ns.spells[3]
    card.cast.small = (sampleSpell and sampleSpell.icon) or ns.ICON
    card.cast.icon:SetTexture(card.cast.small)

    local r, g, b = Theme.ClassColor("PALADIN")
    card.cast.name:SetText(ns.me or ns.TITLE)
    card.cast.name:SetTextColor(r, g, b)
    card.strip:SetColorTexture(r, g, b, 1)

    card.plan.count:SetText("3")
    card.fill:SetShown(true)
    card.fill:SetWidth(floor((CARD_W - 5) * 0.65 + 0.5))

    lastDueMask = nil
    for i = 1, #card.avatars do
        card.avatars[i]:Hide()
    end
end

-- Public API ----------------------------------------------------------------

function Card.Init()
    if not card then
        createCard()
    end
    return card
end

function Card.GetFrame()
    return card
end

function Card.ResetPosition()
    if ns.db then
        ns.db.position = nil
    end
    applyPosition()
end

function Card.Render(queue, tracked)
    missingQueue = queue
    lastTracked = tracked or 0
    if not card then
        createCard()
    end

    if lastScale ~= ns.db.scale then
        lastScale = ns.db.scale
        card:SetScale(lastScale)
        if ns.Mover and ns.Mover.IsActive() then
            ns.Mover.RefreshOverlays()
        end
    end

    local nextMember = pickNextTarget(queue)
    local hasRealCard = nextMember ~= nil and (ns.sim ~= nil or ns.db.solo or IsInGroup())
    local showPreview = not hasRealCard and unlockActive
    local visible = hasRealCard or showPreview

    if not hasRealCard then
        nextMember = nil
    end

    if lastVisible ~= visible then
        lastVisible = visible
        card:SetAlpha(visible and 1 or 0)
        card.plan:SetShown(visible)
        card.cast:SetShown(visible)
    end

    if showPreview then
        renderUnlockPreview()
        return
    end

    if previewShown then
        previewShown = false
        lastUnit, lastName, lastSpell, lastBig = nil, nil, nil, nil
        lastCount, lastFill, lastDueMask = nil, nil, nil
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
