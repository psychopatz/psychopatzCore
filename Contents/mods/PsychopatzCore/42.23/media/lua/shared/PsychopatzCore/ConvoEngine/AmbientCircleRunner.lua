-- Unified multi-actor ambient banter circle runner for PsychopatzCore (<= 260 LOC).
-- Story selection, provenance/appraisal, and overheard fact recording live in
-- AmbientCircleRunner_Selection.lua. Retires PsychopatzAmbientBanter.lua cleanly.
-- Bounded PC_RingCache cooldowns, 0 ModData bytes, cleared via ConvoRuntimeReset.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local ConvoSession = require "PsychopatzCore/ConvoEngine/ConvoSession"
local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local SelectionSlice = require "PsychopatzCore/ConvoEngine/AmbientCircleRunner_Selection"

require "PsychopatzCore/Dialogue/Social/social_ambient_banter"
require "PsychopatzCore/Dialogue/Stories/social_core_stories_ambient"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Runner = PsychopatzCore.ConvoEngine.AmbientCircleRunner or {}
PsychopatzCore.ConvoEngine.AmbientCircleRunner = Runner
PsychopatzCore.AmbientCircleRunner = Runner

Runner.VERSION = 1
Runner.DEFAULT_COOLDOWN_SECONDS = 150
Runner.DEFAULT_MAX_TURNS = 3
Runner.MAX_COOLDOWN_PAIRS = 64
Runner.MAX_STORY_COOLDOWNS = 64

local PROVIDERS = PC_Registry.GetOrCreate("Core.AmbientStoryProviders", {
    keyField = "id",
    ownerField = "owner",
    priorityField = "priority",
    orderBy = "priority_desc",
    defaultPriority = 50,
})

Runner._providers = PROVIDERS
Runner._pairCooldowns = Runner._pairCooldowns or RingCache.NewMap(Runner.MAX_COOLDOWN_PAIRS)
Runner._storyCooldowns = Runner._storyCooldowns or RingCache.NewMap(Runner.MAX_STORY_COOLDOWNS)
Runner._seq = tonumber(Runner._seq) or 0

SelectionSlice.Attach(Runner, PROVIDERS)

local function extractID(actor)
    if type(actor) ~= "table" then return tostring(actor or "") end
    return tostring(actor.actorID or actor.actorId or actor.id or "")
end

local function extractFirstName(actor)
    if type(actor) ~= "table" then return "Survivor" end
    local id = type(actor.identity) == "table" and actor.identity or nil
    local raw = (id and (id.forename or id.displayName))
        or actor.firstName or actor.displayName or actor.name
    if type(raw) ~= "string" or raw == "" then return "Survivor" end
    return string.match(raw, "^%s*(%S+)") or raw
end

local function pairKey(idA, idB)
    return (idA < idB) and (idA .. "|" .. idB) or (idB .. "|" .. idA)
end

local function normalizeParticipant(raw)
    if type(raw) ~= "table" then return nil end
    local actor = type(raw.actor) == "table" and raw.actor or raw
    local id = extractID(raw)
    if id == "" then id = extractID(actor) end
    if id == "" then return nil end
    local prof = Personality.Resolve(actor)
    return {
        id = id,
        name = raw.name or extractFirstName(actor),
        isPlayer = raw.isPlayer == true,
        actor = actor,
        role = raw.role or actor.internalRole or actor.role or "member",
        disposition = prof and prof.axes or {},
        context = {
            actorRole = raw.role or actor.internalRole or actor.role or "member",
            voiceRegister = prof and prof.voiceRegister or "guarded",
        },
    }
end

