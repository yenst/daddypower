local _, ns = ...

-- Assignments window (DaddyPowerPlan): per-class blessing grid, aura selector,
-- Boss Judgement slots with Paladin picker, and synced Paladin portrait tabs.
local Theme = ns.Theme
local W = ns.W
local PlanWindow = {}
ns.PlanWindow = PlanWindow

local PAD = 12
local CELL_W = 152
local CELL_H = 44
local GAP = 6
local SECTION_GAP = 12
local AURA_SIZE = 36
local AURA_STEP = 41
local HEADER_ICON_SIZE = 22
local HEADER_ICON_GAP = 2
local JUDGE_H = 36
local BODY_H = 3 * CELL_H + 2 * GAP + SECTION_GAP + AURA_SIZE + SECTION_GAP + JUDGE_H + PAD

local TAB_SIZE = 36
local TAB_GAP = 4
local TAB_ROWS = 7
local PICK_W = 150
local PICK_H = 22
local PICK_ROWS = 10
local MEMBER_W = 260
local MEMBER_H = 26
local MEMBER_ICON = 22
local TAKEN_CLASS_STRIDE = 8

local BLESSING_ORDER = { 2, 1, 3 } -- Might, Wisdom, Kings
local FALLBACK_ICONS = {
    "Spell_Holy_SealOfWisdom",
    "Spell_Holy_FistOfJustice",
    "Spell_Magic_MageArmor",
}
local ICON_PREFIX = "Interface\\Icons\\"
local PEER_COLOR = { 0.36, 0.78, 1 }

local STATE_META = {
    ok = { "Covered", "good" },
    due = { "Missing", "accent" },
    away = { "Away", "dim" },
    dead = { "Dead", "bad" },
    unknown = { "Unknown", "dim" },
}

local ceil = math.ceil
local floor = math.floor
local ipairs = ipairs
local min = math.min
local pairs = pairs
local pcall = pcall
local tableInsert = table.insert
local tableSort = table.sort
local unpack = unpack

local panel
local picker
local flyout
local memberRows = {}
local selectedPaladin
local pendingOpen = false
local lastPanelScale
local membersRef = {}

local rows = {}
local auraButtons = {}
local bossSlots = {}
local pickerChoices = {}
local tabs = {}
local tabNames = {}
local takenSlots = {}
local classTotal = {}
local classDue = {}

-- Helpers -------------------------------------------------------------------

local function getPlan(name)
    if name == ns.me then
        return ns.db
    end
    return ns.peers[name]
end

local function getSelectedPlan()
    if not getPlan(selectedPaladin) then
        selectedPaladin = ns.me
    end
    return selectedPaladin, getPlan(selectedPaladin)
end

local function knowsSpell(name, kind, id)
    if name == ns.me then
        if kind == "auras" then
            return ns.auras[id] ~= nil and ns.auras[id].rank ~= nil
        end
        return ns.spells[id] ~= nil
    end
    local peer = ns.peers[name]
    local known = peer and peer[kind]
    return not known or known[id] == true
end

local function addOtherPaladinLines(kind, classIndex, id, isClash)
    local color = isClash and Theme.bad or PEER_COLOR
    local function maybeAdd(name, plan)
        if name == selectedPaladin then
            return
        end
        local matches = (kind == "aura") and (plan.aura == id) or (plan.assign[classIndex] == id)
        if matches then
            GameTooltip:AddLine(name, color[1], color[2], color[3])
        end
    end
    maybeAdd(ns.me, ns.db)
    for name, peer in pairs(ns.peers) do
        maybeAdd(name, peer)
    end
end

local function hideTooltip()
    GameTooltip:Hide()
end

-- Tooltips & click handlers -------------------------------------------------

local function classTooltip(row)
    local classIndex = row.c
    local activeName, activePlan = getSelectedPlan()
    local overrides = activePlan.normal[classIndex]
    GameTooltip:SetText(ns.ClassName(classIndex), Theme.ClassColor(ns.CLASSES[classIndex]))
    local anyMember = false
    for _, member in ipairs(membersRef) do
        if member.c == classIndex then
            anyMember = true
            -- Coverage is only tracked for your own blessings.
            local meta = STATE_META[member.state]
            local label = "Unassigned"
            local color = Theme.dim
            if meta then
                label = meta[1]
                color = Theme[meta[2]]
            elseif member.id then
                label = "Not learned"
            end
            local id = overrides and overrides[member.name]
            if activeName ~= ns.me then
                label = ns.BLESSING_LABELS[id or activePlan.assign[classIndex]] or "Unassigned"
                if id then label = label .. " (override)" end
                color = Theme.muted
            elseif id then
                label = ns.BLESSING_LABELS[id] .. "  ·  " .. label
            end
            GameTooltip:AddDoubleLine(member.name, label, 1, 1, 1, color[1], color[2], color[3])
        end
    end
    if not anyMember then
        GameTooltip:AddLine("Nobody in the group", 0.6, 0.6, 0.6)
    end
    for name, peer in pairs(ns.peers) do
        if peer.assign[classIndex] then
            GameTooltip:AddDoubleLine(name, ns.BLESSING_LABELS[peer.assign[classIndex]],
                PEER_COLOR[1], PEER_COLOR[2], PEER_COLOR[3], 0.82, 0.82, 0.82)
        end
    end
    if anyMember then GameTooltip:AddLine("Click for individual overrides") end
    if (activePlan.assign[classIndex] or overrides) and ns.Sync.CanControl(activeName) then
        GameTooltip:AddLine("Right-click to clear class and overrides", 0.6, 0.6, 0.6)
    end
