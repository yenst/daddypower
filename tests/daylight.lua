-- Run with lua5.1 tests/daylight.lua. Reuse the same 40-player WoW mock
-- as the Ellesmere, combat, and standalone tests, changing only the UI suite.
local function setup(ns, game)
    -- Exercise the same delayed login path as a reload during combat.
    game.combat(true)
    local events, movers, saved, skins = {}, {}, {}, {}
    local plugin, api = {}, { major = 1, minor = 33 }
    DaylightUI = { API = api }
    local raid, party = game.widget(), game.widget()
    local preview, pet = game.widget(), game.widget()
    local tint, font, unlocked, attached = 0.6, "DaylightFont.ttf", false, 0
    local hidden = {}
    function issecretvalue(value) return value == hidden end

    function api.For(name)
        assert(name == "DaddyPower")
        return plugin
    end
    function api.Font() return font end
    function api.Accent() return tint, 0.3, 0.8 end
    function api.Colors() return { TEXT = { 0.8, 0.8, 0.9 }, LABEL = { 1, 0.9, 0.7 } } end
    function api.CardColors() return { window = { 0.08, 0.08, 0.09 }, card = { 0.1, 0.1, 0.11 } } end
    function api.GetSetting(scope, key)
        assert(scope == "general")
        return ({ textOutline = "OUTLINE", textShadow = false, windowAlpha = 0.82 })[key]
    end
    function api.ClassColor(token)
        assert(not issecretvalue(token))
        return 0.7, 0.8, 0.9
    end
    function api.IsUnlocked() return unlocked end
    function api.Skin(frame, opts)
        assert(not InCombatLockdown())
        skins[frame] = opts
    end
    function api.Switch(parent)
        local sw = CreateFrame("Button", nil, parent)
        function sw.SetOn(value) sw.on = value end
        return sw
    end
    function api.Button(parent, label)
        local b = CreateFrame("Button", nil, parent)
        b.text = b:CreateFontString()
        b.text:SetText(label)
        return b
    end
    function api.Close(parent, dismiss)
        local b = CreateFrame("Button", nil, parent)
        b:SetScript("OnClick", dismiss)
        return b
    end
    function api.Attach(button)
        assert(button == raid or button == party)
        assert(not InCombatLockdown())
        attached = attached + 1
        button.holder = game.widget()
        button.holder.raidData = {}
        return button.holder
    end
    function plugin.On(event, fn)
        assert(not events[event], "duplicate listener for " .. event)
        events[event] = fn
        if event == "FrameMade" then
            fn("raid", raid, "raid1", false)
            fn("raid", preview, "raid1", true)
            fn("partypet", pet, "raid1", false)
        end
        return {}
    end
    function plugin.RegisterMover(frame, key, label, default)
        assert(not movers[key] and label:find("DaddyPower"))
        movers[key] = { frame = frame, default = default }
        frame:SetPoint(unpack(default))
        return true
    end
    function plugin.ResetMover(key)
        local e = assert(movers[key])
        e.frame:SetPoint(unpack(e.default))
        saved[key] = nil
        return true
    end
    function plugin.SaveMover(key)
        assert(not InCombatLockdown())
        saved[key] = { movers[key].frame:GetPoint() }
        return true
    end
    local function unlock(value)
        unlocked = value
        events.UnlockChanged(value)
    end
    local function checkFrames()
        local marker = raid.holder.indicator
        assert(marker.texture.textureID == 19740 and marker:IsShown())
        assert(not preview.holder and not pet.holder)
        assert(marker.host == raid.holder and marker.size == 16)
        events.FrameMade("party", party, "raid2", false)
        game.flush()
        assert(party.holder.indicator.texture.textureID == 19742)
        assert(attached == 2)
        raid:SetSize(64, 18)
        events.FrameStyled("raid", raid, "raid1", false)
        game.flush()
        assert(marker.size == 9)
        events.FrameRemoved("raid", raid, "raid1", false)
        events.FrameUnitChanged("raid", raid, "raid2", false)
        game.flush()
        assert(marker.texture.textureID == 19742)
        events.FrameUnitChanged("raid", raid, hidden, false)
        game.flush()
        assert(not marker:IsShown())
        events.FrameUnitChanged("raid", raid, "raid1", false)
        game.flush()
        assert(marker:IsShown() and attached == 2)
        events.FrameRemoved("party", party, "raid2", false)
        game.flush()
        assert(not party.holder.indicator:IsShown())
    end
    local function checkMovers(card, launcher, cast)
        local anchor = movers.card.frame
        assert(card.parent == anchor and anchor._point[4] == 120 and anchor._point[5] == -80)
        assert(movers.launcher.frame == launcher and not launcher:IsShown())
        ns.Mover.SetActive(true, true)
        assert(ns.Mover.IsActive() and not cast.attrs.spell)
        unlock(true)
        assert(not ns.Mover.IsActive() and launcher:IsShown() and ns.Card.IsUnlocked())
        assert(not cast.attrs.spell and not cast.attrs.macrotext2)
        assert(not ns.Mover.SetActive(true, true))
        unlock(false)
        assert(not launcher:IsShown() and cast.attrs.spell == "19740")
        card.plan.scripts.OnDragStart()
        anchor:SetPoint("TOP", UIParent, "TOP", 150, -100)
        card.plan.scripts.OnDragStop()
        assert(saved.card[4] == 150 and ns.db.position.y == -100)
        assert(movers.card.default[5] == -100)
        ns.Mover.ResetAll()
        assert(not saved.card and not ns.db.position and anchor._point[4] == 260)
        ns.db.scale = 1.25
        ns.Refresh()
        game.flush()
        assert(anchor:GetWidth() == 190 * ns.db.scale and card:GetScale() == ns.db.scale)
        anchor:SetScale(1.5)
        card.plan.scripts.OnDragStart()
        anchor:SetPoint("TOP", UIParent, "TOP", 150, -100)
        card.plan.scripts.OnDragStop()
        assert(movers.card.default[5] == -150 and ns.db.position.y == -120)
        ns.Mover.SetActive(true, true)
        local overlay = ns.Mover.GetOverlay("DaddyPower_Launcher")
        overlay.scripts.OnDragStart()
        launcher:SetPoint("CENTER", UIParent, "CENTER", 30, 70)
        overlay.scripts.OnDragStop()
        ns.Mover.SetActive(false, true)
        assert(saved.launcher[4] == 30 and ns.db.launcherPosition.y == 70)
    end
    local function checkSettings()
        ns.PlanWindow.Toggle()
        local plan = game.frames.DaddyPowerPlan
        assert(skins[plan].window)
        plan.close.scripts.OnClick()
        assert(not plan:IsShown())
        local panel = game.canvas()
        panel:Show()
        panel.scripts.OnShow()
        local sw
        for _, b in ipairs(game.buttons) do
            if b._font and b._font.value == "Blessings on Daylight frames" then sw = b end
        end
        assert(sw and sw.on)
        sw.scripts.OnClick(sw)
        game.flush()
        assert(not ns.db.daylightBlessings and ns.db.ellesmereBlessings and not raid.holder.indicator:IsShown())
        sw.scripts.OnClick(sw)
        game.flush()
        assert(ns.db.daylightBlessings and raid.holder.indicator:IsShown())
    end
    local function checkCombat(cast)
        unlock(true)
        game.combat(true)
        game.fire("PLAYER_REGEN_DISABLED")
        assert(not raid.holder.indicator:IsShown())
        local writes = game.writes()
        font, tint = "Next.ttf", 0.5
        events.StyleChanged()
        unlock(false)
        events.FrameUnitChanged("raid", raid, "raid2", false)
        assert(ns.Theme.font ~= font and game.writes() == writes)
        game.combat(false)
        game.fire("PLAYER_REGEN_ENABLED")
        game.flush()
        assert(not ns.Card.IsUnlocked() and cast.attrs.spell == "19740")
        assert(ns.Theme.font == font and ns.Theme.accent[1] == tint)
        assert(raid.holder.indicator.texture.textureID == 19742)
    end
    return function()
        assert(not ns.db and not game.frames.DaddyPowerNext and not next(movers))
        game.combat(false)
        game.fire("PLAYER_REGEN_ENABLED")
        game.flush()
        local t = ns.Theme
        assert(t.daylight == api and not t.ellesmere and not t.skin and not next(game.eui))
        assert(t.font == font and t.fontFlags == "OUTLINE" and not t.fontShadow)
        assert(t.bg[4] == 0.82 and t.bgRaised[3] == 0.11 and t.accent[1] == tint)
        assert(t.ClassColor("PALADIN") == 0.7 and t.ClassColor(hidden) == 0.8)
        assert(ns.W.IconPath("settings"):find("DaylightUI", 1, true))
        tint = 0.7
        events.StyleChanged()
        events.Login()
        assert(t.accent[1] == tint)
        local card, cast = game.frames.DaddyPowerCard, game.frames.DaddyPowerNext
        assert(skins[card].window and skins[card].noBevel)
        checkFrames()
        checkMovers(card, game.frames.DaddyPowerLauncher, cast)
        checkSettings()
        checkCombat(cast)
        ns.db.assign, ns.db.normal = {}, {}
        ns.Refresh()
        game.flush()
        assert(not raid.holder.indicator:IsShown())
        events.FrameStyled("raid", raid, "raid2", false)
        assert(not game.pending())
        print("Daylight theme, settings, dual movers, live assignments and combat recovery passed")
    end
