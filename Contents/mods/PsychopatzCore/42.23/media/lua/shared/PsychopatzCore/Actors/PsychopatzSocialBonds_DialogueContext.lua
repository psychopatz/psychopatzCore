-- Canonical DialogueContext builder and activity/time/quadrant normalization for SocialBonds.
return function(SocialBonds, Internal)
    local normStr = Internal.normStr
    local firstNameOf = Internal.firstNameOf
    local _feelingMod = nil
    local function getFeeling()
        if _feelingMod ~= nil then return _feelingMod or nil end
        local mod = PsychopatzCore and PsychopatzCore.Feeling or nil
        if not mod then
            local okF, loadedF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
            mod = (okF and type(loadedF) == "table") and loadedF or false
        end
        _feelingMod = mod
        return mod or nil
    end

    local function resolveQuadrant(approval, respect)
        local Graph = PsychopatzCore and PsychopatzCore.RelationshipGraph or nil
        if Graph and type(Graph.ResolveAttitude) == "function" then
            return Graph.ResolveAttitude(approval, respect)
        end
        local app = tonumber(approval) or 0
        local resp = tonumber(respect) or 0
        if app >= 10 and resp >= 10 then return "admire" end
        if app >= 10 and resp <= -10 then return "pity" end
        if app <= -10 and resp >= 10 then return "fear" end
        if app <= -10 and resp <= -10 then return "despise" end
        if app >= 10 then return "sympathetic" end
        if app <= -10 then return "dislikes" end
        if resp >= 10 then return "impressed" end
        if resp <= -10 then return "dismissive" end
        return "indifferent"
    end

    local function normalizeTimeOfDay(rawTime, hour)
        local t = normStr(rawTime)
        if t == "dawn" then return "dawn" end
        if t == "morning" or t == "sunrise" then return "morning" end
        if t == "afternoon" or t == "day" or t == "noon" then return "afternoon" end
        if t == "dusk" or t == "sunset" or t == "evening" then return "dusk" end
        if t == "night" or t == "twilight" or t == "midnight" then return "night" end
        local hr = tonumber(hour)
        if hr ~= nil then
            hr = hr % 24
            if hr >= 5 and hr < 6.5 then return "dawn"
            elseif hr >= 6.5 and hr < 12 then return "morning"
            elseif hr >= 12 and hr < 18 then return "afternoon"
            elseif hr >= 18 and hr < 21 then return "dusk"
            else return "night" end
        end
        return nil
    end

    local function normalizeActivity(liveState)
        if type(liveState) ~= "table" then return "idle", "none", nil end
        local orderKind = normStr(
            liveState.orderKind
            or (type(liveState.orderSpec) == "table" and liveState.orderSpec.kind)
            or (type(liveState.order) == "table" and (liveState.order.kind or liveState.order.type))
            or ""
        )
        local rawBeh = normStr(liveState.activeBehavior or liveState.behavior or liveState.activity or "")
        local followMode = type(liveState.followState) == "table" and normStr(liveState.followState.mode) or ""
        local job = liveState.job or liveState.stateJob
        local posture = normStr(liveState.posture or "")

        local activity = "idle"
        if liveState.inCombat == true or string.find(rawBeh, "combat", 1, true)
            or string.find(rawBeh, "attack", 1, true)
        then
            activity = "combat"
        elseif liveState.isSleeping == true or posture == "sleeping"
            or string.find(rawBeh, "sleep", 1, true)
        then
            activity = "sleeping"
        elseif orderKind == "follow"
            or followMode == "follow" or followMode == "following"
            or followMode == "follow_hold" or followMode == "abstract_follow"
            or string.find(rawBeh, "follow", 1, true)
        then
            activity = "following"
            if orderKind == "" then orderKind = "follow" end
        elseif orderKind == "stay" or orderKind == "hold"
            or string.find(rawBeh, "hold", 1, true)
        then
            activity = "holding"
            if orderKind == "" then orderKind = "stay" end
        elseif orderKind == "guard" or orderKind == "patrol"
            or string.find(rawBeh, "guard", 1, true)
            or string.find(rawBeh, "patrol", 1, true)
        then
            activity = "guarding"
        elseif liveState.isWorking == true or (type(job) == "string" and job ~= "")
            or string.find(rawBeh, "work", 1, true)
            or string.find(rawBeh, "job", 1, true)
            or string.find(rawBeh, "facility", 1, true)
        then
            activity = "working"
        elseif liveState.isSitting == true or posture == "sitting" or posture == "resting"
            or string.find(rawBeh, "rest", 1, true)
            or string.find(rawBeh, "sit", 1, true)
        then
            activity = "resting"
        elseif string.find(rawBeh, "scaveng", 1, true) or string.find(rawBeh, "loot", 1, true) then
            activity = "scavenging"
        end

        if orderKind == "" then orderKind = "none" end
        return activity, orderKind, job
    end

    ---Single canonical DialogueContext builder shared across PsychopatzCore,
    ---DynamicTrading, and ProjectHoomans.
    function SocialBonds.BuildDialogueContext(spec)
        spec = type(spec) == "table" and spec or {}
        local actor = type(spec.actor) == "table" and spec.actor or {}
        local listener = type(spec.listener) == "table" and spec.listener or {}
        local rel = type(spec.relationship) == "table" and spec.relationship or {}
        local liveState = type(spec.liveState) == "table" and spec.liveState or {}
        local env = type(spec.env) == "table" and spec.env or {}

        local approval = tonumber(spec.approval or rel.approval) or 0
        local respect = tonumber(spec.respect or rel.respect) or 0
        local familiarity = tonumber(spec.familiarity or rel.familiarity) or 0
        local trust = tonumber(spec.trust or rel.trust) or 0

        local rawBond = spec.bond or rel.bond
        if rawBond == nil and type(rel.extensions) == "table"
            and type(rel.extensions.ProjectHoomans) == "table"
        then
            rawBond = rel.extensions.ProjectHoomans.bond
        end
        local bondDesc = SocialBonds.Describe(rawBond, listener, { approval = approval, respect = respect })

        local isColonist = spec.isColonist == true or actor.colonist == true
            or actor.recruited == true or actor.colonyOwned == true
            or (type(actor.snapshot) == "table" and (actor.snapshot.colonist == true
                or actor.snapshot.recruited == true or actor.snapshot.colonyOwned == true))
        local isCompanion = spec.isCompanion == true or actor.isCompanion == true
            or actor.isPlayerCompanion == true or isColonist
        local sameFaction = spec.sameFaction == true or isColonist

        local VPR = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil
        local rawRole = spec.role or spec.roleID or spec.actorRole
            or actor.role or actor.npcType or actor.archetypeID or ""
        if rawRole == "" then
            if isColonist then rawRole = "colonist"
            elseif isCompanion then rawRole = "companion"
            else rawRole = "neutral" end
        end
        local role = (VPR and type(VPR.ResolveRole) == "function")
            and VPR.ResolveRole(rawRole) or normStr(rawRole)
        if role == "" then role = "neutral" end

        local socialStyle = normStr(spec.socialStyle or actor.socialStyle
            or (type(actor.social) == "table" and type(actor.social.personality) == "table"
                and actor.social.personality.socialStyle)
            or "neutral")
        if socialStyle == "" then socialStyle = "neutral" end

        local voiceRegister = spec.voiceRegister
        if not voiceRegister and VPR and type(VPR.ResolveVoiceRegister) == "function" then
            local effectiveBondForVoice = bondDesc.isEstranged and "enmity" or bondDesc.bondClass
            voiceRegister = VPR.ResolveVoiceRegister(role, socialStyle, effectiveBondForVoice)
        end

        local relStateStr = normStr(spec.relationshipState or rel.state or "")
        local relBond = bondDesc.relBond
        local isFirstMeet = spec.isFirstMeet == true
        if not relBond then
            if relStateStr == "enemy" then relBond = "nemesis"
            elseif relStateStr == "rival" then relBond = "rival"
            elseif relStateStr == "lover" or relStateStr == "spouse" then relBond = relStateStr
            elseif relStateStr == "member" or isColonist or isCompanion or sameFaction then relBond = "member"
            elseif relStateStr == "friend" then relBond = "friend"
            elseif relStateStr == "acquaintance" or familiarity >= 10 then relBond = "acquaintance"
            else
                relBond = "stranger"
                if spec.isFirstMeet == nil and relStateStr ~= "acquaintance"
                    and familiarity < 5 and not isColonist and not isCompanion
                then
                    isFirstMeet = true
                end
            end
        end
        if bondDesc.bondClass ~= "none" or isColonist or isCompanion then isFirstMeet = false end

        local quadrant = resolveQuadrant(approval, respect)
        local Feeling = getFeeling()
        local projected = (Feeling and type(Feeling.ProjectCoherentState) == "function")
            and Feeling.ProjectCoherentState(spec.pad, spec.gist, rel, bondDesc, actor, {
                stance = spec.stance,
                approval = approval, respect = respect, familiarity = familiarity, trust = trust,
                relationshipState = relStateStr, bondClass = bondDesc.bondClass, isEstranged = bondDesc.isEstranged,
                hostile = spec.hostile == true or rel.hostile == true,
                role = role, socialStyle = socialStyle, feeling = spec.feeling, feelingFamily = spec.feelingFamily,
                feelingIntensity = spec.feelingIntensity,
            })
            or nil
        local stance = (projected and projected.stance) or spec.stance or "neutral"
        if not projected and not spec.stance and quadrant == "admire" then
            stance = "positive"
        elseif projected and stance == "neutral" and quadrant == "admire" and not projected.isCutoff
            and projected.route ~= "hostile_inline" and not (type(spec.gist) == "table" and spec.gist.unresolvedOffense)
        then
            stance = "positive"
        end

        local activity, orderKind, job = normalizeActivity(liveState)
        local channel = normStr(spec.channel or spec.channelMedium or "in_person")
        if channel ~= "radio" then channel = "in_person" end
        local timeOfDay = normalizeTimeOfDay(
            spec.timeOfDay or spec.timeBand or env.timeBand, spec.hour or env.hour
        )

        local healthState = normStr(liveState.healthState or actor.healthState or "")
        local injured = spec.injured == true or liveState.injured == true
            or healthState == "injured" or healthState == "critical"
            or healthState == "bleeding" or healthState == "wounded"
        local tired = spec.tired == true or liveState.tired == true
            or (type(liveState.needs) == "table" and (tonumber(liveState.needs.fatigue) or 0) >= 0.75)
            or normStr(liveState.staminaState) == "exhausted"
        local hungry = spec.hungry == true
            or (type(liveState.needs) == "table" and (tonumber(liveState.needs.hunger) or 0) >= 0.75)
        local mood = spec.mood
        if not mood then
            if spec.moodPanicked == true then mood = "panicked"
            elseif injured or spec.moodInPain == true then mood = "in_pain"
            elseif spec.moodStressed == true then mood = "stressed"
            elseif tired or spec.moodTired == true then mood = "tired"
            elseif hungry or spec.moodHungry == true then mood = "hungry"
            elseif spec.moodCheerful == true then mood = "cheerful"
            end
        end

        local ctx = {
            actorID = tostring(spec.actorID or actor.id or actor.actorId or "npc"),
            role = role, roleID = role, actorRole = role,
            voiceRegister = voiceRegister, socialStyle = socialStyle,
            bondClass = bondDesc.bondClass, bondKind = bondDesc.bondKind,
            relBond = relBond, bondBadge = bondDesc.badge,
            isEstranged = bondDesc.isEstranged, isFirstMeet = isFirstMeet,
            isColonist = isColonist, isCompanion = isCompanion, sameFaction = sameFaction,
            approval = approval, respect = respect, familiarity = familiarity, trust = trust,
            relationQuadrant = quadrant, stance = stance,
            activity = activity, orderKind = orderKind, stateJob = job,
            mood = mood, injured = injured, tired = tired, hungry = hungry,
            inSettlement = spec.inSettlement == true or liveState.inSettlement == true,
            channel = channel, channelMedium = channel, signalQuality = spec.signalQuality,
            timeOfDay = timeOfDay, hour = spec.hour or env.hour,
            traits = spec.traits or actor.traits, playerTraits = spec.playerTraits,
            knows = spec.knows,
            foggy = env.foggy == true or env.isFoggy == true or spec.foggy == true,
            raining = env.raining == true or env.isRaining == true or env.isStorm == true or spec.raining == true,
            snowing = env.snowing == true or env.isSnowing == true or spec.snowing == true,
            cold = env.cold == true or spec.cold == true,
            hot = env.hot == true or spec.hot == true,
            wind = env.wind == true or spec.wind == true,
            isNightOrDusk = env.isNightOrDusk == true or spec.isNightOrDusk == true
                or timeOfDay == "dusk" or timeOfDay == "night",
            topAnchorType = spec.topAnchorType or rel.topAnchorType,
            topAnchorTarget = spec.topAnchorTarget or rel.topAnchorTarget,
            turnIndex = tonumber(spec.turnIndex) or 0, seed = spec.seed,
        }

        local tokens = {}
        if type(spec.tokens) == "table" then
            for k, v in pairs(spec.tokens) do tokens[k] = v end
        end
        local speakerFirst = firstNameOf(actor)
        if speakerFirst and not tokens["speaker.name"] then tokens["speaker.name"] = speakerFirst end
        local listenerFirst = firstNameOf(listener)
        if listenerFirst and not tokens["listener.name"] then tokens["listener.name"] = listenerFirst end
        if bondDesc.vocative and not tokens["listener.vocative"] then tokens["listener.vocative"] = bondDesc.vocative end
        if bondDesc.kinNoun and not tokens["listener.kin_noun"] then tokens["listener.kin_noun"] = bondDesc.kinNoun end
        if bondDesc.kinTitle and not tokens["rel.kin_title"] then tokens["rel.kin_title"] = bondDesc.kinTitle end
        if liveState.jobLabel and not tokens["state.job"] then tokens["state.job"] = tostring(liveState.jobLabel) end
        if spec.sceneLocation and not tokens["scene.location"] then tokens["scene.location"] = tostring(spec.sceneLocation) end
        if spec.factionName and not tokens["faction.name"] then tokens["faction.name"] = tostring(spec.factionName) end
        ctx.speakerActor = actor
        ctx.listenerActor = listener
        ctx.relationship = rel
        ctx.tokens = tokens

        local ActorPers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        if ActorPers and type(ActorPers.ApplyToDialogueContext) == "function" then
            ActorPers.ApplyToDialogueContext(ctx, actor, { mood = ctx.mood })
        end
        local EpiRef = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.EpistemicReference or nil
        if EpiRef and type(EpiRef.HydrateTurnTokens) == "function" then
            EpiRef.HydrateTurnTokens(ctx, tokens)
        end

        for i = 1, #SocialBonds._contributorOrder do
            local fn = SocialBonds._contextContributors[SocialBonds._contributorOrder[i]]
            if type(fn) == "function" then pcall(fn, ctx, tokens, spec) end
        end

        return ctx, tokens
    end
end
