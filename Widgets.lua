local _, ns = ...

-- Flat UI primitives shared with Dancouncil, Marketplace and BestedXP: crisp
-- 1-physical-pixel borders, dark neutral surfaces, bundled glyphs, and
-- optional DaylightUI or EllesmereUI styling.
local Theme = ns.Theme
local W = {}
ns.W = W

local floor = math.floor
local max = math.max
local pairs = pairs
local pcall = pcall
local type = type
local unpack = unpack

W.TITLE_BAR_HEIGHT = 26
local ICON_BASE = "Interface\\AddOns\\DaddyPower\\Media\\icons\\"
local DAYLIGHT_ICON_BASE = "Interface\\AddOns\\DaylightUI\\Media\\"
local DAYLIGHT_ICONS = {
    close = DAYLIGHT_ICON_BASE .. "ui-close.png",
    down = DAYLIGHT_ICON_BASE .. "ui-chevron.png",
    settings = DAYLIGHT_ICON_BASE .. "gear-small.png",
}
local EUI_ICON_BASE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"
local EUI_ICONS = {
    close = EUI_ICON_BASE .. "eui-close.png",
    down = EUI_ICON_BASE .. "eui-arrow-down3.png",
    settings = EUI_ICON_BASE .. "settings.png",
    sync = EUI_ICON_BASE .. "sync.png",
}
W.ICONS = {
    autoAssign = ICON_BASE .. "auto-assign",
    close = ICON_BASE .. "close",
    down = ICON_BASE .. "down",
    settings = ICON_BASE .. "settings",
    sync = ICON_BASE .. "sync",
}
W.QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

function W.IconPath(nameOrPath)
    if Theme.daylight and DAYLIGHT_ICONS[nameOrPath] then
        return DAYLIGHT_ICONS[nameOrPath]
    end
    if Theme.ellesmere and EUI_ICONS[nameOrPath] then
        return EUI_ICONS[nameOrPath]
    end
    return W.ICONS[nameOrPath] or nameOrPath
end

local ICON_CROP = 0.07
local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

local trackedFonts = setmetatable({}, { __mode = "k" })
local trackedAccents = {}

-- Helpers -------------------------------------------------------------------

local function disablePixelSnap(tex)
    if tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
end

local cachedPerfectPixel
local displayWatcher

local function refreshPhysicalHeight()
    local _, ph
    if GetPhysicalScreenSize then
        _, ph = GetPhysicalScreenSize()
    end
    cachedPerfectPixel = (ph and ph > 0) and (768 / ph) or 1
end

function W.PixelSize(frame)
    if not cachedPerfectPixel then
        refreshPhysicalHeight()
        if not displayWatcher and CreateFrame then
            displayWatcher = CreateFrame("Frame")
            if displayWatcher.RegisterEvent and displayWatcher.SetScript then
                displayWatcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
                displayWatcher:SetScript("OnEvent", refreshPhysicalHeight)
            end
        end
    end
    local es = (frame and frame.GetEffectiveScale and frame:GetEffectiveScale())
        or (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale())
        or 1
    if type(es) ~= "number" or es <= 0 then
        es = 1
    end
    return cachedPerfectPixel / es
end

local function makeSolid(parent, layer, color, sublevel)
    local tex = parent:CreateTexture(nil, layer, nil, sublevel)
    tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    tex:SetAllPoints()
    return tex
end

local function raiseAbove(parent, delta)
    local child = CreateFrame("Frame", nil, parent)
    child:SetAllPoints()
    if parent.GetFrameLevel and child.SetFrameLevel then
        child:SetFrameLevel((parent:GetFrameLevel() or 0) + (delta or 3))
    end
    return child
end

local function makeBorderStrip(frame, layer, sublevel, r, g, b, a)
    local t = frame:CreateTexture(nil, layer, nil, sublevel)
    t:SetColorTexture(r, g, b, a)
    disablePixelSnap(t)
    return t
end

