local T = require("tools.test_kernel.lua.kernel")

T.suite("social_conversation.core_voice_performance_pipeline", function()
    local function makeFakeEmitter()
        local calls = { played = {}, stopped = {}, params = {} }
        local nextHandle = 100
        local emitter = {
            _calls = calls,
            playSound = function(_, alias)
                nextHandle = nextHandle + 1
                calls.played[#calls.played + 1] = { handle = nextHandle, alias = alias }
                return nextHandle
            end,
            stopSoundLocal = function(_, handle)
                calls.stopped[#calls.stopped + 1] = handle
                return true
            end,
            setParameterValueByName = function(_, handle, name, value)
                calls.params[#calls.params + 1] = { handle = handle, name = name, value = value }
            end,
        }
        return emitter
    end

    local function makeFakeBody(isFemale, uuid)
        local emitter = makeFakeEmitter()
        local worldSounds = {}
        local body = {
            _emitter = emitter,
            _worldSounds = worldSounds,
            isFemale = function() return isFemale == true end,
            getModData = function() return { PNC_UUID = uuid } end,
            getEmitter = function() return emitter end,
            playSoundLocal = function(_, alias)
                return emitter:playSound(alias)
            end,
            addWorldSoundUnlessInvisible = function(_, r, v, s)
                worldSounds[#worldSounds + 1] = { radius = r, volume = v, stressHumans = s }
            end,
        }
        return body
    end

    T.test("deterministic_voice_profile_and_catalog_pack_resolution", function()
        T.addPackagePaths()
        local Profile = require("PsychopatzCore/Voice/PsychopatzVoiceProfile")
        local Catalog = require("PsychopatzCore/Voice/PsychopatzVoiceCatalog")

        local p1 = Profile.GetForActor({ actorID = "trader-alpha", isFemale = true, role = "trader" })
        local p2 = Profile.GetForActor({ actorID = "trader-alpha", isFemale = true, role = "trader" })
        T.equal(p1.slot, p2.slot, "same actorID produces identical voice slot")
        T.equal(p1.pitch, p2.pitch, "same actorID produces identical pitch")
        T.equal(p1.prefix, "VoiceFemale", "female actor resolves VoiceFemale prefix")

        -- Explicit override takes precedence
        local pOverride = Profile.GetForActor({
            actorID = "trader-unique",
            isFemale = false,
            voiceProfile = { slot = "VoiceMale:3", pitch = -12 },
        })
        T.equal(pOverride.slot, "VoiceMale:3", "override slot applies")
        T.equal(pOverride.pitch, -12, "override pitch applies")

        -- Stock B42 sound resolution + death cause resolution
        T.equal(Catalog.ResolveDeathEvent("eaten"), "death.eaten", "eaten -> death.eaten")
        T.equal(Catalog.ResolveDeathEvent("fall"), "death.fall", "fall -> death.fall")
        T.equal(Catalog.ResolveDeathEvent("bullet"), "death.alone", "bullet -> death.alone")

        local soundRadio = Catalog.ResolveSoundName("social.greet", p1, { channelMedium = "radio" })
        T.equal(soundRadio, "VoiceFemaleWhisperHey", "radio channel uses radioSuffix")

        local soundMuffled = Catalog.ResolveSoundName("respiratory.cough", p1, { muffled = true })
        T.equal(soundMuffled, "VoiceFemaleMuffledCough", "muffled modifier swaps cough to MuffledCough")

        -- Tier 2 custom pack hook overrides stock suffix cleanly
        Catalog.RegisterPack("test_pack", {
            priority = 90,
            cues = {
                female = {
                    mercantile = { trade_open = "PCVoice_Test_Female_Mercantile_TradeOpen" },
                },
            },
        })
        local custom = Catalog.ResolveSoundName("trade.open", p1, { register = "mercantile" })
        T.equal(custom, "PCVoice_Test_Female_Mercantile_TradeOpen", "custom pack overrides stock cue")
        Catalog.UnregisterPack("test_pack")
        local fallback = Catalog.ResolveSoundName("trade.open", p1, { register = "mercantile" })
        T.equal(fallback, "VoiceFemaleLureCmon", "unregistered pack falls back cleanly to stock suffix")
    end)

    T.test("portrait_vs_body_sink_priority_and_tts_arbitration", function()
        T.addPackagePaths()
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Gateway = require("PsychopatzCore/Voice/PsychopatzVoiceGateway")
        local Catalog = require("PsychopatzCore/Voice/PsychopatzVoiceCatalog")

        Playback.Reset()
        Pipeline.Reset()

        local freeEmitter = makeFakeEmitter()
        local uiSounds = {}
        local worldSounds = {}
        local origGetWorld = _G.getWorld
        local origGetSpecificPlayer = _G.getSpecificPlayer
        local origGetSoundManager = _G.getSoundManager
        local origWorldSoundManager = _G.WorldSoundManager

        _G.getWorld = function()
            return {
                getFreeEmitter = function() return freeEmitter end,
            }
        end
        _G.getSpecificPlayer = function()
            return {
                getX = function() return 100 end,
                getY = function() return 200 end,
                getZ = function() return 0 end,
                HasTrait = function() return false end,
            }
        end
        _G.getSoundManager = function()
            return {
                playUISound = function(_, alias)
                    uiSounds[#uiSounds + 1] = alias
                    return 777
                end,
            }
        end
        _G.WorldSoundManager = {
            instance = {
                addSound = function(_, _, x, y, z, r, v, s)
                    worldSounds[#worldSounds + 1] = { x = x, y = y, z = z, r = r, v = v }
                end,
            },
        }

        -- 1. Abstract trader (no live body) over radio -> Portrait sink + radio squelch + semantic anim
        local portraitCalls = {}
        local fakeView = {
            spec = {
                portrait = { actorID = "dt-trader-1", isFemale = true },
                context = { actorID = "dt-trader-1", traderRole = "merchant", conversationMode = "radio" },
            },
            portraitPart = {
                portrait = {
                    pulseSpeech = function(_, text, gesture)
                        portraitCalls[#portraitCalls + 1] = { text = text, gesture = gesture }
                    end,
                },
            },
        }

        local res1 = Pipeline.HandleConversationMessage({
            conversationID = "conv-dt-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "dt-trader-1",
            text = "Let's make a deal.",
            performance = { branch = "TRADE_OPEN", channelMedium = "radio" },
        }, { view = fakeView, now = 1000 })

        T.equal(res1.playedVoice, true, "DTAbstract portrait plays voice")
        T.equal(res1.voiceSink, "portrait", "abstract actor routes to portrait sink")
        T.equal(res1.playedAnim, true, "portrait animation runs")
        T.equal(portraitCalls[1].gesture, "thumbsup", "semantic TRADE_OPEN picks thumbsup gesture")
        T.equal(uiSounds[1], Playback.RADIO_SQUELCH_SOUND, "radio call plays radio squelch")
        T.truthy(#freeEmitter._calls.played >= 1, "portrait voice plays through parameterized FMOD emitter")
        T.truthy(#freeEmitter._calls.params >= 2, "CharacterVoiceType and CharacterVoicePitch applied")

        -- 1b. Secondary surface registering host.activePortraitPart inherits animations via ONE path
        local overrideCalls = {}
        fakeView.host = {
            activePortraitPart = {
                portrait = {
                    pulseSpeech = function(_, text, gesture)
                        overrideCalls[#overrideCalls + 1] = { text = text, gesture = gesture }
                    end,
                },
            },
        }
        local prevBaseCount = #portraitCalls
        local resOverride = Pipeline.HandleConversationMessage({
            conversationID = "conv-dt-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "dt-trader-1",
            text = "Alright, 10 percent off.",
            performance = { branch = "HAGGLE_ACCEPTED", channelMedium = "in_person" },
        }, { view = fakeView, now = 2500 })
        T.equal(resOverride.playedAnim, true, "activePortraitPart override plays animation")
        T.equal(#overrideCalls, 1, "activePortraitPart receives animation exactly once")
        T.equal(overrideCalls[1].gesture, "thumbsup", "HAGGLE_ACCEPTED routes thumbsup to override portrait")
        T.equal(#portraitCalls, prevBaseCount, "hidden base portrait is not double-animated while override is active")
        fakeView.host.activePortraitPart = nil

        -- 2. Live body registered -> routes audio to 3D body sink instead of portrait sink
        local liveBody = makeFakeBody(false, "ph-npc-1")
        local bodyAnims = {}
        Pipeline.RegisterBodySink("test_ph", {
            resolveBody = function(id)
                if id == "ph-npc-1" then return liveBody end
                return nil
            end,
            performBody = function(id, _, cue)
                bodyAnims[#bodyAnims + 1] = { id = id, anim = cue.bodyAnim }
                return true
            end,
        })

        local res2 = Pipeline.HandleConversationMessage({
            conversationID = "conv-ph-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "ph-npc-1",
            text = "Hey there!",
            performance = { act = "GREET", channelMedium = "in_person" },
        }, { view = fakeView, now = 5000 })

        T.equal(res2.playedVoice, true, "live NPC plays voice")
        T.equal(res2.voiceSink, "body", "live NPC routes voice to 3D body sink")
        T.equal(bodyAnims[1].anim, "wavehi", "live NPC plays body animation")

        -- 3. Death interruption cancels active voice and plays cause-specific world sound
        local deathHandle = Playback.InterruptForDeath(
            { actorID = "ph-npc-1", isFemale = false, x = 10, y = 20, z = 0 },
            liveBody,
            "eaten",
            { now = 5200 }
        )
        T.truthy(deathHandle and deathHandle ~= 0, "death vocal plays")
        T.truthy(#liveBody._emitter._calls.stopped >= 1, "active speech stopped on death")
        T.equal(liveBody._emitter._calls.played[#liveBody._emitter._calls.played].alias, "VoiceMaleDeathEaten", "eaten death plays DeathEaten")
        T.truthy(#liveBody._worldSounds >= 1, "death emits world sound")

        -- 4. TTS arbitration suppresses short bark while keeping animation
        local origWillHandle = Gateway.WillHandle
        Gateway.WillHandle = function() return true end
        local res3 = Pipeline.HandleConversationMessage({
            conversationID = "conv-dt-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "dt-trader-1",
            text = "Safe travels.",
            performance = { act = "FAREWELL" },
        }, { view = fakeView, now = 9000 })
        T.equal(res3.suppressedByTTS, true, "short vocal suppressed when PBrainZ TTS handles message")
        T.equal(res3.playedVoice, false, "no overlapping short vocal played")
        T.equal(res3.playedAnim, true, "portrait animation still plays during TTS")
        Gateway.WillHandle = origWillHandle

        Pipeline.UnregisterBodySink("test_ph")
        Playback.Reset()
        Pipeline.Reset()
        _G.getWorld = origGetWorld
        _G.getSpecificPlayer = origGetSpecificPlayer
        _G.getSoundManager = origGetSoundManager
        _G.WorldSoundManager = origWorldSoundManager
    end)

    T.test("phase5_distance_culling_register_variants_stealth_signal_and_metrics", function()
        T.addPackagePaths()
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Cues = require("PsychopatzCore/Performance/PsychopatzPerformanceCues")

        Playback.Reset()
        Pipeline.Reset()

        -- 1. Register-aware GREET variants give distinct animations & voice cues
        local warmGreet = Cues.ResolveCue({ act = "GREET", voiceRegister = "warm" })
        local tactGreet = Cues.ResolveCue({ act = "GREET", voiceRegister = "tactical" })
        local roughGreet = Cues.ResolveCue({ act = "GREET", voiceRegister = "rough" })
        local merchGreet = Cues.ResolveCue({ act = "GREET", voiceRegister = "mercantile" })
        T.equal(warmGreet.portraitAnim, "wavehi", "warm greet -> wavehi")
        T.equal(tactGreet.portraitAnim, "salute", "tactical greet -> salute")
        T.equal(roughGreet.portraitAnim, "stop", "rough greet -> stop")
        T.equal(merchGreet.portraitAnim, "comehere", "mercantile greet -> comehere")

        -- 2. Praise carries verified base-game EmoteClapping companion SFX
        local praiseCue = Cues.ResolveCue({ act = "PRAISE" })
        T.equal(praiseCue.portraitAnim, "clap", "praise -> clap")
        T.equal(praiseCue.companionSound, "EmoteClapping", "praise includes EmoteClapping")

        local freeEmitter = makeFakeEmitter()
        local uiSounds = {}
        local origGetWorld = _G.getWorld
        local origGetSpecificPlayer = _G.getSpecificPlayer
        local origGetSoundManager = _G.getSoundManager

        _G.getWorld = function() return { getFreeEmitter = function() return freeEmitter end } end
        _G.getSpecificPlayer = function()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                HasTrait = function() return false end,
            }
        end
        _G.getSoundManager = function()
            return {
                playUISound = function(_, alias)
                    uiSounds[#uiSounds + 1] = alias
                    return 888
                end,
            }
        end

        -- 3. O(1) Distance culling skips far-away ambient NPC
        local farBody = makeFakeBody(false, "far-npc")
        farBody.getX = function() return 500 end
        farBody.getY = function() return 500 end
        local hFar, _, farReason = Playback.PlayLocal(farBody, "respiratory.cough", { now = 1000 })
        T.equal(hFar, 0, "far ambient NPC voice is culled")
        T.equal(farReason, "culled_distance", "returns culled_distance reason")

        -- 4. Poor radio signal (< 0.4) plays RadioZap instead of RadioButton
        local resPoor = Pipeline.HandleConversationMessage({
            conversationID = "conv-radio-poor",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "dt-radio-1",
            text = "Static... can you hear me?",
            performance = { act = "GREET", channelMedium = "radio", signalQuality = 0.2 },
        }, { now = 2000 })
        T.equal(resPoor.playedVoice, true, "poor radio portrait voice plays")
        T.equal(uiSounds[1], "RadioZap", "poor signal plays RadioZap")

        -- 5. Stealth auto-downgrades loud GREET to whisper
        local resStealth = Pipeline.HandleConversationMessage({
            conversationID = "conv-stealth",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "ph-stealth-1",
            text = "Keep your head down.",
            performance = { act = "GREET", sneaking = true },
        }, { now = 4000 })
        T.equal(resStealth.playedVoice, true, "stealth greeting still plays")
        local metrics = Pipeline.GetMetrics()
        T.equal(metrics.stealthDowngraded, 1, "stealth downgrade counter incremented")
        T.equal(metrics.playback.culledDistance, 1, "distance cull counter incremented")

        Playback.Reset()
        Pipeline.Reset()
        _G.getWorld = origGetWorld
        _G.getSpecificPlayer = origGetSpecificPlayer
        _G.getSoundManager = origGetSoundManager
    end)

    T.test("physical_contact_channel_gating_and_choreography_fallback", function()
        T.addPackagePaths()
        local Channel = require("PsychopatzCore/Conversation/PsychopatzConversationChannel")
        local Cues = require("PsychopatzCore/Performance/PsychopatzPerformanceCues")
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")

        Playback.Reset()
        Pipeline.Reset()

        -- 1. Channel capability contract
        local inPerson = Channel.Resolve("in_person")
        local radio = Channel.Resolve("radio")
        T.equal(Channel.HasCapability(inPerson, "physicalContact"), true, "in_person grants physicalContact")
        T.equal(Channel.HasCapability(radio, "physicalContact"), false, "radio denies physicalContact")

        -- 2. Cue resolution preserves choreographyEvent & requiresPhysicalContact
        local kissCue = Cues.ResolveCue({
            choreographyEvent = "social_kiss",
            choreographyContext = { affinity = 70 },
            bodyAnim = "wavehi",
            portraitAnim = "wavehi",
            voiceEvent = "mood.relief",
        })
        T.equal(kissCue.choreographyEvent, "social_kiss", "choreographyEvent preserved")
        T.equal(kissCue.requiresPhysicalContact, true, "requiresPhysicalContact inferred true")
        T.equal(kissCue.choreographyContext.affinity, 70, "choreographyContext preserved")

        local freeEmitter = makeFakeEmitter()
        local origGetWorld = _G.getWorld
        local origGetSpecificPlayer = _G.getSpecificPlayer
        local origGetSoundManager = _G.getSoundManager

        _G.getWorld = function() return { getFreeEmitter = function() return freeEmitter end } end
        _G.getSpecificPlayer = function()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                HasTrait = function() return false end,
            }
        end
        _G.getSoundManager = function()
            return { playUISound = function() return 1 end }
        end

        local liveBody = makeFakeBody(true, "ph-partner-1")
        local choreoCalls = {}
        local bodyCalls = {}
        local portraitCalls = {}
        local allowChoreo = true

        Pipeline.RegisterBodySink("test_choreo_sink", {
            priority = 90,
            resolveBody = function(id)
                if id == "ph-partner-1" then return liveBody end
                return nil
            end,
            performChoreography = function(id, _, cue)
                choreoCalls[#choreoCalls + 1] = { id = id, event = cue.choreographyEvent }
                return allowChoreo
            end,
            performBody = function(id, _, cue)
                bodyCalls[#bodyCalls + 1] = { id = id, anim = cue.bodyAnim }
                return true
            end,
        })

        local fakeView = {
            spec = {
                portrait = { actorID = "ph-partner-1", isFemale = true },
                context = { actorID = "ph-partner-1" },
            },
            portraitPart = {
                portrait = {
                    pulseSpeech = function(_, text, gesture)
                        portraitCalls[#portraitCalls + 1] = { text = text, gesture = gesture }
                    end,
                },
            },
        }

        -- 3. in_person invokes performChoreography and skips redundant solo performBody
        local resInPerson = Pipeline.HandleConversationMessage({
            conversationID = "conv-kiss-1",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "ph-partner-1",
            text = "Come here.",
            performance = {
                choreographyEvent = "social_kiss",
                bodyAnim = "wavehi",
                portraitAnim = "wavehi",
                voiceEvent = "mood.relief",
                channelMedium = "in_person",
            },
        }, { view = fakeView, now = 1000 })
        T.equal(resInPerson.playedChoreography, true, "in_person invokes performChoreography")
        T.equal(resInPerson.playedAnim, true, "in_person marks playedAnim true")
        T.equal(#choreoCalls, 1, "performChoreography called once")
        T.equal(choreoCalls[1].event, "social_kiss", "choreographyEvent forwarded")
        T.equal(#bodyCalls, 0, "solo performBody skipped when choreography handled it")

        -- 4. radio skips BOTH performChoreography and solo performBody; portrait + voice still run
        local resRadio = Pipeline.HandleConversationMessage({
            conversationID = "conv-kiss-radio",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "ph-partner-1",
            text = "Wish you were here.",
            performance = {
                choreographyEvent = "social_kiss",
                bodyAnim = "wavehi",
                portraitAnim = "wavehi",
                voiceEvent = "mood.relief",
                channelMedium = "radio",
            },
        }, { view = fakeView, now = 5000 })
        T.equal(resRadio.playedChoreography, false, "radio never invokes performChoreography")
        T.equal(resRadio.playedVoice, true, "radio still plays portrait voice")
        T.equal(resRadio.voiceSink, "portrait", "radio routes voice to portrait sink")
        T.equal(#choreoCalls, 1, "performChoreography not called on radio")
        T.equal(#bodyCalls, 0, "solo performBody not called on radio")
        T.truthy(#portraitCalls >= 2, "portrait still animates on radio")

        -- 5. in_person when performChoreography declines (e.g. busy/combat) falls back to solo performBody
        allowChoreo = false
        local resDeclined = Pipeline.HandleConversationMessage({
            conversationID = "conv-kiss-2",
            speaker = "npc",
            speakerKind = "npc",
            speakerID = "ph-partner-1",
            text = "Not right now.",
            performance = {
                choreographyEvent = "social_hug",
                bodyAnim = "shrug",
                portraitAnim = "shrug",
                voiceEvent = "mood.sigh",
                channelMedium = "in_person",
            },
        }, { view = fakeView, now = 9000 })
        T.equal(resDeclined.playedChoreography, false, "declined choreography sets playedChoreography false")
        T.equal(resDeclined.playedAnim, true, "fallback solo performBody still animates")
        T.equal(#bodyCalls, 1, "solo performBody called as graceful fallback")
        T.equal(bodyCalls[1].anim, "shrug", "fallback bodyAnim matches cue")

        Pipeline.UnregisterBodySink("test_choreo_sink")
        Playback.Reset()
        Pipeline.Reset()
        _G.getWorld = origGetWorld
        _G.getSpecificPlayer = origGetSpecificPlayer
        _G.getSoundManager = origGetSoundManager
    end)
end)

T.finish()
