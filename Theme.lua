local _, ns = ...

-- The standalone palette follows DaylightUI or EllesmereUI when available.
local floor = math.floor
local format = string.format
local pcall = pcall
local type = type

local Theme = {
    bg = { 0.067, 0.067, 0.067, 0.97 },
    barBg = { 0, 0, 0, 0.50 },
    bgRaised = { 0.085, 0.085, 0.085, 0.92 },
    bgHover = { 0.13, 0.13, 0.13, 0.96 },
    inset = { 0.04, 0.04, 0.04, 0.85 },
    input = { 0.02, 0.02, 0.02, 1 },
    border = { 0.20, 0.20, 0.20, 1 },
    borderControl = { 0.25, 0.25, 0.25, 1 },
    hairline = { 1, 1, 1, 0.08 },
    hoverWash = { 1, 1, 1, 0.06 },
    rowAlt = { 1, 1, 1, 0.025 },
    text = { 0.95, 0.95, 0.95, 1 },
    muted = { 1, 1, 1, 0.55 },
    dim = { 1, 1, 1, 0.35 },
    accent = { 0.94, 0.72, 0.27, 1 }, -- warm gold matching icon when standalone
    good = { 0.24, 0.86, 0.48, 1 },
    bad = { 0.95, 0.38, 0.36, 1 },
    font = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
    fontFlags = "",
    fontShadow = true,
    ellesmere = false,
    skin = nil,
}
ns.Theme = Theme

local listeners = {}
local skinRegistered = false

local function readColor(c)
    if type(c) ~= "table" then
        return nil
    end
    local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return r, g, b
    end
end

local function notifyListeners()
    for i = 1, #listeners do
        pcall(listeners[i])
    end
end

-- DaylightUI ----------------------------------------------------------------

local CARD_COLORS = {
    bg = "window", bgRaised = "card", bgHover = "controlHover",
    inset = "sidebar", input = "stage", border = "cardEdge",
    borderControl = "cardLit", hairline = "line",
}
local TEXT_COLORS = { text = "TEXT", muted = "LABEL", dim = "OFF", good = "GOOD", bad = "BAD" }

local function copyColors(keys, source)
    for name, key in pairs(keys) do
        local c = source and source[key]
        local r, g, b = readColor(c)
        if r then
            local dest = Theme[name]
            dest[1], dest[2], dest[3], dest[4] = r, g, b, c[4] or 1
        end
    end
end

local function syncFromDaylight(api)
    Theme.daylight, Theme.ellesmere, Theme.skin = api, false, nil
    local r, g, b = api.Accent()
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        Theme.accent[1], Theme.accent[2], Theme.accent[3] = r, g, b
    end
    local file = api.Font()
    if type(file) == "string" and file ~= "" then Theme.font = file end
    if api.CardColors then copyColors(CARD_COLORS, api.CardColors()) end
    if api.Colors then copyColors(TEXT_COLORS, api.Colors()) end
    if not api.GetSetting then return end
    local flags = api.GetSetting("general", "textOutline")
    if type(flags) == "string" then Theme.fontFlags = flags end
    Theme.fontShadow = api.GetSetting("general", "textShadow") ~= false
    Theme.bg[4] = api.GetSetting("general", "windowAlpha") or Theme.bg[4]
end

-- EllesmereUI ---------------------------------------------------------------

local function syncFromSkin(S)
    if type(S) ~= "table" then
        return
    end
    Theme.ellesmere = true
    if type(S.GetAccentColor) == "function" then
        local ok, r, g, b = pcall(S.GetAccentColor)
        if ok and type(r) == "number" then
            Theme.accent = { r, g, b, 1 }
        end
    end
    if type(S.GetPanelColor) == "function" then
        local ok, r, g, b, a = pcall(S.GetPanelColor)
        if ok and type(r) == "number" then
            Theme.bgRaised = { r, g, b, a or 0.92 }
        end
    end
    if type(S.GetFont) == "function" then
        local ok, path, flags = pcall(S.GetFont)
        if ok and type(path) == "string" and path ~= "" then
            Theme.font = path
            Theme.fontFlags = type(flags) == "string" and flags or ""
            Theme.fontShadow = (Theme.fontFlags == "")
        end
    end
end

local function syncFromCore()
    local eui = _G.EllesmereUI
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUI")
    if not (loaded and type(eui) == "table") then
        return
    end
    Theme.ellesmere = true
    local r, g, b = readColor(eui.ELLESMERE_GREEN)
    if r then
        Theme.accent = { r, g, b, 1 }
    end
    if type(eui.GetFontPath) == "function" then
        local ok, path = pcall(eui.GetFontPath, "blizzardSkin")
        if ok and type(path) == "string" and path ~= "" then
            Theme.font = path
        end
    end
    if type(eui.GetFontOutlineFlag) == "function" then
        local ok, flags = pcall(eui.GetFontOutlineFlag, "blizzardSkin")
        if ok and type(flags) == "string" then
            Theme.fontFlags = flags
            Theme.fontShadow = (flags == "")
        end
    end
end

local function onSkinReady(S)
    if Theme.daylight then return end
    Theme.skin = S
    syncFromSkin(S)
    if type(S.OnLooksChanged) == "function" then
        S.OnLooksChanged(function()
            if Theme.daylight then return end
            syncFromSkin(S)
            notifyListeners()
        end)
    end
    notifyListeners()
end

function Theme.OnChange(fn)
    if type(fn) == "function" then
        listeners[#listeners + 1] = fn
    end
end

function Theme.RegisterSkin()
    if skinRegistered or Theme.daylight then
        return
    end
    local eui = _G.EllesmereUI
    if type(eui) == "table" and type(eui.RegisterSkin) == "function" then
        skinRegistered = true
        eui.RegisterSkin("DaddyPower", onSkinReady)
    end
end

function Theme.Load()
    local api = ns.Daylight.Connect()
    if api then
        syncFromDaylight(api)
        notifyListeners()
        return
    end
    Theme.RegisterSkin()
    if Theme.skin then
        syncFromSkin(Theme.skin)
    else
        syncFromCore()
    end
    notifyListeners()
end

if not ns.Daylight.Available() then Theme.RegisterSkin() end

function Theme.Hex(color)
    local c = color or Theme.text
    return format("|cff%02x%02x%02x",
        floor((c[1] or 1) * 255 + 0.5),
        floor((c[2] or 1) * 255 + 0.5),
        floor((c[3] or 1) * 255 + 0.5))
end

function Theme.ClassColor(token)
    if ns.IsSecret(token) then return 0.8, 0.8, 0.8 end
    if Theme.daylight and Theme.daylight.ClassColor then
        return Theme.daylight.ClassColor(token)
    end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c and c.r then
        return c.r, c.g, c.b
    end
    return 0.8, 0.8, 0.8
end
