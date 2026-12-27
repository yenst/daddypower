local _, ns = ...

-- One out-of-combat action for the current target. A nameplate is only an
-- anchor and can be recycled. The spell always goes to "target".
local WildButton = {}
ns.WildButton = WildButton
local W = ns.W
local Theme = ns.Theme
local ipairs = ipairs
local pcall = pcall
local SIZE, LOGO_SIZE, RING = 38, 29, 2
local BADGE_SIZE, BADGE_OFFSET, CROP = 18, 2, 0.07
local HOVER_ALPHA = 0.15
local PLATE_GAP, CARD_GAP = 2, 8
local TARGET_EVENTS = {
    "UNIT_AURA", "UNIT_FLAGS", "UNIT_CONNECTION", "UNIT_PHASE",
    "UNIT_HEALTH", "UNIT_LEVEL", "UNIT_NAME_UPDATE", "UNIT_FACTION",
}

local watcher, watching, dirty, dead, layoutDirty
local button, anchor, plateToken, scale, armedSpell
local rank, name, class, expires, rangeSpell

-- Position -----------------------------------------------------------------

local function targetPlate()
    local plate = C_NamePlate.GetNamePlateForUnit("target")
    if ns.IsSecret(plate) or not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    if not plate:IsVisible() then return end
    local alpha = plate.GetEffectiveAlpha and plate:GetEffectiveAlpha()
    if ns.IsSecret(alpha) or alpha == 0 then return end
    local unit = plate.GetUnit and plate:GetUnit()
    if ns.IsSecret(unit) then return end
    if not unit then unit = plate.namePlateUnitToken end
    if ns.IsSecret(unit) then return end
    if unit and not ns.Flag(UnitIsUnit, unit, false, "target") then return end
    return plate, unit
end

local function place(plate, unit)
    local host = plate or ns.Card.GetFrame()
    plateToken = unit
    if anchor == host then return end
    button:ClearAllPoints()
    -- The plate's invisible click area can be much wider than the player's name.
    if plate and pcall(button.SetPoint, button, "TOP", plate, "BOTTOM", 0, -PLATE_GAP) then
        anchor = plate
        return
    end
    -- Anchor to the card without inheriting its alpha when the queue is empty.
    anchor, plateToken = ns.Card.GetFrame(), nil
    button:SetPoint("LEFT", anchor, "RIGHT", CARD_GAP, 0)
end

local function position()
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local ok, plate, unit = pcall(targetPlate)
        if ok and plate then return place(plate, unit) end
    end
    place()
end

-- Range and clicks ---------------------------------------------------------

local function trackRange(spellID)
    local enable = C_Spell.EnableSpellRangeCheck
    if not enable or rangeSpell == spellID then return end
    if rangeSpell then pcall(enable, rangeSpell, false) end
    rangeSpell = nil
    if spellID and pcall(enable, spellID, true) then rangeSpell = spellID end
end

local function outOfRange()
    if not C_Spell.IsSpellInRange then return false end
    local ok, value = pcall(C_Spell.IsSpellInRange, rank.spellID, "target")
    return ok and not ns.IsSecret(value) and value == false
end

