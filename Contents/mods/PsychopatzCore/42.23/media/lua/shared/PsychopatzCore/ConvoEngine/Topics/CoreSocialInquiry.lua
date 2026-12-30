-- Core Social Inquiry conversation router & follow-up choice builder.
-- Bridges TopicRegistry + PsychopatzSocialInquiry + ActorKnowledgeClient so
-- DynamicTrading (DT_STANDALONE & DT_EXPANDED), ProjectHoomans, and convo_sandbox
-- all share one zero-duplication peer-inquiry loop.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

require "PsychopatzCore/ConvoEngine/TopicRegistry"

local ConvoEngine = PsychopatzCore.ConvoEngine
local CoreSocialInquiry = ConvoEngine.CoreSocialInquiry or {}
ConvoEngine.CoreSocialInquiry = CoreSocialInquiry

local OWNER = "PsychopatzCore"

local function getSocialInquiry()
    local mod = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(mod) == "table" then return mod end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function getKnowledgeClient()
    return PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
end

local function getWorkingMemory()
    local nlu = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    if nlu and type(nlu.WorkingMemory) == "table" then return nlu.WorkingMemory end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    return (ok and type(mod) == "table") and mod or nil
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    local out = string.gsub(s, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    return out
end

local function normText(s)
    local out = string.lower(trim(tostring(s or "")))
    out = string.gsub(out, "[^%w%s']", " ")
    out = string.gsub(out, "%s+", " ")
    return trim(out)
end

local SELF_STOPWORDS = {
    yourself = true,
    ["your family"] = true,
    ["your past"] = true,
    ["your life"] = true,
    ["your story"] = true,
    ["tell me about it"] = true,
}

local function mergePeersIntoContext(ctx, peers, activePeer)
    if type(ctx) ~= "table" then return end
    if type(peers) == "table" and #peers > 0 then
        ctx.discoveredPeers = type(ctx.discoveredPeers) == "table" and ctx.discoveredPeers or {}
        local indexByID = {}
        for i = 1, #ctx.discoveredPeers do
            local p = ctx.discoveredPeers[i]
            if type(p) == "table" and p.actorID then indexByID[p.actorID] = i end
        end
        for i = 1, #peers do
            local p = peers[i]
            if type(p) == "table" and p.actorID then
                if indexByID[p.actorID] then
                    ctx.discoveredPeers[indexByID[p.actorID]] = p
                else
                    ctx.discoveredPeers[#ctx.discoveredPeers + 1] = p
                    indexByID[p.actorID] = #ctx.discoveredPeers
                end
            end
        end
    end
    if type(activePeer) == "table" and activePeer.actorID then
        ctx.activeInquiryPeer = activePeer
    end
    local wm = ctx.workingMemory
    local WM = wm and getWorkingMemory() or nil
    if WM and type(WM.RecordTurn) == "function" then
        local refPeer = activePeer or (type(peers) == "table" and #peers == 1 and peers[1]) or nil
        if type(refPeer) == "table" and refPeer.actorID and refPeer.name then
            WM.RecordTurn(wm, {
                topic = "social_inquiry",
                peerID = refPeer.actorID,
                peerName = refPeer.name,
            })
        end
    end
end

local function buildSpeakerRecordFromContext(ctx)
    if type(ctx) ~= "table" then return nil end
    if type(ctx.speakerActor) == "table" then return ctx.speakerActor end
    local aid = tostring(ctx.actorID or ctx.npcID or ctx.traderID or "")
    if aid ~= "" then
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        local reg = actors and actors.DefaultRegistry or nil
        if reg then
            local live = (type(reg.Peek) == "function" and reg:Peek(aid))
                or (type(reg.Get) == "function" and reg:Get(aid)) or nil
            if type(live) == "table" then return live end
        end
    end
    return {
        actorId = aid ~= "" and aid or "speaker",
        id = aid ~= "" and aid or "speaker",
        displayName = ctx.npcName or ctx.knownName or "Survivor",
        role = ctx.role or ctx.npcRole or ctx.actorRole,
        factionID = ctx.factionID,
        communityID = ctx.communityID or ctx.groupID,
        traits = ctx.traits,
        socialStyle = ctx.socialStyle,
    }
end

local function buildRelationshipFromContext(ctx)
    if type(ctx) ~= "table" then return {} end
    if type(ctx.relationship) == "table" then return ctx.relationship end
    return {
        familiarity = tonumber(ctx.familiarity) or 0,
        approval = tonumber(ctx.approval) or 0,
        respect = tonumber(ctx.respect) or 0,
        stance = ctx.stance or "neutral",
        hostile = ctx.hostile == true or string.lower(tostring(ctx.stance or "")) == "hostile",
    }
end

-- Executes a social inquiry request using server-authoritative ActorKnowledgeClient
-- when available in live PZ SP/MP, or direct SocialInquiry.Evaluate in headless/sandbox runs.
function CoreSocialInquiry.Execute(ctx, aspect, options)
    options = type(options) == "table" and options or {}
    local Inquiry = getSocialInquiry()
    if not Inquiry then
        return { text = "It's just me out here.", branch = "SOCIAL_INQUIRY_UNAVAILABLE", suppressDebate = true }
    end

    local speakerActorID = tostring(options.actorID or (type(ctx) == "table" and (ctx.actorID or ctx.npcID or ctx.traderID)) or "")
    local rel = options.relationship or buildRelationshipFromContext(ctx)
    local traits = options.traits or (type(ctx) == "table" and ctx.traits) or nil
    local env = options.env or (type(ctx) == "table" and ctx.socialInquiryEnv) or nil

    -- Prefer live authoritative ActorKnowledgeClient when running inside PZ SP/MP
    -- and no custom headless env was supplied.
    local client = (not env) and getKnowledgeClient() or nil
    if client and type(client.RequestSocialInquiry) == "function"
        and speakerActorID ~= "" and options.forceLocal ~= true
    then
        local ok, accepted, payload = pcall(client.RequestSocialInquiry, speakerActorID, aspect, {
            sourceActorID = options.sourceActorID or speakerActorID,
            provider = options.provider or (type(ctx) == "table" and ctx.provider) or "Core",
            targetActorID = options.targetActorID,
            queryText = options.queryText,
            roster = options.roster,
            relationship = rel,
            familiarity = rel.familiarity,
            approval = rel.approval,
            stance = rel.stance,
            hostile = rel.hostile,
            traits = traits,
            suppressReply = options.suppressReply == true,
        })
        if ok and accepted == true then
            if type(payload) == "table" then
                mergePeersIntoContext(ctx, payload.peers, payload.activePeer)
                return {
                    text = payload.responseText or "",
                    branch = "SOCIAL_INQUIRY_" .. string.upper(tostring(aspect or "ROSTER")),
                    allowed = payload.allowed == true,
                    reason = payload.reason,
                    peers = payload.peers or {},
                    activePeer = payload.activePeer,
                    snapshots = payload.snapshots,
                    suppressDebate = true,
                    dispatchedToServer = true,
                }
            end
            -- Remote MP client dispatched async: reply will arrive via ActorSocialInquiryResult.
            -- Return text = nil (never "") so callers do not emit an empty speech bubble.
            return {
                text = nil,
                async = true,
                pending = true,
                suppressReply = true,
                branch = "SOCIAL_INQUIRY_PENDING",
                suppressDebate = true,
                dispatchedToServer = true,
            }
        end
    end

    local speakerActor = options.speakerActor or buildSpeakerRecordFromContext(ctx)
    local res = Inquiry.Evaluate(speakerActor, {
        aspect = aspect,
        targetActorID = options.targetActorID,
        queryText = options.queryText,
        roster = options.roster or (type(ctx) == "table" and ctx.discoveredPeers) or nil,
        relationship = rel,
        traits = traits,
        allowSinglePeerFallback = options.allowSinglePeerFallback,
    }, env)

    if type(res) == "table" then
        mergePeersIntoContext(ctx, res.peers, res.activePeer)
        local interjection = nil
        local nearby = options.nearbyActorIDs or (type(ctx) == "table" and ctx.nearbyActorIDs) or nil
        if nearby and res.allowed == true and type(Inquiry.TryNearbyInterjection) == "function" then
            interjection = Inquiry.TryNearbyInterjection(
                speakerActor, res.activePeer, aspect, nearby,
                tostring(speakerActorID) .. ":" .. tostring(aspect)
            )
        end
        return {
            text = res.responseText or "",
            branch = "SOCIAL_INQUIRY_" .. string.upper(tostring(aspect or "ROSTER")),
            allowed = res.allowed == true,
            reason = res.reason,
            peers = res.peers or {},
            activePeer = res.activePeer,
            referrals = res.referrals or {},
            interjection = interjection,
            suppressDebate = true,
        }
    end
    return { text = "It's just me out here.", branch = "SOCIAL_INQUIRY_FALLBACK", suppressDebate = true }
end

function CoreSocialInquiry.HandleRoster(ctx, ir)
    return CoreSocialInquiry.Execute(ctx, "roster", {
        queryText = type(ir) == "table" and (ir.rawText or ir.normalizedText) or nil,
    })
end

function CoreSocialInquiry.HandleGroupCheckIn(ctx, ir)
    return CoreSocialInquiry.Execute(ctx, "group_checkin", {
        queryText = type(ir) == "table" and (ir.rawText or ir.normalizedText) or nil,
    })
end

local function detectAspectAndPeer(ctx, rawText)
    local norm = normText(rawText)
    if norm == "" then return nil, nil end
    if norm == "back to topics" or norm == "back" or norm == "never mind" then
        if type(ctx) == "table" then ctx.activeInquiryPeer = nil end
        return nil, nil
    end

    -- Never intercept self-about queries like "tell me about yourself" or "your family".
    for phrase, block in pairs(SELF_STOPWORDS) do
        if block and string.find(norm, phrase, 1, true) ~= nil then
            return nil, nil
        end
    end

    local Inquiry = getSocialInquiry()
    if not Inquiry then return nil, nil end

    local candidatePeers = {}
    if type(ctx) == "table" and type(ctx.discoveredPeers) == "table" then
        for i = 1, #ctx.discoveredPeers do candidatePeers[#candidatePeers + 1] = ctx.discoveredPeers[i] end
    end
    if #candidatePeers == 0 and type(ctx) == "table" then
        local speaker = buildSpeakerRecordFromContext(ctx)
        if speaker then
            candidatePeers = Inquiry.ResolvePeers(speaker, {}, ctx.socialInquiryEnv)
        end
    end

    local matchedPeer = Inquiry.MatchPeerByName(candidatePeers, norm)
    local activePeer = (type(ctx) == "table" and type(ctx.activeInquiryPeer) == "table") and ctx.activeInquiryPeer or nil
    local targetPeer = matchedPeer or activePeer

    -- Check aspect phrases.
    if string.find(norm, "how do you two get along", 1, true)
        or string.find(norm, "do you two get along", 1, true)
        or string.find(norm, "how do you get along with", 1, true)
        or string.find(norm, "what do you think of", 1, true)
        or string.find(norm, "do you trust", 1, true)
    then
        if targetPeer then return "opinion", targetPeer end
    end

    if string.find(norm, "where is ", 1, true)
        or string.find(norm, "where's ", 1, true)
        or string.find(norm, "where can i find ", 1, true)
    then
        if matchedPeer then return "whereabouts", matchedPeer end
        if activePeer and string.find(norm, "right now", 1, true) then
            return "whereabouts", activePeer
        end
    end

    if string.find(norm, "what does ", 1, true)
        and (string.find(norm, " handle", 1, true) or string.find(norm, " do", 1, true))
    then
        if matchedPeer then return "role", matchedPeer end
    end

    if (string.find(norm, "what's ", 1, true) or string.find(norm, "what is ", 1, true))
        and string.find(norm, " like", 1, true)
    then
        if matchedPeer then return "personality", matchedPeer end
    end

    if string.find(norm, "tell me about ", 1, true) or string.find(norm, "what about ", 1, true) then
        if matchedPeer then return "personality", matchedPeer end
    end

    return nil, nil
end

-- Intercepts peer-targeted free-text & follow-up button queries cleanly before
-- generic fallback parsing, without touching self-directed topics.
function CoreSocialInquiry.TryDispatch(ctx, ir)
    local raw = type(ir) == "table" and (ir.rawText or ir.normalizedText) or ""
    if raw == "" then return nil end
    local WM = getWorkingMemory()
    if WM and type(WM.PreResolve) == "function" then
        local pre = WM.PreResolve(type(ctx) == "table" and ctx.workingMemory or nil, raw, ctx)
        if type(pre) == "table" and (pre.kind == "anaphora_peer" or pre.kind == "carryover_peer")
            and pre.aspect and pre.targetActorID
        then
            return CoreSocialInquiry.Execute(ctx, pre.aspect, {
                targetActorID = pre.targetActorID,
                queryText = pre.rewrittenText or raw,
            })
        end
    end
    local aspect, peer = detectAspectAndPeer(ctx, raw)
    if not aspect or not peer then return nil end
    return CoreSocialInquiry.Execute(ctx, aspect, {
        targetActorID = peer.actorID,
        queryText = raw,
    })
end

-- Builds bounded 1st-person follow-up chips once peers have been revealed in this
-- conversation session. All navigation controls carry `kind = "ui_utility", log = false`.
function CoreSocialInquiry.BuildFollowUpChoices(ctx)
    if type(ctx) ~= "table" then return {} end
    local active = type(ctx.activeInquiryPeer) == "table" and ctx.activeInquiryPeer or nil
    local peers = type(ctx.discoveredPeers) == "table" and ctx.discoveredPeers or nil
    local out = {}

    if active and active.name and active.name ~= "" then
        local name = tostring(active.name)
        out[#out + 1] = {
            id = "core.social_inquiry.ask_personality." .. tostring(active.actorID),
            label = "What's " .. name .. " like?",
            text = "What's " .. name .. " like?",
            utterance = "What's " .. name .. " like?",
            order = 33,
            topicID = "core.social_inquiry.peer_personality",
            owner = OWNER,
        }
        out[#out + 1] = {
            id = "core.social_inquiry.ask_opinion." .. tostring(active.actorID),
            label = "How do you two get along?",
            text = "How do you two get along?",
            utterance = "How do you two get along?",
            order = 34,
            topicID = "core.social_inquiry.peer_opinion",
            owner = OWNER,
        }
        out[#out + 1] = {
            id = "core.social_inquiry.ask_role." .. tostring(active.actorID),
            label = "What does " .. name .. " handle?",
            text = "What does " .. name .. " handle?",
            utterance = "What does " .. name .. " handle?",
            order = 35,
            topicID = "core.social_inquiry.peer_role",
            owner = OWNER,
        }
        out[#out + 1] = {
            id = "core.social_inquiry.ask_whereabouts." .. tostring(active.actorID),
            label = "Where is " .. name .. " right now?",
            text = "Where is " .. name .. " right now?",
            utterance = "Where is " .. name .. " right now?",
            order = 36,
            topicID = "core.social_inquiry.peer_whereabouts",
            owner = OWNER,
        }
        out[#out + 1] = {
            id = "core.social_inquiry.back",
            label = "Back to topics",
            text = "Back to topics",
            kind = "ui_utility",
            log = false,
            order = 37,
            owner = OWNER,
            action = function()
                ctx.activeInquiryPeer = nil
            end,
        }
        return out
    end

    if peers and #peers > 0 then
        local limit = math.min(3, #peers)
        for i = 1, limit do
            local p = peers[i]
            if type(p) == "table" and p.name and p.name ~= "" then
                local phrase = "Tell me about " .. tostring(p.name) .. "."
                out[#out + 1] = {
                    id = "core.social_inquiry.peer." .. tostring(p.actorID),
                    label = phrase,
                    text = phrase,
                    utterance = phrase,
                    order = 33 + i,
                    topicID = "core.social_inquiry.about_peer",
                    owner = OWNER,
                }
            end
        end
    end
    return out
end

function CoreSocialInquiry.Register()
    local TopicRegistry = ConvoEngine.TopicRegistry
    if not TopicRegistry or type(TopicRegistry.Register) ~= "function" then return false end
    if TopicRegistry.Topics and TopicRegistry.Topics["core.social_inquiry.roster"] then
        return true
    end

    -- Priority 92 sits cleanly below DT's trader-specific dt.companion (96) so
    -- TopicRegistry.AuditConflicts reports zero alias_priority_collision errors
    -- while non-trader NPCs (ProjectHoomans / Core) still resolve natively.
    TopicRegistry.Register({
        id = "core.social_inquiry.roster",
        owner = OWNER,
        intent = "QUESTION",
        topic = "companion",
        factClass = "companion",
        branch = "SOCIAL_INQUIRY_ROSTER",
        priority = 92,
        utterances = {
            "Who else is with you?",
            "Who's with you?",
            "Who are you running with?",
            "Who's in your group?",
            "Anyone with you?",
        },
        handler = function(ctx, ir)
            return CoreSocialInquiry.HandleRoster(ctx, ir)
        end,
    })

    TopicRegistry.Register({
        id = "core.social_inquiry.peer_opinion",
        owner = OWNER,
        intent = "QUESTION",
        topic = "social_inquiry_opinion",
        factClass = "social_inquiry_opinion",
        branch = "SOCIAL_INQUIRY_OPINION",
        priority = 88,
        utterances = {
            "How do you two get along?",
            "Do you two get along?",
        },
        handler = function(ctx, ir)
            local active = type(ctx) == "table" and ctx.activeInquiryPeer or nil
            return CoreSocialInquiry.Execute(ctx, "opinion", {
                targetActorID = active and active.actorID or nil,
                queryText = type(ir) == "table" and (ir.rawText or ir.normalizedText) or nil,
            })
        end,
    })

    TopicRegistry.Register({
        id = "core.social_inquiry.group_checkin",
        owner = OWNER,
        intent = "QUESTION",
        topic = "group_checkin",
        factClass = "group_checkin",
        branch = "SOCIAL_INQUIRY_GROUP_CHECKIN",
        priority = 90,
        utterances = {
            "How are you getting along with the others?",
            "How are you getting on with everyone?",
            "How's everyone getting along?",
            "Any trouble with the others?",
        },
        handler = function(ctx, ir)
            return CoreSocialInquiry.HandleGroupCheckIn(ctx, ir)
        end,
    })

    if type(TopicRegistry.RegisterShortcutProvider) == "function" then
        TopicRegistry.RegisterShortcutProvider("core.social_inquiry.followups", {
            owner = OWNER,
            priority = 70,
            surfaces = { "root", "inline", "radio" },
            matches = function(ctx)
                if type(ctx) ~= "table" or ctx.hostile == true then return false end
                if type(ctx.activeInquiryPeer) == "table" and ctx.activeInquiryPeer.name then
                    return true
                end
                return type(ctx.discoveredPeers) == "table" and #ctx.discoveredPeers > 0
            end,
            collect = function(ctx)
                local rows = CoreSocialInquiry.BuildFollowUpChoices(ctx)
                for i = 1, #rows do
                    local r = rows[i]
                    if r.kind == "ui_utility" then
                        r.band = "utility"
                        r.salience = 40
                    else
                        r.band = "social"
                        r.salience = 66 - i
                    end
                    r.semanticKey = "SOCIAL_INQUIRY:" .. tostring(r.id or i)
                end
                return rows
            end,
        })
    end

    return true
end

-- Auto-register when TopicRegistry is already loaded.
if ConvoEngine.TopicRegistry and type(ConvoEngine.TopicRegistry.Register) == "function" then
    CoreSocialInquiry.Register()
end

return CoreSocialInquiry