local function borderSetColor(self, nr, ng, nb, na)
    if type(nr) == "table" then
        nr, ng, nb, na = nr[1], nr[2], nr[3], nr[4]
    end
    na = na or 1
    self.top:SetColorTexture(nr, ng, nb, na)
    self.bottom:SetColorTexture(nr, ng, nb, na)
    self.left:SetColorTexture(nr, ng, nb, na)
    self.right:SetColorTexture(nr, ng, nb, na)
end

function W.Border(frame, color, layer, sublevel)
    local c = color or Theme.border
    local r, g, b, a = c[1], c[2], c[3], c[4] or 1
    layer = layer or "BORDER"
    sublevel = sublevel or 0

    local top = makeBorderStrip(frame, layer, sublevel, r, g, b, a)
    local bottom = makeBorderStrip(frame, layer, sublevel, r, g, b, a)
    local left = makeBorderStrip(frame, layer, sublevel, r, g, b, a)
    local right = makeBorderStrip(frame, layer, sublevel, r, g, b, a)
    local lastPx

    local function snap()
        local px = W.PixelSize(frame)
        if px == lastPx then
            return
        end
        lastPx = px
        top:ClearAllPoints()
        top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        top:SetHeight(px)

        bottom:ClearAllPoints()
        bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        bottom:SetHeight(px)

        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -px)
        left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, px)
        left:SetWidth(px)

        right:ClearAllPoints()
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -px)
        right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, px)
        right:SetWidth(px)
    end

    snap()
    if frame.HookScript then
        frame:HookScript("OnShow", snap)
        frame:HookScript("OnSizeChanged", snap)
    end

    return {
        top = top,
        bottom = bottom,
        left = left,
        right = right,
        SetColor = borderSetColor,
    }
end

local function setBorderColor(target, r, g, b, a)
    if type(r) == "table" then
        r, g, b, a = r[1], r[2], r[3], r[4]
    end
    a = a or 1
    if target.border and target.border.SetColor then
        target.border:SetColor(r, g, b, a)
        return
    end
    local eui = Theme.ellesmere and _G.EllesmereUI
    local pp = eui and (eui.PanelPP or eui.PP)
    if pp and pp.SetBorderColor then
        pp.SetBorderColor(target, r, g, b, a)
    end
end

local function applyTextFont(fs, size, explicitFlags)
    local flags = (explicitFlags ~= nil) and explicitFlags or (Theme.fontFlags or "")
    local useShadow = (Theme.daylight or flags == "") and Theme.fontShadow ~= false
    local eui = Theme.ellesmere and _G.EllesmereUI
    if eui and type(eui.PrimeFontShadow) == "function" then
        pcall(eui.PrimeFontShadow, fs, useShadow)
    end
    fs:SetFont(Theme.font, size, flags)
    if not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags)
    end
    if fs.SetShadowOffset then
        if useShadow then
            fs:SetShadowOffset(1, -1)
            if fs.SetShadowColor then
                fs:SetShadowColor(0, 0, 0, 0.85)
            end
        else
            fs:SetShadowOffset(0, 0)
        end
    end
end

Theme.OnChange(function()
    for fs, info in pairs(trackedFonts) do
        applyTextFont(fs, info.size, info.flags)
    end
    for i = 1, #trackedAccents do
        pcall(trackedAccents[i])
    end
end)

function W.TrackAccent(fn)
    trackedAccents[#trackedAccents + 1] = fn
end

-- Typography & lines --------------------------------------------------------

function W.SetFont(fs, size, flags)
    trackedFonts[fs] = { size = size, flags = flags }
    applyTextFont(fs, size, flags)
end

function W.Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    W.SetFont(fs, size or 12)
    fs:SetTextColor(unpack(color or Theme.text))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function W.Line(parent, color)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(color or Theme.hairline))
    line:SetHeight(W.PixelSize(parent))
    disablePixelSnap(line)
    return line
end

function W.ClassIcon(tex, token)
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
    if coords then
        tex:SetTexture(CLASS_ICONS)
        tex:SetTexCoord(coords[1] + 0.02, coords[2] - 0.02, coords[3] + 0.02, coords[4] - 0.02)
    else
        tex:SetTexture("Interface\\Icons\\ClassIcon_" .. token)
        tex:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
    end
end

