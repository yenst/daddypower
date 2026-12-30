local _, ns = ...

-- Compact floating missing-blessing card (DaddyPowerCard / DaddyPowerNext).
-- Appears out of combat when someone needs a blessing or while unlocked
-- for positioning. RegisterStateDriver hides it in combat.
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
local GREATER_CAST = "/cast [@%s,help,nodead] %s"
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

local card, holder
local MOVER = "card"
local missingQueue = {}
local lastTracked = 0
local skippedName
local selectedClass
local hoveredAvatar
local lastUnit, lastName, lastSpell, lastBig
local lastCount, lastFill, lastScale, lastVisible, lastDueMask
local dueClasses = {}

local suiteUnlockActive = false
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
    ns.Daylight.Save(MOVER, ns.db.position)
end

local function applyPosition()
    if not card or InCombatLockdown() then
        return
    end
    if holder then
        card:ClearAllPoints()
        card:SetPoint("CENTER", holder, "CENTER", 0, 0)
        return
    end
    local pos = loadPosition() or DEFAULT_POS
    card:ClearAllPoints()
    card:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
end

-- Tooltip & icon helpers ----------------------------------------------------

function Card.UseKeyDown()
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
            GameTooltip:AddDoubleLine("Right-click", inlineIcon(self.bigIcon), 0.6, 0.6, 0.6, 1, 1, 1)
        end
        GameTooltip:AddLine("Shift-right-click to skip", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine("Click to assign", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function hideTooltip()
    GameTooltip:Hide()
end

local function isCastClick(self, mouse)
    if mouse == "LeftButton" then
        return true
    end
    return mouse == "RightButton" and self.big and not IsShiftKeyDown()
        and not IsAltKeyDown() and not IsControlKeyDown()
end

local function beforeCast(self, mouse, down)
    if unlockActive or ns.sim or InCombatLockdown() or down ~= Card.UseKeyDown() then
        return
    end
    if isCastClick(self, mouse) then
        self._aimedInPreClick = true
        ns.Aim(self.target, true, mouse == "RightButton")
    end
end

local function afterCast(self, mouse, down)
    if unlockActive or InCombatLockdown() then
        return
    end
    -- Decide once per click, even if Shift changes before button release.
    if ns.sim then
        if down then
            return
        end
    elseif down ~= Card.UseKeyDown() then
        return
    end
    if mouse == "RightButton" and IsShiftKeyDown() then
        skippedName = self.target
        ns.Schedule()
    elseif not isCastClick(self, mouse) then
        return
    elseif ns.sim then
        ns.Sim.Cast(self.target, mouse == "RightButton")
    else
        if not self._aimedInPreClick then
            ns.Aim(self.target, true, mouse == "RightButton")
        end
        self._aimedInPreClick = nil
        ns.Schedule()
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
        showQueueTooltip(self)
        ns.Schedule() -- re-check range before the click
    end)
    cast:SetScript("OnLeave", hideTooltip)
    cast:SetScript("PreClick", beforeCast)
    cast:SetScript("PostClick", afterCast)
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
    local target = holder or parent
    side:SetScript("OnDragStart", function()
        if not unlockActive and not InCombatLockdown() and not ns.db.locked then
            W.StartDrag(target)
        end
    end)
    side:SetScript("OnDragStop", function()
        if not W.StopDrag(target) then return end
        local point, _, relPoint, x, y = target:GetPoint(1)
        savePosition(point, relPoint, x, y)
    end)
    return side
end

local function showClassTooltip(self)
    if unlockActive then return end
    hoveredAvatar = self
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.ClassName(self.classIndex))
    for _, member in ipairs(missingQueue) do
        if member.c == self.classIndex then
            GameTooltip:AddDoubleLine(member.name, inlineIcon(member.spell.icon), 1, 1, 1, 1, 1, 1)
        end
    end
    if selectedClass == self.classIndex then
        GameTooltip:AddLine("Click to return to all classes")
    else
        GameTooltip:AddLine("Click to focus this class")
    end
    GameTooltip:Show()
end

local function leaveClass(self)
    if hoveredAvatar ~= self then return end
    hoveredAvatar = nil
    if GameTooltip:IsOwned(self) then hideTooltip() end
end

local function toggleClass(self)
    if unlockActive or InCombatLockdown() then return end
    if selectedClass == self.classIndex then
        selectedClass = nil
    else
        selectedClass = self.classIndex
    end
    skippedName = nil
    lastDueMask = nil
    Card.Render(missingQueue, lastTracked)
end

