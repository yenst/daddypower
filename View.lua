local _, D = ...
local Theme, W = D.Theme, D.W
BINDING_HEADER_DADDYPOWER = "DaddyPower"
BINDING_NAME_DADDYPOWER_OVERVIEW = "Toggle blessing assignments"
_G["BINDING_NAME_CLICK DaddyPowerNext:LeftButton"] = "Cast next missing blessing"

local CARD_W, CARD_H = 190, 36
local PAD, CELL_W, CELL_H, GAP = 12, 152, 44, 6
local BODY_H = 3 * CELL_H + 2 * GAP + 12 + 36 + 12 + 36 + PAD
local PEER = { 0.36, 0.78, 1 }

local card, panel, members, missing, skipped
local rows = {}
local lastUnit, lastName, lastSpell, lastBig, lastCount, lastFill, lastScale, lastVisible

local function className(c)
    local token = D.classes[c]
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or token
end

-- Missing-blessing card -----------------------------------------------------

local function texture(path)
    return "|T" .. path .. ":14:14:0:0:64:64:5:59:5:59|t"
end

local function queueTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    for i, m in ipairs(missing) do
        if i > 12 then
            GameTooltip:AddLine("+" .. (#missing - 12), 0.6, 0.6, 0.6)
            break
        end
        local r, g, b = Theme.ClassColor(D.classes[m.c])
        GameTooltip:AddDoubleLine(m.name, texture(m.spell.icon), r, g, b, 1, 1, 1)
    end
    if self == card.cast then
        if self.big then GameTooltip:AddDoubleLine("Shift-click", texture(self.bigIcon), 0.6, 0.6, 0.6, 1, 1, 1) end
        GameTooltip:AddLine("Right-click to skip", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine("Click to assign", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function hideTip()
    GameTooltip:Hide()
end

-- Holding Shift over the card previews the Greater Blessing it will cast.
local function paintSpell(cast)
    cast.icon:SetTexture(cast.hot and cast.big and IsShiftKeyDown() and cast.bigIcon or cast.small)
end

local function makeCard()
    card = CreateFrame("Frame", "DaddyPowerCard", UIParent)
    card:SetSize(CARD_W, CARD_H)
    card:SetClampedToScreen(true)
    card:SetClampRectInsets(0, 0, 16, 0) -- leave room for the class avatars
    card:SetMovable(true)
    W.Backdrop(card, "raised")
    local pos = D.db.position or { "CENTER", "CENTER", 260, 60 }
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

    local cast = CreateFrame("Button", "DaddyPowerNext", card, "SecureActionButtonTemplate")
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
        paintSpell(self)
        queueTip(self)
        D.Schedule() -- pick someone in range before the click
    end)
    cast:SetScript("OnLeave", function(self)
        self.hot = false
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        paintSpell(self)
        hideTip()
    end)
    cast:SetScript("OnEvent", paintSpell)
    cast:SetScript("PostClick", function(self, mouse, down)
        if mouse == "RightButton" and not down and not InCombatLockdown() then
            skipped = self.target
            D.Schedule()
        elseif D.sim and mouse == "LeftButton" and not down then
            D.SimCast(self.target, self.big and IsShiftKeyDown())
        elseif mouse == "LeftButton" and not InCombatLockdown() then
            D.Aim(self.target, true, self.big and IsShiftKeyDown())
            D.Schedule()
        end
    end)
    card.cast = cast

    -- Counter doubles as the drag handle and the way into the assignments.
    local side = CreateFrame("Button", nil, card)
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
        if mouse == "RightButton" then D.OpenSettings() else D.ToggleOverview() end
    end)
    side:SetScript("OnEnter", queueTip)
    side:SetScript("OnLeave", hideTip)
    side:SetScript("OnDragStart", function()
        if not InCombatLockdown() and not D.db.locked then card:StartMoving() end
    end)
    side:SetScript("OnDragStop", function()
        if InCombatLockdown() then return end
        card:StopMovingOrSizing()
        local point, _, relative, x, y = card:GetPoint()
        D.db.position = { point, relative, x, y }
    end)
    card.plan = side

    -- Classes still missing a blessing, stacked over the top border.
    card.avatars = {}
    for i = 1, #D.classes do
        local a = W.Avatar(card, 20, 2)
        a:SetPoint("CENTER", card, "TOPLEFT", 54 + (i - 1) * 15, 4)
        a:SetFrameLevel((card:GetFrameLevel() or 0) + 20 - i) -- left sits in front
        a:Hide()
        card.avatars[i] = a
    end

    W.TrackAccent(function()
        side.count:SetTextColor(unpack(Theme.accent))
        lastFill = nil
    end)
    RegisterStateDriver(card, "visibility", "[combat] hide; show")
end

function D.ResetCard()
    D.db.position = nil
    if card and not InCombatLockdown() then
        card:ClearAllPoints()
        card:SetPoint("CENTER", UIParent, "CENTER", 260, 60)
    end
end

-- Assignment window ---------------------------------------------------------

local order = { 2, 1, 3 } -- Might, Wisdom, Kings
local fallback = { "Spell_Holy_SealOfWisdom", "Spell_Holy_FistOfJustice", "Spell_Magic_MageArmor" }
local icons = "Interface\\Icons\\"
local states = {
    ok = { "Covered", "good" },
    due = { "Missing", "accent" },
    away = { "Away", "dim" },
    dead = { "Dead", "bad" },
    unknown = { "Unknown", "dim" },
}

-- The window edits one Paladin at a time: you, or a synced Paladin.
local selected
local function plan(name)
    if name == D.me then return D.db end
    return D.peers[name]
end
local function current()
    if not plan(selected) then selected = D.me end
    return selected, plan(selected)
end
local function knows(name, kind, id)
    if name == D.me then
        if kind == "auras" then return D.auras[id].rank ~= nil end
        return D.spells[id] ~= nil
    end
    local known = D.peers[name][kind]
    return not known or known[id] == true
end
local function firstName(name)
    return name:match("^[^%s%-]+") or name
end

local function otherLines(match, clash)
    local color = clash and Theme.bad or PEER
    local function line(name, p)
        if name ~= selected and match(p) then GameTooltip:AddLine(name, color[1], color[2], color[3]) end
    end
    line(D.me, D.db)
    for name, peer in pairs(D.peers) do line(name, peer) end
end

local function classTip(row)
    local i = row.c
    GameTooltip:SetText(className(i), Theme.ClassColor(D.classes[i]))
    local any
    for _, m in ipairs(members) do
        if m.c == i then
            any = true
            -- Coverage is only tracked for your own blessings.
            local state = states[m.state]
            local text, color = "Unassigned", Theme.dim
            if state then
                text, color = state[1], Theme[state[2]]
            elseif m.id then
                text = "Not learned"
            end
            if m.specific then text = D.labels[m.id] .. "  ·  " .. text end
            GameTooltip:AddDoubleLine(m.name, text, 1, 1, 1, color[1], color[2], color[3])
        end
    end
    if not any then GameTooltip:AddLine("Nobody in the group", 0.6, 0.6, 0.6) end
    for name, peer in pairs(D.peers) do
        if peer.assign[i] then
            GameTooltip:AddDoubleLine(name, D.labels[peer.assign[i]], PEER[1], PEER[2], PEER[3], 0.82, 0.82, 0.82)
        end
    end
    local name, p = current()
    if p.assign[i] and D.CanControl(name) then GameTooltip:AddLine("Right-click to clear", 0.6, 0.6, 0.6) end
end

local function choose(b, mouse)
    if InCombatLockdown() then return end
    local name, p = current()
    if not D.CanControl(name) then return end
    local id = b.id
    if mouse == "RightButton" then
        id = nil
    elseif not knows(name, "spells", id) then
        return
    end
    if name ~= D.me then return D.AssignPeer(name, b.c, id) end
    if not id then D.ClearOverrides(b.c) end
    p.assign[b.c] = id
    D.Broadcast()
    D.Refresh()
end

local function blessTip(b)
    local name, p = current()
    GameTooltip:SetText(D.labels[b.id], 1, 1, 1)
    otherLines(function(other) return other.assign[b.c] == b.id end, p.assign[b.c] == b.id)
    if not knows(name, "spells", b.id) then GameTooltip:AddLine("Not learned", 0.6, 0.6, 0.6) end
end

local function auraTip(b)
    local name, p = current()
    GameTooltip:SetText(D.auras[b.id].name or "Aura", 1, 1, 1)
    otherLines(function(other) return other.aura == b.id end, p.aura == b.id)
    if not knows(name, "auras", b.id) then GameTooltip:AddLine("Not learned", 0.6, 0.6, 0.6) end
end

local function chooseAura(b, mouse)
    if InCombatLockdown() then return end
    local name = current()
    if not D.CanControl(name) then return end
    local id = b.id
    if mouse == "RightButton" then
        id = nil
    elseif not knows(name, "auras", id) then
        return
    end
    if name == D.me then D.SetAura(id) else D.AssignPeerAura(name, id) end
end

-- Boss Judgement slots and their Paladin picker.
local picker, choices, boss, auras = nil, {}, {}, {}
local PICK_W, PICK_H = 150, 22

local function pick(b)
    if InCombatLockdown() then return end
    local present = false
    for _, m in ipairs(members) do
        if m.name == b.player and m.c == 5 then present = true break end
    end
    if not present then picker:Hide() return end
    D.AssignJudge(picker.slot, b.player)
    picker:Hide()
end

local function choice(index)
    local item = CreateFrame("Button", nil, picker)
    item:SetSize(PICK_W, PICK_H)
    item:SetPoint("TOPLEFT", 3 + math.floor((index - 1) / 10) * PICK_W, -3 - ((index - 1) % 10) * PICK_H)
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
    item:SetScript("OnClick", pick)
    return item
end

local function menu(b, mouse)
    if InCombatLockdown() then return end
    local close = picker:IsShown() and picker.slot == b.id
    picker:Hide()
    if mouse == "RightButton" then D.AssignJudge(b.id, nil) return end
    if close then return end
    picker.slot = b.id
    local count = 0
    local r, g, bl = Theme.ClassColor("PALADIN")
    for _, m in ipairs(members) do
        if m.c == 5 then
            count = count + 1
            local item = choices[count]
            if not item then
                item = choice(count)
                choices[count] = item
            end
            local current = D.judges[b.id] == m.name
            item.player = m.name
            item.text:SetText(m.name)
            item.text:SetTextColor(r, g, bl)
            item.mark:SetColorTexture(unpack(Theme.accent))
            item.mark:SetShown(current)
            item:Show()
        end
    end
    for i = count + 1, #choices do choices[i]:Hide() end
    if count == 0 then return end
    picker:SetSize(math.ceil(count / 10) * PICK_W + 6, math.min(10, count) * PICK_H + 6)
    picker:ClearAllPoints()
    picker:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 0, 2)
    picker:Show()
end

local function slot(parent, index, spellID)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(CELL_W, 36)
    W.Backdrop(b, "inset")
    b.id = index
    local tile = CreateFrame("Frame", nil, b)
    tile:SetSize(28, 28)
    tile:SetPoint("LEFT", 4, 0)
    local info = C_Spell.GetSpellInfo(spellID)
    local icon = tile:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetTexture(info and info.iconID or W.QUESTION)
    W.Border(tile, { 0, 0, 0, 1 }, "OVERLAY")
    local wash = b:CreateTexture(nil, "HIGHLIGHT")
    wash:SetAllPoints()
    wash:SetColorTexture(unpack(Theme.hoverWash))
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetPoint("TOPLEFT", 1, -1)
    b.mark:SetPoint("BOTTOMLEFT", 1, 1)
    b.mark:SetWidth(2)
    b.player = W.Text(b, 12)
    b.player:SetPoint("LEFT", tile, "RIGHT", 8, 0)
    b.player:SetWidth(CELL_W - 66)
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(W.ICONS.down)
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -8, 0)
    arrow:SetVertexColor(1, 1, 1, 0.5)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", menu)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Judgement of " .. D.judgeLabels[index], 1, 1, 1)
        if D.judges[index] then GameTooltip:AddLine(D.judges[index], Theme.ClassColor("PALADIN")) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", hideTip)
    return b