end

assert(loadfile("tests/raid.lua"))(setup)

-- Optional means optional. The base addon must work on its own and when
-- Daylight explicitly refuses callbacks or changes to a different API major.
local function fallback(mode, configure)
    assert(loadfile("tests/raid.lua"))(function(ns, game)
        configure()
        return function()
            if mode == "inactive" then
                assert(not ns.db and not game.frames.DaddyPowerNext and not next(game.eui))
            elseif mode == "ellesmere" then
                assert(ns.Theme.ellesmere and game.eui.DaddyPower_Card and not ns.Theme.daylight)
            else
                local cast = game.frames.DaddyPowerNext
                assert(ns.db and cast and not ns.Theme.daylight and not ns.Theme.ellesmere)
                ns.Mover.SetActive(true, true)
                assert(ns.Card.IsUnlocked() and not cast.attrs.spell)
                ns.Mover.SetActive(false, true)
                assert(cast.attrs.spell)
            end
        end
    end)
end

fallback("ellesmere", function()
    DaylightUI = { API = { major = 2, For = error } }
end)
fallback("inactive", function()
    function UnitClass() return "Druid", "DRUID" end
    DaylightUI = { API = { major = 1, For = error, Accent = error, Font = error } }
end)
fallback("inactive", function()
    C_AddOns = { IsAddOnLoaded = function(name) return name == "PallyPower" end }
end)
fallback("standalone", function()
    C_AddOns, DaylightUI, EllesmereUI = nil, nil, nil
end)
fallback("standalone", function()
    local function refused() return { On = function() end } end
    DaylightUI = { API = { major = 1, For = refused, Accent = error, Font = error } }
    EllesmereUI = nil
end)
print("Daylight version, class, PallyPower, standalone and declined plugin checks passed")
