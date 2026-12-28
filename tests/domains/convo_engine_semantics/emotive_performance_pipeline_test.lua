-- End-to-end real-path tests for ConvoEngine emotive performance schema,
-- lossless plumbing, smart feeling precedence, overhead banter hook,
-- player solo AnimVars with frame-0 cancel, and DialogueQualityAudit validation.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function stubEngineModules()
    local baseClass = {
        derive = function(self, name)
            local cls = { Type = name }
            cls.__index = cls
            setmetatable(cls, { __index = self })
            return cls
        end,
        new = function(self, character)
            return setmetatable({ character = character }, self)
        end,
        stop = function() end,
        perform = function() end,
    }
    _G.ISBaseTimedAction = _G.ISBaseTimedAction or baseClass
    _G.ISTimedActionQueue = _G.ISTimedActionQueue or {
        getTimedActionQueue = function() return { queue = {} } end,
        add = function() end,
    }
    package.loaded["TimedActions/ISBaseTimedAction"] = package.loaded["TimedActions/ISBaseTimedAction"] or _G.ISBaseTimedAction
    package.loaded["TimedActions/ISTimedActionQueue"] = package.loaded["TimedActions/ISTimedActionQueue"] or _G.ISTimedActionQueue
    package.loaded["ISUI/ISPanel"] = package.loaded["ISUI/ISPanel"] or baseClass
    package.loaded["ISUI/ISButton"] = package.loaded["ISUI/ISButton"] or baseClass
    package.loaded["ISUI/ISCollapsableWindow"] = package.loaded["ISUI/ISCollapsableWindow"] or baseClass
    package.loaded["ISUI/ISTextEntryBox"] = package.loaded["ISUI/ISTextEntryBox"] or baseClass
    package.loaded["ISUI/ISScrollingListBox"] = package.loaded["ISUI/ISScrollingListBox"] or baseClass
    package.loaded["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] = package.loaded["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] or {
        Get = function(_, default) return default end,
    }
    PsychopatzCore = PsychopatzCore or {}
    PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
    PsychopatzCore.Conversation.Settings = PsychopatzCore.Conversation.Settings or package.loaded["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"]
end

