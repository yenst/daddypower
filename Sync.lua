local _, ns = ...

-- PallyPower Forever (PLPWR) protocol interoperability and DPJ1 routing.
-- Exchanges SELF, ASELF, FREEASSIGN, NASSIGN, ASSIGN, MASSIGN, PASSIGN,
-- AASSIGN, REQ, and CLEAR over PARTY, RAID, INSTANCE_CHAT, and WHISPER.
local Sync = {}
ns.Sync = Sync

local PREFIX = "PLPWR"
local JUDGEMENT_PREFIX = "DPJ1"
local SYMBOL_OF_KINGS_ID = 21177
local MAX_NASSIGN_PAYLOAD = 235
local BLESSING_WIRE_SLOTS = 6
local AURA_WIRE_SLOTS = 7
local REQ_REPLY_COOLDOWN = 2
local WISDOM, MIGHT, KINGS = 1, 2, 3
local DEFAULT_ORDER = { KINGS, WISDOM, MIGHT }
local PHYSICAL_ORDER = { KINGS, MIGHT, WISDOM }
local PHYSICAL = { WARRIOR = true, ROGUE = true, HUNTER = true }

local ALLOWED_CHANNELS = {
    PARTY = true,
    RAID = true,
    INSTANCE_CHAT = true,
    WHISPER = true,
}

local format = string.format
local concat = table.concat
local min = math.min
local next = next
local pairs = pairs
local tonumber = tonumber

local lastReplyAt = {}
local ranksScratch = {}
local classesScratch = {}

local function getItemCount(itemID)
    if C_Item and C_Item.GetItemCount then
        return C_Item.GetItemCount(itemID)
    end
    if GetItemCount then
        return GetItemCount(itemID)
    end
    return 0
end

local function send(message, target)
    if ns.sim then
        return
    end
    local channel = target and "WHISPER" or ns.GetGroupChannel()
    C_ChatInfo.SendAddonMessage(PREFIX, message, channel, target)
end

-- Forever names contain spaces; only NASSIGN encodes spaces as underscores.
local function encodeWireName(name)
    return (name:gsub(" ", "_"))
end

local function positiveID(raw)
    local id = tonumber(raw)
    if id and id > 0 then
        return id
    end
    return nil
end

-- Two hex digits per spell slot, "nn" when unlearned.
local function parseKnownSpells(ranks, count, out)
    local known = out or {}
    for i = 1, count do
        local ch = ranks:sub(i * 2 - 1, i * 2 - 1)
        known[i] = ch ~= "" and ch ~= "n"
    end
    return known
end

local function clearPlan(plan, keepAura)
    if not keepAura then
        plan.aura = nil
    end
    ns.Wipe(plan.assign)
    ns.Wipe(plan.normal)
end

local function ensurePeer(name)
    local peer = ns.peers[name]
    if peer then
        return peer
    end
    local unit = ns.FindGroupUnit(name)
    if not unit or not ns.IsUnitPaladin(unit) then
        return nil
    end
    peer = { assign = {}, normal = {} }
    ns.peers[name] = peer
    return peer
end

local function resolveTargetState(rawName, sender, isLeader)
    if not rawName then
        return nil, false
    end
    local name = Ambiguate(rawName, "none")
    if name == ns.me or name == UnitName("player") then
        if isLeader or ns.db.free then
            return ns.db, true
        end
        return nil, false
    end
    local peer = ns.peers[name]
    if sender ~= name and not isLeader and not (peer and peer.free) then
        return nil, false
    end
    if not peer then
        peer = ensurePeer(name)
    end
    return peer, false
end

-- Outgoing protocol ---------------------------------------------------------

local function sendAura(target)
    ns.Wipe(ranksScratch)
    for i = 1, AURA_WIRE_SLOTS do
        local aura = ns.auras[i]
        local rank = aura and aura.rank
        ranksScratch[i] = rank and format("%x0", rank) or "nn"
    end
    send("ASELF " .. concat(ranksScratch) .. "@" .. (ns.db.aura or 0), target)
end

local function encodeClasses(assign)
    ns.Wipe(classesScratch)
    for i = 1, #ns.CLASSES do
        local id = assign[i]
        if id and id > 0 then
            classesScratch[i] = id
        else
            classesScratch[i] = "n"
        end
    end
    return concat(classesScratch)
end