end

-- Paladin portraits hang off the window's left edge, like Marketplace's tabs.
-- They show once there is someone besides you to plan for.
local tabs, names, renderPanel = {}, {}, nil
local TAB, TAB_ROWS = 36, 7

local function paintTab(t)
    local on = t.paladin == selected
    local locked = not D.CanControl(t.paladin)
    t.icon:SetAlpha((on or t.hover) and 1 or locked and 0.4 or 0.65)
    t.icon:SetDesaturated(locked)
    t:SetBorderColor(on and Theme.accent or t.hover and Theme.muted or Theme.borderControl)
    t.bar:SetColorTexture(unpack(Theme.accent))
    t.bar:SetShown(on)
    t.wash:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.1)
    t.wash:SetShown(on)
end

-- Live portrait in range, stand-in art in the simulation, otherwise the class
-- icon with an initial so Paladins stay apart.
local function portrait(t)
    local shown
    if t.art then
        shown = t.icon:SetTexture(t.art) ~= false
    elseif t.near then
        shown = pcall(SetPortraitTexture, t.icon, t.unit)
    end
    if shown then
        t.icon:SetTexCoord(0.15, 0.85, 0.15, 0.85) -- the square inside the round portrait
        t.initial:SetText("")
    else
        W.ClassIcon(t.icon, "PALADIN")
        t.initial:SetText(firstName(t.paladin):match("^[%z\1-\127\194-\244][\128-\191]*") or "")
    end