function Runner.RegisterStoryProvider(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" or type(spec.select) ~= "function" then
        return false, "invalid_story_provider"
    end
    return PROVIDERS:Register(id, {
        id = id,
        owner = tostring(spec.owner or "PsychopatzCore"),
        priority = tonumber(spec.priority) or 50,
        select = spec.select,
    }, { owner = spec.owner or "PsychopatzCore", priority = tonumber(spec.priority) or 50 })
end

function Runner.UnregisterStoryProvider(id)
    if type(id) ~= "string" or id == "" then return false end
    return PROVIDERS:Unregister(id)
end

function Runner.ListStoryProviders()
    local out, list = {}, PROVIDERS:List()
    for i = 1, #list do
        out[#out + 1] = { id = list[i].id, owner = list[i].owner, priority = list[i].priority }
    end
    return out
end

function Runner.Reset()
    Runner._pairCooldowns:Clear()
    Runner._storyCooldowns:Clear()
    Runner._seq = 0
    return true
end

Runner.ResetCooldowns = Runner.Reset

function Runner.IsOnCooldown(idA, idB, nowSec, cooldownSec)
    local a, b = tostring(idA or ""), tostring(idB or "")
    if a == "" or b == "" then return false end
    local last = Runner._pairCooldowns:Get(pairKey(a, b))
    if last == nil then return false end
    return ((tonumber(nowSec) or 0) - last) < (tonumber(cooldownSec) or Runner.DEFAULT_COOLDOWN_SECONDS)
end

function Runner.OpenCircle(spec)
    spec = type(spec) == "table" and spec or {}
    local rawParts = type(spec.participants) == "table" and spec.participants or {}
    local participants = {}
    for i = 1, #rawParts do
        local p = normalizeParticipant(rawParts[i])
        if p then
            participants[#participants + 1] = p
            if #participants >= 4 then break end
        end
    end
    if #participants < 2 then return nil, "insufficient_participants" end

    local idA, idB = participants[1].id, participants[2].id
    local nowSec = tonumber(spec.nowSec) or 0
    if spec.skipCooldown ~= true and Runner.IsOnCooldown(idA, idB, nowSec, spec.cooldownSeconds) then
        return nil, "pair_on_cooldown"
    end

    local ctx = type(spec.context) == "table" and spec.context or {}
    local selected = nil
    if type(spec.storyID) == "string" and spec.storyID ~= "" and DialogueStories.Get(spec.storyID) then
        selected = {
            storyID = spec.storyID,
            kind = tostring(spec.kind or "ambient"),
            topic = tostring(spec.topic or spec.storyID),
            maxTurns = tonumber(spec.maxTurns),
        }
    else
        selected = Runner.SelectStory(participants, ctx)
    end
    if not selected or not selected.storyID or not DialogueStories.Get(selected.storyID) then
        return nil, "story_unavailable"
    end

    local mergedCtx = {}
    for k, v in pairs(ctx) do mergedCtx[k] = v end
    if type(selected.context) == "table" then
        for k, v in pairs(selected.context) do mergedCtx[k] = v end
    end
    local mergedTokens = {}
    if type(spec.tokens) == "table" then
        for k, v in pairs(spec.tokens) do mergedTokens[k] = v end
    end
    if type(selected.tokens) == "table" then
        for k, v in pairs(selected.tokens) do mergedTokens[k] = v end
    end

    Runner._seq = Runner._seq + 1
    local maxTurns = math.max(1, math.min(4, tonumber(spec.maxTurns or selected.maxTurns) or Runner.DEFAULT_MAX_TURNS))
    local session, err = ConvoSession.Open({
        id = spec.id or ("ambient_circle:" .. tostring(Runner._seq)),
        storyID = selected.storyID,
        mode = "ambient_circle",
        topic = selected.topic or selected.storyID,
        subject = selected.subject,
        participants = participants,
        initiatorID = spec.initiatorID or idA,
        maxTurns = maxTurns,
        context = mergedCtx,
        tokens = mergedTokens,
        nowHours = tonumber(spec.nowHours or ctx.worldAgeHours) or 0,
        collectHooks = false,
    })
    if not session then return nil, err or "session_open_failed" end

    Runner._pairCooldowns:Put(pairKey(idA, idB), nowSec)
    Runner._storyCooldowns:Put(selected.storyID, nowSec)

    return {
        id = session.id,
        session = session,
        storyID = selected.storyID,
        kind = selected.kind or "ambient",
        topic = selected.topic or selected.storyID,
        providerID = selected.providerID,
        provenance = selected.provenance,
        appraisal = selected.appraisal,
        overheardFacts = selected.overheardFacts or {},
        participants = participants,
        deliverySink = type(spec.deliverySink) == "function" and spec.deliverySink or nil,
        started = false,
        closed = false,
        lines = {},
    }
end

function Runner.StepTurn(circle, nowMs)
    if type(circle) ~= "table" or circle.closed == true or not circle.session then
        return nil, "circle_closed"
    end
    local sess = circle.session
    if sess.status ~= "active" then
        circle.closed = true
        return nil, "session_inactive"
    end

    local turn, err
    if not circle.started then
        circle.started = true
        turn, err = sess:OpenTurn()
    else
        turn, err = sess:SelectNextAutonomousTurn(tostring(nowMs or sess.turnCount))
    end
    if not turn then
        circle.closed = true
        return nil, err or "no_turn"
    end

    local speakerID = tostring(turn.speakerID or turn.actorID or sess.initiatorID or "")
    local targetID = nil
    for i = 1, #circle.participants do
        if circle.participants[i].id ~= speakerID then
            targetID = circle.participants[i].id
            break
        end
    end

    local delivered = {}
    local function emitOne(spID, lineText, perf)
        local text = tostring(lineText or "")
        if text == "" then return end
        local sp = sess.participants and sess.participants[spID] or nil
        local payload = {
            speakerID = spID,
            speakerName = (sp and sp.name) or "Survivor",
            targetID = targetID,
            text = text,
            storyID = circle.storyID,
            topic = circle.topic,
            nodeID = turn.nodeID,
            performance = perf,
            overheardFacts = circle.overheardFacts,
            terminal = (turn.terminal == true) or (sess.status ~= "active"),
        }
        circle.lines[#circle.lines + 1] = payload
        delivered[#delivered + 1] = payload
        if circle.deliverySink then
            PC_Util.safeBoundary("AmbientCircle.Deliver", circle.deliverySink, payload, circle)
        end
    end

    if turn.kind == "open" then
        emitOne(speakerID, turn.text, turn.performance)
    else
        local choiceLine = turn.choiceText or turn.say or turn.text
        local replyLine = turn.replyText or turn.reply
        local responderID = turn.responderID or targetID or sess.initiatorID
        emitOne(speakerID, choiceLine, turn.playerPerformance or (type(turn.offer) == "table" and turn.offer.playerPerformance or nil))
        if type(replyLine) == "string" and replyLine ~= "" then
            emitOne(responderID, replyLine, turn.performance)
        end
    end

    if turn.terminal == true or sess.status ~= "active" then
        circle.closed = true
    end
    return delivered[1], delivered
end

return Runner
