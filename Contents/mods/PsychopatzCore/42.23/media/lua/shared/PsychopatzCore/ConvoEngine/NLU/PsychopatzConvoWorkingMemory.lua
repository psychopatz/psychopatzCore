-- Bounded, RAM-only Conversational Working Memory & Free-Text Repair Primitive.
-- Performance & footprint contract:
--   * 0 bytes persisted to ModData / ModStorage (ephemeral per-session RAM only).
--   * Fixed 4-turn scalar ring buffer (no actor/world table clones).
--   * Zero OnTick polling; runs strictly on player submit.
--   * Partial-intent recovery runs ONLY on main parser miss (0 fast-path overhead).
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero goto).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local WM = PsychopatzCore.ConvoEngine.NLU.WorkingMemory or {}
PsychopatzCore.ConvoEngine.NLU.WorkingMemory = WM
PsychopatzCore.ConvoEngine.WorkingMemory = WM

local TradeFocus = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory_TradeFocus"
local ListCursor = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory_ListCursor"

WM.VERSION = 2
WM.MAX_TURNS = 4
WM.MAX_FIELD_LEN = 64
WM.SetTradeFocus = TradeFocus.Set
WM.GetTradeFocus = TradeFocus.Get
WM.SetActiveList = ListCursor.Set
WM.GetActiveList = ListCursor.Get
WM.AdvanceActiveList = ListCursor.Advance
WM.PickFromActiveList = ListCursor.PickOrdinal
WM.ClearActiveList = ListCursor.Clear

local CARRYOVER_PREFIXES = {
    "i meant ",
    "meant ",
    "no, ",
    "no ",
    "actually, ",
    "actually ",
    "what about ",
    "how about ",
    "and ",
    "also ",
    "maybe ",
}

local TRADE_ITEM_KEYWORDS = {
    food = "food",
    canned = "canned food",
    soup = "soup",
    fish = "fish",
    seafood = "seafood",
    cod = "cod fish",
    meat = "meat",
    water = "water",
    drink = "drinks",
    soda = "soda",
    coffee = "coffee",
    ammo = "ammo",
    bullets = "ammo",
    shells = "shotgun shells",
    gun = "firearms",
    guns = "firearms",
    weapon = "weapons",
    weapons = "weapons",
    rifle = "rifles",
    pistol = "pistols",
    meds = "medical supplies",
    medicine = "medical supplies",
    bandage = "bandages",
    bandages = "bandages",
    antibiotics = "medical supplies",
    firstaid = "medical supplies",
    tools = "tools",
    hammer = "tools",
    axe = "tools",
    crowbar = "tools",
    nails = "building supplies",
    gas = "fuel",
    fuel = "fuel",
    gasoline = "fuel",
    battery = "batteries",
    batteries = "batteries",
    book = "books",
    books = "books",
    magazine = "magazines",
    cigarettes = "cigarettes",
    smokes = "cigarettes",
    clothes = "clothing",
    jacket = "clothing",
    bag = "bags",
    backpack = "bags",
    seeds = "seeds",
}

local RELATIONAL_PATTERNS = {
    { needle = "mad at me", kind = "hostile_check" },
    { needle = "angry at me", kind = "hostile_check" },
    { needle = "angry with me", kind = "hostile_check" },
    { needle = "pissed at me", kind = "hostile_check" },
    { needle = "hate me", kind = "hostile_check" },
    { needle = "do you trust me", kind = "trust_check" },
    { needle = "you trust me", kind = "trust_check" },
    { needle = "do you like me", kind = "trust_check" },
    { needle = "are we good", kind = "trust_check" },
    { needle = "we good", kind = "trust_check" },
    { needle = "we cool", kind = "trust_check" },
}

local function cleanScalar(value, maxLen)
    if value == nil then return nil end
    local s = tostring(value)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    if s == "" then return nil end
    local lim = maxLen or WM.MAX_FIELD_LEN
    if #s > lim then s = string.sub(s, 1, lim) end
    return s
