-- World-, Need-, Broadcast-, Channel-, and Commerce-Aware Mixed-Initiative Follow-Up Planner.
-- Appends at most 1 grounded proactive follow-up question every >= 3 turns,
-- strictly suppressed during combat, urgency, low/exhausted patience, or active grievances.
-- Surfaces visible player wounds/rain, fresh (< 2h) TV/radio broadcasts,
-- pluggable domain proactive providers (e.g. trader bag/cooler/shortage pitches),
-- NPC low ammo/food/water (ph.inventory_readiness), and channel-aware topic prompts.
-- RAM-only, 0 save bytes, 0 OnTick, Kahlua2-safe Lua 5.1 (<= 225 LOC).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local MI = PsychopatzCore.ConvoEngine.MixedInitiative or {}
PsychopatzCore.ConvoEngine.MixedInitiative = MI

MI.VERSION = 3
MI.COOLDOWN_TURNS = 3
MI.Providers = MI.Providers or {}
MI.ProviderOrder = MI.ProviderOrder or {}

local function compareProviders(a, b)
    local pa = MI.Providers[a] and tonumber(MI.Providers[a].priority) or 50
    local pb = MI.Providers[b] and tonumber(MI.Providers[b].priority) or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

function MI.RegisterProvider(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.evaluate) ~= "function" then
        return false, "invalid_provider"
    end
    local existed = MI.Providers[id] ~= nil
    MI.Providers[id] = {
        id = id,
        owner = tostring(spec.owner or "core"),
        priority = tonumber(spec.priority) or 50,
        evaluate = spec.evaluate,
    }
    if not existed then
        MI.ProviderOrder[#MI.ProviderOrder + 1] = id
    end
    PC_Util.sort(MI.ProviderOrder, compareProviders)
    return true, id
end

function MI.UnregisterProvider(id)
    id = tostring(id or "")
    if id == "" or not MI.Providers[id] then return false end
    MI.Providers[id] = nil
    for i = #MI.ProviderOrder, 1, -1 do
        if MI.ProviderOrder[i] == id then table.remove(MI.ProviderOrder, i) end
    end
    return true
end

local FOLLOWUPS_BY_TOPIC = {
    survival_lore = {
        question = "How about you - holding up alright out here?",
        qud = { kind = "HEALTH_CHECK", topic = "wellbeing", ttlTurns = 2 },
    },
    emotion_state = {
        question = "Need to take five and catch your breath?",
        qud = { kind = "YES_NO", topic = "rest", ttlTurns = 2 },
    },
    stock_query = {
        question = "Want me to open up my pack so you can look?",
        qud = { kind = "PROPOSAL", topic = "trade", action = "TRADE_OPEN", ttlTurns = 2 },
        radioQuestion = "Want me to check my route and swing your way?",
        radioQud = { kind = "YES_NO", topic = "rendezvous", action = "RENDEZVOUS_QUOTE", ttlTurns = 2 },
        requiresTrader = true,
    },
    medical = {
        question = "You got any scratches I should know about?",
        qud = { kind = "HEALTH_CHECK", topic = "medical", ttlTurns = 2 },
    },
}

local function isRadioChannel(ctx)
    if type(ctx) ~= "table" then return false end
    local ch = string.lower(tostring(ctx.channel or ctx.channelMedium or ctx.conversationMode or ctx.mode or ""))
    return ch == "radio" or ch == "remote" or ctx.isRadio == true
end

local function isSuppressed(ctx)
    if type(ctx) ~= "table" then return false end
    if ctx.inCombat == true or ctx.urgent == true or ctx.hostile == true then return true end
    local patience = string.lower(tostring(ctx.patienceLevel or ""))
    if patience == "low" or patience == "exhausted" then return true end
    local sit = type(ctx.dialogueSituation) == "table" and ctx.dialogueSituation or nil
    if sit and sit.inCombat == true then return true end
    if type(ctx.gist) == "table" and ctx.gist.unresolvedOffense ~= nil then return true end
    local padV = tonumber(ctx.padV) or (type(ctx.pad) == "table" and tonumber(ctx.pad.v)) or nil
    if padV ~= nil and padV <= -15 then return true end
    if string.lower(tostring(ctx.feelingFamily or "")) == "aversive" then return true end
    return false
end

local function pickFreshBroadcastFollowUp(wm, ctx)
    if ctx.lastBroadcastPropagation ~= nil or ctx.skipBroadcastFollowUp == true then return nil end
    local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    local digest = PsychopatzCore and PsychopatzCore.BroadcastDigest or nil
    if not wkg or type(wkg.PeekLastBroadcast) ~= "function" then return nil end
    local fact = wkg.PeekLastBroadcast()
    if type(fact) ~= "table" or wm.lastProactiveBroadcastID == fact.factID then return nil end

    local nowH = tonumber(ctx.worldAgeHours)
    if digest and type(digest.ClassifyRecency) == "function" then
        local band = digest.ClassifyRecency(fact, nowH)
        if band ~= "fresh_shock" then return nil end
    end
    local actorID = ctx.actorID or ctx.npcID or (type(ctx.actor) == "table" and (ctx.actor.actorID or ctx.actor.id))
    if actorID and type(wkg.KnowledgeState) == "table" and type(wkg.KnowledgeState.byActor) == "table" then
        local entry = wkg.KnowledgeState.byActor[tostring(actorID)]
        local ref = entry and entry.refs and entry.refs[fact.factID] or nil
        if type(ref) ~= "table" or ref.provenance == "told" then return nil end
    else
        return nil
    end
    local p = type(fact.payload) == "table" and fact.payload or {}
    local ch = tostring(p.channel or "the broadcast")
    local claim = tostring(p.claim or p.excerpt or "what just aired")
    wm.lastProactiveBroadcastID = fact.factID
    return {
        question = "Did you catch what " .. ch .. " just said about " .. claim .. "?",
        qud = { kind = "YES_NO", topic = "broadcast", factID = fact.factID, ttlTurns = 2 },
    }
end

local function pickProviderFollowUp(wm, ir, ctx)
    for i = 1, #MI.ProviderOrder do
        local prov = MI.Providers[MI.ProviderOrder[i]]
        if prov and type(prov.evaluate) == "function" then
            local ok, res = PC_Util.safeBoundary("MixedInitiative.Provider:" .. prov.id, prov.evaluate, wm, ir, ctx)
            if ok and type(res) == "table" and type(res.question) == "string" and res.question ~= "" then
                return res
            end
        end
    end
    return nil
end

local EMPTY_REQ = {}

local function pickNeedOrWorldFollowUp(wm, ir, ctx)
    if ctx.playerBleeding == true or ctx.playerInjured == true or ctx.listenerInjured == true then
        local q = (ctx.playerBleeding == true)
            and "Hold on - you're bleeding pretty bad. Need help patching that up?"
            or "Looks like you took a rough hit - need a clean bandage?"
        return { question = q, qud = { kind = "HEALTH_CHECK", topic = "medical", ttlTurns = 2 } }
    end

    local bcast = pickFreshBroadcastFollowUp(wm, ctx)
    if bcast then return bcast end

    local provSpec = pickProviderFollowUp(wm, ir, ctx)
    if provSpec then return provSpec end

    if Facts and type(Facts.Query) == "function" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, EMPTY_REQ)
        if type(rd) == "table" and rd.available == true then
            if rd.unarmed ~= true and rd.hasAmmoData == true and (tonumber(rd.ammoCount) or 0) <= 3 then
                local wpn = tostring(rd.primaryWeapon or "gun")
                return {
                    question = "I'm running dry on ammo for my " .. wpn .. " - got any spare rounds?",
                    qud = { kind = "YES_NO", topic = "ammo", ttlTurns = 2 },
                }
            elseif (tonumber(rd.hunger) or 0) >= 0.60 then
                return {
                    question = "Stomach's been growling all morning - got any extra food to spare?",
                    qud = { kind = "YES_NO", topic = "food", ttlTurns = 2 },
                }
            elseif (tonumber(rd.thirst) or 0) >= 0.60 then
                return {
                    question = "Running real low on clean water - know anywhere nearby to refill?",
                    qud = { kind = "YES_NO", topic = "water", ttlTurns = 2 },
                }
            end
        end
    end

    if ctx.raining == true or ctx.isRaining == true or ctx.isStorm == true then
        return {
            question = "Rain's coming down hard - you got a dry spot lined up before dark?",
            qud = { kind = "YES_NO", topic = "shelter", ttlTurns = 2 },
        }
    end
    return nil
