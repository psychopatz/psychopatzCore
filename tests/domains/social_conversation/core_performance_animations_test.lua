local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.core_performance_animations", function()
    T.test("self_registering_registry_aliases_and_subscriber_replay", function()
        T.addPackagePaths()
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        require("PsychopatzCore/Definitions/Animations/CoreGestures")
        require("PsychopatzCore/Definitions/Animations/CoreEmotions")

        -- 1. Built-in CoreGestures & CoreEmotions auto-loaded
        local wave = Animations.ResolvePortrait("greeting.wavehi")
        T.truthy(wave, "greeting.wavehi resolves")
        T.equal(wave.state, "wavehi", "wavehi portrait state")
        T.truthy(wave.weaponEmote and wave.weaponEmote.firearm == "wavehi_Rifle", "weaponEmote preserved")

        local cryQuiet = Animations.ResolvePortrait("cry_quiet")
        T.truthy(cryQuiet, "cry_quiet alias resolves")
        T.equal(cryQuiet.state, "cry_quiet", "cry_quiet portrait state")

        local cryAlias = Animations.ResolvePortrait("cry")
        T.truthy(cryAlias, "cry alias resolves")
        T.equal(cryAlias.state, "cry_quiet", "cry -> cry_quiet")

        local cryKneel = Animations.ResolvePortrait("cry_kneel")
        T.truthy(cryKneel, "cry_kneel resolves")
        T.equal(cryKneel.looped, true, "cry_kneel is looped")

        -- 2. Late subscriber receives replay + live updates + enrichment merge
        local replayed = {}
        local token = {}
        Animations.Subscribe(token, function(entry)
            replayed[entry.id] = entry
        end)
        T.truthy(replayed["social.cry_standing_sob"], "late subscriber receives replay")

        Animations.Register("custom.test_celebrate", {
            kind = "solo",
            aliases = { "celebrate_test" },
            durationMs = 2500,
            portrait = { state = "celebrate_test" },
        })
        T.truthy(replayed["custom.test_celebrate"], "subscriber receives new registration")
        T.equal(Animations.ResolvePortrait("celebrate_test").state, "celebrate_test", "custom alias resolves with zero whitelist edit")

        -- Enriching an existing entry merges `live` without losing `portrait`
        Animations.Register("custom.test_celebrate", {
            live = { bump = "CelebrateTest", sceneId = "social.reaction.celebrate_test" },
        })
        T.equal(Animations.ResolvePortrait("celebrate_test").state, "celebrate_test", "portrait preserved on enrich")
        T.equal(Animations.ResolveLive("celebrate_test").bump, "CelebrateTest", "live bump merged")

        -- 3. Canonical alias protection: another registration must NOT hijack an already-owned Core alias
        local origBye = Animations.ResolvePortrait("wavebye")
        T.truthy(origBye, "wavebye resolves before hijack attempt")
        T.equal(origBye.state, "wavebye", "wavebye points to wavebye")

        Animations.Register("custom.test_hijacker", {
            kind = "solo",
            aliases = { "wavebye", "thumbsup", "clap", "thankyou", "thumbsdown", "stop", "insult", "comehere", "followme", "unclaimed_alias_ok" },
            portrait = { state = "hijacked_wrong_state" },
        })
        T.equal(Animations.ResolvePortrait("wavebye").state, "wavebye", "wavebye alias protected from hijack")
        T.equal(Animations.ResolvePortrait("thumbsup").state, "thumbsup", "thumbsup alias protected from hijack")
        T.equal(Animations.ResolvePortrait("clap").state, "clap", "clap alias protected from hijack")
        T.equal(Animations.ResolvePortrait("thankyou").state, "thankyou", "thankyou alias protected from hijack")
        T.equal(Animations.ResolvePortrait("thumbsdown").state, "thumbsdown", "thumbsdown alias protected from hijack")
        T.equal(Animations.ResolvePortrait("stop").state, "stop", "stop alias protected from hijack")
        T.equal(Animations.ResolvePortrait("insult").state, "insult", "insult alias protected from hijack")
        T.equal(Animations.ResolvePortrait("comehere").state, "comehere", "comehere alias protected from hijack")
        T.equal(Animations.ResolvePortrait("followme").state, "followme", "followme alias protected from hijack")
        T.equal(Animations.ResolvePortrait("unclaimed_alias_ok").state, "hijacked_wrong_state", "unclaimed alias still binds")

        Animations.Unsubscribe(token)
    end)

    T.test("portrait_panel_dynamic_lookup_and_mp_remote_sink", function()
        T.addPackagePaths()
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        require("PsychopatzCore/Definitions/Animations/CoreGestures")
        require("PsychopatzCore/Definitions/Animations/CoreEmotions")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        Pipeline.Reset()
        Playback.Reset()

        -- 1. PortraitPanel:playAnimation uses Animations.ResolvePortrait dynamically
        _G.ISUI3DModel = _G.ISUI3DModel or { derive = function(_, n) return { Type = n } end }
        _G.ISPanel = _G.ISPanel or { derive = function(_, n) return { Type = n } end }
        package.loaded["ISUI/ISUI3DModel"] = package.loaded["ISUI/ISUI3DModel"] or _G.ISUI3DModel
        package.loaded["ISUI/ISPanel"] = package.loaded["ISUI/ISPanel"] or _G.ISPanel
        _G.PsychopatzCore = _G.PsychopatzCore or {}
        _G.PsychopatzCore.UI = _G.PsychopatzCore.UI or {}
        _G.PsychopatzPortraitPanel = _G.PsychopatzPortraitPanel or {}
        require("PsychopatzCore/UI/Components/PsychopatzPortraitPanel_View")

        local applied = {}
        local fakePanel = setmetatable({
            portraitAnimationEnabled = true,
            modelView = {
                javaObject = {},
                setVariable = function(_, k, v) applied[k] = v end,
                setState = function(_, s) applied._state = s end,
            },
        }, { __index = _G.PsychopatzPortraitPanel })

        T.equal(fakePanel:playAnimation("cry_sob", 4800), true, "playAnimation accepts cry_sob dynamically")
        T.equal(applied.PNCPortraitState, "cry_sob", "PNCPortraitState set to cry_sob")

        Animations.Register("custom.test_salute_ex", {
            portrait = { state = "salute_ex" },
        })
        T.equal(fakePanel:playAnimation("custom.test_salute_ex", 1500), true, "playAnimation accepts custom registered state")
        T.equal(applied.PNCPortraitState, "salute_ex", "custom state applied without whitelist edit")

        -- 2. Dedicated MP client-only remote sink receives liveAnimation + eventID + conversationToken even with nil body
        local remoteCalls = {}
        Pipeline.RegisterBodySink("test_mp_remote", {
            priority = 95,
            supportsRemoteCommand = true,
            resolveBody = function() return nil end,
            performBody = function(actorID, body, cue, ctx)
                remoteCalls[#remoteCalls + 1] = {
                    actorID = actorID,
                    body = body,
                    anim = cue.bodyAnim,
                    eventID = ctx.eventID,
                    token = ctx.conversationToken,
                }
                return true
            end,
        })

        local resInPerson = Pipeline.HandleConversationMessage({
            conversationID = "conv-mp-1",
            messageID = "msg-42",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "npc-mp-1",
            text = "Hello!",
            liveAnimation = "greeting.wavehi",
            source = { conversationToken = "tok-abc" },
        }, { now = 1000 })
        T.equal(resInPerson.playedAnim, true, "remote MP sink animated in_person")
        T.equal(#remoteCalls, 1, "remote sink invoked once")
        T.equal(remoteCalls[1].anim, "greeting.wavehi", "liveAnimation forwarded")
        T.equal(remoteCalls[1].eventID, "msg-42", "eventID forwarded")
        T.equal(remoteCalls[1].token, "tok-abc", "conversationToken forwarded")

        -- Radio must NOT invoke remote MP body sink
        Pipeline.HandleConversationMessage({
            conversationID = "conv-mp-radio",
            messageID = "msg-43",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "npc-mp-1",
            text = "Copy that.",
            liveAnimation = "greeting.wavehi",
            performance = { channelMedium = "radio" },
        }, { now = 4000 })
        T.equal(#remoteCalls, 1, "radio skips remote MP body sink")

        Pipeline.UnregisterBodySink("test_mp_remote")
        Pipeline.Reset()
        Playback.Reset()
    end)

    T.test("canonical_12_feelings_variant_pools_anti_repeat_and_resting_mood_idles", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        require("PsychopatzCore/Definitions/Animations/CoreGestures")
        require("PsychopatzCore/Definitions/Animations/CoreEmotions")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        Pipeline.Reset()
        Playback.Reset()
        Animations.ResetHistory()

        -- 1. All 12 canonical feelings have >= 4 distinct portrait-AND-live variations
        T.equal(#Feeling.CANONICAL, 12, "12 canonical feelings exist")
        for i = 1, #Feeling.CANONICAL do
            local fname = Feeling.CANONICAL[i]
            local pool = Animations.GetPool("emotion." .. fname)
            T.truthy(#pool >= 4, "emotion." .. fname .. " has >= 4 variations (got " .. tostring(#pool) .. ")")
            local seenStates = {}
            local seenBumps = {}
            local hasMild, hasMod, hasStrong = false, false, false
            for j = 1, #pool do
                local e = pool[j]
                T.truthy(e.portrait and e.portrait.state, e.id .. " has portrait.state")
                T.truthy(e.live and e.live.bump and e.live.sceneId, e.id .. " has live.bump & sceneId")
                T.falsy(seenStates[e.portrait.state], "unique portrait state in emotion." .. fname)
                T.falsy(seenBumps[e.live.bump], "unique live bump in emotion." .. fname)
                seenStates[e.portrait.state] = true
                seenBumps[e.live.bump] = true
                if e.intensity == "mild" then hasMild = true end
                if e.intensity == "moderate" then hasMod = true end
                if e.intensity == "strong" then hasStrong = true end
            end
            T.truthy(hasMild and hasMod and hasStrong, "emotion." .. fname .. " covers mild/moderate/strong")
        end

        -- 2. All 4 looped feeling-family resting idles registered
        local idleIds = { "idle_positive", "idle_vulnerable", "idle_aversive", "idle_calm" }
        for i = 1, #idleIds do
            local r = Animations.ResolvePortrait(idleIds[i])
            T.truthy(r, idleIds[i] .. " resolves")
            T.equal(r.looped, true, idleIds[i] .. " is looped")
        end

        -- 3. PickVariant respects intensity AND never repeats previous 2 turns for same actor
        Animations.ResetHistory()
        local firstStrong = Animations.PickVariant("emotion.angry", {
            actorID = "actor-lru-1",
            intensity = "strong",
            requirePortrait = true,
            requireLive = true,
        })
        T.truthy(firstStrong, "strong pick succeeded")
        T.equal(firstStrong.intensity, "strong", "first strong pick matches strong intensity")

        local prev1, prev2 = firstStrong.id, nil
        for turn = 2, 10 do
            local p = Animations.PickVariant("emotion.angry", {
                actorID = "actor-lru-1",
                intensity = "moderate",
                requirePortrait = true,
                requireLive = true,
            })
            T.truthy(p, "turn " .. tostring(turn) .. " pick succeeded")
            T.truthy(p.id ~= prev1, "turn " .. tostring(turn) .. " did not repeat previous turn")
            if prev2 then
                T.truthy(p.id ~= prev2, "turn " .. tostring(turn) .. " did not repeat turn-2")
            end
            prev2 = prev1
            prev1 = p.id
        end

        -- 4. Pipeline automatically drives BOTH Portrait and Live-Body from feeling + feelingIntensity
        --    and updates portrait:setRestingMood(family) cleanly.
        _G.ISUI3DModel = _G.ISUI3DModel or { derive = function(_, n) return { Type = n } end }
        _G.ISPanel = _G.ISPanel or { derive = function(_, n) return { Type = n } end }
        package.loaded["ISUI/ISUI3DModel"] = package.loaded["ISUI/ISUI3DModel"] or _G.ISUI3DModel
        package.loaded["ISUI/ISPanel"] = package.loaded["ISUI/ISPanel"] or _G.ISPanel
        _G.PsychopatzCore = _G.PsychopatzCore or {}
        _G.PsychopatzCore.UI = _G.PsychopatzCore.UI or {}
        _G.PsychopatzPortraitPanel = _G.PsychopatzPortraitPanel or {}
        require("PsychopatzCore/UI/Components/PsychopatzPortraitPanel_View")

        local appliedVars = {}
        local fakePortrait = setmetatable({
            portraitAnimationEnabled = true,
            modelView = {
                javaObject = {},
                setVariable = function(_, k, v) appliedVars[k] = v end,
                setState = function(_, s) appliedVars._state = s end,
            },
        }, { __index = _G.PsychopatzPortraitPanel })

        local liveCalls = {}
        Pipeline.RegisterBodySink("test_feeling_sync", {
            priority = 96,
            supportsRemoteCommand = true,
            resolveBody = function() return nil end,
            performBody = function(actorID, _, cue)
                liveCalls[#liveCalls + 1] = { actorID = actorID, bodyAnim = cue.bodyAnim }
                return true
            end,
        })

        Animations.ResetHistory()
        local res = Pipeline.HandleConversationMessage({
            conversationID = "conv-feel-1",
            messageID = "msg-feel-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "npc-feel-1",
            text = "You have got to be kidding me.",
            performance = { feeling = "disgust", feelingIntensity = "strong" },
        }, {
            now = 1000,
            view = {
                spec = { context = { actorConversationContext = { feeling = "disgust", feelingIntensity = "strong" } } },
                portraitPart = { portrait = fakePortrait },
            },
        })

        T.equal(res.playedAnim, true, "feeling-driven message played animation")
        T.equal(res.pickedVariant, "emotion.disgust.v4", "strong disgust picked v4")
        T.equal(#liveCalls, 1, "live body sink received feeling variation")
        T.equal(liveCalls[1].bodyAnim, res.pickedVariant, "live body and portrait played exact same variation")
        T.equal(fakePortrait.restingIdleState, "idle_aversive", "portrait resting mood set to idle_aversive")

        -- After animation expires, refreshAnimationState settles to resting idle_aversive (not blank idle)
        fakePortrait:refreshAnimationState(9999999999999)
        T.equal(appliedVars.PNCPortraitState, "idle_aversive", "expired animation settles into idle_aversive")

        Pipeline.UnregisterBodySink("test_feeling_sync")
        Pipeline.Reset()
        Playback.Reset()
    end)
end)

T.finish()