T.suite("convo_engine_semantics.emotive_performance_pipeline", function()
    T.test("dialogue_and_stories_performance_schema_and_when_feeling_inference", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")

        Dialogue.RegisterPool("test.emo.schema", {
            {
                id = "test_emo_disgust_short",
                tier = "override",
                when = { feeling = "disgust", feelingIntensity = "strong" },
                performance = "disgust",
                lines = { "Get that rotten mess away from me." },
            },
            {
                id = "test_emo_inferred_angry",
                tier = "normal",
                when = { feeling = "angry", feelingIntensity = "moderate" },
                lines = { "Do not push me right now." },
            },
        }, { owner = "test_emo" })

        local text1, vid1, vObj1 = Dialogue.Select("test.emo.schema", {
            actorID = "npc_1",
            feeling = "disgust",
            feelingIntensity = "strong",
        })
        T.equal(vid1, "test_emo_disgust_short")
        T.truthy(text1 and text1 ~= "")
        T.truthy(type(vObj1.performance) == "table" and vObj1.performance.anim == "disgust",
            "string shorthand performance normalized to { anim = 'disgust' }")
        T.equal(vObj1.inferredFeeling, "disgust")
        T.equal(vObj1.inferredFeelingIntensity, "strong")

        local _, vid2, vObj2 = Dialogue.Select("test.emo.schema", {
            actorID = "npc_1",
            feeling = "angry",
            feelingIntensity = "moderate",
        })
        T.equal(vid2, "test_emo_inferred_angry")
        T.equal(vObj2.performance, nil)
        T.equal(vObj2.inferredFeeling, "angry", "when.feeling preserved as inferredFeeling")
        T.equal(vObj2.inferredFeelingIntensity, "moderate")

        Dialogue.RegisterChain("test.emo.chain", {
            steps = { { pool = "test.emo.schema" } },
        })
        local composed = Dialogue.Compose("test.emo.chain", {
            actorID = "npc_1",
            feeling = "disgust",
            feelingIntensity = "strong",
        })
        T.truthy(composed and composed.performance and composed.performance.anim == "disgust",
            "Dialogue.Compose preserves winning performance")
        T.equal(composed.feeling, "disgust")
        T.equal(composed.feelingIntensity, "strong")

        local okDef, storyID = Stories.Define({
            id = "test.emo.story",
            owner = "test_emo",
            allowFewChoices = true,
            opening = {
                {
                    id = "open_sad",
                    when = { feeling = "sad" },
                    performance = { anim = "emotion.sad.v2", feeling = "sad", feelingIntensity = "moderate" },
                    lines = { "It has been a long week." },
                },
            },
            choices = {
                {
                    id = "comfort",
                    label = "Hang in there.",
                    say = "Hang in there, we will make it.",
                    playerPerformance = { anim = "emotion.happy.v1" },
                    aiBias = { warm = 5 },
                    replies = {
                        {
                            id = "comfort_reply",
                            performance = { anim = "emotion.grateful.v1" },
                            ["goto"] = "warm_end",
                            lines = { "Thanks for saying that." },
                        },
                    },
                },
            },
            endings = {
                warm_end = {
                    performance = { anim = "emotion.grateful.v4", feeling = "grateful", feelingIntensity = "strong" },
                    lines = { "Means a lot." },
                },
            },
        })
        T.equal(okDef, true, "story defined cleanly")
        local opened = Stories.Open(storyID, { actorID = "npc_1", feeling = "sad", feelingIntensity = "moderate" })
        T.truthy(opened and opened.performance and opened.performance.anim == "emotion.sad.v2")
        T.equal(opened.feeling, "sad")
        T.equal(opened.feelingFamily, "vulnerable")
        T.equal(opened.feelingIntensity, "moderate")

        local step = Stories.ResolveChoice(storyID, opened.choices[1], { actorID = "npc_1", feeling = "sad" })
        T.truthy(step and step.performance and step.performance.anim == "emotion.grateful.v4",
            "ending performance overrides reply performance")
        T.equal(step.feeling, "grateful")
        T.equal(step.feelingIntensity, "strong")
        T.truthy(step.playerPerformance and step.playerPerformance.anim == "emotion.happy.v1",
            "playerPerformance preserved on resolved choice")
    end)

    T.test("defer_to_feeling_precedence_and_signature_cues_win", function()
        T.addPackagePaths()
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        Pipeline.Reset()
        Animations.ResetHistory()

        local playedAnims = {}
        local restingMoods = {}
        local fakeView = {
            spec = { context = { actorID = "npc_2", feeling = "angry", feelingIntensity = "strong" } },
            portraitPart = {
                portrait = {
                    pulseSpeech = function() end,
                    playAnimation = function(_, anim) playedAnims[#playedAnims + 1] = anim end,
                    setRestingMood = function(_, fam) restingMoods[#restingMoods + 1] = fam end,
                },
            },
        }

        -- Generic CHAT cue has deferToFeeling=true -> non-calm feeling ("angry") wins over generic "yes"
        local r1 = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "npc_2",
            text = "What do you want?",
            provenance = { speechAct = "CHAT" },
        }, { view = fakeView, now = 1000 })
        T.truthy(r1.pickedVariant and string.find(r1.pickedVariant, "^emotion%.angry%.v"),
            "CHAT defers to non-calm angry emotion: " .. tostring(r1.pickedVariant))
        T.equal(restingMoods[#restingMoods], "aversive", "resting mood synced to aversive")

        -- Signature GREET cue does NOT deferToFeeling -> wavehi still wins even when angry!
        local r2 = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "npc_2",
            text = "Hey.",
            provenance = { speechAct = "GREET" },
        }, { view = fakeView, now = 5000 })
        T.equal(r2.pickedVariant, nil, "GREET does not defer to feeling pool")
        T.equal(playedAnims[#playedAnims], "wavehi", "signature GREET keeps wavehi")

        -- Nested feeling table unwrapping works cleanly
        local r3 = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "npc_3",
            text = "Ugh.",
            provenance = { speechAct = "INFORM" },
        }, {
            view = {
                spec = { context = { actorID = "npc_3", actorConversationContext = { feeling = { current = "disgust", intensity = "moderate", family = "aversive" } } } },
                portraitPart = fakeView.portraitPart,
            },
            now = 9000,
        })
        T.truthy(r3.pickedVariant and string.find(r3.pickedVariant, "^emotion%.disgust%.v"),
            "nested feeling table unwrapped cleanly: " .. tostring(r3.pickedVariant))
    end)

    T.test("player_solo_anim_vars_and_frame0_cancel", function()
        T.addPackagePaths()
        stubEngineModules()
        local PlayerAnim = require("PsychopatzCore/Animation/PsychopatzPlayerAnimationController")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        require("PsychopatzCore/Definitions/Animations/CoreEmotions")

        local vars = {}
        local moving, aiming, attacking, cancelled = false, false, false, false
        local fakePlayer = {
            getUsername = function() return "tester" end,
            isLocalPlayer = function() return true end,
            isDead = function() return false end,
            isSeatedInVehicle = function() return false end,
            isMoving = function() return moving end,
            isAiming = function() return aiming end,
            isAttacking = function() return attacking end,
            pressedCancelAction = function() return cancelled end,
            setVariable = function(_, k, v) vars[k] = v end,
        }

        -- In-person player INSULT triggers player solo emotion.angry.* without portrait/voice steal
        local res = Pipeline.HandleConversationMessage({
            speakerKind = "player",
            speakerID = "tester",
            text = "Back off!",
            provenance = { speechAct = "INSULT" },
        }, { player = fakePlayer, channelMedium = "in_person", now = 1000 })
        T.equal(res.playedAnim, true, "player solo emotion played in-person")
        T.equal(res.playedVoice, false, "player lane does not play NPC voice")
        T.equal(vars.PNC_AnimActive, true)
        T.equal(vars.PNC_AnimStyle, "emo_angry")
        T.equal(vars.PNC_AnimRole, "Solo")
        T.truthy(string.match(tostring(vars.PNC_AnimPhase or ""), "^v%d+$"))

        -- Frame-0 cancel on WASD (isMoving = true)
        moving = true
        local stillActive = PlayerAnim.Maintain(1050)
        T.equal(stillActive, false, "WASD cancels player solo emotion on frame 0")
        T.equal(vars.PNC_AnimActive, false)
        T.equal(vars.PNC_AnimStyle, "")
        moving = false

        -- Frame-0 cancel on Aim
        local ok2 = PlayerAnim.PlayAnimVars("emotion.flirty.v2", { player = fakePlayer, now = 2000 })
        T.equal(ok2, true)
        T.equal(vars.PNC_AnimStyle, "emo_flirty")
        aiming = true
        T.equal(PlayerAnim.Maintain(2016), false, "Aim cancels player solo emotion on frame 0")
        T.equal(vars.PNC_AnimActive, false)
        aiming = false

        -- Frame-0 cancel on Attack
        local ok3 = PlayerAnim.PlayAnimVars("emotion.happy.v1", { player = fakePlayer, now = 3000 })
        T.equal(ok3, true)
        attacking = true
        T.equal(PlayerAnim.Maintain(3016), false, "Attack cancels player solo emotion on frame 0")
        T.equal(vars.PNC_AnimActive, false)
        attacking = false

        -- Frame-0 cancel on Esc
        local ok4 = PlayerAnim.PlayAnimVars("emotion.guilty.v1", { player = fakePlayer, now = 4000 })
        T.equal(ok4, true)
        cancelled = true
        T.equal(PlayerAnim.Maintain(4016), false, "Esc cancels player solo emotion on frame 0")
        T.equal(vars.PNC_AnimActive, false)
        cancelled = false

        -- Radio channel blocks player solo emotion
        local radioRes = Pipeline.HandleConversationMessage({
            speakerKind = "player",
            speakerID = "tester",
            text = "Back off!",
            provenance = { speechAct = "INSULT" },
        }, { player = fakePlayer, channelMedium = "radio", now = 5000 })
        T.equal(radioRes.playedAnim, false, "radio blocks player solo emotion")
    end)

    T.test("topic_registry_session_resting_mood_overhead_banter_and_audit", function()
        T.addPackagePaths()
        stubEngineModules()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local Session = require("PsychopatzCore/UI/Conversation/PsychopatzConversationSession")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        -- 1. TopicRegistry.BuildChoices preserves full structured response table
        TopicRegistry.Register({
            id = "test_emo_topic",
            owner = "test_emo_owner",
            intent = "ASK",
            topic = "test_emo_topic",
            choice = { id = "ask_emo", text = "How are you holding up?", order = 10 },
            handler = function()
                return {
                    text = "Not great.",
                    branch = "TEST_EMO",
                    feeling = "sad",
                    feelingIntensity = "strong",
                    performance = { anim = "emotion.sad.v4" },
                }
            end,
        })
        local choices = TopicRegistry.BuildChoices("test_emo_owner", { actorID = "npc_t1" })
        T.equal(#choices, 1)
        local resp = choices[1].response("How are you holding up?")
        T.equal(type(resp), "table", "BuildChoices row.response returns full structured table")
        T.equal(resp.text, "Not great.")
        T.equal(resp.feeling, "sad")
        T.truthy(resp.performance and resp.performance.anim == "emotion.sad.v4")

        -- 2. Session:start syncs initial resting mood on frame 0
        local syncedMood = nil
        local fakeView = {
            spec = { context = { actorID = "npc_s1", feeling = "angry", feelingFamily = "aversive" } },
            historyPart = { setMessages = function() end, addMessage = function() end, setTyping = function() end },
            choicesPart = { setChoices = function() end },
            portraitPart = {
                portrait = {
                    setRestingMood = function(_, fam) syncedMood = fam end,
                    pulseSpeech = function() end,
                    playAnimation = function() end,
                },
            },
        }
        local sess = Session.New(fakeView, {
            npcID = "npc_s1",
            persistHistory = false,
            start = "landing",
            context = fakeView.spec.context,
            nodes = { landing = { choices = {} } },
        })
        sess:start()
        T.equal(syncedMood, "aversive", "Session:start sets resting mood on frame 0 before first line")

        -- 3. SocialFlavorClient overhead banter routes through Pipeline with 6000ms cooldown
        local SocialFlavorClient = require("PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
        SocialFlavorClient.Internal.resetOverheadAnimCooldowns()
        local bodyCalls = 0
        local lastOverheadCtx = nil
        Pipeline.RegisterBodySink("test_overhead_sink", {
            priority = 200,
            resolveBody = function() return { fake = true } end,
            performBody = function(_, _, _, ctx)
                bodyCalls = bodyCalls + 1
                lastOverheadCtx = ctx
                return true
            end,
        })
        local item1 = {
            eventID = "ov_1",
            family = "banter",
            lane = SocialFlavorClient.LANE_BEAT,
            speakerKind = "npc",
            speakerID = "npc_ov1",
            speakerName = "Bob",
            priority = 50,
            basePriority = 50,
            weight = 1,
            familyCooldownMs = 0,
            speakerCooldownMs = 0,
            context = { feeling = "happy", feelingIntensity = "moderate" },
            presentationState = { conversationUI = false },
        }
        SocialFlavorClient.Internal.publish(item1, "Nice day out.", false, 10000)
        T.equal(bodyCalls, 1, "first overhead banter fires live body animation")
        T.equal(lastOverheadCtx and lastOverheadCtx.overheadOnly, true, "overheadOnly flag passed to body sink")
        -- Second line within 6000ms suppressed by per-speaker overhead cooldown
        local item2 = {}
        for k, v in pairs(item1) do item2[k] = v end
        item2.eventID = "ov_2"
        SocialFlavorClient.Internal.publish(item2, "Still nice.", false, 12000)
        T.equal(bodyCalls, 1, "second overhead banter within 6000ms throttled by cooldown")
        -- After 6000ms cooldown expires, fires again
        local item3 = {}
        for k, v in pairs(item1) do item3[k] = v end
        item3.eventID = "ov_3"
        SocialFlavorClient.Internal.publish(item3, "Really nice.", false, 17000)
        T.equal(bodyCalls, 2, "overhead banter fires again after 6000ms cooldown")
        Pipeline.UnregisterBodySink("test_overhead_sink")

        -- 4. DialogueQualityAudit catches invalid performance animation IDs
        Dialogue.RegisterPool("test.emo.bad_anim_pool", {
            {
                id = "bad_perf_v1",
                performance = { anim = "emotion.totally_nonexistent_xyz" },
                lines = { "This animation does not exist." },
            },
        }, { owner = "test_emo_audit" })
        local scored = Audit.ScorePool("test.emo.bad_anim_pool")
        local foundBadAnim = false
        for i = 1, #(scored.issues or {}) do
            if scored.issues[i].kind == "unknown_performance_anim" then
                foundBadAnim = true
                break
            end
        end
        T.equal(foundBadAnim, true, "DialogueQualityAudit flags unknown_performance_anim")
        Dialogue._pools["test.emo.bad_anim_pool"] = nil
        Dialogue._variantIndex["bad_perf_v1"] = nil
    end)
end)

T.finish()
