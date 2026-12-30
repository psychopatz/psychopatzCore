-- Lossless message metadata builder, feeling unwrapping, actor-context
-- extraction, and cue resolution for PsychopatzPerformancePipeline.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}

local M = {}

local function trim(value)
    local s = tostring(value or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end
M.trim = trim

local function extractEventID(message)
    if type(message) ~= "table" then return "" end
    local value = message.messageID
    if value == nil or tostring(value) == "" then
        local convID = tostring(message.conversationID or "")
        if convID ~= "" or message.sequence ~= nil then
            value = convID .. ":" .. tostring(message.sequence or 0)
        end
    end
    return tostring(value or "")
end
M.extractEventID = extractEventID

local function extractConversationToken(message, viewCtx)
    local src = type(message and message.source) == "table" and message.source or nil
    local token = src and (src.conversationToken or src.conversation_token) or nil
    if token == nil or tostring(token) == "" then
        local state = type(viewCtx) == "table" and viewCtx.conversationLifecycleState or nil
        token = state and state.token or nil
    end
    if token == nil or tostring(token) == "" then return nil end
    return tostring(token)
end
M.extractConversationToken = extractConversationToken

local function unwrapFeelingFields(rawFeeling, rawIntensity, rawFamily)
    local feeling = nil
    local intensity = nil
    local family = nil
    if type(rawFeeling) == "table" then
        local f = rawFeeling.current or rawFeeling.primary or rawFeeling.feeling
        if type(f) == "string" and trim(f) ~= "" then
            feeling = string.lower(trim(f))
        end
        local inten = rawFeeling.intensity or rawFeeling.feelingIntensity
        if type(inten) == "string" and trim(inten) ~= "" then
            intensity = string.lower(trim(inten))
        end
        local fam = rawFeeling.family or rawFeeling.feelingFamily
        if type(fam) == "string" and trim(fam) ~= "" then
            family = string.lower(trim(fam))
        end
    elseif type(rawFeeling) == "string" and trim(rawFeeling) ~= "" then
        feeling = string.lower(trim(rawFeeling))
    end
    if not intensity and type(rawIntensity) == "string" and trim(rawIntensity) ~= "" then
        intensity = string.lower(trim(rawIntensity))
    end
    if not family and type(rawFamily) == "string" and trim(rawFamily) ~= "" then
        family = string.lower(trim(rawFamily))
    end
    return feeling, intensity, family
end
M.unwrapFeelingFields = unwrapFeelingFields

local function normalizePerformanceField(rawPerf)
    if type(rawPerf) == "string" then
        local s = trim(rawPerf)
        return s ~= "" and { anim = s } or nil
    end
    if type(rawPerf) == "table" then
        local copy = {}
        local any = false
        for k, v in pairs(rawPerf) do
            if v ~= nil then
                copy[k] = v
                any = true
            end
        end
        return any and copy or nil
    end
    return nil
end
M.normalizePerformanceField = normalizePerformanceField

-- Canonical lossless metadata builder for all ConvoEngine / UI / Adopter message queues.
function M.BuildMessageMeta(res, ctx, extra)
    res = type(res) == "table" and res or {}
    ctx = type(ctx) == "table" and ctx or {}
    extra = type(extra) == "table" and extra or {}

    local perf = normalizePerformanceField(extra.performance or res.performance)
    local portraitAnim = extra.portraitAnimation or res.portraitAnimation
        or (perf and (perf.portraitAnim or perf.anim)) or nil

    local f1, i1, fam1 = unwrapFeelingFields(
        extra.feeling or res.feeling or (perf and perf.feeling),
        extra.feelingIntensity or res.feelingIntensity or (perf and perf.feelingIntensity),
        extra.feelingFamily or res.feelingFamily or (perf and perf.feelingFamily)
    )
    local actorConvoCtx = type(ctx.actorConversationContext) == "table" and ctx.actorConversationContext or nil
    local f2, i2, fam2 = unwrapFeelingFields(
        (actorConvoCtx and actorConvoCtx.feeling) or ctx.feeling,
        (actorConvoCtx and actorConvoCtx.feelingIntensity) or ctx.feelingIntensity,
        (actorConvoCtx and actorConvoCtx.feelingFamily) or ctx.feelingFamily
    )
    local feeling = f1 or f2
    local feelingIntensity = i1 or i2
    local feelingFamily = fam1 or fam2
    if not feelingFamily and feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.FamilyOf) == "function" then
            feelingFamily = Feeling.FamilyOf(feeling)
        end
    end

    local resProv = type(res.provenance) == "table" and res.provenance or {}
    local extraProv = type(extra.provenance) == "table" and extra.provenance or {}
    local branch = extraProv.branch or extra.branch or resProv.branch or res.branch or nil
    local act = extraProv.act or extraProv.speechAct or extra.act or extra.speechAct
        or resProv.act or resProv.speechAct or res.act or res.speechAct or res.intent or nil
    local poolID = extraProv.poolID or extra.poolID or resProv.poolID or res.poolID or nil
    local role = extraProv.role or extra.role or resProv.role or res.role or nil
    local storyID = extraProv.storyID or extra.storyID or resProv.storyID or res.storyID or nil

    local prov = {}
    for k, v in pairs(resProv) do prov[k] = v end
    for k, v in pairs(extraProv) do prov[k] = v end
    if branch ~= nil then prov.branch = branch end
    if act ~= nil then prov.act = act; prov.speechAct = act end
    if poolID ~= nil then prov.poolID = poolID end
    if role ~= nil then prov.role = role end
    if storyID ~= nil then prov.storyID = storyID end
    if feeling ~= nil and prov.feeling == nil then prov.feeling = feeling end
    if feelingIntensity ~= nil and prov.feelingIntensity == nil then prov.feelingIntensity = feelingIntensity end
    if feelingFamily ~= nil and prov.feelingFamily == nil then prov.feelingFamily = feelingFamily end

    local meta = {}
    for k, v in pairs(extra) do
        meta[k] = v
    end
    meta.performance = perf
    meta.portraitAnimation = portraitAnim
    meta.feeling = feeling
    meta.feelingIntensity = feelingIntensity
    meta.feelingFamily = feelingFamily
    meta.provenance = prov
    return meta