-- Round class avatar with a ring in the surface color, so overlapping ones read
-- as a stack. Takes no mouse input: clicks go to whatever is underneath.
local CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
function W.Disc(parent, r, g, b)
    if not parent.CreateMaskTexture then return end
    local disc = parent:CreateTexture(nil, "BACKGROUND")
    disc:SetColorTexture(r, g, b, 1)
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(disc)
    disc:AddMaskTexture(mask)
    return disc
end

function W.Avatar(parent, size, ring)
    local a = CreateFrame("Button", nil, parent)
    a:SetSize(size + ring * 2, size + ring * 2)
    a:SetHitRectInsets(ring, ring, ring, ring)
    local back = W.Disc(a, Theme.bg[1], Theme.bg[2], Theme.bg[3])
    if back then back:SetAllPoints() end
    function a:SetSelected(selected)
        if not back then return end
        local color = Theme.bg
        if selected then color = Theme.accent end
        back:SetColorTexture(color[1], color[2], color[3], 1)
    end
    local icon = a:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", ring, -ring)
    icon:SetPoint("BOTTOMRIGHT", -ring, ring)
    function a:SetClass(token)
        local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
        if coords then
            icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            icon:SetTexCoord(unpack(coords))
        else
            W.ClassIcon(icon, token)
        end
    end
    return a
end

-- Panels --------------------------------------------------------------------

local PANEL_STYLES = {
    inset = { bg = "inset", border = "border", eui = { inset = true } },
    raised = { bg = "bgRaised", border = "border", eui = {} },
    input = { bg = "input", border = "border" },
}

-- Only the queue and main window have a fixed footprint. Use a native shell
-- there and flat card colors for the frequently redrawn grid and icons.
local WINDOW_SHELL = { window = true }
local CARD_SHELL = { window = true, borderPx = 1, noBevel = true }

local function daylightShell(frame, options)
    local api = Theme.daylight
    if not api or not api.Skin then return false end
    local function paint() api.Skin(frame, options) end
    paint()
    W.TrackAccent(paint)
    return true
end

-- Skinning lives on an inner bgFrame so EUI's restrip pass never touches
-- caller-created textures on the frame itself.
function W.Backdrop(frame, styleOrBg, borderColor)
    if styleOrBg == "raised" and not borderColor and daylightShell(frame, CARD_SHELL) then
        return frame
    end
    local bgFrame = CreateFrame("Frame", nil, frame)
    bgFrame:SetAllPoints()
    if frame.GetFrameLevel and bgFrame.SetFrameLevel then
        bgFrame:SetFrameLevel(frame:GetFrameLevel() or 0)
    end
    frame.bgFrame = bgFrame

    local spec = (type(styleOrBg) == "string") and PANEL_STYLES[styleOrBg] or nil
    local S = Theme.skin
    if S and S.Panel and spec and spec.eui and not borderColor then
        S.Panel(bgFrame, spec.eui)
    else
        local fill = (spec and Theme[spec.bg])
            or (type(styleOrBg) == "table" and styleOrBg)
            or Theme.bgRaised
        local edge = borderColor or (spec and Theme[spec.border]) or Theme.border
        bgFrame.bg = makeSolid(bgFrame, "BACKGROUND", fill, -6)
        bgFrame.border = W.Border(bgFrame, edge, "BORDER", -5)
    end

    function frame:SetBorderColor(r, g, b, a)
        setBorderColor(bgFrame, r, g, b, a)
    end
    return frame
end

function W.Panel(parent, styleOrBg, borderColor, globalName)
    return W.Backdrop(CreateFrame("Frame", globalName, parent), styleOrBg, borderColor)
end

-- Icon tiles ----------------------------------------------------------------

-- Square icon button, the grid's building block. Idle tiles sit back
-- (desaturated, dimmed); the chosen one is full color with an accent frame
-- and underline. Drawn by hand so secure tiles look the same as plain ones.
local tiles = setmetatable({}, { __mode = "k" })