end

local function tab(index)
    local b = CreateFrame("Button", nil, panel)
    b:SetSize(TAB, TAB)
    b:SetPoint("TOPRIGHT", panel, "TOPLEFT", -2 - math.floor((index - 1) / TAB_ROWS) * (TAB + 4),
        -W.TITLE_BAR_HEIGHT - 10 - ((index - 1) % TAB_ROWS) * (TAB + 4))
    W.Backdrop(b, Theme.bgRaised, Theme.borderControl)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.wash = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.wash:SetAllPoints()
    b.bar = b:CreateTexture(nil, "OVERLAY")
    b.bar:SetPoint("TOPRIGHT", -1, -2)
    b.bar:SetPoint("BOTTOMRIGHT", -1, 2)
    b.bar:SetWidth(2)
    b.initial = W.Text(b, 16, nil, "CENTER")
    W.SetFont(b.initial, 16, "OUTLINE")
    b.initial:SetPoint("CENTER")
    b:SetScript("OnClick", function(self)
        if InCombatLockdown() then return end
        selected = self.paladin
        picker:Hide()
        -- Immediate, so an aura tile can never cast for the previous tab.
        renderPanel(missing, members)
    end)
    b:SetScript("OnEnter", function(self)
        self.hover = true
        paintTab(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.paladin, Theme.ClassColor("PALADIN"))
        if not D.CanControl(self.paladin) then
            GameTooltip:AddLine("View only: needs lead, assist or Free Assignment", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        paintTab(self)
        hideTip()
    end)
    return b
end

local function renderTabs()
    local active = current()
    wipe(names)
    for name in pairs(D.peers) do names[#names + 1] = name end
    table.sort(names)
    table.insert(names, 1, D.me)
    local count = #names > 1 and #names or 0
    for i = 1, count do
        local t = tabs[i]
        if not t then
            t = tab(i)
            tabs[i] = t
        end
        local name = names[i]
        local unit = name == D.me and "player" or nil
        if not unit then
            for _, m in ipairs(members) do
                if m.name == name then unit = m.unit break end
            end
        end
        local near = unit ~= nil and D.Flag(UnitIsVisible, unit, false)
        local art = D.sim and D.sim.portraits[name]
        -- Portraits only redraw when something about them changed.
        if t.paladin ~= name or t.unit ~= unit or t.near ~= near or t.art ~= art then
            t.paladin, t.unit, t.near, t.art = name, unit, near, art
            portrait(t)
        end
        paintTab(t)
        t:Show()
    end
    for i = count + 1, #tabs do tabs[i]:Hide() end
    panel.who:SetText(count > 0 and firstName(active) or "")
    local columns = math.ceil(count / TAB_ROWS)
    if panel.columns ~= columns then
        panel.columns = columns
        panel:SetClampRectInsets(-columns * (TAB + 4), 0, 24, 0) -- keep the tabs on screen too
    end
end

local function makePanel()
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:SetAllPoints()
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")

    local width = PAD * 2 + CELL_W * 3 + GAP * 2
    panel = W.Window("DaddyPowerPlan", holder, width, W.TITLE_BAR_HEIGHT + 10 + BODY_H)
    local settings = W.GlyphButton(panel.bar, W.ICONS.settings, 22, function()
        panel:Hide()
        D.OpenSettings()
    end, "Settings", true)
    settings:SetPoint("RIGHT", -26, 0)
    local sync = W.GlyphButton(panel.bar, W.ICONS.sync, 22, function()
        D.Request()
        D.Broadcast()
    end, "Sync", true)
    sync:SetPoint("RIGHT", settings, "LEFT", -2, 0)

    panel.who = W.Text(panel.bar, 13)
    panel.who:SetPoint("LEFT", panel.title, "RIGHT", 10, 0)
    panel.who:SetTextColor(Theme.ClassColor("PALADIN"))
    panel.sim = W.Text(panel.bar, 11, PEER)
    panel.sim:SetPoint("RIGHT", sync, "LEFT", -8, 0)
    panel.sim:SetText("Simulation")

    local body = CreateFrame("Frame", nil, panel)
    body:SetSize(width, BODY_H)
    body:SetPoint("TOPLEFT", 0, -W.TITLE_BAR_HEIGHT - 10)

    -- One cell per class: class icon, then Might, Wisdom and Kings side by side.
    local y = 0
    for i, token in ipairs(D.classes) do
        local cell = W.Panel(body, "inset")
        cell:SetSize(CELL_W, CELL_H)
        cell:SetPoint("TOPLEFT", PAD + ((i - 1) % 3) * (CELL_W + GAP), -y - math.floor((i - 1) / 3) * (CELL_H + GAP))
        local row = W.Tile(cell, 34, function(self, mouse)
            if mouse == "RightButton" then choose(self, mouse) end
        end, classTip)
        row:SetPoint("LEFT", 5, 0)
        row.c, row.vivid = i, true
        W.ClassIcon(row.icon, token)
        row.count = W.Text(row, 10, Theme.text, "RIGHT")
        W.SetFont(row.count, 10, "OUTLINE")
        row.count:SetPoint("BOTTOMRIGHT", -2, 3)
        row.buttons = {}
        for j, id in ipairs(order) do
            local spell = D.spells[id]
            local btn = W.Tile(cell, 32, choose, blessTip)
            btn:SetPoint("LEFT", 46 + (j - 1) * 34, 0)
            btn.icon:SetTexture(spell and spell.icon or icons .. fallback[id])
            btn.c, btn.id = i, id
            row.buttons[id] = btn
        end
        rows[i] = row
    end
    y = y + 3 * CELL_H + 2 * GAP + 12

    for i, aura in ipairs(D.auras) do
        local b = W.Tile(body, 36, chooseAura, auraTip, true)
        b:SetPoint("TOPLEFT", PAD + (i - 1) * 41, -y)
        b.icon:SetTexture(aura.icon or W.QUESTION)
        b.id = i
        auras[i] = b
    end
    y = y + 36 + 12

    for i, id in ipairs({ 20165, 20166, 21082 }) do
        local b = slot(body, i, id)
        b:SetPoint("TOPLEFT", PAD + (i - 1) * (CELL_W + GAP), -y)
        boss[i] = b
    end

    picker = W.Panel(panel, { 0.05, 0.05, 0.05, 0.98 }, Theme.borderControl)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker:Hide()
    panel:SetScript("OnShow", function(self) self:RegisterEvent("UNIT_PORTRAIT_UPDATE") end)
    panel:SetScript("OnHide", function(self)
        self:UnregisterEvent("UNIT_PORTRAIT_UPDATE")
        for _, t in ipairs(tabs) do t.paladin = nil end -- redraw on the next open
        picker:Hide()
    end)
    panel:SetScript("OnEvent", function(_, _, unit)
        if issecretvalue and issecretvalue(unit) then return end
        for _, t in ipairs(tabs) do
            if t.unit == unit and t:IsShown() then portrait(t) end
        end
    end)
end

function D.ToggleOverview()
    if panel and panel:IsShown() and not InCombatLockdown() and not D.openAfterCombat then panel:Hide() return end
    if InCombatLockdown() then print(D.TAG .. "Opens after combat.") D.openAfterCombat = true return end
    if not panel then makePanel() end
    panel:Show()
    D.Refresh()
end
function D.OverviewShown()
    return panel ~= nil and panel:IsShown()
end
function DaddyPowerToggle()
    if D.db then D.ToggleOverview() end
end

-- Rendering -----------------------------------------------------------------

local taken = {}
local function take(p)
    for i = 1, #D.classes do
        local id = p.assign[i]
        if id then taken[i * 8 + id] = true end
    end
    if p.aura then taken[-p.aura] = true end
end

function renderPanel(_, roster)
    panel:SetScale(D.db.scale)
    panel.sim:SetShown(D.sim ~= nil)
    renderTabs()
    local active, p = current()
    local own = active == D.me
    local alpha = D.CanControl(active) and 1 or 0.5

    -- taken[class * 8 + blessing] marks what the other Paladins already cover.
    wipe(taken)
    if not own then take(D.db) end
    for name, peer in pairs(D.peers) do
        if name ~= active then take(peer) end
    end

    for i, row in ipairs(rows) do
        local due, total = 0, 0
        for _, m in ipairs(roster) do
            if m.c == i then
                total = total + 1
                if m.state == "due" then due = due + 1 end
            end
        end
        if row.total ~= total then
            local r, g, b = Theme.ClassColor(D.classes[i])
            row.total = total
            row.faint = total == 0
            row.count:SetText(total > 0 and total or "")
            row:SetEdge(r, g, b, total > 0 and 1 or 0.3)
        end
        row:SetPip(own and due > 0 and Theme.accent or nil)
        local mine = p.assign[i]
        for id, btn in pairs(row.buttons) do
            btn:SetAlpha(alpha)
            btn:SetState(mine == id, not knows(active, "spells", id))
            btn:SetPip(taken[i * 8 + id] and (mine == id and Theme.bad or PEER) or nil)
        end
        if GameTooltip:IsOwned(row) then classTip(row) GameTooltip:Show() end
    end

    for i, b in ipairs(auras) do
        local a = D.auras[i]
        -- Only your own tab casts. Other tabs just assign.
        local spell = own and not D.sim and a.rank and a.name or nil
        if b.bound ~= spell then
            b.bound = spell
            b:SetAttribute("*type1", spell and "spell" or nil)
            b:SetAttribute("spell", spell)
        end
        if a.icon and b.art ~= a.icon then
            b.art = a.icon
            b.icon:SetTexture(a.icon)
        end
        b:SetAlpha(alpha)
        b:SetState(p.aura == i, not knows(active, "auras", i))
        b:SetPip(taken[-i] and (p.aura == i and Theme.bad or PEER) or nil)
    end

    local r, g, bl = Theme.ClassColor("PALADIN")
    for i, b in ipairs(boss) do
        local name = D.judges[i]
        if name then
            b.player:SetText(firstName(name))
            b.player:SetTextColor(r, g, bl)
        else
            b.player:SetText("—")
            b.player:SetTextColor(unpack(Theme.dim))
        end
        b.mark:SetColorTexture(unpack(Theme.accent))
        b.mark:SetShown(name == D.me)
    end
end

local due = {}
local lastDue
local function renderAvatars(queue)
    local mask = 0
    wipe(due)
    for _, m in ipairs(queue) do
        if not due[m.c] then
            due[m.c] = true
            mask = mask + 2 ^ m.c
        end
    end
    if mask == lastDue then return end
    lastDue = mask
    local shown = 0
    for c, token in ipairs(D.classes) do
        if due[c] then
            shown = shown + 1
            card.avatars[shown]:SetClass(token)
            card.avatars[shown]:Show()
        end
    end
    for i = shown + 1, #card.avatars do card.avatars[i]:Hide() end
end

-- First in line after a skipped player, preferring whoever is in range.
local function nextTarget(queue)
    local count, start = #queue, 0
    if skipped then
        for i = 1, count do
            if queue[i].name == skipped then start = i break end
        end
        if start == 0 then skipped = nil end
    end
    if C_Spell.IsSpellInRange then
        for k = 0, count - 1 do
            local m = queue[(start + k) % count + 1]
            local ok, near = pcall(C_Spell.IsSpellInRange, m.spell.name, m.unit)
            if not m.unit or not ok or issecretvalue and issecretvalue(near) or near ~= false then return m end
        end
    end
    return queue[start % math.max(count, 1) + 1]
end

function D.Render(queue, roster, tracked)
    members, missing = roster, queue
    if not card then makeCard() end
    if D.openAfterCombat then D.ToggleOverview() D.openAfterCombat = nil end
    local cast = card.cast
    local m = nextTarget(queue)
    if lastScale ~= D.db.scale then
        lastScale = D.db.scale
        card:SetScale(lastScale)
    end
    local visible = m ~= nil and (D.sim or D.db.solo or IsInGroup()) or false
    if not visible then m = nil end
    if lastVisible ~= visible then
        lastVisible = visible
        card:SetAlpha(visible and 1 or 0)
        card.plan:SetShown(visible)
        cast:SetShown(visible)
    end
    local unit = m and m.unit
    local name = m and m.name
    -- Simulated players get no spell, so a click can never cast for real.
    local spell = m and not D.sim and m.spell.name or nil
    local big = m and not m.specific and m.spell.greater or nil
    -- Unrelated aura changes should never rewrite secure attributes.
    if unit ~= lastUnit or name ~= lastName or spell ~= lastSpell or big ~= lastBig then
        lastUnit, lastName, lastSpell, lastBig = unit, name, spell, big
        cast.target, cast.big, cast.bigIcon = name, big, big and m.spell.greaterIcon
        cast:SetAttribute("unit", unit)
        cast:SetAttribute("spell", spell)
        cast:SetAttribute("shift-spell1", spell and (big or spell))
        if m then
            local r, g, b = Theme.ClassColor(D.classes[m.c])
            cast.small = m.spell.icon
            paintSpell(cast)
            cast.name:SetText(name)
            cast.name:SetTextColor(r, g, b)
            card.strip:SetColorTexture(r, g, b, 1)
        end
    end
    if visible then
        local count = #queue
        renderAvatars(queue)
        if lastCount ~= count then
            lastCount = count
            card.plan.count:SetText(count)
        end
        local fill = math.floor((CARD_W - 5) * (tracked and tracked > 0 and (tracked - count) / tracked or 0) + 0.5)
        if lastFill ~= fill then
            lastFill = fill
            card.fill:SetShown(fill > 0)
            card.fill:SetWidth(math.max(fill, 1))
            card.fill:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.9)
        end
        if GameTooltip:IsOwned(cast) then queueTip(cast) elseif GameTooltip:IsOwned(card.plan) then queueTip(card.plan) end
    end
    if panel and panel:IsShown() then renderPanel(queue, roster) end
end