end

function MI.MaybeFollowUp(wm, ir, ctx)
    if type(wm) ~= "table" or type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    if isSuppressed(ctx) then return nil end
    local turn = tonumber(wm.turnCount) or 0
    local last = tonumber(wm.lastProactiveTurn) or -99
    if (turn - last) < MI.COOLDOWN_TURNS then return nil end

    local spec = pickNeedOrWorldFollowUp(wm, ir, ctx)
    if not spec then
        local topic = string.lower(tostring(ir.topic or ""))
        local cand = FOLLOWUPS_BY_TOPIC[topic]
        if cand then
            local roleLow = string.lower(tostring(ctx.role or ctx.actorRole or ctx.traderRole or ""))
            local isTrader = (ctx.isTrader == true) or (roleLow == "trader") or (roleLow == "merchant")
            if cand.requiresTrader ~= true or isTrader then
                if isRadioChannel(ctx) and type(cand.radioQuestion) == "string" then
                    spec = { question = cand.radioQuestion, qud = cand.radioQud or cand.qud }
                else
                    spec = cand
                end
            end
        end
    end
    if not spec then return nil end

    wm.lastProactiveTurn = turn
    if type(WM.PushQUD) == "function" and type(spec.qud) == "table" then
        WM.PushQUD(wm, spec.qud)
    end
    return spec.question
end

return MI