local function paintTile(b)
    local a = Theme.accent
    local icon = b.icon
    if b.disabled then
        icon:SetDesaturated(true)
        icon:SetAlpha(0.2)
    elseif b.selected or b.hover or (b.vivid and not b.faint) then
        icon:SetDesaturated(false)
        icon:SetAlpha(1)
    else
        icon:SetDesaturated(true)
        icon:SetAlpha(b.faint and 0.35 or 0.6)
    end
    if b.selected then
        b.bar:SetColorTexture(a[1], a[2], a[3], 1)
        b.wash:SetColorTexture(a[1], a[2], a[3], 0.16)
    end
    b.bar:SetShown(b.selected)
    b.wash:SetShown(b.selected)
    if b.selected then
        b.border:SetColor(a[1], a[2], a[3], 1)
    elseif b.hover and not b.disabled then
        b.border:SetColor(Theme.muted)
    elseif b.edge then
        b.border:SetColor(b.edge[1], b.edge[2], b.edge[3], b.edge[4] or 1)
    else
        b.border:SetColor(Theme.borderControl)
    end
end

local function tilePostClick(self, mouse, down)
    if not down and self._onClick then
        self._onClick(self, mouse)
    end
end

local function tileOnEnter(self)
    self.hover = true
    paintTile(self)
    if self._onTip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self._onTip(self)
        GameTooltip:Show()
    end
end

local function tileOnLeave(self)
    self.hover = false
    paintTile(self)
    GameTooltip:Hide()
end

local function tileSetState(self, selected, disabled)
    selected = selected == true
    disabled = disabled == true
    if selected == self.selected and disabled == self.disabled and self.painted then
        return
    end
    self.selected, self.disabled, self.painted = selected, disabled, true
    paintTile(self)
end

local function tileSetPip(self, color)
    if color == self.pipColor then
        return
    end
    self.pipColor = color
    self.pip:SetShown(color ~= nil)
    self.pipEdge:SetShown(color ~= nil)
    if color then
        self.pip:SetColorTexture(color[1], color[2], color[3], 1)
    end
end

local function tileSetEdge(self, r, g, b2, a)
    if r then
        local edge = self.edge
        if edge then
            edge[1], edge[2], edge[3], edge[4] = r, g, b2, a
        else
            self.edge = { r, g, b2, a }
        end
    else
        self.edge = nil
    end
    paintTile(self)
end

function W.Tile(parent, size, onClick, onTip, secure)
    local b = CreateFrame("Button", nil, parent, secure and "SecureActionButtonTemplate" or nil)
    b:SetSize(size, size)
    b.selected, b.disabled, b.hover = false, false, false
    b._onClick = onClick
    b._onTip = onTip
    makeSolid(b, "BACKGROUND", Theme.input)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)

    b.wash = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.wash:SetAllPoints()
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.08)

    b.bar = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.bar:SetPoint("BOTTOMLEFT", 1, 1)
    b.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    b.bar:SetHeight(2)
    b.border = W.Border(b, Theme.borderControl, "OVERLAY", 2)

    -- Corner pip: someone else covers this slot (or clashes with it).
    b.pipEdge = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.pipEdge:SetSize(7, 7)
    b.pipEdge:SetPoint("TOPRIGHT", -1, -1)
    b.pipEdge:SetColorTexture(0, 0, 0, 0.9)
    b.pip = b:CreateTexture(nil, "OVERLAY", nil, 4)
    b.pip:SetSize(5, 5)
    b.pip:SetPoint("TOPRIGHT", -2, -2)
    b.pipEdge:Hide()
    b.pip:Hide()

    if secure then
        b:RegisterForClicks("AnyDown", "AnyUp")
        b:SetScript("PostClick", tilePostClick)
    else
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", onClick)
    end
    b:SetScript("OnEnter", tileOnEnter)
    b:SetScript("OnLeave", tileOnLeave)

    b.SetState = tileSetState
    b.SetPip = tileSetPip
    b.SetEdge = tileSetEdge
    b.Repaint = paintTile
    tiles[b] = true
    paintTile(b)
    return b
end

W.TrackAccent(function()
    for tile in pairs(tiles) do
        paintTile(tile)
    end
end)

-- Buttons --------------------------------------

