local _, D = ...
local prefix = "PLPWR"
local countItem = C_Item and C_Item.GetItemCount or GetItemCount or function() return 0 end
local secret = issecretvalue or function() return false end
local channels = { PARTY=true, RAID=true, INSTANCE_CHAT=true, WHISPER=true }
D.peers = {}

function D.SyncInit()
    C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    C_ChatInfo.RegisterAddonMessagePrefix("DPJ1")
end

local function instance()
    return IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance()
end

local function send(message, target)
    if D.sim then return end
    local channel = target and "WHISPER" or instance() and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY"
    C_ChatInfo.SendAddonMessage(prefix, message, channel, target)
end

function D.Request()
    if IsInGroup() then send("REQ") D.RequestJudgements() end
end

-- Forever names contain spaces. Only NASSIGN uses underscores for spaces.
local function wire(name)
    return (name:gsub(" ", "_"))
end

function D.ClearOverrides(class, owner)
    owner = owner or D.me
    local plan = owner == D.me and D.db or D.peers[owner]
    local names = plan and plan.normal[class]
    if not names then return end
    if IsInGroup() then
        for name in pairs(names) do
            send(string.format("NASSIGN %s %d %s 0", wire(owner), class, wire(name)))
        end
    end
    plan.normal[class] = nil
end

-- Same rule PallyPower applies: lead or assist, or the Paladin opted in.
function D.CanControl(name)
    if name == D.me then return true end
    local peer = D.peers[name]
    if not peer then return false end
    if peer.free or D.sim then return true end
    return not instance() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) or false
end

function D.AssignPeer(name, class, id)
    if not D.CanControl(name) then return end
    if not id then D.ClearOverrides(class, name) end
    D.peers[name].assign[class] = id
    send(string.format("ASSIGN %s %d %d", name, class, id or 0))
    D.Schedule()
end

function D.AssignPeerAura(name, id)
    if not D.CanControl(name) then return end
    D.peers[name].aura = id
    send(string.format("AASSIGN %s %d", name, id or 0))
    D.Schedule()
end

local function sendAura(target)
    local ranks = {}
    for i = 1, 7 do
        local rank = D.auras[i] and D.auras[i].rank
        ranks[i] = rank and string.format("%x0",rank) or "nn"
    end
    send("ASELF "..table.concat(ranks).."@"..(D.db.aura or 0), target)
end

function D.SetAura(id)
    D.db.aura = id
    if IsInGroup() then sendAura() end
    D.Schedule()
end

local function publish(target)
    if not IsInGroup() then return end
    local ranks, classes = {}, {}
    for i = 1, 6 do
        local spell = D.spells[i]
        ranks[i] = spell and (spell.rank or 0) > 0
            and string.format("%x%x", math.min(spell.rank, 15), spell.talent or 0) or "nn"
    end
    for i = 1, #D.classes do
        local id = D.db.assign[i]
        classes[i] = id and id > 0 and id or "n"
    end
    send("SELF " .. table.concat(ranks) .. "@" .. table.concat(classes), target)
    sendAura(target)
    send("FREEASSIGN " .. (D.db.free and "YES" or "NO") .. " | SYMCOUNT " .. countItem(21177), target)
    local batch = ""
    for class, names in pairs(D.db.normal) do
        for name, id in pairs(names) do
            local entry = string.format("%s %d %s %d", wire(D.me), class, wire(name), id)
            if #batch + #entry > 235 then
                send("NASSIGN " .. batch, target)
                batch = ""
            end
            batch = batch == "" and entry or batch .. "@" .. entry
        end
    end
    if batch ~= "" then send("NASSIGN " .. batch, target) end
end

function D.Broadcast()
    publish()
end

-- Authorize against live roster unit tokens, including for whispers.
local function member(name)
    if name == D.me then return "player" end
    local raid = IsInRaid()
    for i = 1, GetNumGroupMembers() - (raid and 0 or 1) do
        local unit = (raid and "raid" or "party") .. i
        local full = GetUnitName(unit, true)
        if not secret(full) and full == name then return unit end
    end
end

local function positive(id)
    id = tonumber(id)
    if id and id > 0 then return id end
end

-- Two hex digits per spell, "nn" when not learned.
local function knownSpells(ranks, count)
    local known = {}
    for i = 1, count do
        local rank = ranks:sub(i * 2 - 1, i * 2 - 1)
        known[i] = rank ~= "" and rank ~= "n"
    end
    return known