end

function M.extractActorContext(message, opts)
    opts = type(opts) == "table" and opts or {}
    local Channel = (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Channel)
        or (opts and opts.Channel) or nil
    local perf = type(message and message.performance) == "table" and message.performance or {}
    local prov = type(message and message.provenance) == "table" and message.provenance or {}
    local src = type(message and message.source) == "table" and message.source or {}
    local view = opts.view
    local spec = view and view.spec or nil
    local viewCtx = spec and spec.context or nil
    local portraitSpec = spec and (spec.portrait or spec.actor or spec.npc) or nil

    local actorID = trim(
        opts.actorID
        or perf.actorID
        or (message and (message.speakerID or message.npcUUID))
        or (viewCtx and (viewCtx.actorID or viewCtx.npcID))
        or (portraitSpec and (portraitSpec.actorID or portraitSpec.id))
    )

    local isFemale = opts.isFemale
    if isFemale == nil then isFemale = perf.isFemale end
    if isFemale == nil and portraitSpec and portraitSpec.isFemale ~= nil then
        isFemale = portraitSpec.isFemale == true
    end
    if isFemale == nil and viewCtx and viewCtx.isFemale ~= nil then
        isFemale = viewCtx.isFemale == true
    end

    local identitySeed = opts.identitySeed or perf.identitySeed
        or (portraitSpec and portraitSpec.identitySeed)
        or (viewCtx and viewCtx.identitySeed)
    local register = opts.voiceRegister or perf.voiceRegister
        or prov.voiceRegister
        or (viewCtx and (viewCtx.voiceRegister or viewCtx.traderRole or viewCtx.role))
    local channelMedium = opts.channelMedium or perf.channelMedium
        or src.channelMedium or src.channel
        or (viewCtx and viewCtx.conversationMode)
        or "in_person"

    local signalInfo = (viewCtx and viewCtx.signalInfo) or (spec and spec.signalInfo)
    local signalQuality = opts.signalQuality or perf.signalQuality
        or (type(signalInfo) == "table" and tonumber(signalInfo.quality))
        or nil

    local normalizedMedium = string.lower(tostring(channelMedium or "in_person"))
    local resolvedChannel = nil
    if Channel and type(Channel.Resolve) == "function" then
        resolvedChannel = Channel.Resolve({
            channel = opts.channel or perf.channel or (spec and spec.channel) or (viewCtx and viewCtx.channel),
            medium = normalizedMedium,
            context = viewCtx,
        })
    end

    local actorConvoCtx = viewCtx and type(viewCtx.actorConversationContext) == "table"
        and viewCtx.actorConversationContext or nil
    local feelingSources = {
        { opts.feeling, opts.feelingIntensity, opts.feelingFamily },
        { perf.feeling, perf.feelingIntensity, perf.feelingFamily },
        { prov.feeling, prov.feelingIntensity, prov.feelingFamily },
        { message and message.feeling, message and message.feelingIntensity, message and message.feelingFamily },
        { actorConvoCtx and actorConvoCtx.feeling, actorConvoCtx and actorConvoCtx.feelingIntensity, actorConvoCtx and actorConvoCtx.feelingFamily },
        { viewCtx and viewCtx.feeling, viewCtx and viewCtx.feelingIntensity, viewCtx and viewCtx.feelingFamily },
    }
    local feeling, feelingIntensity, feelingFamily = nil, nil, nil
    for i = 1, #feelingSources do
        local srcEntry = feelingSources[i]
        local f, inten, fam = unwrapFeelingFields(srcEntry[1], srcEntry[2], srcEntry[3])
        if not feeling and f then feeling = f end
        if not feelingIntensity and inten then feelingIntensity = inten end
        if not feelingFamily and fam then feelingFamily = fam end
    end
    if not feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.Resolve) == "function" then
            local liveCtx = actorConvoCtx or viewCtx
            if type(liveCtx) == "table" and (liveCtx.relationship or liveCtx.mood or liveCtx.actor or liveCtx.approval ~= nil) then
                local actorRef = type(liveCtx.actor) == "table" and liveCtx.actor or { actorID = actorID }
                local okF, resolved = pcall(Feeling.Resolve, actorRef, liveCtx)
                if okF and type(resolved) == "table" then
                    local f, inten, fam = unwrapFeelingFields(resolved)
                    feeling = f or feeling
                    feelingIntensity = feelingIntensity or inten
                    feelingFamily = feelingFamily or fam
                end
            end
        end
    end
    if not feelingFamily and feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.FamilyOf) == "function" then
            feelingFamily = Feeling.FamilyOf(feeling)
        end
    end

    return {
        actorID = actorID,
        id = actorID,
        isFemale = isFemale,
        identitySeed = identitySeed,
        voiceRegister = register,
        voiceProfile = opts.voiceProfile or perf.voiceProfile
            or (portraitSpec and portraitSpec.voiceProfile),
        feeling = feeling,
        feelingIntensity = feelingIntensity,
        feelingFamily = feelingFamily,
        channelMedium = normalizedMedium,
        channel = resolvedChannel,
        signalQuality = signalQuality,
        muffled = opts.muffled == true or perf.muffled == true,
        sneaking = opts.sneaking == true or perf.sneaking == true,
        nearbyZombieDanger = opts.nearbyZombieDanger == true or perf.nearbyZombieDanger == true,
        surfaceID = trim(opts.surfaceID or (message and message.conversationID) or "portrait_default"),
        eventID = trim(opts.eventID or extractEventID(message)),
        conversationToken = opts.conversationToken or extractConversationToken(message, viewCtx),
        overheadOnly = opts.overheadOnly == true,
        body = opts.body,
        view = view,
        message = message,
    }