local function paintButton(btn)
    if btn._euiSkinned then
        btn.text:SetTextColor(unpack(btn.selected and Theme.accent or Theme.text))
        return
    end
    btn.bg:SetColorTexture(unpack(btn.hover and Theme.bgHover or Theme.bgRaised))
    if btn.selected then
        btn.border:SetColor(unpack(Theme.accent))
    else
        btn.border:SetColor(unpack(btn.hover and Theme.muted or Theme.borderControl))
    end
    btn.text:SetTextColor(unpack(Theme.text))
end

-- Keep tiny pagination controls flat so a native caption cannot clip.
local MIN_BUTTON_WIDTH = 58
local function daylightButton(parent, label, width, height, onClick)
    local btn = Theme.daylight.Button(parent, label, height)
    btn:SetWidth(width)
    btn:SetScript("OnClick", onClick)
    function btn:SetSelected(on)
        self.selected = on == true
        if self.SetActive then self.SetActive(self.selected) end
        if self.text then self.text:SetTextColor(unpack(self.selected and Theme.accent or Theme.text)) end
    end
    W.TrackAccent(function() btn:SetSelected(btn.selected) end)
    return btn
end

function W.Button(parent, label, width, height, onClick)
    if Theme.daylight and Theme.daylight.Button and width >= MIN_BUTTON_WIDTH then
        return daylightButton(parent, label, width, height, onClick)
    end
    local btn = CreateFrame("Button", nil, parent)
    btn.hover = false
    btn.selected = false
    btn:SetSize(width, height or 22)

    local S = Theme.skin
    if S and S.Button then
        S.Button(btn)
        btn._euiSkinned = true
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
    end

    btn.text = W.Text(btn, 11, Theme.text, "CENTER")
    btn.text:SetPoint("LEFT", 6, 0)
    btn.text:SetPoint("RIGHT", -6, 0)
    btn.text:SetText(label or "")

    function btn:SetSelected(on)
        self.selected = on == true
        paintButton(self)
    end

    btn:SetScript("OnEnter", function(self)
        self.hover = true
        paintButton(self)
    end)
    btn:SetScript("OnLeave", function(self)
        self.hover = false
        paintButton(self)
    end)
    btn:SetScript("OnClick", onClick)
    W.TrackAccent(function()
        paintButton(btn)
    end)
    paintButton(btn)
    return btn
end

-- Flat glyph button. Always keep the bundled glyphs as a fallback.
function W.GlyphButton(parent, iconKey, size, onClick, tip, bare)
    local btn = CreateFrame("Button", nil, parent)
    btn.hover = false
    btn:SetSize(size, size)

    local S = Theme.skin
    if bare then
        btn._bare = true
    elseif S and S.Button then
        S.Button(btn)
        btn._euiSkinned = true
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
    end

    local holder = raiseAbove(btn, 3)
    local tex = holder:CreateTexture(nil, "OVERLAY")
    local glyph = floor(size * 0.55 + 0.5)
    tex:SetSize(glyph, glyph)
    tex:SetPoint("CENTER")
    tex:SetTexture(W.IconPath(iconKey))

    local function paint()
        tex:SetTexture(W.IconPath(iconKey))
        tex:SetVertexColor(1, 1, 1, btn.hover and 1 or 0.6)
        if btn.bg then
            btn.bg:SetColorTexture(unpack(btn.hover and Theme.bgHover or Theme.bgRaised))
            btn.border:SetColor(unpack(btn.hover and Theme.muted or Theme.borderControl))
        end
    end
    btn:SetScript("OnEnter", function(self)
        self.hover = true
        paint()
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hover = false
        paint()
        GameTooltip:Hide()
    end)
    btn:SetScript("OnClick", onClick)
    W.TrackAccent(paint)
    paint()
    return btn
end

-- Toggles -------------------------------------------------------------------

local function daylightToggle(parent, label, get, set)
    local sw = Theme.daylight.Switch(parent)
    local text = W.Text(sw, 12, Theme.text)
    text:SetPoint("LEFT", sw, "RIGHT", 6, 0)
    text:SetText(label)
    sw:SetHitRectInsets(0, -(text:GetStringWidth() or 0) - 6, 0, 0)
    function sw:Update() self.SetOn(get() == true) end
    sw:SetScript("OnClick", function(self)
        set(get() ~= true)
        self:Update()
    end)
    sw:Update()
    return sw