local function sendBlessings(target)
    ns.Wipe(ranksScratch)
    for i = 1, BLESSING_WIRE_SLOTS do
        local spell = ns.spells[i]
        if spell and (spell.rank or 0) > 0 then
            ranksScratch[i] = format("%x%x", min(spell.rank, 15), spell.talent or 0)
        else
            ranksScratch[i] = "nn"
        end
    end

    send("SELF " .. concat(ranksScratch) .. "@" .. encodeClasses(ns.db.assign), target)
end

local function publish(target)
    if not IsInGroup() then return end
    sendBlessings(target)
    sendAura(target)
    send("FREEASSIGN " .. (ns.db.free and "YES" or "NO") .. " | SYMCOUNT " .. getItemCount(SYMBOL_OF_KINGS_ID), target)

    local batch = ""
    local selfWire = encodeWireName(ns.me)
    for classIndex, names in pairs(ns.db.normal) do
        for playerName, id in pairs(names) do
            local entry = format("%s %d %s %d", selfWire, classIndex, encodeWireName(playerName), id)
            if #batch + #entry > MAX_NASSIGN_PAYLOAD then
                send("NASSIGN " .. batch, target)
                batch = ""
            end
            if batch == "" then
                batch = entry
            else
                batch = batch .. "@" .. entry
            end
        end
    end
    if batch ~= "" then
        send("NASSIGN " .. batch, target)
    end
end

-- Incoming command handlers -------------------------------------------------

local function handleClear(msg, isLeader)
    local keepAura = msg == "CLEAR SKIP"
    if isLeader then
        for _, peer in pairs(ns.peers) do
            clearPlan(peer, keepAura)
        end
    elseif not ns.db.free then
        return false, false
    end
    clearPlan(ns.db, keepAura)
    return true, true
end

