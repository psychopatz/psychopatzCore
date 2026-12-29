-- Living Memory & World-Fact Conversational Hook Primitive for PsychopatzCore (E7A).
-- Voice-conditioned memory callbacks live in social_hooks.lua (`social.hook.*`)
-- via PsychopatzConvoHooks_Collectors.lua and retire cleanly via RepeatHistory.
-- 0 bytes persisted, 0 OnTick, <= 245 LOC; Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Collectors = require "PsychopatzCore/ConvoEngine/PsychopatzConvoHooks_Collectors"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Hooks = PsychopatzCore.ConvoEngine.ConvoHooks or {}
PsychopatzCore.ConvoEngine.ConvoHooks = Hooks

Hooks.VERSION = 2
Hooks.MAX_MEMORY_SCAN = 8
Hooks.MAX_WORLD_SCAN = 8
Hooks.MAX_HOOKS = 2
Hooks.SPATIAL_THREAT_TTL_MS = 90000

local function normLower(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", ""))
end

local function compareHooks(a, b)
    if (a.priority or 0) ~= (b.priority or 0) then return (a.priority or 0) > (b.priority or 0) end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function collectSpatialThreatHooks(actor, context, options, out)
    local threat = (type(context) == "table" and type(context.lastSpatialThreat) == "table" and context.lastSpatialThreat)
        or (type(actor) == "table" and type(actor.runtime) == "table" and type(actor.runtime.lastSpatialThreat) == "table" and actor.runtime.lastSpatialThreat) or nil
    if not threat then return end
    local now = tonumber((type(options) == "table" and options.now) or (type(context) == "table" and context.now))
    local at = tonumber(threat.at)
    if now and at and (now - at) > Hooks.SPATIAL_THREAT_TTL_MS then return end
    local loc = tostring(threat.location or threat.phrase or "")
    if loc == "" then return end
    local count = math.max(1, math.floor(tonumber(threat.count) or 1))
    local portal, kind = tostring(threat.portal or ""), tostring(threat.kind or "zombie")
    local isBreach = threat.isBreach == true or portal == "door" or portal == "window" or portal == "barricade"
    local isHorde = threat.isHorde == true or count >= 12

    if isBreach then
        local cp = count >= 5 and "a whole pack" or (count >= 2 and "several of them" or "something")
        out[#out + 1] = {
            id = "spatial:breach", kind = "spatial_threat", priority = 97,
            subjectLabel = "something banging " .. loc, locationLabel = loc, timeLabel = "just now",
            line = "Hold on - I just heard " .. cp .. " banging " .. loc .. ".",
            detail = "Right " .. loc .. ". Sounds like " .. cp .. " trying to force a way in - stay ready.",
            followUpLabel = "Where's that banging coming from?", followUpUtterance = "Where's that banging coming from?",
        }
    elseif isHorde then
        out[#out + 1] = {
            id = "spatial:horde", kind = "spatial_threat", priority = 97,
            subjectLabel = "a massive horde", locationLabel = loc, timeLabel = "just now",
            line = "Keep your voice down - there's a massive horde " .. loc .. ".",
            detail = "Counted at least " .. tostring(count) .. " of 'em packed " .. loc .. ". One loud sound and they'll be all over us.",
            followUpLabel = "How many did you see?", followUpUtterance = "How many did you see?",
        }
    else
        local noun = (kind == "human_hostile" or kind == "bandit" or kind == "hostile")
            and (count > 1 and "hostiles" or "a hostile")
            or (count >= 6 and "a pack of walkers" or (count > 1 and "walkers" or "a walker"))
        out[#out + 1] = {
            id = "spatial:contact", kind = "spatial_threat", priority = 90,
            subjectLabel = noun, locationLabel = loc, timeLabel = "just a minute ago",
            line = "Stay sharp - spotted " .. noun .. " " .. loc .. ".",
            detail = "Saw " .. noun .. " " .. loc .. ". Watch your corners if we head that way.",
            followUpLabel = "Where did you see them?", followUpUtterance = "Where did you see them?",
        }
    end
end

local function collectStateAndTensionHooks(actor, playerKey, context, out)
    local ms = type(actor) == "table" and type(actor.runtime) == "table" and actor.runtime.pendingMilestone or nil
    if type(ms) == "table" and type(ms.line) == "string" and ms.line ~= "" then
        local target, alt = tostring(ms.playerKey or ""), string.gsub(tostring(playerKey or ""), "^player:", "")
        if target == "" or target == playerKey or target == alt then
            out[#out + 1] = {
                id = "milestone:" .. tostring(ms.kind or "tier"), kind = "relationship_milestone",
                milestoneKind = ms.kind, priority = 96, subjectLabel = "our standing",
                line = ms.line, detail = tostring(ms.detail or ms.line),
                followUpLabel = tostring(ms.followUp or "Glad we're on the same page."),
                followUpUtterance = tostring(ms.followUp or "Glad we're on the same page."),
                timeLabel = "just now", locationLabel = "right here",
            }
        end
    end

    local hostile = type(context) == "table" and context.hostile == true
    if hostile then return end
    local injured = (type(context) == "table" and context.injured == true) or (type(actor) == "table" and actor.injured == true)
    if injured then
        out[#out + 1] = {
            id = "state:injured", kind = "personal_state", priority = 88, subjectLabel = "injury",
            line = "Been nursing a bad hit - could really use a breather and clean bandages.",
            detail = "Took a rough scrape earlier. Still on my feet, just slowing me down.",
            followUpLabel = "Do you need medical supplies?", followUpUtterance = "Do you need medical supplies?",
            timeLabel = "just earlier", locationLabel = "right here",
        }
    end
    local atm = PsychopatzCore.ConvoEngine.ConvoAtmosphere
    if atm and type(atm.ResolveInfectionTension) == "function" then
        local inf = atm.ResolveInfectionTension(actor, context)
        if type(inf) == "table" and inf.kind == "secret_bite" then
            out[#out + 1] = {
                id = "tension:secret_bite", kind = "infection_tension", priority = 95, subjectLabel = "that bite",
                line = "Look... keep your voice down. Caught a bad bite back there. Don't tell the others yet, alright?",
                detail = "Got me right through the sleeve. I know what a bite means - just need a minute to think straight.",
                followUpLabel = "Let me take a look at it.", followUpUtterance = "Let me take a look at it.",
                timeLabel = "just earlier", locationLabel = "right here",
            }
        elseif type(inf) == "table" and inf.kind == "fever_scare" then
            out[#out + 1] = {
                id = "tension:fever_scare", kind = "infection_tension", priority = 91, subjectLabel = "this fever",
                line = "Don't tell the rest of the group, but I've been burning up since that scratch. Hoping it's just a regular infection.",
                detail = "Wrapped it best I could, just feels hot as hell. Keep an eye on me if I start slipping.",
                followUpLabel = "Have you cleaned and dressed it?", followUpUtterance = "Have you cleaned and dressed it?",
                timeLabel = "since earlier", locationLabel = "right here",
            }
        end
    end
    if atm and type(atm.ResolvePhysicalStrain) == "function" then
        local st = atm.ResolvePhysicalStrain(actor, context)
        if type(st) == "table" and st.strain and st.leadCue and st.strain ~= "panicked" then
            out[#out + 1] = {
                id = "strain:" .. tostring(st.strain), kind = "physical_strain", priority = 83,
                subjectLabel = tostring(st.strain), line = st.leadCue,
                detail = "Been pushing hard out here and it's catching up fast. Could really use shelter and a breather.",
                followUpLabel = "Let's get you squared away.", followUpUtterance = "Let's get you squared away.",
                timeLabel = "right now", locationLabel = "out here",
            }
        end
    end
end

function Hooks.Select(actor, context, options)
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    local playerKey = tostring(options.playerKey or context.playerKey or "player:local")
    local candidates = {}

    collectSpatialThreatHooks(actor, context, options, candidates)
    collectStateAndTensionHooks(actor, playerKey, context, candidates)
    Collectors.Memory(actor, playerKey, context, Hooks.MAX_MEMORY_SCAN, candidates)
    Collectors.RumorAndPromise(actor, playerKey, candidates)
    Collectors.Grief(actor, candidates)
    Collectors.World(context, Hooks.MAX_WORLD_SCAN, candidates)

    if #candidates == 0 then return {} end
    local rh = PsychopatzCore.Conversation and PsychopatzCore.Conversation.RepeatHistory or nil
    if rh and type(rh.Check) == "function" then
        local filtered = {}
        local hookCtx = {
            characterUUID = playerKey,
            actorID = type(actor) == "table" and (actor.actorId or actor.actorID or actor.id) or (context.actorID or context.npcID),
            worldAgeHours = context.worldAgeHours,
        }
        for i = 1, #candidates do
            if rh.Check("hook:" .. tostring(candidates[i].id or i), { scope = "pair", maxUses = 1 }, hookCtx) then
                filtered[#filtered + 1] = candidates[i]
            end
        end
        candidates = filtered
        if #candidates == 0 then return {} end
    end
    PC_Util.sort(candidates, compareHooks)

    local maxHooks = tonumber(options.maxHooks) or Hooks.MAX_HOOKS
    if #candidates <= maxHooks then return candidates end
    local out = {}
    for i = 1, maxHooks do out[i] = candidates[i] end
    return out
end

function Hooks.Acknowledge(hook, ctx)
    if type(hook) ~= "table" or not hook.id then return false end
    local rh = PsychopatzCore.Conversation and PsychopatzCore.Conversation.RepeatHistory or nil
    if rh and type(rh.Commit) == "function" then
        rh.Commit("hook:" .. tostring(hook.id), { scope = "pair", maxUses = 1 }, ctx or {}, "acknowledged")
        return true
    end
    return false
end

function Hooks.AnswerFollowUp(hook, queryText)
    if type(hook) ~= "table" then return nil end
    local q = normLower(tostring(queryText or ""))
    if q == "" then return nil end

    if string.find(q, "where", 1, true) ~= nil then
        local loc, subj = tostring(hook.locationLabel or "around here"), tostring(hook.subjectLabel or "that")
        if hook.kind == "spatial_threat" then
            return { branch = "CONVO_HOOK_ELABORATED", text = tostring(hook.detail or ("Right " .. loc .. ". Stay sharp.")), suppressDebate = true }
        end
        return { branch = "CONVO_HOOK_ELABORATED", text = "Over near " .. loc .. ", from what I heard about " .. subj .. ".", suppressDebate = true }
    end
    if string.find(q, "when", 1, true) ~= nil then
        return { branch = "CONVO_HOOK_ELABORATED", text = "Happened " .. tostring(hook.timeLabel or "not long ago") .. ". Still fresh enough to watch yourself.", suppressDebate = true }
    end
    local followNorm = normLower(tostring(hook.followUpUtterance or ""))
    if (followNorm ~= "" and q == followNorm)
        or string.find(q, "what happened", 1, true) ~= nil or string.find(q, "tell me more", 1, true) ~= nil
        or string.find(q, "how many", 1, true) ~= nil or string.find(q, "medical supplies", 1, true) ~= nil
    then
        return { branch = "CONVO_HOOK_ELABORATED", text = tostring(hook.detail or hook.line or "That's about all I know for sure."), suppressDebate = true }
    end
    return nil
end

function Hooks.TryDispatch(ctx, ir)
    if type(ctx) ~= "table" or type(ctx.activeConvoHook) ~= "table" then return nil end
    local raw = type(ir) == "table" and (ir.rawText or ir.normalizedText) or ""
    if raw == "" then return nil end
    local answered = Hooks.AnswerFollowUp(ctx.activeConvoHook, raw)
    if answered ~= nil then
        Hooks.Acknowledge(ctx.activeConvoHook, ctx)
        ctx.activeConvoHook = nil
    end
    return answered
end

function Hooks.BuildFollowUpChoice(hooks)
    if type(hooks) ~= "table" or #hooks == 0 then return nil end
    local top = hooks[1]
    if type(top) ~= "table" or not top.followUpLabel or top.followUpLabel == "" then return nil end
    return {
        id = "hook.followup." .. tostring(top.id or "active"),
        kind = "suggestion", band = "band1_reaction",
        label = tostring(top.followUpLabel), text = tostring(top.followUpLabel),
        utterance = tostring(top.followUpUtterance or top.followUpLabel),
        source = "ConvoHooks", variant = "chip",
    }
end

return Hooks