end

function W.Toggle(parent, label, get, set)
    if Theme.daylight and Theme.daylight.Switch then return daylightToggle(parent, label, get, set) end
    local S = Theme.skin
    if S and S.Checkbox then
        local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        S.Checkbox(cb)
        local text = W.Text(cb, 12, Theme.text)
        text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        text:SetText(label)
        cb:SetHitRectInsets(0, -(text:GetStringWidth() or 0) - 6, 0, 0)
        function cb:Update()
            self:SetChecked(get() == true)
        end
        cb:SetScript("OnClick", function(self)
            set(self:GetChecked() == true)
            self:Update()
        end)
        cb:Update()
        return cb
    end

    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(320, 22)

    local box = CreateFrame("Frame", nil, btn)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 4, 0)
    makeSolid(box, "BACKGROUND", Theme.input)
    local border = W.Border(box, Theme.borderControl, "BORDER")
    local check = box:CreateTexture(nil, "OVERLAY")
    check:SetPoint("TOPLEFT", 3, -3)
    check:SetPoint("BOTTOMRIGHT", -3, 3)

    local text = W.Text(btn, 12, Theme.text)
    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    text:SetText(label)

    function btn:Update()
        check:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
        check:SetShown(get() == true)
    end
    btn:SetScript("OnClick", function(self)
        set(not (get() == true))
        self:Update()
    end)
    btn:SetScript("OnEnter", function()
        border:SetColor(Theme.accent)
    end)
    btn:SetScript("OnLeave", function()
        border:SetColor(Theme.borderControl)
    end)
    W.TrackAccent(function()
        btn:Update()
    end)
    btn:Update()
    return btn
end

-- Flat horizontal slider ----------------------------------------------------

function W.Slider(parent, label, minVal, maxVal, step, formatFn, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(300, 38)

    local title = W.Text(holder, 11, Theme.muted)
    title:SetPoint("TOPLEFT", 0, 0)
    title:SetText(label or "")

    local valText = W.Text(holder, 11, Theme.text, "RIGHT")
    valText:SetPoint("TOPRIGHT", 0, 0)

    local track = CreateFrame("Frame", nil, holder)
    track:SetHeight(6)
    track:SetPoint("TOPLEFT", 0, -20)
    track:SetPoint("TOPRIGHT", 0, -20)
    makeSolid(track, "BACKGROUND", Theme.input, -2)
    W.Border(track, Theme.borderControl, "BORDER", -1)

    local fill = track:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", 1, 1)
    fill:SetWidth(1)

    local slider = CreateFrame("Slider", nil, track)
    slider:SetPoint("TOPLEFT", 0, 4)
    slider:SetPoint("BOTTOMRIGHT", 0, -4)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(8, 14)
    thumb:SetColorTexture(1, 1, 1, 0.92)
    slider:SetThumbTexture(thumb)

    local function syncVisual(v)
        local frac = (v - minVal) / (maxVal - minVal)
        local tw = track:GetWidth() or 300
        fill:SetWidth(max(1, floor((tw - 2) * frac + 0.5)))
        fill:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.85)
        valText:SetText(formatFn(v))
    end

    local ready = false
    slider:SetScript("OnValueChanged", function(_, v)
        v = floor(v / step + 0.5) * step
        syncVisual(v)
        if ready then
            onChange(v)
        end
    end)
    track:SetScript("OnSizeChanged", function()
        syncVisual(slider:GetValue() or minVal)
    end)
    W.TrackAccent(function()
        syncVisual(slider:GetValue() or minVal)
    end)

    function holder:SetValue(v)
        ready = false
        slider:SetValue(v)
        syncVisual(v)
        ready = true
    end
    return holder
end

-- Window --------------------------------------------------------------------

-- A secure parent can disappear mid-drag without delivering OnDragStop.
-- PLAYER_REGEN_ENABLED finishes any interrupted drag outside lockdown.
local movingFrame

function W.StartDrag(frame, onStart)
    if InCombatLockdown() then return end
    movingFrame = frame
    if onStart then
        onStart(frame)
    else
        frame:StartMoving()
    end