end

local function blessingTooltip(btn)
    local activeName, activePlan = getSelectedPlan()
    GameTooltip:SetText(ns.BLESSING_LABELS[btn.id], 1, 1, 1)
    addOtherPaladinLines("assign", btn.c, btn.id, activePlan.assign[btn.c] == btn.id)
    if not knowsSpell(activeName, "spells", btn.id) then
        GameTooltip:AddLine("Not learned", 0.6, 0.6, 0.6)
    end
    if ns.Sync.CanControl(activeName) then
        GameTooltip:AddLine("Scroll to change blessing", 0.6, 0.6, 0.6)
    end
end

local function auraTooltip(btn)
    local activeName, activePlan = getSelectedPlan()
    local aura = ns.auras[btn.id]
    GameTooltip:SetText((aura and aura.name) or "Aura", 1, 1, 1)
    addOtherPaladinLines("aura", nil, btn.id, activePlan.aura == btn.id)
    if not knowsSpell(activeName, "auras", btn.id) then
        GameTooltip:AddLine("Not learned", 0.6, 0.6, 0.6)
    end
end

local function setBlessing(classIndex, blessingID)
    if InCombatLockdown() then
        return
    end
    local activeName, activePlan = getSelectedPlan()
    if not ns.Sync.CanControl(activeName) then
        return
    end
    if blessingID and not knowsSpell(activeName, "spells", blessingID) then
        return
    end
    if activeName ~= ns.me then
        ns.Sync.AssignPeer(activeName, classIndex, blessingID)
        return
    end
    if not blessingID then
        ns.Sync.ClearOverrides(classIndex)
    end
    activePlan.assign[classIndex] = blessingID
    ns.Sync.BroadcastBlessings()
    ns.Refresh()
end

local function onChooseBlessing(btn, mouse)
    if mouse == "RightButton" then
        setBlessing(btn.c, nil)
    else
        setBlessing(btn.c, btn.id)
    end
end

