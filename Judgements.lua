local _, ns = ...

-- Session-only Boss Judgement assignments (Light, Wisdom, Crusader) synced
-- over the DaddyPower-only DPJ1 addon channel.
local Judgements = {}
ns.Judgements = Judgements

local PREFIX = "DPJ1"
local NUM_SLOTS = 3
local REPLY_COOLDOWN = 2

local next = next
local pairs = pairs

local lastReplyAt = -REPLY_COOLDOWN
local paladinScratch = {}
local planScratch = {}

local function send(msg)
    if ns.sim then
        return
    end
    C_ChatInfo.SendAddonMessage(PREFIX, msg, ns.GetGroupChannel())
end

local function share()
    local judges = ns.judges
    send("J|" .. (judges[1] or "") .. "|" .. (judges[2] or "") .. "|" .. (judges[3] or ""))
end

local function collectGroupPaladins()
    ns.Wipe(paladinScratch)
    if next(ns.byName) then
        for name, member in pairs(ns.byName) do
            if member.c == ns.PALADIN_CLASS_ID then
                paladinScratch[name] = true
            end
        end
        return paladinScratch
    end
    local isRaid = IsInRaid()
    local first = isRaid and 1 or 0
    local last = isRaid and GetNumGroupMembers() or GetNumSubgroupMembers()
    for i = first, last do
        local unit
        if isRaid then
            unit = "raid" .. i
        elseif i == 0 then
            unit = "player"
        else
            unit = "party" .. i
        end
        local fullName = GetUnitName(unit, true)
        if not ns.IsSecret(fullName) and fullName and ns.IsUnitPaladin(unit) then
            paladinScratch[fullName] = true
        end
    end
    return paladinScratch
end

-- Public API ----------------------------------------------------------------

function Judgements.Request()
    if IsInGroup() then
        send("?")
    end
end

function Judgements.Clear()
    ns.Wipe(ns.judges)
    lastReplyAt = -REPLY_COOLDOWN
end

function Judgements.Assign(index, name)
    if name then
        for i = 1, NUM_SLOTS do
            if ns.judges[i] == name then
                ns.judges[i] = nil
            end
        end
    end
    ns.judges[index] = name
    if IsInGroup() then
        if ns.IsOfficer("player") then
            share()
        else
            ns.Print("Local plan only. Leaders and assistants can share Judgements.")
        end
    end
    if ns.Schedule then
        ns.Schedule()
    end
end

function Judgements.Receive(msg, unit)
    if msg == "?" then
        local now = GetTime()
        if ns.IsOfficer("player") and next(ns.judges) and now - lastReplyAt >= REPLY_COOLDOWN then
            lastReplyAt = now
            share()
        end
        return
    end
    if not ns.IsOfficer(unit) then
        return
    end
    local a, b, c = msg:match("^J|([^|]*)|([^|]*)|([^|]*)$")
    if not a then
        return
    end

    local validPaladins = collectGroupPaladins()
    planScratch[1], planScratch[2], planScratch[3] = a, b, c
    for i = 1, NUM_SLOTS do
        local name = planScratch[i]
        if name == "" then
            planScratch[i] = nil
        elseif not validPaladins[name] then
            return
        else
            validPaladins[name] = nil
        end
    end

    for i = 1, NUM_SLOTS do
        if planScratch[i] == ns.me and ns.judges[i] ~= ns.me then
            ns.Print("Your boss Judgement: " .. ns.JUDGE_LABELS[i])
        end
        ns.judges[i] = planScratch[i]
    end
    if ns.Schedule then
        ns.Schedule()
    end
end