end

function W.StopDrag(frame)
    if not movingFrame or InCombatLockdown() then return false end
    if frame and frame ~= movingFrame then return false end
    movingFrame:StopMovingOrSizing()
    movingFrame = nil
    return true
end

local function makeCloseButton(bar, frame)
    local function dismiss()
        if not InCombatLockdown() then frame:Hide() end
    end
    if Theme.daylight and Theme.daylight.Close then
        local close = Theme.daylight.Close(bar, dismiss, 22)
        close:SetPoint("RIGHT", -2, 0)
        return close
    end
    local close = CreateFrame("Button", nil, bar)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -2, 0)
    if bar.GetFrameLevel and close.SetFrameLevel then
        close:SetFrameLevel((bar:GetFrameLevel() or 0) + 1)
    end

    local S = Theme.skin
    if S and S.CloseButton then
        S.CloseButton(close)
    else
        local tex = close:CreateTexture(nil, "OVERLAY")
        tex:SetSize(11, 11)
        tex:SetPoint("CENTER")
        tex:SetTexture(W.IconPath("close"))
        tex:SetVertexColor(1, 1, 1, 0.65)
        W.TrackAccent(function()
            tex:SetTexture(W.IconPath("close"))
        end)
        close:SetScript("OnEnter", function()
            tex:SetVertexColor(1, 1, 1, 1)
        end)
        close:SetScript("OnLeave", function()
            tex:SetVertexColor(1, 1, 1, 0.65)
        end)
    end
    close:SetScript("OnClick", dismiss)
    return close
end

-- Title bar with logo, drag handle and close button.
function W.Window(globalName, parent, width, height)
    local frame = CreateFrame("Frame", globalName, parent)
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetClampRectInsets(0, 0, 24, 0)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:Hide()
    if type(UISpecialFrames) == "table" and globalName then
        UISpecialFrames[#UISpecialFrames + 1] = globalName
    end

    local S = Theme.skin
    if S and S.Shell then
        S.Shell(frame)
    elseif not daylightShell(frame, WINDOW_SHELL) then
        makeSolid(frame, "BACKGROUND", Theme.bg, -8)
        local topStrip = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        topStrip:SetColorTexture(unpack(Theme.barBg))
        topStrip:SetPoint("TOPLEFT")
        topStrip:SetPoint("TOPRIGHT")
        topStrip:SetHeight(W.TITLE_BAR_HEIGHT)

        frame.border = W.Border(frame, Theme.border, "OVERLAY", 6)
    end

    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(W.TITLE_BAR_HEIGHT)
    -- Sit above EUI's border overlay.
    if frame.GetFrameLevel and bar.SetFrameLevel then
        bar:SetFrameLevel((frame:GetFrameLevel() or 0) + 10)
    end
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() W.StartDrag(frame) end)
    bar:SetScript("OnDragStop", function() W.StopDrag(frame) end)

    local topRule = W.Line(bar)
    topRule:SetPoint("BOTTOMLEFT")
    topRule:SetPoint("BOTTOMRIGHT")

    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.LOGO)
    logo:SetSize(38, 38)
    logo:SetPoint("CENTER", bar, "TOPLEFT", 32, -1)
    -- A bump in the title bar's own color, so the mascot grows out of the window.
    local disc
    if Theme.ellesmere then
        disc = W.Disc(bar, 0.055, 0.051, 0.043) -- EllesmereUI's title strip as it renders
    else
        disc = W.Disc(bar, Theme.bg[1] * 0.5, Theme.bg[2] * 0.5, Theme.bg[3] * 0.5)
    end
    if disc then
        disc:SetSize(50, 50)
        disc:SetPoint("CENTER", logo)
    end

    frame.title = W.Text(bar, 13)
    frame.title:SetPoint("LEFT", bar, "LEFT", 62, 0) -- centered in the bar, not on the logo
    local function paintTitle()
        frame.title:SetText(Theme.Hex(Theme.accent) .. ns.TITLE .. "|r")
    end
    paintTitle()
    W.TrackAccent(paintTitle)

    frame.close = makeCloseButton(bar, frame)
    frame.bar = bar
    return frame
end