local function handleAura(command, msg, sender, isLeader)
    local name, rawID, learned
    if command == "ASELF" then
        name = sender
        learned, rawID = msg:match("^ASELF ([0-9a-fn]+)@([0-7n])$")
    else
        name, rawID = msg:match("^AASSIGN (.+) ([0-7])$")
    end
    if not rawID then
        return false, false
    end
    local targetState = resolveTargetState(name, sender, isLeader)
    if not targetState then
        return false, false
    end
    local id = positiveID(rawID)
    targetState.aura = (id and ns.auras[id]) and id or nil
    if learned and targetState ~= ns.db then
        targetState.auras = parseKnownSpells(learned, #ns.auras, targetState.auras)
    end
    -- Aura selection does not invalidate blessing coverage.
    return true, false
end

local function handleBulkAssign(command, msg, sender, isLeader)
    local name, slots, learned
    if command == "SELF" then
        name = sender
        learned, slots = msg:match("^SELF ([0-9a-fn]+)@([0-6n]+)$")
    else
        name, slots = msg:match("^PASSIGN (.+)@([0-6n]+)$")
    end
    if not slots or #slots ~= #ns.CLASSES then
        return false, false
    end
    local targetState, isMine = resolveTargetState(name, sender, isLeader)
    if not targetState then
        return false, false
    end
    if learned and targetState ~= ns.db then
        targetState.spells = parseKnownSpells(learned, BLESSING_WIRE_SLOTS, targetState.spells)
    end
    -- SELF carries only class assignments; overrides arrive separately via NASSIGN.
    for i = 1, #ns.CLASSES do
        targetState.assign[i] = positiveID(slots:sub(i, i))
    end
    return true, isMine
end

local function handleAssign(msg, sender, isLeader)
    local name, rawClass, rawID = msg:match("^ASSIGN (.+) ([1-9]) ([0-6])$")
    local targetState, isMine = resolveTargetState(name, sender, isLeader)
    if not targetState then
        return false, false
    end
    targetState.assign[tonumber(rawClass)] = positiveID(rawID)
    return true, isMine
end

local function handleMassAssign(msg, sender, isLeader)
    local name, rawID = msg:match("^MASSIGN (.+) ([0-6])$")
    local targetState, isMine = resolveTargetState(name, sender, isLeader)
    if not targetState then
        return false, false
    end
    local id = positiveID(rawID)
    for i = 1, #ns.CLASSES do
        targetState.assign[i] = id
    end
    return true, isMine
end

local function setOverride(plan, classIndex, target, id)
    local overrides = plan.normal[classIndex]
    if not overrides then
        if not id then return end
        overrides = {}
        plan.normal[classIndex] = overrides
    end
    overrides[target] = id
    if not next(overrides) then
        plan.normal[classIndex] = nil
    end
end

local function handleNormalAssign(msg, sender, isLeader)
    local touched = false
    local anyMine = false
    for entry in msg:sub(9):gmatch("[^@]+") do
        local rawName, rawClass, rawTarget, rawID = entry:match("^(%S+) ([1-9]) (%S+) ([0-7])$")
        if rawName then
            local targetState, isMine = resolveTargetState((rawName:gsub("_", " ")), sender, isLeader)
            local target = Ambiguate((rawTarget:gsub("_", " ")), "none")
            if targetState and ns.FindGroupUnit(target) then
                local classIndex = tonumber(rawClass)
                local id = positiveID(rawID)
                setOverride(targetState, classIndex, target, id)
                touched = true
                if isMine then
                    anyMine = true
                end
            end
        end
    end
    return touched, anyMine
end

local function handleFreeAssign(msg, sender)
    local peer = ensurePeer(sender)
    if not peer then
        return false, false
    end
    peer.free = msg:match("^FREEASSIGN YES") ~= nil
    return true, false
end

-- Public API ----------------------------------------------------------------

function Sync.Init()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    C_ChatInfo.RegisterAddonMessagePrefix(JUDGEMENT_PREFIX)
end

function Sync.ClearSession()
    ns.Wipe(lastReplyAt)
end

function Sync.Request()
    if IsInGroup() then
        send("REQ")
        ns.Judgements.Request()
    end
end

function Sync.Broadcast()
    publish()
end

function Sync.BroadcastBlessings()
    if IsInGroup() then sendBlessings() end
end

function Sync.SetAura(auraID)
    ns.db.aura = auraID
    if IsInGroup() then
        sendAura()
    end
    if ns.Schedule then
        ns.Schedule()
    end
end

function Sync.ClearOverrides(classIndex, owner)
    owner = owner or ns.me
    local plan = (owner == ns.me) and ns.db or ns.peers[owner]
    local names = plan and plan.normal[classIndex]
    if not names then
        return
    end
    if IsInGroup() then
        local ownerWire = encodeWireName(owner)
        for playerName in pairs(names) do
            send(format("NASSIGN %s %d %s 0", ownerWire, classIndex, encodeWireName(playerName)))
        end
    end
    plan.normal[classIndex] = nil
end

-- Same rule PallyPower applies: lead or assist (outside instance groups), or
-- the target Paladin opted into Free Assignment.
function Sync.CanControl(name)
    if name == ns.me then
        return true
    end
    local peer = ns.peers[name]
    if not peer then
        return false
    end
    if peer.free or ns.sim then
        return true
    end
    return not ns.IsInstanceGroup() and ns.IsOfficer("player")
end

-- One-click blessing assignments --------------------------------------------

local function getCasters()
    local casters = { { name = ns.me, spells = ns.spells, assign = ns.db.assign } }
    local fixed = {}
    for name, peer in pairs(ns.peers) do
        if Sync.CanControl(name) and peer.spells then
            casters[#casters + 1] = { name = name, spells = peer.spells, assign = peer.assign }
        else
            fixed[#fixed + 1] = peer
        end
    end
    table.sort(casters, function(a, b) return a.name < b.name end)
    return casters, fixed
end

-- Prefer a free caster. If necessary, move an earlier blessing to another
-- caster who knows it. Each search can displace at most two other blessings.
local function placeBlessing(casters, id, chosen, seen)
    for _, caster in ipairs(casters) do
        if caster.spells[id] and not chosen[caster] then
            chosen[caster] = id
            return true
        end
    end
    for _, caster in ipairs(casters) do
        if caster.spells[id] and not seen[caster] then
            seen[caster] = true
            if placeBlessing(casters, chosen[caster], chosen, seen) then
                chosen[caster] = id
                return true
            end
        end
    end
    return false
end

local function chooseBlessings(casters, covered, order)
    local chosen = {}
    local count = 0
    for _, id in ipairs(order) do
        if covered[id] or placeBlessing(casters, id, chosen, {}) then
            count = count + 1
        end
    end
    return chosen, count
end

local function assignClass(casters, fixed, index, token)
    local covered = {}
    for _, peer in ipairs(fixed) do
        local id = peer.assign[index]
        if id and (not peer.spells or peer.spells[id]) then covered[id] = true end
    end
    -- Keep the same roles across classes whenever full coverage is possible.
    local chosen, count = chooseBlessings(casters, covered, DEFAULT_ORDER)
    if count < #DEFAULT_ORDER and PHYSICAL[token] then
        chosen, count = chooseBlessings(casters, covered, PHYSICAL_ORDER)
    end
    for _, caster in ipairs(casters) do
        if caster.assign[index] ~= chosen[caster] then
            caster.assign[index] = chosen[caster]
            caster.changed = true
        end
    end
    return count
end

function Sync.AutoAssign()
    local casters, fixed = getCasters()
    local total = 0
    for index, token in ipairs(ns.CLASSES) do
        total = total + assignClass(casters, fixed, index, token)
    end
    for _, caster in ipairs(casters) do
        if caster.changed and IsInGroup() then
            if caster.name == ns.me then
                sendBlessings()
            else
                send("PASSIGN " .. caster.name .. "@" .. encodeClasses(caster.assign))
            end
        end
    end
    ns.Refresh()
    return total, #ns.CLASSES * #DEFAULT_ORDER
end

-- Manual assignments --------------------------------------------------------

function Sync.AssignOverride(owner, classIndex, target, id)
    if ns.IsSecret(owner) or ns.IsSecret(target) or ns.IsSecret(id) then return end
    if not target or not Sync.CanControl(owner) then return end
    local plan = ns.peers[owner]
    if owner == ns.me then plan = ns.db end
    local overrides = plan.normal[classIndex]
    if (overrides and overrides[target]) == id then return end
    setOverride(plan, classIndex, target, id)
    if IsInGroup() then
        send(format("NASSIGN %s %d %s %d", encodeWireName(owner), classIndex, encodeWireName(target), id or 0))
    end
    ns.Refresh()
end

function Sync.AssignPeer(name, classIndex, blessingID)
    if name == ns.me or not Sync.CanControl(name) then
        return
    end
    local peer = ns.peers[name]
    if not peer then
        return
    end
    if not blessingID then
        Sync.ClearOverrides(classIndex, name)
    end
    peer.assign[classIndex] = blessingID
    if IsInGroup() then
        send(format("ASSIGN %s %d %d", name, classIndex, blessingID or 0))
    end
    if ns.Schedule then
        ns.Schedule()
    end
end

function Sync.AssignPeerAura(name, auraID)
    if name == ns.me or not Sync.CanControl(name) then
        return
    end
    local peer = ns.peers[name]
    if not peer then
        return
    end
    peer.aura = auraID
    if IsInGroup() then
        send(format("AASSIGN %s %d", name, auraID or 0))
    end
    if ns.Schedule then
        ns.Schedule()
    end
end

function Sync.Receive(route, msg, channel, sender)
    if ns.IsSecret(route) or ns.IsSecret(sender) or ns.IsSecret(msg) then
        return
    end
    if (route ~= PREFIX and route ~= JUDGEMENT_PREFIX) or not ALLOWED_CHANNELS[channel] then
        return
    end
    if not sender or not IsInGroup() then
        return
    end
    sender = Ambiguate(sender, "none")
    if sender == ns.me then
        return
    end
    local unit = ns.FindGroupUnit(sender)
    if not unit then
        return
    end
    if route == JUDGEMENT_PREFIX then
        return ns.Judgements.Receive(msg, unit)
    end

    local isLeader = not ns.IsInstanceGroup() and ns.IsOfficer(unit)
    if msg == "REQ" then
        local now = GetTime()
        if not lastReplyAt[sender] or now - lastReplyAt[sender] >= REQ_REPLY_COOLDOWN then
            lastReplyAt[sender] = now
            if isLeader or ns.IsInstanceGroup() then
                publish()
            else
                publish(sender)
            end
        end
        return
    end

    local handled, isMine = false, false
    local command = msg:match("^(%u+) ")
    if msg == "CLEAR" or msg == "CLEAR SKIP" then
        handled, isMine = handleClear(msg, isLeader)
    elseif command == "ASELF" or command == "AASSIGN" then
        handled, isMine = handleAura(command, msg, sender, isLeader)
    elseif command == "SELF" or command == "PASSIGN" then
        handled, isMine = handleBulkAssign(command, msg, sender, isLeader)
    elseif command == "ASSIGN" then
        handled, isMine = handleAssign(msg, sender, isLeader)
    elseif command == "MASSIGN" then
        handled, isMine = handleMassAssign(msg, sender, isLeader)
    elseif command == "NASSIGN" then
        handled, isMine = handleNormalAssign(msg, sender, isLeader)
    elseif command == "FREEASSIGN" then
        handled, isMine = handleFreeAssign(msg, sender)
    end

    if not handled then
        return
    end
    if isMine then
        ns.Refresh()
    elseif ns.Schedule then
        ns.Schedule()
    end
end
