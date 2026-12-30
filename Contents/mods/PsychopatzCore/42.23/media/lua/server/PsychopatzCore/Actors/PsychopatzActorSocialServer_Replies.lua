-- Server-side social reaction selection, player key resolution, and actor social lookup helpers.
-- Loaded by PsychopatzActorSocialServer.lua; attaches shared helpers to Server.Internal.

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local SocialAuthority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorSocialServer = PsychopatzCore.ActorSocialServer or {}
local Server = PsychopatzCore.ActorSocialServer
local I = Server.Internal or {}
Server.Internal = I

local FALLBACK_REPLIES = {
    INSULT = {
        radio = "Watch your mouth over the airwaves, stranger.",
        radio_fed_up = "That's it. You're done on this frequency. *click*",
        in_person = "Watch how you talk to me.",
        in_person_fed_up = "I'm done listening to you. We're through here.",
    },
    HATE_SPEECH = {
        radio = "Don't bring that filth onto this frequency. We're done. *click*",
        radio_fed_up = "Don't bring that filth onto this frequency. We're done. *click*",
        in_person = "I don't stand for that kind of talk. We're done here.",
        in_person_fed_up = "I don't stand for that kind of talk. We're done here.",
    },
    SWEAR_VENT = {
        radio = "Copy - sounds like a hell of a day on your end.",
        in_person = "Rough day, huh?",
    },
    HOSTILE_REMARK = {
        radio = "Keep it civil on the band or switch off.",
        radio_fed_up = "Fine. Find another channel. *click*",
        in_person = "Easy. Nobody needs that kind of attitude.",
        in_person_fed_up = "Alright, enough. I'm walking away.",
    },
    THREATEN = {
        radio = "Big talk over a radio. Watch yourself out there.",
        radio_fed_up = "Threaten me again and I'll remember your signal. Channel closed. *click*",
        in_person = "Careful what you say next.",
        in_person_fed_up = "You just made a serious mistake. We're done talking.",
    },
    APOLOGIZE = {
        radio = "Copy that. Forget about it - what do you need?",
        in_person = "Alright, forget about it. Let's move on.",
    },
    COMPLIMENT = {
        radio = "Appreciate that. Nice to hear something decent on the band.",
        in_person = "Thanks, I appreciate that.",
    },
    THANK = {
        radio = "Anytime. Stay safe out there.",
        in_person = "No problem.",
    },
    GIFT = {
        radio = "Can't hand things through a radio - hold onto it until we meet up.",
        in_person = "Hey, I appreciate that.",
    },
    COMPLAIN = {
        radio = "Tell me about it. Rough out there on every frequency.",
        in_person = "Yeah, things have been rough lately.",
    },
    SELF_REFLECTION = {
        radio = "Don't beat yourself up. Everybody slips up out here.",
        in_person = "Hey, don't be too hard on yourself.",
    },
    FLIRT = {
        radio = "Easy there, smooth talker - folks might be listening on the band.",
        in_person = "Easy there - let's keep our heads on straight.",
    },
    COMFORT = {
        radio = "Appreciate hearing a steady voice on the band.",
        in_person = "Appreciate that. We'll pull through.",
    },
    JOKE = {
        radio = "Heh, needed a laugh on watch.",
        in_person = "Heh, not bad.",
    },
    BRAG = {
        radio = "Copy that - sounds like you're holding your own.",
        in_person = "Good for you - just don't get sloppy out there.",
    },
    MOCK = {
        radio = "Save the smart talk for another frequency.",
        radio_fed_up = "Done listening to you. *click*",
        in_person = "Knock it off. Nobody's laughing.",
        in_person_fed_up = "That's enough out of you. Take a hike.",
    },
    CONFESS = {
        radio = "Appreciate you saying it straight over the air.",
        in_person = "Fair enough - better out in the open.",
    },
    EXPRESS_LOVE = {
        radio = "Stay safe out there - I mean it.",
        in_person = "Appreciate you saying that. Means a lot out here.",
    },
    MISS_YOU = {
        radio = "Good to hear your voice on the band. Stay in one piece.",
        in_person = "Good to see you back in one piece.",
    },
}

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function worldAgeHours()
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return tonumber(signals.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function playerKeyCandidates(player)
    local out = {}
    local seen = {}
    local function push(k)
        if type(k) == "string" and k ~= "" and not seen[k] then
            seen[k] = true
            out[#out + 1] = k
        end
    end
    local actorsMod = rawget(PsychopatzCore, "Actors")
    local pi = type(actorsMod) == "table" and rawget(actorsMod, "PlayerIdentity") or nil
    if player and type(pi) == "table" and type(pi.GetTargetKey) == "function" then
        local okKey, canonical = pcall(pi.GetTargetKey, player)
        if okKey and type(canonical) == "string" and canonical ~= "" then
            push(canonical)
        end
    end
    if type(player) == "table" and type(player.characterUUID) == "string" and player.characterUUID ~= "" then
        push("player:" .. player.characterUUID)
    end
    if player then
        if type(player.getOnlineID) == "function" then
            local ok, oid = pcall(player.getOnlineID, player)
            if ok and tonumber(oid) ~= nil and tonumber(oid) >= 0 then
                local idStr = tostring(math.floor(tonumber(oid)))
                push("player:online_" .. idStr)
                push("player:online:" .. idStr)
            end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then
                push("player:" .. uname)
                push("player:user:" .. uname)
            end
        end
    end
    push("player:local")
    return out
end

local function playerKeyFor(player)
    local candidates = playerKeyCandidates(player)
    return candidates[1] or "player:local", candidates
end

Server.ResolvePlayerKey = playerKeyFor
Server.ResolvePlayerKeyCandidates = playerKeyCandidates

local function relTierFrom(approval)
    approval = tonumber(approval) or 0
    if approval <= -15 then return "hostile" end
    if approval < 0 then return "wary" end
    if approval >= 25 then return "friendly" end
    return "stranger"
end

local function sendResult(player, command, payload)
    return Transport.SendToClient(player, commandModule(), command, payload, {
        immediate = not Transport.HasTickLoop(),
    }) == true
end

local function resolveActorTable(actorID)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" then
        local actor = registry:Get(actorID)
        if type(actor) == "table" then return actor end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" then return fbActor end
    return { actorID = actorID }
end

local function selectReactionText(act, channel, result, args, seed, resolvedFeeling, extraFlags)
    extraFlags = type(extraFlags) == "table" and extraFlags or nil
    local hostility = tonumber(result and result.hostilityCount) or 0
    local threshold = tonumber(act.escalationThreshold) or 0
    local fedUp = (extraFlags and extraFlags.fedUp == true) or (threshold > 0 and hostility >= threshold)
    local aggro = extraFlags and extraFlags.aggro == true or false
    local annoyed = (not fedUp) and (not aggro) and threshold > 0 and hostility >= math.max(1, threshold - 1)

    local ctx = {
        npcID = tostring(args.actorID or ""),
        relTier = relTierFrom(result and result.approval),
        relationshipTier = relTierFrom(result and result.approval),
        actorRole = args.actorRole and string.lower(tostring(args.actorRole)) or nil,
        actorVoiceRegister = args.voiceRegister,
        npcAnnoyed = annoyed,
        npcFedUp = fedUp,
    }
    Channel.ToDSLContext(channel, ctx)

    local poolID = act.poolID
    local text = nil
    if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool(poolID) then
        local dlgCtx = {
            actorID = tostring(args.actorID or "npc"),
            roleID = ctx.actorRole,
            role = ctx.actorRole,
            voiceRegister = ctx.actorVoiceRegister,
            channelMedium = channel.medium,
            channel = channel.medium,
            signalQuality = channel.signalQuality,
            stance = (ctx.relationshipTier == "hostile" or ctx.relationshipTier == "wary") and "negative"
                or ((ctx.relationshipTier == "friendly" or ctx.relationshipTier == "trusted" or ctx.relationshipTier == "ally") and "positive" or "neutral"),
            fed_up = fedUp == true,
            annoyed = annoyed == true,
            hostile = aggro == true or ctx.relationshipTier == "hostile",
            hostilityCount = hostility,
            insultCount = hostility,
            insultForm = args and args.insultForm or nil,
            insultKind = args and args.insultKind or nil,
            insultSeverity = args and args.insultSeverity or nil,
            insultMirrorable = (args and args.insultMirrorable == true and args.insultKind ~= "hate_speech") or nil,
            topic = (extraFlags and extraFlags.topic) or (aggro and "aggro" or nil),
            traits = args and args.traits or nil,
            bondClass = extraFlags and extraFlags.bondClass or nil,
            bondKind = extraFlags and extraFlags.bondKind or nil,
            isEstranged = extraFlags and extraFlags.isEstranged == true or false,
            relTier = ctx.relationshipTier,
            relationshipTier = ctx.relationshipTier,
        }
        if type(resolvedFeeling) == "table" then
            Feeling.ApplyToDialogueContext(dlgCtx, resolvedFeeling)
        end
        local actorTbl = resolveActorTable(args.actorID)
        if type(Personality.ApplyToDialogueContext) == "function" then
            Personality.ApplyToDialogueContext(dlgCtx, actorTbl)
        end
        local dlgTokens = nil
        local allowMirror = (args and args.insultMirrorable == true)
            and (args.insultKind ~= "hate_speech")
            and (hostility < 1)
            and (not (extraFlags and extraFlags.lastMirroredTurn == true))
            and (type(args.insultTerm) == "string" and args.insultTerm ~= "")
        if allowMirror then
            dlgTokens = { ["slot.insult_term"] = args.insultTerm }
        end
        if type(args and args.complaintTarget) == "string" and args.complaintTarget ~= "" then
            dlgTokens = dlgTokens or {}
            dlgTokens["slot.complaint_target"] = args.complaintTarget
        end
        text = Dialogue.Select(poolID, dlgCtx, dlgTokens, seed)
    end
    if not text then
        local fb = FALLBACK_REPLIES[act.id]
        if fb then
            local key = channel.isRemote and "radio" or "in_person"
            if (fedUp or aggro) and fb[key .. "_fed_up"] then
                text = fb[key .. "_fed_up"]
            else
                text = fb[key]
            end
        end
    end
    text = text or "Understood."
    return Channel.WrapDelivery(text, channel, seed), fedUp, annoyed
end

local function resolveSocialTable(actorID)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" then
        local actor = registry:Get(actorID)
        if type(actor) == "table" and type(actor.social) == "table" then
            return actor.social, registry
        end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" and type(fbActor.social) == "table" then
        return fbActor.social, registry
    end
    if type(Server.FallbackSocial[actorID]) == "table" then
        return Server.FallbackSocial[actorID], registry
    end
    return nil, registry
end

local function buildSnapshotFor(actorID, targetKey, fallbackKeys)
    local socialTbl, registry = resolveSocialTable(actorID)
    if type(SocialAuthority.BuildSocialSnapshotFromTable) == "function" then
        return SocialAuthority.BuildSocialSnapshotFromTable(socialTbl, targetKey, {
            registry = registry,
            fallbackKeys = fallbackKeys,
        })
    end
    return nil
end

local function resolveAndMutate(actorID, targetKey, spec)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" and registry:Get(actorID) then
        local committed, status, res = SocialAuthority.ApplySocialEvent(actorID, targetKey, spec)
        if committed then return true, status, res end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" then
        fbActor.social = type(fbActor.social) == "table" and fbActor.social or {}
        return SocialAuthority.ApplySocialEventOnTable(fbActor.social, targetKey, spec)
    end
    Server.FallbackSocial[actorID] = type(Server.FallbackSocial[actorID]) == "table"
        and Server.FallbackSocial[actorID] or {}
    return SocialAuthority.ApplySocialEventOnTable(Server.FallbackSocial[actorID], targetKey, spec)
end

I.commandModule = commandModule
I.worldAgeHours = worldAgeHours
I.playerKeyFor = playerKeyFor
I.sendResult = sendResult
I.resolveActorTable = resolveActorTable
I.selectReactionText = selectReactionText
I.resolveSocialTable = resolveSocialTable
I.buildSnapshotFor = buildSnapshotFor
I.resolveAndMutate = resolveAndMutate

return I
