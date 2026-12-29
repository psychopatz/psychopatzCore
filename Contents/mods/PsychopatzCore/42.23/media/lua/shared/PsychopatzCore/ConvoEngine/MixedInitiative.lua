-- World-, Need-, and Broadcast-Aware Mixed-Initiative Follow-Up Planner (E7A).
-- Appends at most 1 grounded proactive follow-up question every >= 3 turns,
-- strictly suppressed during combat, urgency, low/exhausted patience, or active grievances.
-- Surfaces visible player wounds/rain, NPC low ammo/food/water (ph.inventory_readiness),
-- and fresh (< 2h) TV/radio broadcasts before falling back to topic prompts.
-- RAM-only, 0 save bytes, 0 OnTick, Kahlua2-safe Lua 5.1 (<= 175 LOC).

local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local MI = PsychopatzCore.ConvoEngine.MixedInitiative or {}
PsychopatzCore.ConvoEngine.MixedInitiative = MI

MI.VERSION = 2
MI.COOLDOWN_TURNS = 3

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
        requiresTrader = true,
    },
    medical = {
        question = "You got any scratches I should know about?",
        qud = { kind = "HEALTH_CHECK", topic = "medical", ttlTurns = 2 },
    },
}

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
    -- Epistemic honesty: NPC only raises a fresh broadcast if they actually heard it (not player-told!).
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

local EMPTY_REQ = {}

local function pickNeedOrWorldFollowUp(wm, ctx)
    if ctx.playerBleeding == true or ctx.playerInjured == true or ctx.listenerInjured == true then
        local q = (ctx.playerBleeding == true)
            and "Hold on - you're bleeding pretty bad. Need help patching that up?"
            or "Looks like you took a rough hit - need a clean bandage?"
        return { question = q, qud = { kind = "HEALTH_CHECK", topic = "medical", ttlTurns = 2 } }
    end

    local bcast = pickFreshBroadcastFollowUp(wm, ctx)
    if bcast then return bcast end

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

    local spec = pickNeedOrWorldFollowUp(wm, ctx)
    if not spec then
        local topic = string.lower(tostring(ir.topic or ""))
        local cand = FOLLOWUPS_BY_TOPIC[topic]
        if cand then
            local roleLow = string.lower(tostring(ctx.role or ctx.actorRole or ""))
            local isTrader = (ctx.isTrader == true) or (roleLow == "trader") or (roleLow == "merchant")
            if cand.requiresTrader ~= true or isTrader then
                spec = cand
            end
        end
    end
    if not spec then return nil end

    wm.lastProactiveTurn = turn
    if type(WM.PushQUD) == "function" then
        WM.PushQUD(wm, spec.qud)
    end
    return spec.question
end

return MI