end

local function clear(state, keepAura)
    if not keepAura then state.aura = nil end
    wipe(state.assign)
    wipe(state.normal)
end

local lastReply = {}
function D.Receive(route, msg, channel, sender)
    if secret(route) or secret(sender) or secret(msg) then return end
    if (route ~= prefix and route ~= "DPJ1") or not channels[channel] or not sender or not IsInGroup() then return end
    sender = Ambiguate(sender, "none")
    if sender == D.me then return end
    local unit = member(sender)
    if not unit then return end
    if route == "DPJ1" then return D.ReceiveJudgements(msg,unit) end
    local leader = not instance() and (UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit))
    if msg == "REQ" then
        local now = GetTime()
        if not lastReply[sender] or now - lastReply[sender] >= 2 then
            lastReply[sender] = now
            if leader or instance() then publish() else publish(sender) end
        end
        return
    end
    local mine = false
    local function state(name)
        if not name then return end
        name = Ambiguate(name, "none")
        if name == D.me or name == UnitName("player") then
            if leader or D.db.free then mine = true return D.db end
            return
        end
        local peer = D.peers[name]
        if sender ~= name and not leader and not (peer and peer.free) then return end
        if not peer then
            if not member(name) then return end
            peer = { assign={}, normal={} }
            D.peers[name] = peer
        end
        return peer
    end

    local command = msg:match("^(%u+) ")
    if msg == "CLEAR" or msg == "CLEAR SKIP" then
        if leader then
            for _, peer in pairs(D.peers) do clear(peer, msg == "CLEAR SKIP") end
        elseif not D.db.free then return end
        mine = true
        clear(D.db, msg == "CLEAR SKIP")
    elseif command == "ASELF" or command == "AASSIGN" then
        local name, id, learned
        if command == "ASELF" then
            name = sender
            learned, id = msg:match("^ASELF ([0-9a-fn]+)@([0-7n])$")
        else
            name, id = msg:match("^AASSIGN (.+) ([0-7])$")
        end
        if not id then return end
        local s = state(name)
        if not s then return end
        id = positive(id)
        s.aura = D.auras[id] and id or nil
        if learned and s ~= D.db then s.auras = knownSpells(learned, #D.auras) end
        mine = false -- aura selection does not invalidate blessing coverage
    elseif command == "SELF" or command == "PASSIGN" then
        local name, slots, learned
        if command == "SELF" then
            name = sender
            learned, slots = msg:match("^SELF ([0-9a-fn]+)@([0-6n]+)$")
        else
            name, slots = msg:match("^PASSIGN (.+)@([0-6n]+)$")
        end
        if not slots or #slots ~= #D.classes then return end
        local s = state(name)
        if not s then return end
        if learned and s ~= D.db then s.spells = knownSpells(learned, 6) end
        -- SELF carries only class assignments. Overrides arrive separately.
        for i = 1, #D.classes do s.assign[i] = positive(slots:sub(i,i)) end
    elseif command == "ASSIGN" then
        local name, class, id = msg:match("^ASSIGN (.+) ([1-9]) ([0-6])$")
        local s = state(name)
        if not s then return end
        s.assign[tonumber(class)] = positive(id)
    elseif command == "MASSIGN" then
        local name, id = msg:match("^MASSIGN (.+) ([0-6])$")
        local s = state(name)
        if not s then return end
        for i = 1, #D.classes do s.assign[i] = positive(id) end
    elseif command == "NASSIGN" then
        for entry in msg:sub(9):gmatch("[^@]+") do
            local name, class, target, id = entry:match("^(%S+) ([1-9]) (%S+) ([0-7])$")
            if name then
                local s = state((name:gsub("_", " ")))
                target = Ambiguate((target:gsub("_", " ")), "none")
                if s and member(target) then
                    class = tonumber(class)
                    s.normal[class] = s.normal[class] or {}
                    s.normal[class][target] = positive(id)
                end
            end
        end
    elseif command == "FREEASSIGN" and D.peers[sender] then
        D.peers[sender].free = msg:match("^FREEASSIGN YES") ~= nil
        if D.Schedule then D.Schedule() end
        return
    else
        return
    end
    if mine then D.Refresh() elseif D.Schedule then D.Schedule() end
end
