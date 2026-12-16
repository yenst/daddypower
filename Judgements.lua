local _, D = ...
local prefix = "DPJ1"
D.judges = {}
D.judgeLabels = {"Light","Wisdom","Crusader"}

local function officer(unit)
    return UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit)
end

local function send(msg)
    local channel = IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY"
    C_ChatInfo.SendAddonMessage(prefix,msg,channel)
end

local function share()
    local j = D.judges
    send("J|"..(j[1] or "").."|"..(j[2] or "").."|"..(j[3] or ""))
end

function D.RequestJudgements()
    if IsInGroup() then send("?") end
end

function D.AssignJudge(index,name)
    if name then
        for i=1,3 do if D.judges[i]==name then D.judges[i]=nil end end
    end
    D.judges[index]=name
    if IsInGroup() then
        if officer("player") then share()
        else print(D.TAG.."Local plan only. Leaders and assistants can share Judgements.") end
    end
    D.Schedule()
end

local last = -10
function D.ReceiveJudgements(msg,unit)
    if msg=="?" then
        if officer("player") and next(D.judges) and GetTime()-last>=2 then
            last=GetTime()
            share()
        end
        return
    end
    if not officer(unit) then return end
    local a,b,c = msg:match("^J|([^|]*)|([^|]*)|([^|]*)$")
    if not a then return end
    local names, raid = {}, IsInRaid()
    for i=raid and 1 or 0, raid and GetNumGroupMembers() or GetNumSubgroupMembers() do
        local u = raid and "raid"..i or i==0 and "player" or "party"..i
        local n = GetUnitName(u,true)
        if not (issecretvalue and issecretvalue(n)) and n and select(2,UnitClass(u))=="PALADIN" then
            names[n]=true
        end
    end
    local plan = {a,b,c}
    for i=1,3 do
        local n = plan[i]
        if n=="" then plan[i]=nil
        elseif not names[n] then return
        else names[n]=nil end
    end
    for i=1,3 do
        if plan[i]==D.me and D.judges[i]~=D.me then
            print(D.TAG.."Your boss Judgement: "..D.judgeLabels[i])
        end
    end
    D.judges=plan
    D.Schedule()
end
