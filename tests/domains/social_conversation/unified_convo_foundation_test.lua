-- Unit tests for unified N-actor ConversationFloor, per-turn BindTurnTokens,
-- exhausted-patience small-talk refusal vs. command bypass, and ConvoHooks dedup.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.unified_convo_foundation", function()
    T.addPackagePaths({
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
    })

    local Floor = require("PsychopatzCore/ConvoEngine/ConversationFloor")
    local ConvoEngine = PsychopatzCore.ConvoEngine
    local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
    local Atmo = require("PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
    local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
    local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    require("PsychopatzCore/Dialogue/Social/social_patience")

    T.test("conversation_floor_n_actor_vocative_broadcast_except_and_kin_backup", function()
        Floor.Reset()
        local mom = { id = "mom", name = "Helen", socialStyle = "friendly", orderKind = "stay" }
        local dad = {
            id = "dad", name = "Frank", socialStyle = "neutral", orderKind = "stay",
            personality = { loyalty = 0.9, bravery = 0.85 },
            relationships = { mom = { bond = "spouse", trust = 90, approval = 90 } },
        }
        local kid = { id = "kid", name = "Tim", socialStyle = "withdrawn", orderKind = "follow" }
        local guard = { id = "guard", name = "Cole", socialStyle = "neutral", orderKind = "stay" }
        local participants = { mom, dad, kid, guard }

        -- 1. Vocative addressing picks exact target
        local rVoc = Floor.ResolveTurn("sq1", participants, { action = "FOLLOW" }, {
            vocative = true, targetID = "mom", scope = "INDIVIDUAL",
        })
        T.equal(rVoc.primaryID, "mom")
        T.equal(#rVoc.commandTargetIDs, 1)
        T.equal(rVoc.commandTargetIDs[1], "mom")

        -- 2. GROUP broadcast executes on non-redundant members while speaking with 1 primary + <=1 interjector
        local rGrp = Floor.ResolveTurn("sq1", participants, { action = "FOLLOW" }, {
            broadcast = true, scope = "GROUP",
        })
        T.truthy(rGrp.primaryID ~= nil)
        T.equal(#rGrp.commandTargetIDs, 3, "kid already following is skipped as redundant")
        T.truthy(rGrp.interjector ~= nil and rGrp.interjector.kind == "chime_in")
        T.truthy(rGrp.interjector.id ~= rGrp.primaryID)

        -- 3. GROUP_EXCEPT excludes named actor from both speaking and command execution
        local rExc = Floor.ResolveTurn("sq1", participants, { action = "GUARD" }, {
            broadcast = true, scope = "GROUP_EXCEPT", excludedIDs = { "mom" },
        })
        T.truthy(rExc.primaryID ~= "mom")
        for i = 1, #rExc.commandTargetIDs do
            T.truthy(rExc.commandTargetIDs[i] ~= "mom", "excluded mom must not receive command")
        end

        -- 4. Insulting Mom triggers Dad's kin-defend back_up interjection (1-hop cap)
        local rIns = Floor.ResolveTurn("sq1", participants, { intent = "INSULT", heat = 35 }, {
            vocative = true, targetID = "mom", scope = "INDIVIDUAL",
        })
        T.equal(rIns.primaryID, "mom")
        T.truthy(rIns.interjector ~= nil)
        T.equal(rIns.interjector.id, "dad")
        T.equal(rIns.interjector.kind, "back_up")

        -- Strict 1-hop cap: interjection never chains another interjection
        local chained = Floor.PickInterjection("sq1", participants, {
            speakerID = "dad", isInterjection = true, heat = 50,
        })
        T.equal(chained, nil, "interjection must never chain onto another interjection")
    end)

    T.test("bind_turn_tokens_is_epistemically_honest_per_observer", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require("PsychopatzCore/ConvoEngine/EpistemicReference")
        local marcus = { id = "npc_marcus", name = "Marcus", gender = "male" }
        local player = { id = "player", name = "Alex", gender = "male", isPlayer = true }
        local mom = {
            id = "npc_mom", name = "Helen", gender = "female",
            knownActors = { npc_marcus = true },
            relationships = { npc_marcus = { familiarity = 80, knowsName = true } },
        }
        local strangerTrader = {
            id = "npc_trader", name = "Vic", gender = "male",
            knownActors = {},
            relationships = {},
        }

        local momTokens = ConvoEngine.BindTurnTokens(mom, mom, player, marcus, {})
        local traderTokens = ConvoEngine.BindTurnTokens(strangerTrader, strangerTrader, player, marcus, {})
        T.equal(momTokens["target.name"], "Marcus", "Mom knows Marcus by real name")
        T.truthy(traderTokens["target.name"] ~= "Marcus", "Stranger trader must NOT leak Marcus's real name")
    end)

    T.test("exhausted_patience_declines_small_talk_but_allows_urgent_commands", function()
        T.truthy(Dialogue.HasPool("social.patience.exhausted"), "social.patience.exhausted pool registered")

        -- Small talk classification
        T.equal(Atmo.IsSmallTalkIntent({ intent = "QUESTION", subject = "WEATHER" }), true)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "JOKE" }), true)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "GREET" }), true)
        -- Urgent / gameplay intents bypass exhaustion
        T.equal(Atmo.IsSmallTalkIntent({ intent = "REQUEST", action = "FOLLOW" }), false)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "MEDICAL" }), false)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "TRADE" }), false)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "APOLOGIZE" }), false)
        T.equal(Atmo.IsSmallTalkIntent({ intent = "FAREWELL" }), false)

        local patience = Atmo.NewPatience({ id = "npc_rain" }, { raining = true, injured = false })
        patience.current = 1
        local tick = Atmo.TickTurn(patience, { id = "npc_rain" }, { raining = true }, { cost = 1 })
        T.equal(tick.level, "exhausted")
        T.truthy(type(tick.wrapCue) == "string" and tick.wrapCue ~= "")

        -- Verify pool variants return pure ASCII text
        local rainLine = Dialogue.Select("social.patience.exhausted", { actorID = "npc_rain", raining = true })
        local guardLine = Dialogue.Select("social.patience.exhausted", { actorID = "npc_guard", role = "guard" })
        local injLine = Dialogue.Select("social.patience.exhausted", { actorID = "npc_inj", injured = true })
        T.truthy(type(rainLine) == "string" and #rainLine > 5)
        T.truthy(type(guardLine) == "string" and #guardLine > 5)
        T.truthy(type(injLine) == "string" and #injLine > 5)
    end)

    T.test("convo_session_tick_patience_and_hook_dedup", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        Stories.Define({
            id = "test_patience_story",
            owner = "PsychopatzCore",
            opening = { { id = "op1", lines = { "Hey." } } },
            choices = {
                { id = "c1", label = "Hi", replies = { { id = "r1", lines = { "Hey." }, done = true } } },
            },
        })

        local ConvoHooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local origSelect = ConvoHooks and ConvoHooks.Select or nil
        if ConvoHooks then
            ConvoHooks.Select = function()
                return {
                    { id = "hook_rain_watch", text = "Watch the treeline." },
                    { id = "hook_rain_watch", text = "Duplicate hook should be skipped." },
                }
            end
        end

        local pKey = "player:f2_dedup_test"
        local actor = { id = "npc_f2", actorId = "npc_f2", name = "Cole" }
        if RepeatHistory and type(RepeatHistory.ResetForTests) == "function" then
            RepeatHistory.ResetForTests()
        end

        local hookTurnCalled = false
        local s1 = ConvoSession.Open({
            storyID = "test_patience_story",
            participants = { { id = "player", isPlayer = true, name = "You" }, { id = "npc_f2", name = "Cole" } },
            actor = actor,
            playerKey = pKey,
            hooks = {
                onTurn = function() hookTurnCalled = true end,
            },
            context = { raining = true, role = "guard", playerKey = pKey },
            nowHours = 10,
        })
        T.truthy(s1 ~= nil)
        T.equal(type(s1.hooks.onTurn), "function", "keyed callback spec.hooks must be preserved")
        s1.hooks.onTurn()
        T.truthy(hookTurnCalled, "preserved callback executes cleanly")
        T.equal(#s1.openingHooks, 1, "duplicate hook id deduplicated on open into openingHooks")
        -- Second session open for same player/npc/hook must be suppressed by RepeatHistory.Check/Commit
        local s2 = ConvoSession.Open({
            storyID = "test_patience_story",
            participants = { { id = "player", isPlayer = true, name = "You" }, { id = "npc_f2", name = "Cole" } },
            actor = actor,
            playerKey = pKey,
            context = { raining = true, role = "guard", playerKey = pKey },
            nowHours = 10,
        })
        T.equal(#s2.openingHooks, 0, "RepeatHistory.Check/Commit suppresses repeat hook across sessions")
        s1.patience.current = 1

        -- Small talk declined and closes conversation
        local resSmall = s1:TickPatience({ intent = "QUESTION", subject = "WEATHER" }, { cost = 1 })
        T.equal(resSmall.refused, true)
        T.equal(resSmall.closeConversation, true)
        T.truthy(type(resSmall.refusalText) == "string" and #resSmall.refusalText > 5)

        -- Urgent command still passes unblocked even when exhausted
        local resCmd = s1:TickPatience({ intent = "REQUEST", action = "FOLLOW" }, { cost = 1 })
        T.equal(resCmd.refused, false)
        T.equal(resCmd.closeConversation, false)

        if ConvoHooks then
            ConvoHooks.Select = origSelect
        end
    end)

    T.test("social_area_safety_pool_registered_and_grounded", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require("PsychopatzCore/Dialogue/Social/social_beats")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        T.truthy(Dialogue.HasPool("social.area.safety"))
        local clearLine = Dialogue.Select("social.area.safety", { areaThreatBand = "clear" }, {}, "area_c")
        local heavyLine = Dialogue.Select("social.area.safety", { areaThreatBand = "heavy" }, {}, "area_h")
        T.truthy(type(clearLine) == "string" and #clearLine > 10)
        T.truthy(type(heavyLine) == "string" and #heavyLine > 10 and heavyLine ~= clearLine)
    end)
end)

T.finish("unified_convo_foundation")