local function cycleBlessing(self, delta)
    if InCombatLockdown() or delta == 0 then return end
    local name, plan = getSelectedPlan()
    if not ns.Sync.CanControl(name) then return end
    local current = plan.assign[self.c]
    local step = delta > 0 and -1 or 1
    local start = step > 0 and 0 or 1
    for i, id in ipairs(BLESSING_ORDER) do
        if id == current then start = i end
    end
    for offset = 1, #BLESSING_ORDER do
        local id = BLESSING_ORDER[(start - 1 + step * offset) % #BLESSING_ORDER + 1]
        if id ~= current and knowsSpell(name, "spells", id) then
            setBlessing(self.c, id)
            return
        end
    end
end

local function enableCycling(widget, classIndex)
    widget.c = classIndex
    widget:EnableMouseWheel(true)
    widget:SetScript("OnMouseWheel", cycleBlessing)
end

-- Individual blessings ------------------------------------------------------

local function overrideTooltip(btn)
    local owner, plan = getSelectedPlan()
    local c = flyout.c
    local overrides = plan.normal[c]
    local id = overrides and overrides[btn.memberName]
    GameTooltip:SetText(btn.memberName, Theme.ClassColor(ns.CLASSES[c]))
    GameTooltip:AddLine("Class default: " .. (ns.BLESSING_LABELS[plan.assign[c]] or "None"))
    if id then GameTooltip:AddLine("Override: " .. ns.BLESSING_LABELS[id]) end
    if not ns.Sync.CanControl(owner) then
        GameTooltip:AddLine("View only")
        return
    end
    if not knowsSpell(owner, "spells", btn.id) then
        GameTooltip:AddLine("Not learned")
    elseif btn.id == id then
        GameTooltip:AddLine("Click to restore class default")
    else
        GameTooltip:AddLine("Click for " .. ns.BLESSING_LABELS[btn.id])
    end
    if id then GameTooltip:AddLine("Right-click to restore class default") end
end

local function chooseOverride(btn, mouse)
    if InCombatLockdown() or not flyout:IsShown() then return end
    local owner, plan = getSelectedPlan()
    local member = ns.byName[btn.memberName]
    if owner ~= flyout.owner or not member or member.c ~= flyout.c then return end
    local overrides = plan.normal[member.c]
    local id = btn.id
    if mouse == "RightButton" or (overrides and overrides[member.name] == id) then
        id = nil
    elseif not knowsSpell(owner, "spells", id) then
        return
    end
    ns.Sync.AssignOverride(owner, member.c, member.name, id)
end

local function createMemberRow(index)
    local item = CreateFrame("Frame", nil, flyout)
    item:SetSize(MEMBER_W, MEMBER_H)
    item:SetPoint("TOPLEFT", GAP, -MEMBER_H * index - GAP)
    item.mark = item:CreateTexture(nil, "ARTWORK")
    item.mark:SetSize(2, MEMBER_ICON)
    item.mark:SetPoint("LEFT")
    item.label = W.Text(item, 12)
    item.label:SetPoint("LEFT", GAP, 0)
    item.label:SetPoint("RIGHT", -#BLESSING_ORDER * MEMBER_H - GAP, 0)
    item.label:SetWordWrap(false)
    item.buttons = {}
    for j, id in ipairs(BLESSING_ORDER) do
        local btn = W.Tile(item, MEMBER_ICON, chooseOverride, overrideTooltip)
        btn.id = id
        btn:SetPoint("RIGHT", (j - #BLESSING_ORDER) * MEMBER_H, 0)
        local spell = ns.spells[id]
        btn.icon:SetTexture((spell and spell.icon) or (ICON_PREFIX .. FALLBACK_ICONS[id]))
        item.buttons[id] = btn
    end
    memberRows[index] = item
    return item
end

local function renderMember(index, member, plan, editable)
    local item = memberRows[index] or createMemberRow(index)
    local overrides = plan.normal[member.c]
    local id = overrides and overrides[member.name]
    if item.name ~= member.name or item.c ~= member.c then
        item.name, item.c = member.name, member.c
        item.label:SetText(member.name)
        item.label:SetTextColor(Theme.ClassColor(ns.CLASSES[member.c]))
    end
    item.mark:SetColorTexture(unpack(Theme.accent))
    item.mark:SetShown(id ~= nil)
    for choice, btn in pairs(item.buttons) do
        btn.memberName = member.name
        local inherited = not id and choice == plan.assign[member.c]
        local alpha = 1
        if inherited or not editable then alpha = 0.55 end
        if btn._lastAlpha ~= alpha then
            btn._lastAlpha = alpha
            btn:SetAlpha(alpha)
        end
        btn:SetState(choice == id or inherited, not knowsSpell(flyout.owner, "spells", choice))
        if GameTooltip:IsOwned(btn) then
            overrideTooltip(btn)
            GameTooltip:Show()
        end
    end
    item:Show()
end

local function renderFlyout(owner, plan)
    if not flyout or not flyout:IsShown() then return end
    local c = flyout.c
    local total = classTotal[c]
    if owner ~= flyout.owner or total == 0 then
        flyout:Hide()
        return
    end
    local pages = ceil(total / PICK_ROWS)
    local page = min(flyout.page, pages)
    if flyout.pages ~= pages or flyout.displayPage ~= page then
        flyout.pages, flyout.page, flyout.displayPage = pages, page, page
        flyout.nextPage.text:SetText(page .. "/" .. pages .. " >")
        flyout.nextPage:SetShown(pages > 1)
    end
    local offset = (page - 1) * PICK_ROWS
    local count = 0
    local editable = ns.Sync.CanControl(owner)
    for _, member in ipairs(membersRef) do
        if member.c == c then
            count = count + 1
            if count > offset then renderMember(count - offset, member, plan, editable) end
            if count == offset + PICK_ROWS then break end
        end
    end
    local visible = count - offset
    for i = visible + 1, #memberRows do memberRows[i]:Hide() end
    if flyout.visible ~= visible then
        flyout.visible = visible
        flyout:SetSize(MEMBER_W + 2 * GAP, (visible + 1) * MEMBER_H + 2 * GAP)
    end
end

local function createFlyout()
    flyout = W.Panel(panel, { 0.05, 0.05, 0.05, 0.98 }, Theme.borderControl)
    flyout:SetFrameStrata("FULLSCREEN_DIALOG")
    flyout:SetClampedToScreen(true)
    flyout:EnableMouse(true)
    flyout.title = W.Text(flyout, 12, Theme.accent)
    flyout.title:SetPoint("TOPLEFT", PAD, -PAD)
    local close = W.Button(flyout, "X", MEMBER_ICON, MEMBER_ICON, function() flyout:Hide() end)
    close:SetPoint("TOPRIGHT", -GAP, -GAP)
    flyout.nextPage = W.Button(flyout, "", 54, MEMBER_ICON, function()
        flyout.page = flyout.page % flyout.pages + 1
        renderFlyout(getSelectedPlan())
    end)
    flyout.nextPage:SetPoint("RIGHT", close, "LEFT", -GAP, 0)
end

local function onClassTileClick(self, mouse)
    if InCombatLockdown() then return end
    local wasOpen = flyout and flyout:IsShown() and flyout.c == self.c
    if flyout then flyout:Hide() end
    if mouse == "RightButton" then
        onChooseBlessing(self, mouse)
        return
    end
    if wasOpen or classTotal[self.c] == 0 then return end
    picker:Hide()
    hideTooltip()
    if not flyout then createFlyout() end
    flyout.c, flyout.owner, flyout.page = self.c, selectedPaladin, 1
    flyout.title:SetText(ns.ClassName(self.c) .. " overrides")
    flyout:ClearAllPoints()
    flyout:SetPoint("BOTTOMLEFT", self, "TOPLEFT", 0, GAP)
    flyout:Show()
    renderFlyout(getSelectedPlan())
end

-- Auras and Judgements ------------------------------------------------------

local function onChooseAura(btn, mouse)
    if InCombatLockdown() then
        return
    end
    local activeName = getSelectedPlan()
    if not ns.Sync.CanControl(activeName) then
        return
    end
    local auraID = btn.id
    if mouse == "RightButton" then
        auraID = nil
    elseif not knowsSpell(activeName, "auras", auraID) then
        return
    end
    if activeName == ns.me then
        ns.Sync.SetAura(auraID)
    else
        ns.Sync.AssignPeerAura(activeName, auraID)
    end
end

-- Boss Judgement slots & Paladin picker -------------------------------------

local function onPickJudge(btn)
    if InCombatLockdown() then
        return
    end
    local present = false
    for _, member in ipairs(membersRef) do
        if member.name == btn.player and member.c == ns.PALADIN_CLASS_ID then
            present = true
            break
        end
    end
    if not present then
        picker:Hide()
        return
    end
    ns.Judgements.Assign(picker.slot, btn.player)
    picker:Hide()
end

local function createPickerChoice(index)
    local item = CreateFrame("Button", nil, picker)
    item:SetSize(PICK_W, PICK_H)
    local col = floor((index - 1) / PICK_ROWS)
    local row = (index - 1) % PICK_ROWS
    item:SetPoint("TOPLEFT", 3 + col * PICK_W, -3 - row * PICK_H)

    local wash = item:CreateTexture(nil, "HIGHLIGHT")
    wash:SetAllPoints()
    wash:SetColorTexture(unpack(Theme.hoverWash))

    item.mark = item:CreateTexture(nil, "ARTWORK")
    item.mark:SetPoint("TOPLEFT", 0, -3)
    item.mark:SetPoint("BOTTOMLEFT", 0, 3)
    item.mark:SetWidth(2)

    item.text = W.Text(item, 11)
    item.text:SetPoint("LEFT", 8, 0)
    item.text:SetPoint("RIGHT", -6, 0)
    item:SetScript("OnClick", onPickJudge)
    return item
end

local function onBossSlotClick(btn, mouse)
    if InCombatLockdown() then
        return
    end
    local wasSameSlot = picker:IsShown() and picker.slot == btn.id
    if flyout then flyout:Hide() end
    picker:Hide()
    if mouse == "RightButton" then
        ns.Judgements.Assign(btn.id, nil)
        return
    end
    if wasSameSlot then
        return
    end

    picker.slot = btn.id
    local count = 0
    local r, g, b = Theme.ClassColor("PALADIN")
    for _, member in ipairs(membersRef) do
        if member.c == ns.PALADIN_CLASS_ID then
            count = count + 1
            local item = pickerChoices[count]
            if not item then
                item = createPickerChoice(count)
                pickerChoices[count] = item
            end
            local isAssigned = ns.judges[btn.id] == member.name
            item.player = member.name
            item.text:SetText(member.name)
            item.text:SetTextColor(r, g, b)
            item.mark:SetColorTexture(unpack(Theme.accent))
            item.mark:SetShown(isAssigned)
            item:Show()
        end
    end
    for i = count + 1, #pickerChoices do
        pickerChoices[i]:Hide()
    end
    if count == 0 then
        return
    end

    picker:SetSize(ceil(count / PICK_ROWS) * PICK_W + 6, min(PICK_ROWS, count) * PICK_H + 6)
    picker:ClearAllPoints()
    picker:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    picker:Show()
end

local function createBossSlot(parent, index, spellID)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(CELL_W, JUDGE_H)
    W.Backdrop(btn, "inset")
    btn.id = index

    local tile = CreateFrame("Frame", nil, btn)
    tile:SetSize(28, 28)
    tile:SetPoint("LEFT", 4, 0)
    local info = C_Spell.GetSpellInfo(spellID)
    local icon = tile:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetTexture((info and info.iconID) or W.QUESTION)
    W.Border(tile, { 0, 0, 0, 1 }, "OVERLAY")

    local wash = btn:CreateTexture(nil, "HIGHLIGHT")
    wash:SetAllPoints()
    wash:SetColorTexture(unpack(Theme.hoverWash))

    btn.mark = btn:CreateTexture(nil, "OVERLAY")
    btn.mark:SetPoint("TOPLEFT", 1, -1)
    btn.mark:SetPoint("BOTTOMLEFT", 1, 1)
    btn.mark:SetWidth(2)
    btn.mark:SetColorTexture(unpack(Theme.accent))

    btn.player = W.Text(btn, 12)
    btn.player:SetPoint("LEFT", tile, "RIGHT", 8, 0)
    btn.player:SetWidth(CELL_W - 66)

    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(W.IconPath("down"))
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -8, 0)
    arrow:SetVertexColor(1, 1, 1, 0.5)
    W.TrackAccent(function()
        arrow:SetTexture(W.IconPath("down"))
    end)

    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", onBossSlotClick)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Judgement of " .. ns.JUDGE_LABELS[index], 1, 1, 1)
        if ns.judges[index] then
            GameTooltip:AddLine(ns.judges[index], Theme.ClassColor("PALADIN"))
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", hideTooltip)
    return btn
end

-- Paladin portrait tabs -----------------------------------------------------

local function paintTab(t, force)
    local isSelected = t.paladin == selectedPaladin
    local isLocked = not ns.Sync.CanControl(t.paladin)
    local isHovered = t.hover == true
    if not force
        and t._paintedOn == isSelected
        and t._paintedLocked == isLocked
        and t._paintedHover == isHovered
    then
        return
    end
    t._paintedOn = isSelected
    t._paintedLocked = isLocked
    t._paintedHover = isHovered

    local iconAlpha = 0.65
    if isSelected or isHovered then
        iconAlpha = 1
    elseif isLocked then
        iconAlpha = 0.4
    end
    t.icon:SetAlpha(iconAlpha)
    t.icon:SetDesaturated(isLocked)

    local borderColor = Theme.borderControl
    if isSelected then
        borderColor = Theme.accent
    elseif isHovered then
        borderColor = Theme.muted
    end
    t:SetBorderColor(borderColor)

    if isSelected then
        t.bar:SetColorTexture(unpack(Theme.accent))
        t.wash:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.1)
    end
    t.bar:SetShown(isSelected)
    t.wash:SetShown(isSelected)
end

-- Live portrait when in range, stand-in art in simulation, otherwise the class
-- icon with an initial so Paladins stay distinguishable.
local function updateTabPortrait(t)
    local shown = false
    if t.art then
        shown = t.icon:SetTexture(t.art) ~= false
    elseif t.near then
        shown = pcall(SetPortraitTexture, t.icon, t.unit)
    end
    if shown then
        t.icon:SetTexCoord(0.15, 0.85, 0.15, 0.85) -- square inside the circular portrait
        t.initial:SetText("")
    else
        W.ClassIcon(t.icon, "PALADIN")
        local initial = ns.FirstName(t.paladin):match("^[%z\1-\127\194-\244][\128-\191]*") or ""
        t.initial:SetText(initial)
    end
end

local function createTab(index)
    local btn = CreateFrame("Button", nil, panel)
    btn:SetSize(TAB_SIZE, TAB_SIZE)
    local col = floor((index - 1) / TAB_ROWS)
    local row = (index - 1) % TAB_ROWS
    btn:SetPoint("TOPRIGHT", panel, "TOPLEFT",
        -2 - col * (TAB_SIZE + TAB_GAP),
        -W.TITLE_BAR_HEIGHT - 10 - row * (TAB_SIZE + TAB_GAP))
    W.Backdrop(btn, Theme.bgRaised, Theme.borderControl)

    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetPoint("TOPLEFT", 2, -2)
    btn.icon:SetPoint("BOTTOMRIGHT", -2, 2)

    btn.wash = btn:CreateTexture(nil, "ARTWORK", nil, 1)
    btn.wash:SetAllPoints()

    btn.bar = btn:CreateTexture(nil, "OVERLAY")
    btn.bar:SetPoint("TOPRIGHT", -1, -2)
    btn.bar:SetPoint("BOTTOMRIGHT", -1, 2)
    btn.bar:SetWidth(2)

    btn.initial = W.Text(btn, 16, nil, "CENTER")
    W.SetFont(btn.initial, 16, "OUTLINE")
    btn.initial:SetPoint("CENTER")

    btn:SetScript("OnClick", function(self)
        if InCombatLockdown() then
            return
        end
        selectedPaladin = self.paladin
        picker:Hide()
        -- Render immediately so an aura tile can never cast for the previous tab.
        PlanWindow.Render(membersRef)
    end)
    btn:SetScript("OnEnter", function(self)
        self.hover = true
        paintTab(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.paladin, Theme.ClassColor("PALADIN"))
        if not ns.Sync.CanControl(self.paladin) then
            GameTooltip:AddLine("View only: needs lead, assist or Free Assignment", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        self.hover = false
        paintTab(self)
        hideTooltip()
    end)
    return btn
end

local function resolveTabUnit(name)
    if name == ns.me then
        return "player"
    end
    local cached = ns.byName[name]
    if cached then
        return cached.unit
    end
    for _, member in ipairs(membersRef) do
        if member.name == name then
            return member.unit
        end
    end
    return nil
end

local function renderTabs()
    local activeName = getSelectedPlan()
    ns.Wipe(tabNames)
    for name in pairs(ns.peers) do
        tabNames[#tabNames + 1] = name
    end
    tableSort(tabNames)
    tableInsert(tabNames, 1, ns.me)

    local count = (#tabNames > 1) and #tabNames or 0
    for i = 1, count do
        local t = tabs[i]
        if not t then
            t = createTab(i)
            tabs[i] = t
        end
        local name = tabNames[i]
        local unit = resolveTabUnit(name)
        local near = unit ~= nil and ns.Flag(UnitIsVisible, unit, false)
        local art = ns.sim and ns.sim.portraits[name] or nil
        if t.paladin ~= name or t.unit ~= unit or t.near ~= near or t.art ~= art then
            t.paladin, t.unit, t.near, t.art = name, unit, near, art
            updateTabPortrait(t)
        end
        paintTab(t)
        t:Show()
    end
    for i = count + 1, #tabs do
        tabs[i]:Hide()
    end

    local whoText = (count > 0) and ns.FirstName(activeName) or ""
    if panel._whoText ~= whoText then
        panel._whoText = whoText
        panel.who:SetText(whoText)
    end
    local columns = ceil(count / TAB_ROWS)
    if panel.columns ~= columns then
        panel.columns = columns
        panel:SetClampRectInsets(-columns * (TAB_SIZE + TAB_GAP), 0, 24, 0) -- keep tabs on screen
    end
end

-- Window construction -------------------------------------------------------

local function buildClassGrid(body)
    for classIndex, token in ipairs(ns.CLASSES) do
        local cell = W.Panel(body, "inset")
        enableCycling(cell, classIndex)
        cell:SetSize(CELL_W, CELL_H)
        local col = (classIndex - 1) % 3
        local rowIdx = floor((classIndex - 1) / 3)
        cell:SetPoint("TOPLEFT", PAD + col * (CELL_W + GAP), -rowIdx * (CELL_H + GAP))

        local row = W.Tile(cell, 34, onClassTileClick, classTooltip)
        row:SetPoint("LEFT", 5, 0)
        enableCycling(row, classIndex)
        row.vivid = true
        W.ClassIcon(row.icon, token)

        row.count = W.Text(row, 10, Theme.text, "RIGHT")
        W.SetFont(row.count, 10, "OUTLINE")
        row.count:SetPoint("BOTTOMRIGHT", -2, 3)
        row.overrideMark = W.Text(row, 12, Theme.accent)
        W.SetFont(row.overrideMark, 12, "OUTLINE")
        row.overrideMark:SetPoint("TOPLEFT", 2, -2)
        row.overrideMark:SetText("*")

        row.buttons = {}
        for j, blessingID in ipairs(BLESSING_ORDER) do
            local spell = ns.spells[blessingID]
            local btn = W.Tile(cell, 32, onChooseBlessing, blessingTooltip)
            btn:SetPoint("LEFT", 46 + (j - 1) * 34, 0)
            btn.icon:SetTexture((spell and spell.icon) or (ICON_PREFIX .. FALLBACK_ICONS[blessingID]))
            enableCycling(btn, classIndex)
            btn.id = blessingID
            row.buttons[blessingID] = btn
        end
        rows[classIndex] = row
    end
end

local function buildAutoButton(bar, syncBtn)
    local btn = W.GlyphButton(bar, "autoAssign", HEADER_ICON_SIZE, function()
        if InCombatLockdown() then return end
        local assigned, total = ns.Sync.AutoAssign()
        ns.Print("Auto Assign filled " .. assigned .. " of " .. total .. " class blessing slots.")
    end, nil, true)
    btn:SetPoint("RIGHT", syncBtn, "LEFT", -HEADER_ICON_GAP, 0)
    btn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Auto Assign Blessings")
        GameTooltip:AddLine("Replace class blessings for all Paladins you can edit.")
        GameTooltip:AddLine("Split Kings, Wisdom and Might using synced spells.")
        GameTooltip:AddLine("Keeps individual overrides, auras and Judgements.")
        GameTooltip:Show()
    end)
    return btn
end

local function createPanel()
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:SetAllPoints()
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")

    local width = PAD * 2 + CELL_W * 3 + GAP * 2
    panel = W.Window("DaddyPowerPlan", holder, width, W.TITLE_BAR_HEIGHT + 10 + BODY_H)

    local settingsBtn = W.GlyphButton(panel.bar, "settings", HEADER_ICON_SIZE, function()
        if not InCombatLockdown() then panel:Hide() end
        ns.Settings.Open()
    end, "Settings", true)
    settingsBtn:SetPoint("RIGHT", -26, 0)

    local syncBtn = W.GlyphButton(panel.bar, "sync", HEADER_ICON_SIZE, function()
        ns.Sync.Request()
        ns.Sync.Broadcast()
    end, "Sync", true)
    syncBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -HEADER_ICON_GAP, 0)
    panel.autoAssign = buildAutoButton(panel.bar, syncBtn)

    panel.who = W.Text(panel.bar, 13)
    panel.who:SetPoint("LEFT", panel.title, "RIGHT", 10, 0)
    panel.who:SetTextColor(Theme.ClassColor("PALADIN"))

    panel.sim = W.Text(panel.bar, 11, PEER_COLOR)
    panel.sim:SetPoint("RIGHT", panel.autoAssign, "LEFT", -8, 0)
    panel.sim:SetText("Simulation")

    local body = CreateFrame("Frame", nil, panel)
    body:SetSize(width, BODY_H)
    body:SetPoint("TOPLEFT", 0, -W.TITLE_BAR_HEIGHT - 10)

    buildClassGrid(body)

    local y = 3 * CELL_H + 2 * GAP + SECTION_GAP
    for i, aura in ipairs(ns.auras) do
        local btn = W.Tile(body, AURA_SIZE, onChooseAura, auraTooltip, true)
        btn:SetPoint("TOPLEFT", PAD + (i - 1) * AURA_STEP, -y)
        btn.icon:SetTexture(aura.icon or W.QUESTION)
        btn.id = i
        auraButtons[i] = btn
    end

    y = y + AURA_SIZE + SECTION_GAP
    for i, spellID in ipairs(ns.JUDGE_SPELLS) do
        local btn = createBossSlot(body, i, spellID)
        btn:SetPoint("TOPLEFT", PAD + (i - 1) * (CELL_W + GAP), -y)
        bossSlots[i] = btn
    end

    picker = W.Panel(panel, { 0.05, 0.05, 0.05, 0.98 }, Theme.borderControl)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker:Hide()

    panel:SetScript("OnShow", function(self)
        self:RegisterEvent("UNIT_PORTRAIT_UPDATE")
    end)
    panel:SetScript("OnHide", function(self)
        if flyout then flyout:Hide() end
        self:UnregisterEvent("UNIT_PORTRAIT_UPDATE")
        for _, t in ipairs(tabs) do
            t.paladin = nil -- redraw portraits on next open
        end
        picker:Hide()
    end)
    panel:SetScript("OnEvent", function(_, _, unit)
        if ns.IsSecret(unit) then
            return
        end
        for _, t in ipairs(tabs) do
            if t.unit == unit and t:IsShown() then
                updateTabPortrait(t)
            end
        end
    end)

    W.TrackAccent(function()
        for _, t in ipairs(tabs) do
            if t:IsShown() then
                paintTab(t, true)
            end
        end
        for _, btn in ipairs(bossSlots) do
            btn.mark:SetColorTexture(unpack(Theme.accent))
        end
    end)
end

-- Rendering helpers ---------------------------------------------------------

local function markPlanTaken(plan)
    for classIndex = 1, #ns.CLASSES do
        local blessingID = plan.assign[classIndex]
        if blessingID then
            takenSlots[classIndex * TAKEN_CLASS_STRIDE + blessingID] = true
        end
    end
    if plan.aura then
        takenSlots[-plan.aura] = true
    end
end

local function tallyRosterClasses(roster)
    for classIndex = 1, #ns.CLASSES do
        classTotal[classIndex] = 0
        classDue[classIndex] = 0
    end
    for i = 1, #roster do
        local member = roster[i]
        local classIndex = member.c
        classTotal[classIndex] = classTotal[classIndex] + 1
        if member.state == "due" then
            classDue[classIndex] = classDue[classIndex] + 1
        end
    end
end

local function renderClassGrid(activeName, activePlan, isOwn, controlAlpha)
    for classIndex, row in ipairs(rows) do
        local total = classTotal[classIndex]
        local due = classDue[classIndex]
        if row.total ~= total then
            local r, g, b = Theme.ClassColor(ns.CLASSES[classIndex])
            row.total = total
            row.faint = total == 0
            row.count:SetText(total > 0 and total or "")
            row:SetEdge(r, g, b, total > 0 and 1 or 0.3)
        end
        row:SetPip((isOwn and due > 0) and Theme.accent or nil)
        row.overrideMark:SetShown(activePlan.normal[classIndex] ~= nil)

        local chosen = activePlan.assign[classIndex]
        for blessingID, btn in pairs(row.buttons) do
            if btn._lastAlpha ~= controlAlpha then
                btn._lastAlpha = controlAlpha
                btn:SetAlpha(controlAlpha)
            end
            btn:SetState(chosen == blessingID, not knowsSpell(activeName, "spells", blessingID))
            local pipColor = nil
            if takenSlots[classIndex * TAKEN_CLASS_STRIDE + blessingID] then
                pipColor = (chosen == blessingID) and Theme.bad or PEER_COLOR
            end
            btn:SetPip(pipColor)
        end

        if GameTooltip:IsOwned(row) then
            classTooltip(row)
            GameTooltip:Show()
        end
    end
end

local function renderAuras(activeName, activePlan, isOwn, controlAlpha)
    for i, btn in ipairs(auraButtons) do
        local aura = ns.auras[i]
        -- Only your own tab binds a real cast; peer tabs only assign.
        local spellName = nil
        if isOwn and not ns.sim and aura and aura.rank then
            spellName = aura.name
        end
        if btn.bound ~= spellName then
            btn.bound = spellName
            btn:SetAttribute("*type1", spellName and "spell" or nil)
            btn:SetAttribute("spell", spellName)
        end
        if aura and aura.icon and btn.art ~= aura.icon then
            btn.art = aura.icon
            btn.icon:SetTexture(aura.icon)
        end
        if btn._lastAlpha ~= controlAlpha then
            btn._lastAlpha = controlAlpha
            btn:SetAlpha(controlAlpha)
        end
        btn:SetState(activePlan.aura == i, not knowsSpell(activeName, "auras", i))
        local pipColor = nil
        if takenSlots[-i] then
            pipColor = (activePlan.aura == i) and Theme.bad or PEER_COLOR
        end
        btn:SetPip(pipColor)
    end
end

local function renderBossJudgements()
    local r, g, b = Theme.ClassColor("PALADIN")
    for i, btn in ipairs(bossSlots) do
        local judgeName = ns.judges[i]
        local isSelf = judgeName == ns.me
        if btn._shownName ~= judgeName then
            btn._shownName = judgeName
            if judgeName then
                btn.player:SetText(ns.FirstName(judgeName))
                btn.player:SetTextColor(r, g, b)
            else
                btn.player:SetText("—")
                btn.player:SetTextColor(unpack(Theme.dim))
            end
        end
        if btn._shownSelf ~= isSelf then
            btn._shownSelf = isSelf
            btn.mark:SetShown(isSelf)
        end
    end
end

-- Public API ----------------------------------------------------------------

function PlanWindow.IsShown()
    return panel ~= nil and panel:IsShown()
end

function PlanWindow.FlushPendingOpen()
    if pendingOpen and not InCombatLockdown() then
        pendingOpen = false
        PlanWindow.Toggle()
    end
end

function PlanWindow.Toggle()
    if InCombatLockdown() then
        if not (panel and panel:IsShown()) then
            pendingOpen = true
            ns.Print("Opens after combat.")
        end
        return
    end
    if panel and panel:IsShown() then
        panel:Hide()
        return
    end
    if not panel then
        createPanel()
    end
    panel:Show()
    ns.Refresh()
end

function PlanWindow.Render(roster)
    if InCombatLockdown() then return end
    membersRef = roster
    if not (panel and panel:IsShown()) then
        return
    end
    if lastPanelScale ~= ns.db.scale then
        lastPanelScale = ns.db.scale
        panel:SetScale(lastPanelScale)
    end
    panel.sim:SetShown(ns.sim ~= nil)
    renderTabs()

    local activeName, activePlan = getSelectedPlan()
    local isOwn = activeName == ns.me
    local controlAlpha = ns.Sync.CanControl(activeName) and 1 or 0.5

    -- takenSlots[class * 8 + blessing] marks what other Paladins already cover.
    ns.Wipe(takenSlots)
    if not isOwn then
        markPlanTaken(ns.db)
    end
    for name, peer in pairs(ns.peers) do
        if name ~= activeName then
            markPlanTaken(peer)
        end
    end

    tallyRosterClasses(roster)
    renderClassGrid(activeName, activePlan, isOwn, controlAlpha)
    renderFlyout(activeName, activePlan)
    renderAuras(activeName, activePlan, isOwn, controlAlpha)
    renderBossJudgements()
end

function DaddyPowerToggle()
    if ns.db then
        PlanWindow.Toggle()
    end
end