end

function M.resolveCueFromMessage(message, opts, ctx, cuesOverride)
    local Cues = cuesOverride or (PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Cues)
    if not Cues or type(Cues.ResolveCue) ~= "function" then return nil end
    local perf = type(message and message.performance) == "table" and message.performance or {}
    local prov = type(message and message.provenance) == "table" and message.provenance or {}
    local src = type(message and message.source) == "table" and message.source or {}
    local pres = type(message and message.presentationState) == "table" and message.presentationState or {}
    return Cues.ResolveCue({
        voiceEvent = perf.voiceEvent or perf.voice or (opts and opts.voiceEvent),
        bodyAnim = perf.bodyAnim or perf.anim or (message and message.liveAnimation) or pres.liveAnimation or (message and message.portraitAnimation) or pres.portraitAnimation,
        portraitAnim = (message and message.portraitAnimation) or pres.portraitAnimation or perf.portraitAnim or perf.anim or (message and message.liveAnimation) or pres.liveAnimation,
        playerAnim = perf.playerAnim,
        choreographyEvent = perf.choreographyEvent or (opts and opts.choreographyEvent),
        choreographyContext = perf.choreographyContext or (opts and opts.choreographyContext),
        requiresPhysicalContact = perf.requiresPhysicalContact,
        role = perf.role or prov.role or src.role,
        poolID = perf.poolID or prov.poolID or src.poolID,
        branch = perf.branch or prov.branch or src.branch,
        act = perf.act or perf.speechAct or prov.speechAct or prov.act or prov.intent,
        voiceRegister = ctx and ctx.voiceRegister,
        durationMs = perf.durationMs,
        allowInCombat = perf.allowInCombat,
    })
end

return M