local function buildAvatars(parent)
    -- Classes still missing a blessing, stacked along the top border.
    local avatars = {}
    local baseLevel = parent:GetFrameLevel() or 0
    for i = 1, #ns.CLASSES do
        local avatar = W.Avatar(parent, AVATAR_SIZE, AVATAR_RING)
        avatar:SetScript("OnClick", toggleClass)
        avatar:SetScript("OnEnter", showClassTooltip)
        avatar:SetScript("OnLeave", leaveClass)
        avatar:SetScript("OnHide", leaveClass)
        avatar:SetPoint("CENTER", parent, "TOPLEFT", AVATAR_BASE_X + (i - 1) * AVATAR_STEP_X, AVATAR_OFFSET_Y)
        avatar:SetFrameLevel(baseLevel + 20 - i) -- left sits in front
        avatar:Hide()
        avatars[i] = avatar
    end
    return avatars
end

-- UI suite unlock modes and standalone mover --------------------------------

local function syncUnlockState()
    local nextActive = suiteUnlockActive or moveUnlockActive
    if nextActive == unlockActive then
        return
    end
    unlockActive = nextActive
    if card and not InCombatLockdown() then
        Card.Render(missingQueue, lastTracked)
        if ns.db.wildBlessings then
            ns.WildButton.Pause()
            ns.Schedule()
        end
    end
end

function Card.OnSuiteUnlock(active)
    suiteUnlockActive = active == true
    if suiteUnlockActive and ns.Mover then
        ns.Mover.OnSuiteUnlock()
    end
    ns.Launcher.SetMoving(suiteUnlockActive)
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
            return holder or card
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
    local elements = { spec, ns.Launcher.UnlockSpec() }
    if type(eui.MakeUnlockElement) == "function" then
        for i, element in ipairs(elements) do
            elements[i] = eui.MakeUnlockElement(element) or element
        end
    end
    pcall(eui.RegisterUnlockElements, eui, elements, ns.TITLE)
    if type(eui.RegisterUnlockModeListener) == "function" then
        pcall(eui.RegisterUnlockModeListener, eui, "DaddyPower_Card", Card.OnSuiteUnlock)
    end
end

local function createCard()
    ns.Launcher.Init()
    holder = ns.Daylight.CardHolder(CARD_W, CARD_H, DEFAULT_POS, loadPosition())
    card = CreateFrame("Frame", "DaddyPowerCard", holder or UIParent)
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
    ns.Daylight.WatchUnlock()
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
            local avatar = card.avatars[shown]
            avatar.classIndex = classIndex
            avatar:SetClass(token)
            avatar:SetSelected(selectedClass == classIndex)
            avatar:Show()
        end
    end
    for i = shown + 1, #card.avatars do
        card.avatars[i]:Hide()
    end
end

local function inRange(member)
    if not member.unit or not (C_Spell and C_Spell.IsSpellInRange) then return true end
    local ok, value = pcall(C_Spell.IsSpellInRange, member.spell.name, member.unit)
    return not ok or ns.IsSecret(value) or value ~= false
end

-- First in line after a skipped player, preferring whoever is in range.
local function pickNextTarget(queue)
    local count = #queue
    if count == 0 then
        skippedName = nil
        selectedClass = nil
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

    local first
    for offset = 0, count - 1 do
        local member = queue[((start + offset) % count) + 1]
        if not selectedClass or member.c == selectedClass then
            first = first or member
            if inRange(member) then return member end
        end
    end
    if first then return first end
    -- The focused class is covered. Resume the whole queue.
    selectedClass = nil
    return pickNextTarget(queue)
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
    -- Give Greater exactly one target, with no default or self-cast fallback.
    -- Plain type2 keeps Shift-right-click reserved for skipping.
    local macro
    if unit and spell and big then
        macro = GREATER_CAST:format(unit, big)
    end
    cast:SetAttribute("type2", macro and "macro" or nil)
    cast:SetAttribute("macrotext2", macro)

    if member then
        local r, g, b = Theme.ClassColor(ns.CLASSES[member.c])
        cast.small = member.spell.icon
        cast.icon:SetTexture(cast.small)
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

function Card.IsUnlocked()
    return unlockActive
end

function Card.ResetPosition()
    if ns.db then
        ns.db.position = nil
    end
    if not ns.Daylight.Reset(MOVER) then applyPosition() end
end

function Card.Render(queue, tracked)
    if InCombatLockdown() then return end
    missingQueue = queue
    lastTracked = tracked or 0
    if not card then
        createCard()
    end

    if lastScale ~= ns.db.scale then
        lastScale = ns.db.scale
        card:SetScale(lastScale)
        if holder and holder:GetWidth() ~= CARD_W * lastScale then
            holder:SetSize(CARD_W * lastScale, CARD_H * lastScale)
            ns.Daylight.Save(MOVER)
        end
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
        if lastDueMask then
            for _, avatar in ipairs(card.avatars) do avatar:Hide() end
            lastDueMask = nil
        end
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
    elseif hoveredAvatar and GameTooltip:IsOwned(hoveredAvatar) then
        showClassTooltip(hoveredAvatar)
    end
end