local function hideTooltip(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function showTooltip(self)
    if not rank or InCombatLockdown() then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(name, Theme.ClassColor(class))
    GameTooltip:AddLine(rank.label, 1, 1, 1)
    if outOfRange() then
        GameTooltip:AddLine("Out of range", 1, 0.4, 0.4)
    else
        GameTooltip:AddLine("Left-click to bless", 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end

local function disarm()
    if not armedSpell then return end
    -- This button is unprotected, so it can release its plate immediately.
    -- Defer the spell attribute change until lockdown ends.
    if anchor then
        button:Hide()
        button:ClearAllPoints()
        anchor, plateToken = nil, nil
    end
    if InCombatLockdown() then return end
    button:SetAttribute("spell", nil)
    armedSpell = nil
end

local function invalidate()
    disarm()
    rank, name, class, expires = nil, nil, nil, nil
    dirty = true
    ns.Schedule()
end

local function beforeCast(self, mouse, down)
    if InCombatLockdown() or mouse ~= "LeftButton" then return end
    local useKeyDown = ns.Card.UseKeyDown()
    -- If the target changed while the mouse was held, releasing over the
    -- reused button must not bless the new player.
    if down then
        self.pressedName, self.pressedRank = name, rank
    elseif self.pressedRank then
        local changed = self.pressedName ~= name or self.pressedRank ~= rank
        self.pressedName, self.pressedRank = nil, nil
        if changed and not useKeyDown then return invalidate() end
    end
    if down ~= useKeyDown then return end
    if not watching or not rank or ns.sim or not ns.db.wildBlessings or ns.Card.IsUnlocked() then
        disarm()
        return
    end
    -- A new aura or group invite can land within the coalescing window.
    local current, target = ns.Wild.Choose(GetTime())
    if rank ~= current or name ~= target or outOfRange() then return invalidate() end
    ns.Aim(nil) -- a failed group cast must not claim this spell's success
    dirty = true
    ns.Schedule()
end

-- Button -------------------------------------------------------------------

local function addArt()
    button.ring = W.Disc(button, 0, 0, 0)
    if button.ring then button.ring:SetAllPoints() end
    local back = W.Disc(button, 0, 0, 0)
    if back then
        back:SetSize(SIZE - RING * 2, SIZE - RING * 2)
        back:SetPoint("CENTER")
    end
    local logo = button:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.LOGO)
    logo:SetSize(LOGO_SIZE, LOGO_SIZE)
    logo:SetPoint("CENTER")
    local badge = CreateFrame("Frame", nil, button)
    badge:SetPoint("BOTTOMRIGHT", BADGE_OFFSET, -BADGE_OFFSET)
    badge:SetSize(BADGE_SIZE, BADGE_SIZE)
    W.Border(badge, Theme.bg, "OVERLAY")
    button.icon = badge:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
    local hover = W.Disc(button, 1, 1, 1)
    if hover then
        hover:SetAllPoints()
        hover:SetDrawLayer("HIGHLIGHT")
        hover:SetAlpha(HOVER_ALPHA)
    end
end

local function buildButton()
    -- Blizzard dispatches the same secure click action, but only outside
    -- lockdown. No protected child or anchor is left on a pooled nameplate.
    button = CreateFrame("Button", nil, UIParent, "InsecureActionButtonTemplate")
    button:Hide()
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata("HIGH")
    button:SetClampedToScreen(true)
    button:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    button:SetAttribute("*type1", "spell")
    button:SetAttribute("unit", "target")
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", hideTooltip)
    button:SetScript("OnHide", hideTooltip)
    button:SetScript("PreClick", beforeCast)
    addArt()
end

local function paint()
    if not button then buildButton() end
    if scale ~= ns.db.scale then
        scale = ns.db.scale
        button:SetScale(scale)
    end
    position()
    local changed = armedSpell ~= rank.spellID
    if changed then
        -- Numeric spell attributes pin the exact learned rank on Forever.
        button:SetAttribute("spell", rank.spellID)
        armedSpell = rank.spellID
    end
    if changed or not button:IsShown() then
        button.icon:SetTexture(rank.icon)
        if button.ring then button.ring:SetColorTexture(Theme.ClassColor(class)) end
        if GameTooltip:IsOwned(button) then showTooltip(button) end
    end
    if not button:IsShown() then button:Show() end
end

-- Events -------------------------------------------------------------------

local function onEvent(_, event, unit)
    if not watching or InCombatLockdown() then return end
    if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_DEAD" then
        return invalidate()
    end
    if ns.IsSecret(unit) then return end
    if event == "NAME_PLATE_UNIT_REMOVED" then
        if not anchor or anchor == ns.Card.GetFrame() or (plateToken and unit ~= plateToken) then return end
        place()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if not ns.Flag(UnitIsUnit, unit, false, "target") then return end
        if not rank then dirty = true end
    elseif event == "SPELL_RANGE_CHECK_UPDATE" then
        if not rangeSpell or unit ~= rangeSpell then return end
    elseif unit == "target" then
        if event == "UNIT_HEALTH" and dead == ns.Flag(UnitIsDeadOrGhost, unit, true) then return end
        dirty = true
    end
    layoutDirty = true
    ns.Schedule()
end

local function startWatching()
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnEvent", onEvent)
    end
    watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
    watcher:RegisterEvent("PLAYER_DEAD")
    watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    watcher:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    if C_Spell.EnableSpellRangeCheck then watcher:RegisterEvent("SPELL_RANGE_CHECK_UPDATE") end
    for _, event in ipairs(TARGET_EVENTS) do watcher:RegisterUnitEvent(event, "target") end
    watching, dirty = true, true
end

function WildButton.Pause()
    disarm()
    if not watching then return end
    watcher:UnregisterAllEvents()
    watching = false
    trackRange(nil)
    rank, name, class, expires = nil, nil, nil, nil
end

function WildButton.Render(now, full, restricted)
    if InCombatLockdown() then return end
    if not ns.db.wildBlessings or ns.sim or restricted or ns.Card.IsUnlocked() then
        if watching or armedSpell then WildButton.Pause() end
        return
    end
    if not watching then startWatching() end
    if full or dirty or (expires and expires <= now) then
        dirty = false
        dead = ns.Flag(UnitIsDeadOrGhost, "target", true)
        rank, name, class, expires = ns.Wild.Choose(now)
        trackRange(rank and rank.spellID)
    elseif not layoutDirty and (not rank or scale == ns.db.scale) then
        return expires
    end
    layoutDirty = false
    if not rank or (rangeSpell and outOfRange()) then
        disarm()
    else
        paint()
    end
    return expires
end