end

local function normText(raw)
    if type(raw) ~= "string" then return "" end
    local s = string.lower(raw)
    s = string.gsub(s, "[^%w%s',%-]", " ")
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function normNoPunct(raw)
    local s = normText(raw)
    s = string.gsub(s, "[,]", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function getSocialInquiry()
    local mod = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(mod) == "table" then return mod end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    return (ok and type(loaded) == "table") and loaded or nil
end

function WM.New()
    return {
        turns = {},
        lastPeerID = nil,
        lastPeerName = nil,
        lastPerson = nil,
        lastItem = nil,
        lastPlace = nil,
        lastThreat = nil,
        lastQuestionIR = nil,
        lastTopic = nil,
        lastBranch = nil,
        lastIntent = nil,
        lastHookTopic = nil,
        lastActorName = nil,
        -- Compact RAM-only overhead beat fields (0 persisted ModData bytes)
        lastThreatBearing = nil,
        lastThreatCount = nil,
        lastBeatEventType = nil,
        lastBeatSpeakerID = nil,
        lastBeatAt = nil,
        -- 2-slot QUD (Question Under Discussion) expectation stack (RAM-only, 0 save bytes)
        activeQUD = nil,
        previousQUD = nil,
        -- Bounded RAM-only commerce item/category focus & pagination cursor (0 save bytes)
        activeItemFocus = nil,
        activeCategoryFocus = nil,
        activeList = nil,
        pendingQuickTrade = nil,
        pendingHoldItems = nil,
        -- Anti-loop clarify/OOD streak counter (0..3, reset on understood turn)
        clarifyStreak = 0,
        lastProactiveTurn = -99,
        turnCount = 0,
    }
end

function WM.Clear(wm)
    if type(wm) ~= "table" then return end
    wm.turns = {}
    wm.lastPeerID = nil
    wm.lastPeerName = nil
    wm.lastPerson = nil
    wm.lastItem = nil
    wm.lastPlace = nil
    wm.lastThreat = nil
    wm.lastQuestionIR = nil
    wm.lastTopic = nil
    wm.lastBranch = nil
    wm.lastIntent = nil
    wm.lastHookTopic = nil
    wm.lastActorName = nil
    wm.lastThreatBearing = nil
    wm.lastThreatCount = nil
    wm.lastBeatEventType = nil
    wm.lastBeatSpeakerID = nil
    wm.lastBeatAt = nil
    wm.activeQUD = nil
    wm.previousQUD = nil
    wm.activeItemFocus = nil
    wm.activeCategoryFocus = nil
    wm.activeList = nil
    wm.pendingQuickTrade = nil
    wm.pendingHoldItems = nil
    wm.clarifyStreak = 0
    wm.lastProactiveTurn = -99
    wm.turnCount = 0
end

function WM.IncrementClarifyStreak(wm)
    if type(wm) ~= "table" then return 1 end
    local nextStreak = (tonumber(wm.clarifyStreak) or 0) + 1
    if nextStreak > 3 then nextStreak = 3 end
    wm.clarifyStreak = nextStreak
    return nextStreak
end

function WM.ResetClarifyStreak(wm)
    if type(wm) ~= "table" then return 0 end
    wm.clarifyStreak = 0
    return 0
end

-- QUD expectation stack (max depth 2, ttlTurns default 2, RAM-only).
local QUD_DEFAULT_CHOICES = {
    YES_NO = {
        { id = "qud.yes", label = "Yeah, let's do it.", utterance = "Yeah", variant = "success" },
        { id = "qud.no", label = "No, not right now.", utterance = "Nah", variant = "quiet" },
    },
    HEALTH_CHECK = {
        { id = "qud.fine", label = "Just a scratch.", utterance = "Just a scratch.", variant = "primary" },
        { id = "qud.bad", label = "Could be better.", utterance = "Could be better.", variant = "warning" },
    },
    PROPOSAL = {
        { id = "qud.agree", label = "Yeah, let's go.", utterance = "Yeah, let's go.", variant = "success" },
        { id = "qud.risky", label = "Nah, too risky.", utterance = "Nah, too risky.", variant = "warning" },
        { id = "qud.later", label = "Maybe later.", utterance = "Maybe later.", variant = "quiet" },
    },
    TOPIC_OFFER = {
        { id = "qud.tell_more", label = "Tell me more.", utterance = "Tell me more.", variant = "primary" },
        { id = "qud.skip", label = "Maybe later.", utterance = "Maybe later.", variant = "quiet" },
    },
}

local QUD_IDENTITY_STOPWORDS = {
    yes = true, yeah = true, yep = true, no = true, nope = true, nah = true,
    ok = true, okay = true, maybe = true, what = true, who = true, where = true,
    why = true, when = true, how = true, stop = true, wait = true, help = true,
    hi = true, hey = true, hello = true, bye = true, thanks = true, sorry = true,
}

function WM.PushQUD(wm, spec)
    if type(wm) ~= "table" or type(spec) ~= "table" then return nil end
    local kind = cleanScalar(spec.kind, 32)
    if not kind then return nil end
    kind = string.upper(kind)
    local ttl = tonumber(spec.ttlTurns) or 2
    if ttl < 1 then ttl = 1 end
    local choices = type(spec.choices) == "table" and spec.choices or QUD_DEFAULT_CHOICES[kind]
    local q = {
        kind = kind,
        topic = cleanScalar(spec.topic, 48),
        action = cleanScalar(spec.action, 48),
        subject = cleanScalar(spec.subject, 48),
        expectedSlots = type(spec.expectedSlots) == "table" and spec.expectedSlots or nil,
        ttlTurns = math.floor(ttl),
        choices = choices,
    }
    wm.previousQUD = wm.activeQUD
    wm.activeQUD = q
    return q
end

function WM.GetActiveQUD(wm)
    if type(wm) ~= "table" then return nil end
    local q = wm.activeQUD
    if type(q) ~= "table" or (tonumber(q.ttlTurns) or 0) <= 0 then return nil end
    return q
end

function WM.ClearQUD(wm)
    if type(wm) ~= "table" then return end
    wm.activeQUD = nil
    wm.previousQUD = nil
end

function WM.DecayQUD(wm)
    if type(wm) ~= "table" then return nil end
    local q = wm.activeQUD
    if type(q) ~= "table" then return nil end
    local nextTTL = (tonumber(q.ttlTurns) or 0) - 1
    if nextTTL <= 0 then
        wm.activeQUD = wm.previousQUD
        wm.previousQUD = nil
        if wm.activeQUD and (tonumber(wm.activeQUD.ttlTurns) or 0) <= 0 then
            wm.activeQUD = nil
        end
    else
        q.ttlTurns = nextTTL
    end
    return wm.activeQUD
end

function WM.ResolveQUD(wm, rawText)
    local q = WM.GetActiveQUD(wm)
    if not q then return nil end
    local plain = normNoPunct(rawText)
    if plain == "" then return nil end

    if q.kind == "HEALTH_CHECK" then
        if string.find(plain, "scratch", 1, true) or string.find(plain, "fine", 1, true)
            or string.find(plain, "good", 1, true) or string.find(plain, "okay", 1, true)
            or string.find(plain, "alright", 1, true)
        then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "OK", intent = "INFORM", speechAct = "INFORM", subject = "HEALTH", rawText = rawText }
        end
        if string.find(plain, "bleed", 1, true) or string.find(plain, "bitten", 1, true)
            or string.find(plain, "hurt", 1, true) or string.find(plain, "rough", 1, true)
            or string.find(plain, "bad", 1, true)
        then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "INJURED", intent = "INFORM", speechAct = "INFORM", subject = "HEALTH", rawText = rawText }
        end
    elseif q.kind == "YES_NO" or q.kind == "PROPOSAL" or q.kind == "TOPIC_OFFER" then
        if string.find(plain, "^maybe") or string.find(plain, "later") or string.find(plain, "not now") then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "DEFER", intent = "DEFER", speechAct = "DEFER", topic = q.topic, action = q.action, rawText = rawText }
        end
        if string.find(plain, "^yeah") or string.find(plain, "^yes") or string.find(plain, "^yep")
            or string.find(plain, "^sure") or string.find(plain, "^alright") or string.find(plain, "let's go")
            or string.find(plain, "lets go") or string.find(plain, "tell me more")
        then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "CONFIRM", intent = "AGREE", speechAct = "CONFIRM", topic = q.topic, action = q.action, rawText = rawText }
        end
        if string.find(plain, "^nah") or string.find(plain, "^no%f[%A]") or string.find(plain, "^nope")
            or string.find(plain, "too risky") or string.find(plain, "pass")
        then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "DENY", intent = "REFUSE", speechAct = "DENY", topic = q.topic, action = q.action, rawText = rawText }
        end
    elseif q.kind == "IDENTITY_CLAIM" then
        local toks = {}
        for tok in string.gmatch(plain, "[%a][%a'%-]*") do toks[#toks + 1] = tok end
        if #toks >= 1 and #toks <= 3 and not QUD_IDENTITY_STOPWORDS[toks[1]] then
            WM.ClearQUD(wm)
            return { kind = q.kind, polarity = "NAME", intent = "INFORM", speechAct = "INFORM", subject = "IDENTITY", value = rawText, rawText = rawText }
        end
    end
    return nil
end

function WM.RecordBeat(wm, info)
    if type(wm) ~= "table" or type(info) ~= "table" then return end
    local bearing = cleanScalar(info.threatBearing or info.bearing or info.location, 64)
    local count = tonumber(info.threatCount or info.count)
    local evType = cleanScalar(info.eventType, 48)
    local spkID = cleanScalar(info.speakerID, 64)
    local at = tonumber(info.at or info.timestamp)
    local topic = cleanScalar(info.topic, 48)
    local loc = cleanScalar(info.location, 64)

    if bearing then wm.lastThreatBearing = bearing end
    if count and count >= 1 then wm.lastThreatCount = math.floor(count) end
    if evType then wm.lastBeatEventType = evType end
    if spkID then wm.lastBeatSpeakerID = spkID end
    if at then wm.lastBeatAt = at end
    if topic then wm.lastTopic = topic end
    if loc then wm.lastPlace = loc end
end

-- Answers elliptical follow-ups ("where?", "how many?", "what was that?")
-- strictly from the latest overhead beat/callout stamped into WorkingMemory.
-- Enforces a <= 90s staleness TTL when `opts.now` and `wm.lastBeatAt` are present.
WM.BEAT_TTL_MS = 90000

local BEAT_EVENT_FALLBACKS = {
    spatial_contact = "Spotted movement",
    door_breach = "Something broke through the door",
    house_alarm = "House alarm tripped",
}

local function selectBeatLine(poolID, ctx, fallbackText)
    pcall(require, "PsychopatzCore/Dialogue/Social/social_beats")
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if dlg and type(dlg.Select) == "function" and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local line = dlg.Select(poolID, ctx)
        if type(line) == "string" and line ~= "" then return line end
    end
    return fallbackText
end

function WM.AnswerBeatFollowUp(wm, rawText, opts)
    if type(wm) ~= "table" or wm.lastBeatEventType == nil then return nil end
    opts = type(opts) == "table" and opts or {}
    local now = tonumber(opts.now)
    local beatAt = tonumber(wm.lastBeatAt)
    local ttlMs = tonumber(opts.ttlMs) or WM.BEAT_TTL_MS
    if now ~= nil and beatAt ~= nil and (now - beatAt) > ttlMs then
        return nil
    end
    local plain = normNoPunct(rawText)
    if plain == "" then return nil end
    local bearing = wm.lastThreatBearing or wm.lastPlace
    local count = tonumber(wm.lastThreatCount)
    local evType = tostring(wm.lastBeatEventType or "")
    local tokens = {
        ["scene.location"] = bearing and tostring(bearing) or "nearby",
        ["target.count"] = count and tostring(count) or "a few",
    }
    local ctx = {
        beatEventType = evType,
        threatCount = count,
        tokens = tokens,
    }
    if plain == "where" or plain == "where at" or plain == "which way" then
        if bearing then
            local line = selectBeatLine("social.beat.followup.where", ctx, "Right there - " .. tostring(bearing) .. ".")
            return {
                kind = "beat_followup_where",
                intent = "QUESTION",
                subject = "THREAT_LOCATION",
                text = line,
                bearing = bearing,
                count = count,
            }
        end
    elseif plain == "how many" or plain == "how many walkers" or plain == "how many zeds" then
        if count and count >= 1 then
            local noun = (count == 1) and "walker" or "walkers"
            local tail = bearing and (" " .. tostring(bearing)) or ""
            local line = selectBeatLine("social.beat.followup.count", ctx, "Counted " .. tostring(count) .. " " .. noun .. tail .. ".")
            return {
                kind = "beat_followup_count",
                intent = "QUESTION",
                subject = "THREAT_COUNT",
                text = line,
                bearing = bearing,
                count = count,
            }
        end
    elseif plain == "what was that" or plain == "what happened" then
        local base = BEAT_EVENT_FALLBACKS[evType] or "Heard trouble"
        local tail = bearing and (" " .. tostring(bearing)) or ""
        local line = selectBeatLine("social.beat.followup.event", ctx, base .. tail .. ".")
        return {
            kind = "beat_followup_event",
            intent = "QUESTION",
            subject = "BEAT_EVENT",
            text = line,
            bearing = bearing,
            count = count,
        }
    end
    return nil
end

function WM.RecordTurn(wm, info)
    if type(wm) ~= "table" or type(info) ~= "table" then return end
    local topic = cleanScalar(info.topic, 48)
    local branch = cleanScalar(info.branch, 48)
    local intent = cleanScalar(info.intent, 32)
    local peerID = cleanScalar(info.peerID, 64)
    local peerName = cleanScalar(info.peerName, 48)
    local item = cleanScalar(info.item, 48)
    local place = cleanScalar(info.place, 64)
    local threat = cleanScalar(info.threat, 48)
    local hookTopic = cleanScalar(info.hookTopic, 48)

    if peerID and peerName then
        wm.lastPeerID = peerID
        wm.lastPeerName = peerName
        wm.lastPerson = peerName
        wm.lastActorName = peerName
    end
    if item then wm.lastItem = item end
    if place then wm.lastPlace = place end
    if threat then wm.lastThreat = threat end
    if topic then wm.lastTopic = topic end
    if branch then wm.lastBranch = branch end
    if intent then wm.lastIntent = intent end
    if hookTopic then wm.lastHookTopic = hookTopic end
    if type(info.questionIR) == "table" then
        wm.lastQuestionIR = {
            intent = cleanScalar(info.questionIR.intent, 32),
            subject = cleanScalar(info.questionIR.subject, 48),
            topic = cleanScalar(info.questionIR.topic, 48),
        }
    end
    wm.turnCount = (tonumber(wm.turnCount) or 0) + 1

    local turns = wm.turns
    if type(turns) ~= "table" then
        turns = {}
        wm.turns = turns
    end
    turns[#turns + 1] = {
        intent = intent,
        branch = branch,
        topic = topic,
        peerID = peerID,
        peerName = peerName,
        item = item,
        place = place,
    }
    while #turns > WM.MAX_TURNS do
        table.remove(turns, 1)
    end
end

local function activePeerFrom(wm, ctx)
    if type(ctx) == "table" and type(ctx.activeInquiryPeer) == "table"
        and ctx.activeInquiryPeer.name and ctx.activeInquiryPeer.name ~= ""
    then
        return ctx.activeInquiryPeer
    end
    if type(wm) == "table" and wm.lastPeerID and wm.lastPeerName then
        return { actorID = wm.lastPeerID, name = wm.lastPeerName }
    end
    if type(ctx) == "table" and type(ctx.discoveredPeers) == "table" and #ctx.discoveredPeers == 1 then
        local only = ctx.discoveredPeers[1]
        if type(only) == "table" and only.name and only.name ~= "" then
            return only
        end
    end
    return nil
end

local function hasPeerPronoun(norm)
    local padded = " " .. norm .. " "
    return string.find(padded, " he ", 1, true) ~= nil
        or string.find(padded, " him ", 1, true) ~= nil
        or string.find(padded, " his ", 1, true) ~= nil
        or string.find(padded, " she ", 1, true) ~= nil
        or string.find(padded, " her ", 1, true) ~= nil
        or string.find(padded, " he's ", 1, true) ~= nil
        or string.find(padded, " she's ", 1, true) ~= nil
        or string.find(padded, " they ", 1, true) ~= nil
        or string.find(padded, " them ", 1, true) ~= nil
end

local function stripCarryoverPrefix(norm)
    for i = 1, #CARRYOVER_PREFIXES do
        local p = CARRYOVER_PREFIXES[i]
        if string.sub(norm, 1, #p) == p then
            local rest = cleanScalar(string.sub(norm, #p + 1), 64)
            if rest and #rest >= 2 then
                return rest, p
            end
        end
    end
    return nil, nil
end

local function findTradeItemKeyword(norm)
    local slotLabel = TradeFocus.FindSlotLabel(norm)
    if slotLabel then return slotLabel, norm end
    for tok in string.gmatch(norm, "[%a]+") do
        local label = TRADE_ITEM_KEYWORDS[tok]
        if label then return label, tok end
    end
    return nil, nil
end

local function matchKnownPeer(norm, ctx)
    if type(ctx) ~= "table" then return nil end
    local Inquiry = getSocialInquiry()
    if not Inquiry or type(Inquiry.MatchPeerByName) ~= "function" then return nil end
    local peers = ctx.discoveredPeers
    if type(peers) == "table" and #peers > 0 then
        local m = Inquiry.MatchPeerByName(peers, norm)
        if m then return m end
    end
    if type(ctx.speakerActor) == "table" and type(Inquiry.ResolvePeers) == "function" then
        local resolved = Inquiry.ResolvePeers(ctx.speakerActor, {}, ctx.socialInquiryEnv)
        if type(resolved) == "table" and #resolved > 0 then
            return Inquiry.MatchPeerByName(resolved, norm)
        end
    end
    return nil
end

-- Pre-resolves third-person peer anaphora ("what's he like?", "where is she?")
-- and repair/carryover utterances ("i meant 6 cod fish", "what about ammo?",
-- "what about Una?") against the bounded 4-turn working memory.
-- Returns nil immediately when no contextual resolution applies (zero churn).
function WM.PreResolve(wm, rawText, ctx)
    local norm = normText(rawText)
    if norm == "" then return nil end
    local plain = normNoPunct(rawText)

    -- 0a. Multi-turn list pagination, ordinals & recommendation decline (RAM-only, 0 overhead when inactive)
    local listRes = ListCursor.PreResolve(wm, plain, rawText, ctx)
    if listRes then return listRes end

    -- 0b. Multi-turn trader item/category focus follow-ups (RAM-only, 0 overhead when inactive)
    local tradeRes = TradeFocus.PreResolve(wm, plain, rawText, ctx)
    if tradeRes then return tradeRes end

    -- 1. Third-person peer pronoun anaphora ("what's he like?", "where is she?",
    --    "what does he do?", "do you trust him?", "tell me about her").
    local activePeer = activePeerFrom(wm, ctx)
    if activePeer and hasPeerPronoun(plain) then
        local pname = tostring(activePeer.name)
        if string.find(plain, "like", 1, true)
            or string.find(plain, "tell me about", 1, true)
            or string.find(plain, "what about", 1, true)
        then
            return {
                kind = "anaphora_peer",
                aspect = "personality",
                targetActorID = activePeer.actorID,
                peerName = pname,
                rewrittenText = "What's " .. pname .. " like?",
            }
        end
        if string.find(plain, "where", 1, true) then
            return {
                kind = "anaphora_peer",
                aspect = "whereabouts",
                targetActorID = activePeer.actorID,
                peerName = pname,
                rewrittenText = "Where is " .. pname .. " right now?",
            }
        end
        if string.find(plain, "trust", 1, true)
            or string.find(plain, "get along", 1, true)
            or string.find(plain, "think of", 1, true)
            or string.find(plain, "opinion", 1, true)
        then
            return {
                kind = "anaphora_peer",
                aspect = "opinion",
                targetActorID = activePeer.actorID,
                peerName = pname,
                rewrittenText = "How do you get along with " .. pname .. "?",
            }
        end
        if string.find(plain, "handle", 1, true)
            or string.find(plain, " job", 1, true)
            or string.find(plain, " role", 1, true)
            or string.find(plain, " do", 1, true)
        then
            return {
                kind = "anaphora_peer",
                aspect = "role",
                targetActorID = activePeer.actorID,
                peerName = pname,
                rewrittenText = "What does " .. pname .. " handle?",
            }
        end
    end

    -- 2. Conversational repair & carryover prefixes ("i meant...", "no, ...", "what about...").
    local rest = stripCarryoverPrefix(norm)
    if rest then
        -- 2a. Peer carryover ("what about Una?", "no, Hollis")
        local mentionedPeer = matchKnownPeer(rest, ctx)
        if mentionedPeer then
            return {
                kind = "carryover_peer",
                aspect = "personality",
                targetActorID = mentionedPeer.actorID,
                peerName = mentionedPeer.name,
                rewrittenText = "Tell me about " .. tostring(mentionedPeer.name) .. ".",
            }
        end

        -- 2b. Trader buying/stock carryover ("what about bandages?", "i meant 6 cod fish", "no, ammo")
        local lastBranch = type(wm) == "table" and tostring(wm.lastBranch or "") or ""
        local lastTopic = type(wm) == "table" and tostring(wm.lastTopic or "") or ""
        local isTrader = type(ctx) == "table" and (ctx.isTrader == true
            or string.lower(tostring(ctx.role or "")) == "trader"
            or string.lower(tostring(ctx.role or "")) == "merchant")
        local itemLabel = findTradeItemKeyword(rest)
        if isTrader and itemLabel then
            if lastBranch == "BUYING_POLICY_RECEIVED" or lastTopic == "buying_policy" then
                return {
                    kind = "carryover_buying",
                    topic = "buying_policy",
                    item = itemLabel,
                    rewrittenText = "will you buy " .. rest .. "?",
                }
            elseif lastBranch == "STOCK_QUERY_RECEIVED" or lastTopic == "stock_query" then
                return {
                    kind = "carryover_stock",
                    topic = "stock_query",
                    item = itemLabel,
                    rewrittenText = "got any " .. rest .. "?",
                }
            else
                return {
                    kind = "carryover_stock",
                    topic = "stock_query",
                    item = itemLabel,
                    rewrittenText = "got any " .. rest .. "?",
                }
            end
        end
    end

    return nil
end

-- Graceful partial-intent recovery: invoked ONLY when the main NLU + TopicRegistry
-- returned ASK_CLARIFICATION (0 cost on normal fast-path parses).
-- Strict OOD guard: pure gibberish always returns nil (0% false positives).
function WM.RecoverPartial(wm, rawText, ctx)
    local plain = normNoPunct(rawText)
    if plain == "" then return nil end

    -- 1. Direct relational question ("why are you mad at me?", "do you trust me?", "are we good?")
    for i = 1, #RELATIONAL_PATTERNS do
        local p = RELATIONAL_PATTERNS[i]
        if string.find(plain, p.needle, 1, true) ~= nil then
            local rel = type(ctx) == "table" and type(ctx.relationship) == "table" and ctx.relationship or {}
            local app = tonumber(ctx and ctx.approval) or tonumber(rel.approval) or 0
            local stance = string.lower(tostring((ctx and ctx.stance) or ""))
            local hostile = (ctx and ctx.hostile == true) or stance == "hostile"
            local reply
            if hostile or app <= -20 then
                reply = "You gave me plenty of reason not to trust you. Keep your distance."
            elseif app < 0 or stance == "negative" then
                reply = "We're not exactly on great terms right now. Give it some time and watch your tone."
            elseif app >= 25 or stance == "positive" or stance == "friendly" then
                reply = "We're solid. You've earned my trust out here - no hard feelings at all."
            else
                reply = "No hard feelings - I just don't know you well enough yet to let my guard down."
            end
            return {
                kind = "partial_relational",
                intent = "QUESTION",
                subject = "RELATIONSHIP_STATUS",
                branch = "RELATIONSHIP_STATUS_RECEIVED",
                text = reply,
                suppressDebate = true,
            }
        end
    end

    -- 2. Mentioned a known/discovered peer name directly.
    -- Ambiguous partial-entity prompts ("what about Dennis?", "Elena?") return
    -- CLARIFY_DISAMBIGUATE; explicit status/wellbeing prompts ("how is Elena doing")
    -- return SOCIAL_INQUIRY_HINT.
    local peer = matchKnownPeer(plain, ctx)
    if peer then
        if type(ctx) == "table" then
            ctx.activeInquiryPeer = peer
        end
        local pronoun = (peer.isFemale == true or peer.gender == "female") and "she" or "he"
        local isExplicitInquiry = string.find(plain, "how is ", 1, true) ~= nil
            or string.find(plain, "hows ", 1, true) ~= nil
            or string.find(plain, "how's ", 1, true) ~= nil
            or string.find(plain, " doing", 1, true) ~= nil
            or string.find(plain, " holding up", 1, true) ~= nil
            or string.find(plain, "where is ", 1, true) ~= nil
            or string.find(plain, "wheres ", 1, true) ~= nil
            or string.find(plain, "where's ", 1, true) ~= nil
        if isExplicitInquiry then
            return {
                kind = "partial_peer",
                intent = "QUESTION",
                subject = "SOCIAL_INQUIRY",
                branch = "SOCIAL_INQUIRY_HINT",
                peer = peer,
                entityName = tostring(peer.name),
                text = "You asking where " .. tostring(peer.name)
                    .. " is, or how " .. pronoun .. "'s holding up?",
                suppressDebate = true,
            }
        end
        return {
            kind = "clarify_disambiguate",
            intent = "CLARIFY_DISAMBIGUATE",
            subject = "SOCIAL_INQUIRY",
            branch = "CLARIFY_DISAMBIGUATE",
            peer = peer,
            entityName = tostring(peer.name),
            text = "You asking where " .. tostring(peer.name)
                .. " is, or how " .. pronoun .. "'s holding up?",
            suppressDebate = true,
        }
    end

    -- 3. Trader conversation mentioning a recognizable supply item ("got ammo?", "seafood?", "bandages")
    local isTrader = type(ctx) == "table" and (ctx.isTrader == true
        or string.lower(tostring(ctx.role or "")) == "trader"
        or string.lower(tostring(ctx.role or "")) == "merchant")
    if isTrader then
        local itemLabel = findTradeItemKeyword(plain)
        if itemLabel then
            return {
                kind = "partial_trader_item",
                intent = "QUESTION",
                subject = "TRADE_ITEM",
                branch = "TRADER_ITEM_CLARIFY",
                item = itemLabel,
                text = "Looking to buy " .. itemLabel .. " from my pack, or trying to offload some?",
                suppressDebate = true,
            }
        end
    end

    return nil
end

return WM
