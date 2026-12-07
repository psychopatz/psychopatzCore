-- Consolidated PsychopatzCore domain test suite: convo_engine_semantics/semantic_runtime (20 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.semantic_runtime", function()
    T.test("convo_engine_action_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}

        local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
        local TextBinding = require "PsychopatzCore/ConvoEngine/TextBinding"
        local ActionContract = require "PsychopatzCore/ConvoEngine/ActionContract"
        local Affordance = require "PsychopatzCore/ConvoEngine/Affordance"

        local function eq(actual, expected, label)
            if actual ~= expected then
                error(string.format("%s: expected %s, got %s",
                    tostring(label or "assertion"), tostring(expected), tostring(actual)))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        -- 1. result.* public IR paths vs private/lua fail-closed check
        truthy(IR.IsPublicContextPath("result.outcome"), "result.outcome public")
        truthy(IR.IsPublicContextPath("result.reasonClass"), "result.reasonClass public")
        truthy(IR.IsPublicContextPath("result.data.site.label"), "result.data.site.label public")
        falsy(IR.IsPublicContextPath("result.private.raw"), "result.private blocked")
        falsy(IR.IsPublicContextPath("result.lua"), "result.lua blocked")

        -- 2. Register presentation resolver and typed sync + async action contracts
        TextBinding.ClearResolvers()
        TextBinding.RegisterResolver("test.site_phrase", function(site)
            if type(site) ~= "table" or not site.label then return nil end
            return "at " .. tostring(site.label)
        end)

        ActionContract.Clear()
        local dispatchCount = 0
        local okReg = ActionContract.Register({
            id = "test.companion.camp",
            capability = "companion.camp",
            mode = "request_response",
            inputs = {
                target = { type = "location", required = true, source = "target" },
                scope = { type = "string", required = false },
            },
            result = {
                site = { type = "location" },
            },
            outcomeMap = {
                pending = "queued",
                queued = "queued",
                accepted = "queued",
                completed = "completed",
                rejected = "rejected",
                failed = "failed",
            },
        }, function(args, _ctx, meta)
            dispatchCount = dispatchCount + 1
            if type(args.target) == "table" and args.target.tooFar == true then
                return {
                    accepted = false,
                    status = "rejected",
                    reason = "camp_site_hint_out_of_range",
                }
            end
            return {
                accepted = true,
                status = "queued",
                data = {
                    site = {
                        label = args.target.label,
                        scope = args.target.scope or "room",
                        private = { internalPtr = "strip-me" },
                    },
                    secretInternal = "never-expose",
                    lua = "strip-me",
                },
                requestID = meta.requestID,
            }
        end)
        truthy(okReg, "camp contract registered")

        local campFamily = {
            id = "command.camp",
            kind = "dialogue",
            exchangeFamily = {
                familyID = "command.camp",
                slots = {
                    camp_site = { type = "location", required = true },
                },
                bindings = {
                    ["camp.locationPhrase"] = {
                        resolver = "test.site_phrase",
                        from = "result.data.site",
                    },
                },
                execute = {
                    use = "test.companion.camp",
                    with = { target = "$slot.camp_site", scope = "single" },
                    mode = "request_response",
                },
                initiatingSay = {
                    keyOrder = { "1" },
                    realizations = {
                        ["1"] = {
                            variants = {
                                {
                                    id = "neutral",
                                    textRole = "spoken_action",
                                    fallback = "Let's camp here.",
                                    translations = { EN = { "Let's camp here." } },
                                },
                            },
                        },
                    },
                },
                replies = {
                    queued = {
                        outcome = "queued",
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "I'll set up camp {camp.locationPhrase}.",
                                            translations = { EN = { "I'll set up camp {camp.locationPhrase}." } },
                                        },
                                    },
                                },
                            },
                        },
                    },
                    completed = {
                        outcome = "completed",
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "We're set up {camp.locationPhrase}.",
                                            translations = { EN = { "We're set up {camp.locationPhrase}." } },
                                        },
                                    },
                                },
                            },
                        },
                    },
                    rejected_out_of_range = {
                        outcome = "rejected_out_of_range",
                        when = { path = "result.reasonClass", op = "eq", value = "out_of_range" },
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "That camp location is too far away.",
                                            translations = { EN = { "That camp location is too far away." } },
                                        },
                                    },
                                },
                            },
                        },
                    },
                    rejected = {
                        outcome = "rejected",
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "I can't camp there.",
                                            translations = { EN = { "I can't camp there." } },
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
        }

        -- 3. Discovery must NOT execute mutating action
        local ctx = {
            capability = { ["companion.camp"] = true },
            slot = { camp_site = { label = "Kitchen", scope = "room" } },
        }
        local discoveryAttempt = Affordance.ExecuteExchange(campFamily, ctx, { discoveryOnly = true })
        eq(discoveryAttempt.accepted, false, "discovery mode blocked")
        eq(dispatchCount, 0, "discovery mode never dispatches")

        -- 4. Execute exchange -> initiating say -> queued reply -> stripped private data
        local ex1 = Affordance.ExecuteExchange(campFamily, ctx, { exchangeID = "ex_camp_1" })
        eq(dispatchCount, 1, "single dispatch")
        eq(ex1.outcome, "queued", "queued outcome")
        eq(ex1.spokenAction, "Let's camp here.", "spoken_action")
        eq(ex1.reply.text, "I'll set up camp at Kitchen.", "queued reply uses camp.locationPhrase")
        eq(ex1.result.data.secretInternal, nil, "undeclared field stripped from result.data")
        eq(ex1.result.data.lua, nil, "lua field stripped from result.data")
        eq(ex1.result.data.site.private, nil, "nested private table stripped from result.data")

        -- 5. Duplicate exchangeID must not re-execute mutation or emit duplicate reply
        local dupEx = Affordance.ExecuteExchange(campFamily, ctx, { exchangeID = "ex_camp_1" })
        eq(dispatchCount, 1, "duplicate exchangeID does not re-dispatch")
        eq(dupEx.duplicate, true, "duplicate flagged")
        eq(dupEx.emittedReply, false, "duplicate does not emit reply")

        -- 6. Stale duplicate queued async update is ignored; completion advances once; second completion ignored
        local dupQueued = Affordance.ApplyActionResult(campFamily, {
            status = "queued",
            data = { site = { label = "Kitchen", scope = "room" } },
        }, ctx, { requestID = ex1.requestID, completeAsync = true })
        eq(dupQueued.accepted, false, "duplicate queued phase ignored")
        eq(dupQueued.duplicate, true, "duplicate queued flagged")
        eq(dupQueued.emittedReply, false, "duplicate queued emits no speech")

        local completed = Affordance.ApplyActionResult(campFamily, {
            status = "completed",
            data = { site = { label = "Kitchen", scope = "room" } },
        }, ctx, { requestID = ex1.requestID, completeAsync = true })
        eq(completed.accepted, true, "async completion accepted")
        eq(completed.outcome, "completed", "completed outcome")
        eq(completed.emittedReply, true, "completion emits reply")
        eq(completed.reply.text, "We're set up at Kitchen.", "completed reply uses resolved site")

        local staleCompleted = Affordance.ApplyActionResult(campFamily, {
            status = "completed",
            data = { site = { label = "Kitchen", scope = "room" } },
        }, ctx, { requestID = ex1.requestID, completeAsync = true })
        eq(staleCompleted.accepted, false, "duplicate completion rejected")
        eq(staleCompleted.stale, true, "duplicate completion marked stale")
        eq(staleCompleted.emittedReply, false, "duplicate completion emits no speech")

        -- 7. Rejected reasonClass drives predicated rejection branch
        local farCtx = {
            capability = { ["companion.camp"] = true },
            slot = { camp_site = { label = "Warehouse", scope = "room", tooFar = true } },
        }
        local farEx = Affordance.ExecuteExchange(campFamily, farCtx, { exchangeID = "ex_camp_far" })
        eq(farEx.outcome, "rejected_out_of_range", "predicated rejection branch selected")
        eq(farEx.reply.text, "That camp location is too far away.", "out_of_range rejection wording")

        print("convo_engine_s6m6_action_contract_smoke: PASS")
    end)

    T.test("convo_engine_affordance", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}

        local Foundation = require "PsychopatzCore/ConvoEngine/Foundation"
        local Affordance = require "PsychopatzCore/ConvoEngine/Affordance"

        local function eq(actual, expected, label)
            if actual ~= expected then
                error(string.format("%s: expected %s, got %s",
                    tostring(label or "assertion"), tostring(expected), tostring(actual)))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local mockAskPerson = {
            id = "social.ask_person",
            kind = "dialogue",
            exchangeFamily = {
                familyID = "social.ask_person",
                slots = {
                    person = { type = "entity.person", required = true, suggest = "known_people", limit = 2 },
                },
                affordance = {
                    textRole = "button_label",
                    labelFallback = "Ask about {slot.person.name}",
                    translations = { EN = { "Ask about {slot.person.name}" } },
                    consumers = { "player", "npc" },
                    groups = { "social", "knowledge" },
                    priority = 10,
                    utility = { curiosity = 2.0 },
                },
                initiatingSay = {
                    keyOrder = { "1" },
                    realizations = {
                        ["1"] = {
                            variants = {
                                {
                                    id = "neutral",
                                    textRole = "spoken_action",
                                    fallback = "Have you seen {slot.person.name}?",
                                    translations = { EN = { "Have you seen {slot.person.name}?" } },
                                },
                            },
                        },
                    },
                },
                replies = {
                    known = {
                        outcome = "known",
                        when = { path = "knowledge.person", op = "eq", value = "known" },
                        act = "INFORM",
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "{slot.person.name} was by the clinic.",
                                            translations = { EN = { "{slot.person.name} was by the clinic." } },
                                        },
                                    },
                                },
                            },
                        },
                        after = { recommend = { "social.follow_up" } },
                    },
                    unknown = {
                        outcome = "unknown",
                        act = "ADMIT_IGNORANCE",
                        say = {
                            keyOrder = { "1" },
                            realizations = {
                                ["1"] = {
                                    variants = {
                                        {
                                            id = "neutral",
                                            textRole = "response",
                                            fallback = "I haven't seen {slot.person.name}.",
                                            translations = { EN = { "I haven't seen {slot.person.name}." } },
                                        },
                                    },
                                },
                            },
                        },
                        after = { ["goto"] = { target = "social.ask_rumor" } },
                    },
                },
            },
        }

        local mockFollowUp = {
            id = "social.follow_up",
            kind = "dialogue",
            exchangeFamily = {
                familyID = "social.follow_up",
                affordance = {
                    textRole = "button_label",
                    labelFallback = "Thank them",
                    translations = { EN = { "Thank them" } },
                    consumers = { "player" },
                    groups = { "social" },
                    priority = 5,
                },
                initiatingSay = {
                    keyOrder = { "1" },
                    realizations = {
                        ["1"] = {
                            variants = {
                                {
                                    id = "neutral",
                                    textRole = "spoken_action",
                                    fallback = "Thanks for letting me know.",
                                    translations = { EN = { "Thanks for letting me know." } },
                                },
                            },
                        },
                    },
                },
            },
        }

        local mockNpcOnly = {
            id = "npc.need_check",
            kind = "dialogue",
            exchangeFamily = {
                familyID = "npc.need_check",
                affordance = {
                    textRole = "button_label",
                    labelFallback = "Check food supplies",
                    translations = { EN = { "Check food supplies" } },
                    consumers = { "npc" },
                    groups = { "survival" },
                    priority = 20,
                    utility = { hunger = 3.0 },
                },
                initiatingSay = {
                    keyOrder = { "1" },
                    realizations = {
                        ["1"] = {
                            variants = {
                                {
                                    id = "neutral",
                                    textRole = "spoken_action",
                                    fallback = "Do we have any food left?",
                                    translations = { EN = { "Do we have any food left?" } },
                                },
                            },
                        },
                    },
                },
            },
        }

        local mockRegistry = {
            CONVO_PLANS = {
                ["social.ask_person"] = mockAskPerson,
                ["social.follow_up"] = mockFollowUp,
                ["npc.need_check"] = mockNpcOnly,
            },
            ConvoPlan = function(id)
                return ({
                    ["social.ask_person"] = mockAskPerson,
                    ["social.follow_up"] = mockFollowUp,
                    ["npc.need_check"] = mockNpcOnly,
                })[tostring(id or "")]
            end,
        }

        -- 1. Strict text role separation: missing initiatingSay must NOT fall back to affordance.label.
        local missingSay = {
            familyID = "broken.no_say",
            affordance = {
                textRole = "button_label",
                labelFallback = "Label Only",
                translations = { EN = { "Label Only" } },
                consumers = { "player" },
            },
        }
        local badSpeech, badErr = Affordance.RenderRoleText(missingSay, "spoken_action", {})
        eq(badSpeech, nil, "missing spoken_action must not fall back to button_label")
        eq(badErr, "spoken_action_missing", "missing spoken_action error code")

        -- 2. Single-slot expansion + limit cap + bound {slot.person.name}.
        local playerOffers = Affordance.Collect("player", {
            slots = {
                person = {
                    { id = "p1", name = "Marcus" },
                    { id = "p2", name = "Elena" },
                    { id = "p3", name = "IgnoredThird" },
                },
            },
        }, { registry = mockRegistry })
        -- Expect 2 expanded person offers + 1 follow_up (npc.need_check excluded because consumer=npc only)
        eq(#playerOffers, 3, "player affordance expansion with slot limit=2")
        eq(playerOffers[1].label, "Ask about Marcus", "rendered button_label slot")
        eq(playerOffers[1].utterance, "Have you seen Marcus?", "rendered spoken_action slot")
        eq(playerOffers[2].label, "Ask about Elena", "second expanded slot label")

        -- 3. Shared player/NPC affordance + deterministic utility scoring.
        local npcBest = Affordance.SelectNpcAffordance({
            utility = { curiosity = 1.0, hunger = 5.0 },
            slots = { person = { { id = "p1", name = "Marcus" } } },
        }, { registry = mockRegistry })
        truthy(npcBest ~= nil, "npc affordance should resolve")
        eq(npcBest.familyID, "npc.need_check", "higher utility+priority wins NPC selection")

        -- 4. Independent reply outcomes + after.recommend + after.goto cycle guard.
        local replyCtx = {
            slot = { person = { name = "Marcus" } },
            knowledge = { person = "known" },
        }
        local knownReply = Affordance.SelectReply("social.ask_person", replyCtx, { registry = mockRegistry })
        truthy(knownReply ~= nil, "known reply resolves")
        eq(knownReply.outcome, "known", "predicate selected known outcome")
        eq(knownReply.text, "Marcus was by the clinic.", "rendered response outcome text")

        local afterKnown = Affordance.ResolveAfter("social.ask_person", "known", replyCtx, {
            registry = mockRegistry,
            consumer = "player",
        })
        eq(afterKnown.mode, "recommend", "after.recommend resolves recommendations")
        eq(afterKnown.recommendations[1].familyID, "social.follow_up", "recommended target family")

        local unknownCtx = {
            slot = { person = { name = "Marcus" } },
            knowledge = { person = "unknown" },
        }
        local unknownReply = Affordance.SelectReply("social.ask_person", unknownCtx, { registry = mockRegistry })
        eq(unknownReply.outcome, "unknown", "fallback unknown outcome")
        local afterUnknown = Affordance.ResolveAfter("social.ask_person", "unknown", unknownCtx, {
            registry = mockRegistry,
            visited = { ["social.ask_rumor"] = true },
        })
        eq(afterUnknown.mode, "blocked", "after.goto blocks cycles")
        eq(afterUnknown.reason, "after_cycle_detected", "after.goto cycle reason")

        print("convo_engine_s6m5_affordance_smoke: PASS")
    end)

    T.test("convo_dsl_and_spatial", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CORE_ROOT = T.layerRoot("common_shared")
        local DT_ROOT = "../DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/"
        package.path = CORE_ROOT .. "?.lua;" .. DT_ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        -- 1. PsychopatzSpatialRelation.RelativeToIsometricScreen
        local Relation = require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
        local origin = { x = 100, y = 100, z = 0 }

        local rRight = Relation.RelativeToIsometricScreen(origin, { x = 110, y = 90, z = 0 })
        equal(rRight.relativeSector8, "RIGHT", "NE is screen RIGHT")
        equal(rRight.clockToken, "CLOCK_03", "NE is 3 o'clock on isometric screen")

        local rLeft = Relation.RelativeToIsometricScreen(origin, { x = 90, y = 110, z = 0 })
        equal(rLeft.relativeSector8, "LEFT", "SW is screen LEFT")
        equal(rLeft.clockToken, "CLOCK_09", "SW is 9 o'clock on isometric screen")

        local rUp = Relation.RelativeToIsometricScreen(origin, { x = 90, y = 90, z = 0 })
        equal(rUp.relativeSector8, "AHEAD", "NW is screen AHEAD")
        equal(rUp.clockToken, "CLOCK_12", "NW is 12 o'clock on isometric screen")

        local rDown = Relation.RelativeToIsometricScreen(origin, { x = 110, y = 110, z = 0 })
        equal(rDown.relativeSector8, "BEHIND", "SE is screen BEHIND")
        equal(rDown.clockToken, "CLOCK_06", "SE is 6 o'clock on isometric screen")

        -- 2. PsychopatzCore ConvoDSL + DynamicTrading trader story & ActorSocialAuthority relationship commit
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Authority = Actors.SocialAuthority
        local ConvoDSL = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL"
        local DTAdapter = require "DTCommon/ConvoEngine/DTCommon_ConvoDSLAdapter"

        local storyPath = "../DynamicTrading/Contents/mods/DTCommon/common/media/translation/EN/ConvoBlocks/branches/story_trader_social.convo"
        local fh = assert(io.open(storyPath, "r"), "story_trader_social.convo exists")
        local rawText = fh:read("*a")
        fh:close()

        local script, parseErr = ConvoDSL.ParseText(rawText, storyPath, "EN")
        equal(parseErr, nil, "story_trader_social.convo parses cleanly with zero ProjectHoomans dependency")
        local _, _, _, _, storyCount = ConvoDSL.ApplyScripts({ script }, "EN")
        truthy(storyCount and storyCount >= 1, "trader story compiled into PsychopatzCore ConvoDSL")

        local registry = Actors.NewRegistry()
        local core = { Actors = { DefaultRegistry = registry } }
        local traderActor, createErr = registry:Create({
            actorId = "dt:trader:caravan_1",
            identitySeed = "dt-trader-1",
        })
        truthy(traderActor, createErr)

        local warmTrader = {
            actorID = traderActor.actorId,
            social = {
                personality = {
                    socialStyle = "warm",
                    compassion = 0.85,
                    sociability = 0.80,
                    materialism = 0.45,
                    aggression = 0.15,
                    bravery = 0.50,
                    forgiveness = 0.80,
                    loyalty = 0.70,
                },
            },
        }

        -- Player picks fair_deal -> warm trader grants approval +3, respect +2, familiarity +2, trade.discount +5
        local reaction, okApplied, info = DTAdapter.ResolveAndApplyReaction(
            "convo.trader.social_exchange",
            "cfair_deal",
            warmTrader,
            "player:char:buyer1",
            {},
            { core = core }
        )
        truthy(reaction ~= nil, "warm trader resolves fair_deal reaction")
        truthy(okApplied == true, "trader relationship deltas committed to PsychopatzCore ActorSocialAuthority")
        equal(info.deltas.approval, 3, "warm trader approval delta is +3")
        equal(info.deltas.respect, 2, "warm trader respect delta is +2")
        equal(info.deltas.familiarity, 2, "warm trader familiarity delta is +2")

        local socialAfter = Authority.GetSocial(traderActor.actorId, core)
        local rel = socialAfter and socialAfter.relationships["player:char:buyer1"]
        truthy(rel ~= nil, "persisted Core relationship record created for DynamicTrading trader")
        equal(rel.approval, 3, "persisted trader approval == 3")
        equal(rel.respect, 2, "persisted trader respect == 2")
        equal(rel.familiarity, 2, "persisted trader familiarity == 2")

        -- Aggressive trader reacting to accuse_gouging opens conflict follow-up + applies negative approval
        local aggTrader = {
            actorID = traderActor.actorId,
            social = {
                personality = {
                    socialStyle = "hostile",
                    compassion = 0.15,
                    aggression = 0.90,
                    bravery = 0.80,
                    forgiveness = 0.10,
                    materialism = 0.85,
                },
            },
        }
        local aggReaction, okAgg = DTAdapter.ResolveAndApplyReaction(
            "convo.trader.social_exchange",
            "caccuse_gouging",
            aggTrader,
            "player:char:buyer1",
            { speakerStyle = "aggressive" },
            { core = core }
        )
        truthy(okAgg == true, "aggressive trader conflict deltas committed")
        truthy(aggReaction.followUpOffers ~= nil and #aggReaction.followUpOffers == 2,
            "aggressive trader opens apologize vs walk_away_clash follow-up")

        local socialAfterConflict = Authority.GetSocial(traderActor.actorId, core)
        local relAfterConflict = socialAfterConflict.relationships["player:char:buyer1"]
        equal(relAfterConflict.approval, -1, "approval updated organically from +3 to -1 after gouging clash")

        -- Autonomous NPC/trader choice selection works identically via DTAdapter
        local warmPick = DTAdapter.PickAutonomousChoice(
            "convo.trader.social_exchange", "start", warmTrader, { relationshipState = "friend" }, { deterministic = true }
        )
        equal(warmPick.id, "convo.trader.social_exchange.fair_deal", "warm trader autonomously picks fair_deal")

        local greedyPick = DTAdapter.PickAutonomousChoice(
            "convo.trader.social_exchange", "start",
            { social = { personality = { materialism = 0.95, bravery = 0.8, compassion = 0.3, aggression = 0.3 } } },
            {}, { deterministic = true }
        )
        equal(greedyPick.id, "convo.trader.social_exchange.haggle_firm", "materialistic actor autonomously picks haggle_firm")

        -- 3. Non-reentrant ConvoDSL streaming (prevents Kahlua2 stack overflow when Catalog.Get calls EnsurePoolLoaded)
        do
            local Loader = ConvoDSL.Loader
            local savedList = _G.listFilesInModDirectory
            local savedReader = _G.getModFileReader
            local savedMods = _G.getActivatedMods
            local savedTargets = {}
            for k, v in pairs(Loader._targets) do savedTargets[k] = v end

            local files = {}
            local fileNames = {}
            files["pool_00_base.convo"] = table.concat({
                "language EN",
                "namespace test",
                "dialogue semantic.test.stream",
                '  say [default] as base_line:',
                '    "Base stream line."',
            }, "\n")
            fileNames[#fileNames + 1] = "pool_00_base.convo"
            for i = 1, 20 do
                local name = string.format("pool_%02d_ext.convo", i)
                fileNames[#fileNames + 1] = name
                files[name] = table.concat({
                    "language EN",
                    "namespace test",
                    "extend semantic.test.stream",
                    string.format("  say [topic=t%d] as ext_%d:", i, i),
                    string.format('    "Extended line %d."', i),
                }, "\n")
            end

            local pools = {}
            local stepDepth = 0
            local maxDepth = 0
            local origApply = Loader.ApplyScripts
            Loader.ApplyScripts = function(...)
                stepDepth = stepDepth + 1
                if stepDepth > maxDepth then maxDepth = stepDepth end
                local a, b, c, d, e = origApply(...)
                stepDepth = stepDepth - 1
                return a, b, c, d, e
            end

            -- Deliberately omit GetRaw and POOLS to verify the Loader._inStep guard
            -- even against a custom Catalog whose Get() calls EnsurePoolLoaded().
            local reentrantCatalog = {
                Get = function(id)
                    if pools[id] == nil and Loader.PendingCount() > 0 then
                        Loader.EnsurePoolLoaded(id)
                    end
                    return pools[id]
                end,
                Register = function(id, def)
                    pools[id] = { id = id, variants = {} }
                    for i = 1, #(def.variants or {}) do
                        pools[id].variants[i] = def.variants[i]
                    end
                    return true
                end,
                Extend = function(id, def)
                    local p = pools[id]
                    if not p then return false end
                    for i = 1, #(def.variants or {}) do
                        p.variants[#p.variants + 1] = def.variants[i]
                    end
                    return true
                end,
            }

            _G.getActivatedMods = function() return { "TestStreamMod" } end
            _G.listFilesInModDirectory = function(modID, relDir)
                if modID == "TestStreamMod" and relDir == "media/translation/EN/ConvoBlocks/social" then
                    return fileNames
                end
                return {}
            end
            _G.getModFileReader = function(modID, relPath)
                if modID ~= "TestStreamMod" then return nil end
                local base = string.match(relPath, "([^/]+)$")
                local content = files[base]
                if not content then return nil end
                local lines = {}
                for line in string.gmatch(content .. "\n", "(.-)\n") do
                    lines[#lines + 1] = line
                end
                local idx = 0
                return {
                    readLine = function()
                        idx = idx + 1
                        return lines[idx]
                    end,
                    close = function() end,
                }
            end

            Loader.BindTargets({ Catalog = reentrantCatalog })
            local diag = Loader.LoadLanguage("EN", { deferStream = true })
            equal(diag.pendingFiles, 21, "deferred streaming queues all 21 Tier 1 files")
            equal(Loader.StepStream(3, 0), 3, "incremental StepStream processes bounded batch of 3")
            equal(Loader.PendingCount(), 18, "18 files remain queued after first tick")
            Loader.FlushStream()

            Loader.ApplyScripts = origApply
            _G.listFilesInModDirectory = savedList
            _G.getModFileReader = savedReader
            _G.getActivatedMods = savedMods
            Loader.BindTargets(savedTargets)

            equal(maxDepth, 1, "ApplyScripts must never re-enter recursively (O(1) stack depth)")
            equal(Loader.PendingCount(), 0, "all queued stream files drained")
            equal(#(diag.errors or {}), 0, "zero loader errors during streaming")
            truthy(pools["semantic.test.stream"] ~= nil, "base + extended stream pool registered")
            equal(#pools["semantic.test.stream"].variants, 21, "all 21 variants merged without drops")
        end

        print("psychopatz_convo_dsl_and_spatial_smoke: ok")
    end)

    T.test("generated_semantic_assets", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        local lexicon = require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/Catalog"
        assert(type(lexicon) == "table", "generated Core lexicon must load")
        assert(type(lexicon.aliasesByConcept) == "table",
            "generated Core lexicon must expose aliasesByConcept")
        assert(type(lexicon.verbFormsBySurface) == "table",
            "generated Core lexicon must expose verbFormsBySurface")
        assert(type(lexicon.aliasesByConcept.FETCH) == "table",
            "generated Core lexicon must retain FETCH aliases")
        assert(type(lexicon.verbFormsBySurface["following"]) == "table",
            "generated Core lexicon must retain reviewed morphology")

        local modules = {
            "PsychopatzCore/ConvoEngine/Patterns/Common/GreetingWhatsUp",
            "PsychopatzCore/ConvoEngine/Patterns/Common/Identity",
            "PsychopatzCore/ConvoEngine/Patterns/Common/WeatherNeeds",
            "PsychopatzCore/ConvoEngine/Patterns/Common/WellbeingActivity",
        }

        for _, module in ipairs(modules) do
            local patterns = require(module)
            assert(type(patterns) == "table" and #patterns > 0,
                "generated Core parser pattern module must load: " .. module)
            for _, pattern in ipairs(patterns) do
                assert(type(pattern.id) == "string" and pattern.id ~= "",
                    "generated Core parser pattern requires an ID")
                assert(type(pattern.match) == "table",
                    "generated Core parser pattern requires match rules")
            end
        end

        print("psychopatz_generated_semantic_assets_smoke: ok")
    end)

    T.test("semantic_autocomplete", function()
        -- Schema-driven, confidence-scored predictive text & autocorrect smoke test.
        package.path = "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;./Contents/mods/PsychopatzCore/common/media/lua/shared/?/init.lua;" .. package.path

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error(tostring(msg or "assertEqual") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "assertTruthy") .. ": expected truthy", 2)
            end
        end

        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Registry = Semantics.Registry
        local Autocomplete = Semantics.Autocomplete

        Registry.Reset()
        Autocomplete.ResetCache()

        Registry.RegisterConcept({ id = "THANK", aliases = { "thanks", "thank you" } })
        Registry.RegisterConcept({ id = "FOLLOW", aliases = { "follow", "come" } })
        Registry.RegisterConcept({ id = "GIVE", aliases = { "give", "offer" } })
        Registry.RegisterConcept({ id = "ITEM", aliases = { "bandage", "water" } })
        Registry.RegisterPattern({
            id = "test.nice_to_see_you",
            match = { { kind = "literal", value = "nice" }, { kind = "literal", value = "to" }, { kind = "literal", value = "see" }, { kind = "literal", value = "you" } },
            emit = { intent = "GREET", speechAct = "GREET" },
            confidence = 0.98,
        })
        Registry.RegisterPattern({
            id = "test.nice_to_meet_you",
            match = { { kind = "literal", value = "nice" }, { kind = "literal", value = "to" }, { kind = "literal", value = "meet" }, { kind = "literal", value = "you" } },
            emit = { intent = "GREET", speechAct = "GREET" },
            confidence = 0.98,
        })
        Registry.RegisterPattern({
            id = "test.follow_me",
            match = { { kind = "literal", value = "follow" }, { kind = "literal", value = "me" } },
            emit = { intent = "REQUEST", speechAct = "REQUEST", action = "FOLLOW" },
            confidence = 0.96,
        })
        Registry.RegisterPattern({
            id = "test.give_item",
            match = { { kind = "concept", id = "GIVE" }, { kind = "any_phrase", capture = "item", minTokens = 1, maxTokens = 3 } },
            emit = { intent = "OFFER", speechAct = "OFFER", action = "GIVE", object = "$capture.item" },
            confidence = 0.94,
        })

        local inventory = { "Bandage", "Canned Beans", "Water Bottle", "Crowbar" }
        local participants = {
            { id = "npc_jordan", fullName = "Jordan Bennett", name = "Jordan Bennett", firstName = "Jordan" },
        }

        -- 1) Empty input -> no chips
        assertEqual(#Autocomplete.Suggest(""), 0, "empty input returns no suggestions")

        -- 2) Schema-driven inventory suggestions (discovered from test.give_item's capture="item")
        local invPrefix = Autocomplete.Suggest("give ban", { inventoryItems = inventory })
        assertTruthy(#invPrefix >= 1, "give ban suggests Bandage")
        assertEqual(invPrefix[1].kind, "inventory", "give ban kind is inventory")
        assertEqual(invPrefix[1].label, "Bandage", "give ban label is Bandage")
        assertEqual(invPrefix[1].replacement, "give bandage", "give ban replacement")
        assertTruthy(invPrefix[1].confidence >= 0.80, "give bandage carries real parser confidence")
        assertEqual(invPrefix[1].action, "GIVE", "give bandage exposes parsed action GIVE")

        local invBare = Autocomplete.Suggest("give ", { inventoryItems = inventory, limit = 3 })
        assertEqual(#invBare, 3, "give <space> suggests top 3 inventory items from schema")
        assertEqual(invBare[1].kind, "inventory", "bare give suggests inventory items")

        local invTypo = Autocomplete.Suggest("give wtaer", { inventoryItems = inventory })
        local hasWaterBottle = false
        for i = 1, #invTypo do
            if invTypo[i].label == "Water Bottle" and invTypo[i].kind == "inventory" then
                hasWaterBottle = true
            end
        end
        assertTruthy(hasWaterBottle,
            "give wtaer typo suggests Water Bottle via Damerau-Levenshtein")

        -- 3) Dynamic zero-hardcoding schema discovery: register brand-new addon patterns at runtime!
        Registry.RegisterPattern({
            id = "addon.barter_item",
            match = { { kind = "literal", value = "barter" }, { kind = "any_phrase", capture = "item", minTokens = 1, maxTokens = 3 } },
            emit = { intent = "REQUEST", speechAct = "REQUEST", action = "TRADE", object = "$capture.item" },
            confidence = 0.95,
        })
        Registry.RegisterPattern({
            id = "addon.escort_actor",
            match = { { kind = "literal", value = "escort" }, { kind = "any_phrase", capture = "actor", minTokens = 1, maxTokens = 2 } },
            emit = { intent = "REQUEST", speechAct = "REQUEST", action = "ESCORT", target = "$capture.actor" },
            confidence = 0.95,
        })
        local barterHit = Autocomplete.Suggest("barter ban", { inventoryItems = inventory })
        assertTruthy(#barterHit >= 1 and barterHit[1].label == "Bandage",
            "brand-new 'barter <item>' schema automatically triggers inventory autocomplete")
        assertEqual(barterHit[1].action, "TRADE", "barter bandage carries real parser action TRADE")
        assertTruthy(barterHit[1].confidence >= 0.80, "barter bandage carries real parser confidence")

        local escortHit = Autocomplete.Suggest("escort ", { groupParticipants = participants })
        assertTruthy(#escortHit >= 1 and escortHit[1].label == "Jordan",
            "brand-new 'escort <actor>' schema automatically triggers participant autocomplete")
        assertEqual(escortHit[1].action, "ESCORT", "escort Jordan carries real parser action ESCORT")

        -- 4) Participant name completion on trailing vocative
        local partHit = Autocomplete.Suggest("nice to see you jor", { groupParticipants = participants })
        assertTruthy(#partHit >= 1, "trailing participant prefix suggests Jordan")
        assertEqual(partHit[1].kind, "participant", "participant kind")
        assertEqual(partHit[1].label, "Jordan", "participant label Jordan")
        assertEqual(partHit[1].intent, "GREET", "nice to see you Jordan scores as GREET via real parser")
        assertTruthy(partHit[1].confidence >= 0.90, "nice to see you Jordan has HIGH real confidence")

        -- 5) Phrase prefix completion ranked by real parser confidence
        local phraseHits = Autocomplete.Suggest("nice to ", {})
        assertTruthy(#phraseHits >= 2, "nice to <space> suggests both nice to meet/see you")
        assertEqual(phraseHits[1].intent, "GREET", "phrase completion carries real GREET intent")
        assertTruthy(phraseHits[1].confidence >= 0.95, "phrase completion carries real >=0.95 confidence")

        -- 6) Word typo autocorrect (adjacent swap = 1 edit)
        local typoHit = Autocomplete.Suggest("follwo", {})
        assertTruthy(#typoHit >= 1 and typoHit[1].kind == "autocorrect", "follwo triggers autocorrect")
        assertEqual(typoHit[1].label, "follow", "follwo autocorrects to follow")

        local thanksTypo = Autocomplete.Suggest("thnaks", {})
        assertTruthy(#thanksTypo >= 1 and thanksTypo[1].label == "thanks", "thnaks autocorrects to thanks")

        -- 7) Active semantic beat spoken utterances (actual spoken content, not button labels)
        local activeBeat = { "I'm Patrick", "Call me Alex Reed", "I'd rather not say." }
        local beatPrefix = Autocomplete.Suggest("im pat", { activeSuggestions = activeBeat })
        assertTruthy(#beatPrefix >= 1, "im pat matches active spoken suggestion I'm Patrick")
        assertEqual(beatPrefix[1].kind, "suggestion", "active suggestion kind is suggestion")
        assertEqual(beatPrefix[1].label, "I'm Patrick", "displays spoken utterance, not button label")
        assertEqual(beatPrefix[1].replacement, "I'm Patrick", "replaces with spoken utterance")

        local beatTypo = Autocomplete.Suggest("i'm patrk", { activeSuggestions = activeBeat })
        assertTruthy(#beatTypo >= 1 and beatTypo[1].label == "I'm Patrick",
            "fuzzy typo matches active spoken utterance I'm Patrick")

        print("psychopatz_semantic_autocomplete_smoke: OK")
    end)

    T.test("semantic_compositional_nlp", function()
        -- Compositional NLP smoke test: ClausePreParser (GROUP / INDIVIDUAL / GROUP_EXCEPT
        -- + modal stripping) and VerbFrameParser (spatial preposition + NP role binding).
        package.path = "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;./Contents/mods/PsychopatzCore/common/media/lua/shared/?/init.lua;" .. package.path

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error(tostring(msg or "assertEqual") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "assertTruthy") .. ": expected truthy", 2)
            end
        end

        local Registry = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
        local VerbFrame = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser"

        Registry.Reset()
        Registry.RegisterConcept("WAIT", { synonyms = { "wait", "stay", "hold", "remain" } })
        Registry.RegisterConcept("FOLLOW", { synonyms = { "follow", "come" } })
        Registry.RegisterPattern("test.wait_at", {
            match = {
                { kind = "concept", id = "WAIT" },
                { kind = "literal", value = "at" },
                { kind = "literal", value = "the", optional = true },
                { kind = "any_phrase", capture = "target", minTokens = 1, maxTokens = 4 },
            },
            output = { intent = "REQUEST", speechAct = "REQUEST", action = "WAIT_AT", target = "$capture.target" },
            confidence = 0.94,
            priority = 130,
        })

        local participants = {
            { id = "npc_meghan", name = "Meghan patz", firstName = "Meghan" },
            { id = "npc_rory", name = "Rory patz", firstName = "Rory" },
            { id = "npc_wilfredo", name = "Wilfredo patz", firstName = "Wilfredo" },
        }

        -- 1) Exact user screenshot sentence: "you all should stay at garbage"
        local ir1 = Parser.Parse("you all should stay at garbage", { groupParticipants = participants })
        assertEqual(ir1.intent, "REQUEST", "ir1 intent")
        assertEqual(ir1.action, "WAIT_AT", "ir1 action")
        assertEqual(ir1.target, "garbage", "ir1 target")
        assertEqual(ir1.extensions.audienceScope.scope, "GROUP", "ir1 GROUP scope")
        assertEqual(ir1.extensions.groupBroadcast, true, "ir1 groupBroadcast")
        assertEqual(ir1.extensions.modality, "suggestion", "ir1 suggestion modality")

        -- 2) Verb-frame fallback with non-"at" preposition + trailing softener:
        local ir2 = Parser.Parse("you all should stay by the garbage for a bit", { groupParticipants = participants })
        assertEqual(ir2.action, "WAIT_AT", "ir2 verb_frame WAIT_AT")
        assertEqual(ir2.target, "garbage", "ir2 verb_frame cleaned target")
        assertEqual(ir2.extensions.audienceScope.scope, "GROUP", "ir2 GROUP scope")

        -- 3) Individual named addressing with polite modal + 2-word preposition:
        local ir3 = Parser.Parse("Meghan, could you wait next to the campfire please", { groupParticipants = participants })
        assertEqual(ir3.action, "WAIT_AT", "ir3 WAIT_AT")
        assertEqual(ir3.target, "campfire", "ir3 target campfire")
        assertEqual(ir3.extensions.audienceScope.scope, "INDIVIDUAL", "ir3 INDIVIDUAL scope")
        assertEqual(#ir3.extensions.audienceScope.targetIDs, 1, "ir3 1 target")
        assertEqual(ir3.extensions.audienceScope.targetIDs[1], "npc_meghan", "ir3 targets Meghan")
        assertEqual(ir3.extensions.modality, "polite", "ir3 polite modality")

        -- 4) Multi-individual subset addressing ("Meghan and Rory, ..."):
        local ir4 = Parser.Parse("Meghan and Rory, hold near the door", { groupParticipants = participants })
        assertEqual(ir4.action, "WAIT_AT", "ir4 WAIT_AT")
        assertEqual(ir4.target, "door", "ir4 target door")
        assertEqual(ir4.extensions.audienceScope.scope, "INDIVIDUAL", "ir4 INDIVIDUAL subset scope")
        assertEqual(#ir4.extensions.audienceScope.targetIDs, 2, "ir4 2 targets")
        assertEqual(ir4.extensions.audienceScope.targetIDs[1], "npc_meghan", "ir4 target 1 Meghan")
        assertEqual(ir4.extensions.audienceScope.targetIDs[2], "npc_rory", "ir4 target 2 Rory")

        -- 5) Group exclusion addressing ("everyone except Meghan follow me"):
        local ir5 = Parser.Parse("everyone except Meghan follow me", { groupParticipants = participants })
        assertEqual(ir5.action, "FOLLOW", "ir5 FOLLOW")
        assertEqual(ir5.extensions.audienceScope.scope, "GROUP_EXCEPT", "ir5 GROUP_EXCEPT scope")
        assertEqual(#ir5.extensions.audienceScope.excludeIDs, 1, "ir5 1 excluded")
        assertEqual(ir5.extensions.audienceScope.excludeIDs[1], "npc_meghan", "ir5 excludes Meghan")

        -- 6) Extensible VerbFrame registration:
        assertTruthy(VerbFrame.RegisterVerbFrame("PATROL", {
            verbs = { "patrol", "sweep" },
            intent = "REQUEST",
            speechAct = "REQUEST",
            bareAction = "PATROL",
            spatialAction = "PATROL_AT",
            confidence = 0.85,
        }), "custom verb frame registers cleanly")
        local ir6 = Parser.Parse("could you patrol around the perimeter", { groupParticipants = participants })
        assertEqual(ir6.action, "PATROL_AT", "ir6 custom verb frame PATROL_AT")
        assertEqual(ir6.target, "perimeter", "ir6 target perimeter")

        -- 7) Negation & prohibition inversions:
        local ir7 = Parser.Parse("don't follow me", { groupParticipants = participants })
        assertEqual(ir7.action, "STAY", "ir7 don't follow me -> STAY")
        assertEqual(ir7.polarity, "negative", "ir7 negative polarity")
        assertEqual(ir7.extensions.negated, true, "ir7 extensions.negated")

        local ir8 = Parser.Parse("Meghan, stop shooting", { groupParticipants = participants })
        assertEqual(ir8.action, "HOLD_FIRE", "ir8 stop shooting -> HOLD_FIRE")
        assertEqual(ir8.polarity, "negative", "ir8 negative polarity")
        assertEqual(ir8.extensions.audienceScope.scope, "INDIVIDUAL", "ir8 targets Meghan")
        assertEqual(ir8.extensions.audienceScope.targetIDs[1], "npc_meghan", "ir8 targetID Meghan")

        local ir9 = Parser.Parse("you all don't sit down", { groupParticipants = participants })
        assertEqual(ir9.action, "STAND", "ir9 don't sit down -> STAND")
        assertEqual(ir9.extensions.audienceScope.scope, "GROUP", "ir9 GROUP scope")

        -- 8) Transitive & ditransitive verb frames:
        local ir10 = Parser.Parse("give Meghan a bandage", { groupParticipants = participants })
        assertEqual(ir10.action, "GIVE", "ir10 GIVE")
        assertEqual(ir10.recipient, "npc_meghan", "ir10 ditransitive recipient Meghan")
        assertEqual(ir10.object, "bandage", "ir10 object bandage")

        local ir11 = Parser.Parse("put the canned beans in the fridge", { groupParticipants = participants })
        assertEqual(ir11.action, "STORE", "ir11 STORE")
        assertEqual(ir11.object, "canned beans", "ir11 object canned beans")
        assertEqual(ir11.destination, "fridge", "ir11 destination fridge")

        local ir12 = Parser.Parse("could you grab some water from the sink", { groupParticipants = participants })
        assertEqual(ir12.action, "FETCH", "ir12 FETCH")
        assertEqual(ir12.object, "water", "ir12 object water")
        assertEqual(ir12.source, "sink", "ir12 source sink")

        local ir13 = Parser.Parse("Meghan, bandage Rory", { groupParticipants = participants })
        assertEqual(ir13.action, "HEAL", "ir13 HEAL")
        assertEqual(ir13.target, "rory", "ir13 target rory")
        assertEqual(ir13.extensions.audienceScope.targetIDs[1], "npc_meghan", "ir13 speaker target Meghan")

        -- 9) Trailing vocatives (with & without commas) and grammatical-object safety:
        local ClausePreParser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClausePreParser"
        local jordanParticipants = {
            { id = "npc_jordan", fullName = "Jordan Bennett", name = "Jordan Bennett", firstName = "Jordan" },
        }
        Registry.RegisterPattern({
            id = "test.nice_to_see_you",
            match = {
                { kind = "literal", value = "nice" },
                { kind = "literal", value = "to" },
                { kind = "literal", value = "see" },
                { kind = "literal", value = "you" },
            },
            emit = { intent = "GREET", speechAct = "GREET" },
            confidence = 0.98,
            priority = 120,
        })
        local ir14 = Parser.Parse("nice to see you jordan", { groupParticipants = jordanParticipants })
        assertEqual(ir14.intent, "GREET", "ir14 unpunctuated trailing vocative GREET")
        assertEqual(ir14.speechAct, "GREET", "ir14 speechAct GREET")
        assertEqual(ir14.extensions.audienceScope.scope, "INDIVIDUAL", "ir14 INDIVIDUAL scope")
        assertEqual(ir14.extensions.audienceScope.targetIDs[1], "npc_jordan", "ir14 targets Jordan")

        local ir15 = Parser.Parse("nice to see you, Jordan!", { groupParticipants = jordanParticipants })
        assertEqual(ir15.intent, "GREET", "ir15 comma trailing vocative GREET")
        assertEqual(ir15.extensions.audienceScope.targetIDs[1], "npc_jordan", "ir15 targets Jordan")

        local ir16 = Parser.Parse("nice to see you jordan bennett", { groupParticipants = jordanParticipants })
        assertEqual(ir16.intent, "GREET", "ir16 full-name trailing vocative GREET")
        assertEqual(ir16.extensions.audienceScope.targetIDs[1], "npc_jordan", "ir16 targets Jordan Bennett")

        local ir17 = Parser.Parse("wait at the campfire jordan please", { groupParticipants = jordanParticipants })
        assertEqual(ir17.action, "WAIT_AT", "ir17 trailing softener + trailing vocative WAIT_AT")
        assertEqual(ir17.target, "campfire", "ir17 target campfire")
        assertEqual(ir17.extensions.audienceScope.targetIDs[1], "npc_jordan", "ir17 targets Jordan")

        -- Negative guards: trailing participant name as grammatical object/predicate must NOT be stripped.
        local guardSentences = {
            "where is jordan",
            "my name is jordan",
            "call me jordan",
            "tell me about jordan",
            "give it to jordan",
            "bandage jordan",
        }
        for _, sentence in ipairs(guardSentences) do
            local frame = ClausePreParser.Analyze(sentence, jordanParticipants)
            assertEqual(frame.audienceScope.scope, "DEFAULT", "guard keeps DEFAULT scope for: " .. sentence)
            assertEqual(string.lower(frame.coreText), sentence, "guard preserves object name for: " .. sentence)
        end

        -- 10) ActorConversationService propagates 1-on-1 actor identity as participant for vocative stripping:
        local ActorService = require "PsychopatzCore/Conversation/PsychopatzActorConversationService"
        local service = ActorService.New({
            actor = {
                actorId = "npc_jordan",
                identity = {
                    fullName = "Jordan Bennett",
                    name = "Jordan Bennett",
                    forename = "Jordan",
                },
            },
        })
        local preview = service:Preview("nice to see you jordan", { npcID = "npc_jordan" }, {})
        assertEqual(preview.ir.intent, "GREET", "1-on-1 ActorService preview recognizes trailing vocative GREET")
        assertEqual(preview.ir.extensions.audienceScope.targetIDs[1], "npc_jordan", "1-on-1 preview targets Jordan")

        -- 11) Generic casual vocatives + object-safety guards:
        local ir18 = Parser.Parse("nice to see you buddy", {})
        assertEqual(ir18.intent, "GREET", "ir18 generic vocative 'buddy' stripped -> GREET")
        local ir19 = Parser.Parse("wait at the campfire pal", {})
        assertEqual(ir19.action, "WAIT_AT", "ir19 generic vocative 'pal' stripped -> WAIT_AT")
        assertEqual(ir19.target, "campfire", "ir19 target campfire")
        for _, guarded in ipairs({ "he is my friend", "help a buddy", "where is the boss" }) do
            local frame = ClausePreParser.Analyze(guarded, {})
            assertEqual(string.lower(frame.coreText), guarded, "generic vocative guard preserves: " .. guarded)
        end

        -- 12) Contraction & chat shorthand normalization:
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
        assertEqual(Normalizer.Normalize("it's nice to see you").normalizedText, "it is nice to see you", "it's expands to it is")
        assertEqual(Normalizer.Normalize("sup").normalizedText, "what is up", "sup expands to what is up")
        assertEqual(Normalizer.Normalize("cya").normalizedText, "see you", "cya expands to see you")
        assertEqual(Normalizer.Normalize("gm").normalizedText, "good morning", "gm expands to good morning")

        -- 13) Reciprocal elliptical follow-ups ("you too", "same here", "likewise"):
        local irRecipGreet = Parser.Parse("same here", { context = { lastBranch = "GREET_ACKNOWLEDGED", currentTopic = "greeting" } })
        assertEqual(irRecipGreet.intent, "GREET", "same here after greeting -> GREET")
        local irRecipBye = Parser.Parse("you too", { context = { lastBranch = "FAREWELL_ACKNOWLEDGED", currentTopic = "farewell" } })
        assertEqual(irRecipBye.intent, "FAREWELL", "you too after farewell -> FAREWELL")
        local irRecipThanks = Parser.Parse("likewise", { context = { lastBranch = "COMPLIMENT_RECEIVED" } })
        assertEqual(irRecipThanks.intent, "THANK", "likewise after compliment -> THANK")

        -- 14) Mid-clause negation cues ("no need to ...", "you don't have to ...", "i'm not ..."):
        local irMidNeg1 = Parser.Parse("no need to follow me", { groupParticipants = participants })
        assertEqual(irMidNeg1.action, "STAY", "no need to follow me -> inverted STAY")
        assertEqual(irMidNeg1.polarity, "negative", "no need to follow me -> negative polarity")
        local irMidNeg2 = Parser.Parse("you don't have to follow me", { groupParticipants = participants })
        assertEqual(irMidNeg2.action, "STAY", "you don't have to follow me -> inverted STAY")
        local midCopula = ClausePreParser.Analyze("i'm not hungry", {})
        assertEqual(midCopula.negated, true, "mid-clause copula negation sets negated=true")
        assertEqual(midCopula.polarity, "negative", "mid-clause copula negation sets polarity=negative")

        -- 15) Obligation-aware bare identity answer ("Psycho" when NPC just asked player's name):
        local pendingIdCtx = { pendingIdentityExchange = { kind = "PLAYER_NAME" } }
        local irBareName = Parser.Parse("Psycho", { context = pendingIdCtx })
        assertEqual(irBareName.intent, "INFORM", "bare name with pendingIdentityExchange -> INFORM")
        assertEqual(irBareName.subject, "IDENTITY", "bare name subject -> IDENTITY")
        assertEqual(irBareName.socialContext.identityClaim, true, "bare name marks identityClaim=true")
        assertEqual(irBareName.slots.identityClaim.name, "Psycho", "bare name captures claimed name")

        local irBareNoPending = Parser.Parse("Psycho", { context = {} })
        assertEqual(irBareNoPending.intent, nil, "bare name WITHOUT pendingIdentityExchange does not false-trigger")
        local irBareQuestion = Parser.Parse("who?", { context = pendingIdCtx })
        assertEqual(irBareQuestion.socialContext and irBareQuestion.socialContext.identityClaim, nil,
            "question during pendingIdentityExchange is not treated as bare name")

        -- 16) O(1) exact-phrase index & fast-path check:
        local patObj = Registry.Patterns["test.nice_to_see_you"]
        assertEqual(patObj._exactPhrase, "nice to see you", "pure-literal pattern precomputes _exactPhrase")

        print("psychopatz_semantic_compositional_nlp_smoke: OK")
    end)

    T.test("semantic_dialogue_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Predicate = require
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPredicate"
        local Offers = require "PsychopatzCore/ConvoEngine/Offer"
        local TextBinding = require
            "PsychopatzCore/ConvoEngine/TextBinding"
        local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
        local State = require
            "PsychopatzCore/ConvoEngine/DialogueState"

        local context = {
            speaker = {id = "npc:alice", traits = {"brave", "kind"}},
            addressee = {id = "player:one", traits = {"patient"}},
            relationship = {speakerToAddressee = {approval = 30}},
            target = {kind = "door"},
        }
        local predicate = {
            all = {
                {path = "speaker.traits", op = "contains", value = "brave"},
                {path = "speaker.traits", op = "contains_all", values = {"brave", "kind"}},
                {path = "relationship.speakerToAddressee.approval", op = "gte", value = 30},
                {path = "target.kind", op = "eq", value = "door"},
            },
        }
        local result = Predicate.Evaluate(predicate, context)
        truthy(result.allowed, "actor-neutral predicate evaluation")

        local swapped = Predicate.Evaluate(predicate, {
            speaker = {id = "player:one", traits = {"brave", "kind"}},
            addressee = {id = "npc:alice"},
            relationship = {speakerToAddressee = {approval = 30}},
            target = {kind = "door"},
        })
        truthy(swapped.allowed, "actor-swapped predicate evaluation")

        local offer, offerReason = Offers.Normalize({
            id = "ask.direction",
            labelKey = "convo.social.location.ask.offer.label",
            labelFallback = "Ask for directions",
            utteranceKey = "convo.social.location.ask.offer.utterance",
            utteranceFallback = "Which way?",
            frame = {intent = "QUESTION", subject = "LOCATION_DIRECTION"},
            consumers = {"participant", "player", "npc"},
            constraints = {path = "speaker.traits", op = "contains", value = "brave"},
        })
        truthy(offer, offerReason)
        equal(offer.consumers[3], "npc", "participant-neutral offer consumers")

        TextBinding.ClearResolvers()
        local registered = TextBinding.RegisterResolver("spatial.direction", function(value)
            return value == "north" and "north" or "unknown"
        end)
        truthy(registered, "typed text resolver registration")
        local rendered, renderReason = TextBinding.Render(
            "Hello, {addressee.name}. {direction} of here.",
            {
                addressee = {name = "One"},
                target = {position = "north"},
            },
            {direction = {resolver = "spatial.direction", from = "target.position"}}
        )
        truthy(rendered, renderReason)
        equal(rendered, "Hello, One. north of here.", "actor-neutral text binding")
        local privateText = TextBinding.Render("{speaker.private}", context)
        equal(privateText, nil, "private text binding rejected")

        local rejected = Predicate.Evaluate({
            path = "speaker.privateMemory",
            op = "exists",
        }, context)
        equal(rejected.allowed, false, "private predicate is fail-closed")
        equal(rejected.status, "private", "private predicate status")

        local ir = IR.New({
            kind = "dialogue",
            speaker = {id = "npc:alice"},
            addressee = {id = "player:one"},
            target = {type = "entity", id = "door:front"},
            participants = {
                {role = "speaker", id = "npc:alice"},
                {role = "addressee", id = "player:one"},
            },
            slotDefinitions = {
                {name = "person", type = "entity.person", required = true},
            },
            referenceDefinitions = {
                {name = "door", type = "entity.location", required = true},
            },
        })
        local valid, reason = IR.Validate(ir)
        truthy(valid, reason)
        equal(ir.speaker.id, ir.actor.id, "speaker actor alias")
        equal(ir.addressee.id, ir.recipient.id, "addressee recipient alias")
        truthy(IR.IsPublicContextPath("slot.person.name"), "typed slot path")
        equal(IR.IsPublicContextPath("speaker.privateMemory"), false,
            "private context path rejected")

        local state = State.New({
            speaker = context.speaker,
            addressee = context.addressee,
            target = context.target,
            relationship = context.relationship,
            slots = {person = {id = "player:one"}},
            references = {door = {id = "door:front"}},
        })
        local projected = state:ToContext()
        equal(projected.speaker.id, "npc:alice", "state speaker projection")
        equal(projected.addressee.id, "player:one", "state addressee projection")
        equal(projected.slot.person.id, "player:one", "typed slot projection")
        equal(projected.reference.door.id, "door:front", "typed reference projection")

        print("psychopatz_semantic_dialogue_contract_smoke: PASS")
    end)

    T.test("semantic_dialogue_flow", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Flow = require "PsychopatzCore/ConvoEngine/DialogueFlow"
        local PackRegistry = Semantics.PackRegistry

        PackRegistry.Reset()

        -- 1. Test Flow.Compare
        equal(Flow.Compare(10, ">=", 5), true, "10 >= 5")
        equal(Flow.Compare(3, ">=", 5), false, "3 >= 5 is false")
        equal(Flow.Compare("guard", "==", "guard"), true, "strings equal")
        equal(Flow.Compare("trader", "~=", "guard"), true, "strings not equal")

        -- 2. Test Flow.EvaluateGate
        local context = {
            capabilities = { ["core.conversation"] = true, ["DT.trade"] = true },
            traderRole = "merchant",
            actor = {
                relationship = {
                    approval = 35,
                    respect = 20,
                    familiarity = 15,
                },
            },
        }

        -- Passes
        equal(Flow.EvaluateGate({ field = "traderRole", op = "==", value = "merchant" }, context), true, "role gate passes")
        equal(Flow.EvaluateGate({ field = "relationship.approval", op = ">=", value = 30 }, context), true, "approval gate passes")
        equal(Flow.EvaluateGate({ capabilityRequired = "DT.trade" }, context), true, "capability gate passes")

        -- Fails
        equal(Flow.EvaluateGate({ field = "relationship.approval", op = ">=", value = 50 }, context), false, "high approval gate fails")
        equal(Flow.EvaluateGate({ capabilityRequired = "projecthoomans.follow" }, context), false, "missing capability fails")

        -- 3. Register Pack with Dialogue Blocks
        local pack, packReason = Semantics.RegisterPack({
            id = "pack.test.story",
            ownerModID = "DynamicTrading",
            dialogueBlocks = {
                ["block_opening_friendly"] = {
                    category = "greeting",
                    priority = 200,
                    weight = 100,
                    gates = {
                        { field = "relationship.approval", op = ">=", value = 25 },
                    },
                    entryNode = "node_welcome_friend",
                    nodes = {
                        node_welcome_friend = {
                            text = "Welcome back, my good friend! What can I do for you?",
                            choices = {
                                {
                                    id = "choice_trade",
                                    text = "Let us trade goods.",
                                    capabilityRequired = "DT.trade",
                                    outcomes = {
                                        { id = "outcome_trade", responseKey = "response.trade.open" },
                                    },
                                },
                                {
                                    id = "choice_story",
                                    text = "Any news from the road?",
                                    gates = {
                                        { field = "relationship.familiarity", op = ">=", value = 10 },
                                    },
                                    outcomes = {
                                        { id = "outcome_story_1", weight = 50, responseKey = "story.muldraugh" },
                                        { id = "outcome_story_2", weight = 50, responseKey = "story.west_point" },
                                    },
                                },
                                {
                                    id = "choice_forbidden",
                                    text = "Follow me.",
                                    capabilityRequired = "projecthoomans.follow",
                                },
                            },
                        },
                    },
                },
                ["block_opening_stranger"] = {
                    category = "greeting",
                    priority = 100,
                    weight = 100,
                    gates = {},
                    entryNode = "node_welcome_stranger",
                    nodes = {
                        node_welcome_stranger = {
                            text = "State your business, stranger.",
                        },
                    },
                },
            },
        })
        truthy(pack, packReason)

        -- 4. Select Dialogue Block with high approval context
        local selectedBlock = Semantics.SelectDialogueBlock("greeting", context, "seed123")
        truthy(selectedBlock, "block selected")
        equal(selectedBlock.id, "block_opening_friendly", "friendly block selected over stranger due to priority 200")
        equal(selectedBlock.entryNode, "node_welcome_friend", "entry node matches")

        -- 5. Test Choice Filtering
        local entryNode = selectedBlock.nodes[selectedBlock.entryNode]
        local filteredChoices = Flow.FilterChoices(entryNode.choices, context)
        -- In context:
        -- choice_trade has capability DT.trade (present) -> PASS
        -- choice_story has familiarity >= 10 (15 >= 10) -> PASS
        -- choice_forbidden has capability projecthoomans.follow (absent) -> DROPPED
        equal(#filteredChoices, 2, "2 choices eligible")
        equal(filteredChoices[1].id, "choice_trade", "trade choice present")
        equal(filteredChoices[2].id, "choice_story", "story choice present")

        -- 6. Test Outcome Resolution
        local storyOutcome = Flow.ResolveOutcome(filteredChoices[2], context, 42)
        truthy(storyOutcome, "story outcome resolved")
        truthy(storyOutcome.responseKey == "story.muldraugh" or storyOutcome.responseKey == "story.west_point",
            "valid weighted outcome selected")

        -- 7. Context with stranger (approval = 0)
        local strangerContext = {
            capabilities = { ["core.conversation"] = true },
            actor = {
                relationship = {
                    approval = 0,
                    respect = 0,
                    familiarity = 0,
                },
            },
        }
        local strangerBlock = Semantics.SelectDialogueBlock("greeting", strangerContext, "seed456")
        equal(strangerBlock.id, "block_opening_stranger", "stranger block selected when approval < 25")

        print("psychopatz_semantic_dialogue_flow_smoke: PASS")
    end)

    T.test("semantic_dialogue_turn", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local dialogueTurn = require "PsychopatzCore/ConvoEngine/DialogueTurn"
        local registry = semantics.Registry
        registry.Reset()

        assert(registry.RegisterPattern({
            id = "answer",
            match = { { kind = "literal", value = "answer" } },
            emit = { intent = "INFORM", speechAct = "INFORM" },
        }))
        assert(registry.RegisterPattern({
            id = "question",
            match = { { kind = "literal", value = "question" } },
            emit = { intent = "QUESTION", speechAct = "QUESTION" },
        }))

        local function parseCandidates(value, options)
            return semantics.Parser.ParseCandidates(value, options)
        end

        local turn, reason = dialogueTurn.Parse(
            "answer, question?",
            parseCandidates,
            { enableFuzzy = false, maxCandidates = 4 }
        )
        assert(reason == "compound", "recognized clauses should form a compound turn")
        assert(turn.compound == true, "compound marker")
        assert(#turn.parts == 2, "compound part count")
        assert(turn.parts[1].text == "answer", "first clause boundary")
        assert(turn.parts[2].text == "question", "second clause boundary")
        assert(turn.parts[1].candidates.selected.patternID == "answer",
            "first clause uses the existing candidate parser")
        assert(turn.parts[2].candidates.selected.patternID == "question",
            "second clause uses the existing candidate parser")

        local fallback, fallbackReason = dialogueTurn.Parse(
            "answer, unknown",
            parseCandidates,
            { enableFuzzy = false, maxCandidates = 4 }
        )
        assert(fallbackReason == "single_clause",
            "unrecognized clauses must preserve ordinary parsing")
        assert(fallback.compound ~= true, "unsafe split must not become compound")

        -- Sentence-period and conjunction compound splits:
        local periodTurn, periodReason = dialogueTurn.Parse(
            "answer. question",
            parseCandidates,
            { enableFuzzy = false, maxCandidates = 4 }
        )
        assert(periodReason == "compound", "period-separated clauses should form a compound turn")
        assert(#periodTurn.parts == 2, "period compound part count")
        assert(periodTurn.parts[1].text == "answer", "period first clause")
        assert(periodTurn.parts[2].text == "question", "period second clause")

        local conjTurn, conjReason = dialogueTurn.Parse(
            "answer and question",
            parseCandidates,
            { enableFuzzy = false, maxCandidates = 4 }
        )
        assert(conjReason == "compound", "conjunction-separated clauses should form a compound turn")
        assert(#conjTurn.parts == 2, "conjunction compound part count")
        assert(conjTurn.parts[1].text == "answer", "conjunction first clause")
        assert(conjTurn.parts[2].text == "question", "conjunction second clause")

        print("psychopatz semantic dialogue turn: ok")
    end)

    T.test("semantic_harness_execution", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local SemanticExecution = require "worker/SemanticExecution"

        local execution, reason = SemanticExecution.new({
            providerID = "DTAbstract",
            materializationMode = "abstract",
            capabilities = { "semantic.conversation" },
            context = { provider = "fixture" },
            callbacks = {
                buildContext = function(context)
                    return { provider = context.provider }
                end,
                submitText = function(_, text)
                    return { accepted = true, text = text }
                end,
                previewText = function(_, text)
                    return { preview = text }
                end,
                submitFrame = function(_, frame)
                    return { frame = frame }
                end,
                snapshot = function(context)
                    return { provider = context.provider }
                end,
            },
        })
        assert(execution ~= nil and reason == nil,
            "semantic execution contract did not construct")
        local description = execution:describe()
        assert(description.schema == "semantic.harness_execution.v1"
            and description.materializationMode == "abstract",
            "semantic execution description lost provider mode")
        assert(description.callbacks.submitText == true
            and description.callbacks.interaction == false,
            "semantic execution callback availability is incorrect")
        assert(execution:buildContext().provider == "fixture",
            "semantic execution context callback failed")
        assert(execution:submitText("hello").text == "hello",
            "semantic execution text callback failed")
        assert(execution:previewText("draft").preview == "draft",
            "semantic execution preview callback failed")
        assert(execution:submitFrame({ id = "choice-1" }).frame.id == "choice-1",
            "semantic execution frame callback failed")
        assert(execution:snapshot().provider == "fixture",
            "semantic execution snapshot callback failed")
        local missing, missingReason = execution:interaction("apply", {})
        assert(missing == nil and missingReason == "callback_unavailable:interaction",
            "semantic execution missing callback did not fail closed")

        local invalid, invalidReason = SemanticExecution.new({
            providerID = "ProjectHoomans",
            materializationMode = "invalid",
        })
        assert(invalid == nil and invalidReason == "invalid_materialization_mode",
            "semantic execution accepted an invalid provider mode")

        print("psychopatz semantic harness execution: ok")
    end)

    T.test("semantic_harness_kernel", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local RuntimeState = require "worker/RuntimeState"
        local Values = require "worker/Values"

        local runtime = RuntimeState.new()
        assert(type(runtime.extensions) == "table", "runtime extension bucket missing")
        runtime.extensions.provider = { mode = "abstract" }
        assert(runtime.extensions.provider.mode == "abstract",
            "provider extension state was not preserved")

        runtime.transcript = { 1, 2, 3 }
        runtime.queued = { 1, 2 }
        runtime.trace = { 1, 2 }
        runtime.transport = { 1, 2 }
        runtime.translationLookups = { 1, 2 }
        runtime.now = 9000
        runtime.turn = 9
        RuntimeState.resetContainers(runtime)
        assert(#runtime.transcript == 0, "runtime transcript was not reset")
        assert(runtime.now == 1000 and runtime.turn == 0,
            "runtime clock was not reset")

        local source = { nested = { value = 3 } }
        local bounded = Values.copy(source)
        bounded.nested.value = 4
        assert(source.nested.value == 3, "bounded copy aliased source state")
        assert(Values.number("4", 0) == 4, "number normalization failed")
        assert(Values.safeString(nil, "fallback") == "fallback",
            "safe string fallback failed")

        print("psychopatz semantic harness kernel: ok")
    end)

    T.test("semantic_harness_protocol", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local Protocol = require "Protocol"

        local function assertEqual(actual, expected, message)
            assert(actual == expected,
                message .. ": expected " .. tostring(expected)
                .. ", got " .. tostring(actual))
        end

        assertEqual(Protocol.VERSION, 1, "protocol version")
        assertEqual(Protocol.MAX_MESSAGE_BYTES, 1024 * 1024,
            "protocol message bound")

        local encoded = Protocol.encode({
            greeting = "Mara",
            nested = { true, 4 },
            explicitNull = Protocol.NULL,
        })
        assert(string.find(encoded, '"explicitNull":null', 1, true),
            "protocol should encode explicit null")

        local decoded = Protocol.decode(encoded)
        assertEqual(decoded.greeting, "Mara", "protocol string round trip")
        assertEqual(decoded.nested[1], true, "protocol boolean round trip")
        assertEqual(decoded.nested[2], 4, "protocol number round trip")
        assertEqual(decoded.explicitNull, nil,
            "protocol decode should retain legacy nil null behavior")

        local request, reason = Protocol.readRequest(
            '{"protocolVersion":1,"id":"request-1","command":"PING"}'
        )
        assert(request and reason == nil, "valid protocol request should decode")
        assertEqual(request.id, "request-1", "request id")

        local invalid, invalidReason = Protocol.readRequest(
            '{"protocolVersion":2,"id":"request-1","command":"PING"}'
        )
        assertEqual(invalid, nil, "invalid protocol version should reject")
        assertEqual(invalidReason, "unsupported_protocol_version",
            "invalid protocol version reason")

        print("psychopatz semantic harness protocol: ok")
    end)

    T.test("semantic_harness_router", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local Router = require "worker/Router"

        local annotated = 0
        local handlers = {
            {
                handle = function(_, command)
                    if command ~= "FIRST" then return false end
                    return false
                end,
            },
            {
                handle = function(_, command, payload)
                    if command ~= "SECOND" then return false end
                    return {
                        ok = true,
                        payload = payload,
                        transport = { { command = "Fact" } },
                    }, nil, true
                end,
            },
        }

        local evidence = {
            annotate = function(response)
                annotated = annotated + 1
                response.transport[1].annotated = true
            end,
        }

        local result, failure, shouldQuit = Router.dispatch(
            handlers,
            {},
            { command = "SECOND", payload = { value = 7 } },
            evidence
        )
        assert(result.ok == true and result.payload.value == 7,
            "router did not return the matching handler result")
        assert(shouldQuit == true and failure == nil,
            "router did not preserve handler control results")
        assert(annotated == 1 and result.transport[1].annotated == true,
            "router did not annotate transport through the supplied seam")

        local unknown, reason = Router.dispatch(handlers, {}, {
            command = "MISSING",
        }, evidence)
        assert(unknown == nil and reason == "unknown_command:MISSING",
            "router unknown-command failure is not canonical")

        print("psychopatz semantic harness router: ok")
    end)

    T.test("semantic_harness_session_envelope", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local Values = require "worker/Values"
        local SessionEnvelope = require "worker/SessionEnvelope"

        local runtime = {
            sourceSnapshot = { npc = { npcID = "npc-1" } },
            sourceMetadata = {
                sourceKind = "FIXTURE",
                sourceID = "fixture:session-envelope",
            },
            sourceProvenance = { schema = "semantic.provenance.v1" },
            sourceWorkingBaseline = { npc = { npcID = "npc-1" } },
            scenario = { npc = { npcID = "npc-1", activeBehavior = "idle" } },
            sourceProviderPayloads = {
                ProjectHoomans = { rawRegistries = { count = 1 } },
                DTAbstract = { mode = "abstract" },
            },
            extensions = { ProjectHoomans = { materialization = "physical" } },
            workingWorldRevision = 3,
            workingResetCount = 1,
        }

        local envelope = SessionEnvelope.project(runtime, Values)
        assert(envelope.schema == SessionEnvelope.SCHEMA,
            "session envelope schema missing")
        assert(envelope.source.metadata.sourceID == "fixture:session-envelope",
            "session envelope lost source metadata")
        assert(envelope.working.revision == 3 and envelope.working.resetCount == 1,
            "session envelope lost working revision state")
        assert(envelope.providerPayloads.ProjectHoomans.rawRegistries.count == 1,
            "session envelope lost namespaced provider payload")
        assert(envelope.extensions.ProjectHoomans.materialization == "physical",
            "session envelope lost opaque provider extension")

        local compact = SessionEnvelope.compact(envelope)
        assert(compact.source.data == nil and compact.providerPayloads == nil,
            "session envelope compact projection retained raw provider data")
        assert(compact.working.baseline == nil,
            "session envelope compact projection retained baseline")

        print("psychopatz semantic harness session envelope: ok")
    end)

    T.test("semantic_harness_transport", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local Evidence = require "worker/TransportEvidence"

        assert(Evidence.configure({ factCommand = "CoreFact" }),
            "fact command configuration failed")
        local dispatches, facts = Evidence.partition({
            { command = "CoreFact", id = 1 },
            { command = "UnknownCommand", id = 2 },
        })
        assert(#facts == 1 and facts[1].id == 1,
            "configured fact command was not partitioned")
        assert(#dispatches == 1 and dispatches[1].id == 2,
            "unknown command was not retained as dispatch evidence")

        assert(Evidence.configure({
            isFactCommand = function(command, event)
                return command == "CallbackFact" and event.kind == "fact"
            end,
        }), "fact classifier configuration failed")
        dispatches, facts = Evidence.partition({
            { command = "CallbackFact", kind = "fact" },
            { command = "CallbackFact", kind = "dispatch" },
        })
        assert(#facts == 1 and #dispatches == 1,
            "provider fact classifier was not applied")

        print("psychopatz semantic harness transport: ok")
    end)

    T.test("semantic_harness_worker_loop", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local WorkerLoop = require "worker/WorkerLoop"

        local emitted = {}
        local requests = { "PING", "QUIT" }
        local index = 0
        local Protocol = {
            emit = function(value, requestID)
                emitted[#emitted + 1] = { value = value, id = requestID }
            end,
            fail = function(requestID, reason)
                emitted[#emitted + 1] = {
                    value = { ok = false, error = reason },
                    id = requestID,
                }
            end,
            readRequest = function(line)
                if line == "PING" then
                    return { id = "one", command = "PING" }
                end
                if line == "QUIT" then
                    return { id = "two", command = "QUIT" }
                end
                return nil, "bad_request"
            end,
        }

        local function lineIterator()
            return function()
                index = index + 1
                return requests[index]
            end
        end

        WorkerLoop.run(
            Protocol,
            function(request)
                if request.command == "PING" then
                    return { ok = true, type = "pong" }
                end
                return { ok = true, type = "closed" }, nil, true
            end,
            {
                hello = function()
                    return { ok = true, type = "hello" }
                end,
                lineIterator = lineIterator,
            }
        )

        assert(#emitted == 3, "worker loop emitted the wrong response count")
        assert(emitted[1].id == "__hello__"
            and emitted[2].id == "one"
            and emitted[3].id == "two",
            "worker loop did not preserve handshake/request correlation")
        assert(emitted[2].value.type == "pong"
            and emitted[3].value.type == "closed",
            "worker loop did not preserve dispatch results")

        print("psychopatz semantic harness worker loop: ok")
    end)

    T.test("semantic_harness_working_world", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = "tools/semantic_harness/lua/?.lua;" .. ROOT .. "?.lua;"
            .. package.path

        local Values = require "worker/Values"
        local WorkingWorld = require "worker/WorkingWorld"

        local runtime = {
            sourceSnapshot = {
                npc = { needs = { hunger = 0.2 } },
                world = { weather = "clear" },
            },
            sourceMetadata = { sourceKind = "SAVE" },
            scenario = {
                npc = { needs = { hunger = 0.8 } },
                world = { weather = "clear" },
            },
        }

        local patches = WorkingWorld.patches(runtime, Values)
        assert(#patches == 1, "working-world patch projection should be bounded")
        assert(patches[1].path == "npc.needs.hunger",
            "working-world patch path is not deterministic")
        assert(patches[1].source == "HARNESS_MUTATION",
            "working-world patch source is not canonical")
        assert(patches[1].baseSource == "SAVE",
            "working-world patch lost source provenance")

        runtime.workingWorldRevision = 4
        WorkingWorld.beginSourceImport(runtime)
        assert(runtime.captureWorkingBaseline == true,
            "source import did not request baseline capture")
        assert(runtime.workingResetCount == 0,
            "source import did not reset reset count")
        assert(runtime.workingWorldRevision == 5,
            "source import revision transition is incorrect")

        WorkingWorld.beginReset(runtime)
        assert(runtime.workingWorldRevision == 6,
            "reset revision transition is incorrect")
        runtime.scenario = { npc = { npcID = "npc-1" } }
        assert(WorkingWorld.captureBaseline(runtime, Values) == true,
            "working-world baseline was not captured")
        assert(runtime.sourceWorkingBaseline.npc.npcID == "npc-1",
            "working-world baseline contains the wrong effective state")
        assert(WorkingWorld.captureBaseline(runtime, Values) == false,
            "working-world baseline recaptured unexpectedly")
        assert(WorkingWorld.incrementResetCount(runtime) == 1,
            "working-world reset count did not increment")

        print("psychopatz semantic harness working world: ok")
    end)

    T.test("semantic_pattern_matcher", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local matcher = require
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher"

        local function assertEqual(actual, expected, message)
            assert(actual == expected,
                message .. ": expected " .. tostring(expected)
                .. ", got " .. tostring(actual))
        end

        local function literal(text, startToken, endToken)
            return {
                kind = "literal",
                text = text,
                value = text,
                startToken = startToken,
                endToken = endToken,
            }
        end

        local symbols = {
            {
                kind = "concept",
                id = "person",
                text = "bob",
                value = "bob",
                startToken = 1,
                endToken = 1,
            },
            literal("medical", 2, 2),
            literal("supplies", 3, 3),
        }

        local result = matcher.Match({
            match = {
                { kind = "concept", id = "person", capture = "subject" },
                {
                    kind = "any_phrase",
                    minTokens = 2,
                    maxTokens = 3,
                    capture = "target",
                },
            },
        }, symbols, { truncated = false })

        assert(result, "concept plus phrase pattern should match")
        assertEqual(result.consumed, 3, "match consumption")
        assertEqual(result.fullCoverage, true, "match coverage")
        assertEqual(result.captures.subject.id, "person", "concept capture")
        assertEqual(result.captures.target.text, "medical supplies", "phrase capture")
        assertEqual(result.captures.target.tokens[2], "supplies", "phrase tokens")

        local emitted = matcher.ResolveEmit({
            actor = "$capture.subject.id",
            target = "$capture.target.text",
            nested = { value = "$capture.subject.value" },
        }, result.captures)
        assertEqual(emitted.actor, "person", "emit concept reference")
        assertEqual(emitted.target, "medical supplies", "emit phrase reference")
        assertEqual(emitted.nested.value, "bob", "emit nested reference")

        local optional = matcher.Match({
            match = {
                { kind = "literal", value = "medical" },
                { kind = "literal", value = "optional", optional = true },
            },
        }, { literal("medical", 1, 1) }, { truncated = false })
        assert(optional, "optional rule should match when absent")
        assertEqual(optional.skipped, 1, "optional rule skip count")

        local semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local registry = semantics.Registry
        registry.Reset()
        assert(registry.RegisterConcept({ id = "person", aliases = { "bob" } }))
        assert(registry.RegisterPattern({
            id = "inspect",
            match = {
                { kind = "concept", id = "person", capture = "subject" },
                {
                    kind = "any_phrase",
                    minTokens = 2,
                    maxTokens = 3,
                    capture = "target",
                },
            },
            emit = {
                intent = "inspect",
                actor = "$capture.subject.id",
                object = "$capture.target.text",
            },
        }))
        assert(registry.RegisterPattern({
            id = "inspect_alternative",
            confidence = 0.50,
            priority = 1,
            match = {
                { kind = "concept", id = "person", capture = "subject" },
                {
                    kind = "any_phrase",
                    minTokens = 2,
                    maxTokens = 3,
                    capture = "target",
                },
            },
            emit = {
                intent = "inspect_alternative",
            },
        }))
        local ir = semantics.Parse("bob medical supplies", { enableFuzzy = false })
        assertEqual(ir.intent, "inspect", "parser intent")
        assertEqual(ir.actor, "person", "parser actor")
        assertEqual(ir.object, "medical supplies", "parser phrase")
        assertEqual(ir.diagnostics.noMatch, false, "parser diagnostics")

        local candidates = semantics.Parser.ParseCandidates(
            "bob medical supplies",
            { enableFuzzy = false, maxCandidates = 4 }
        )
        assertEqual(candidates.kind, "semantic_parse_candidates",
            "candidate result kind")
        assertEqual(candidates.diagnostics.candidateCount, 2,
            "candidate count")
        assertEqual(#candidates.candidates, 2, "returned candidate count")
        assertEqual(candidates.selected.patternID, "inspect",
            "selected candidate preserves Parse winner")
        assertEqual(candidates.selected.exact, true, "exact candidate marker")
        assertEqual(candidates.selected.typedCaptures.subject.id, "person",
            "typed subject capture")
        assertEqual(candidates.selected.typedCaptures.target.kind, "phrase",
            "typed phrase capture")
        assertEqual(candidates.candidates[2].patternID, "inspect_alternative",
            "deterministic alternative ordering")
        assertEqual(ir.intent, candidates.selected.ir.intent,
            "Parse and candidate winner intent")
        assertEqual(ir.object, candidates.selected.ir.object,
            "Parse and candidate winner object")

        print("psychopatz semantic pattern matcher: ok")
    end)

    T.test("semantic_surface_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Registry = Semantic.Registry
        Registry.Reset()

        local function assertEqual(actual, expected, message)
            assert(actual == expected,
                message .. ": expected " .. tostring(expected)
                .. ", got " .. tostring(actual))
        end

        local function registerConcept(id, aliases, priority)
            assert(Registry.RegisterConcept({
                id = id,
                aliases = aliases,
                priority = priority or 1,
                owner = "test",
            }))
        end

        local function registerPattern(id, concept, intent, confidence, priority)
            assert(Registry.RegisterPattern({
                id = id,
                match = { { kind = "concept", id = concept } },
                emit = {
                    intent = intent,
                    speechAct = intent,
                    subject = "RECIPIENT",
                },
                confidence = confidence or 0.96,
                priority = priority or 10,
                owner = "test",
            }))
        end

        registerConcept("INSULT", {
            "fuck you",
            "you idiot",
            "you're useless",
        }, 4)
        registerConcept("HOSTILE", {
            "shut the fuck up",
            "go away",
        }, 3)
        registerConcept("THREAT", {
            "i'll kill you",
        }, 5)
        registerConcept("HELLO", { "hello" }, 1)
        registerConcept("THERE", { "there" }, 1)

        registerPattern("insult", "INSULT", "INSULT", 0.96, 20)
        registerPattern("hostile", "HOSTILE", "HOSTILE_REMARK", 0.96, 20)
        registerPattern("threat", "THREAT", "THREATEN", 0.97, 30)

        local cases = {
            { "fuckyou", "INSULT", "fuck you", "compact_alias" },
            { "fuckyouuuu", "INSULT", "fuck you", "compact_alias" },
            { "shutthefuckup", "HOSTILE_REMARK", "shut the fuck up", "compact_alias" },
            { "youidiot", "INSULT", "you idiot", "compact_alias" },
            { "youreuseless", "INSULT", "you're useless", "compact_alias" },
            { "illkillyou", "THREATEN", "i'll kill you", "compact_alias" },
        }

        -- Elongated tokens like "gooo away" are now collapsed directly by Normalizer.Normalize
        -- before surface recovery needs to run.
        local elongatedBundle = Semantic.Parser.ParseCandidates("gooo away", { enableFuzzy = true })
        assert(elongatedBundle.selected, "elongated input must match")
        assertEqual(elongatedBundle.selected.ir.intent, "HOSTILE_REMARK", "intent gooo away")
        assertEqual(elongatedBundle.selected.ir.normalizedText, "go away", "normalizer collapsed gooo away")

        for _, case in ipairs(cases) do
            local bundle = Semantic.Parser.ParseCandidates(case[1], {
                enableFuzzy = true,
            })
            assert(bundle.selected, "recovery candidate expected for " .. case[1])
            assertEqual(bundle.selected.ir.intent, case[2], "intent " .. case[1])
            assertEqual(bundle.selected.recovered, true, "recovered " .. case[1])
            assertEqual(
                bundle.selected.surfaceRecovery.recoveredNormalizedText,
                case[3],
                "recovered surface " .. case[1]
            )
            assertEqual(
                bundle.selected.surfaceRecovery.kind,
                case[4],
                "recovery kind " .. case[1]
            )
            assertEqual(
                bundle.selected.ir.normalizedText,
                Semantic.Normalizer.Normalize(case[1]).normalizedText,
                "IR preserves normalized input " .. case[1]
            )
            assert(
                bundle.selected.ir.provenance.surfaceRecovery ~= nil,
                "IR recovery provenance expected for " .. case[1]
            )
        end

        local exact = Semantic.Parser.ParseCandidates("fuck you", {
            enableFuzzy = true,
        })
        assertEqual(exact.selected.exact, true, "exact input remains exact")
        assertEqual(exact.selected.recovered, false, "exact input is not recovery")
        assert(
            exact.selected.confidence
                > Semantic.Parser.ParseCandidates("fuckyou", {}).selected.confidence,
            "recovered input carries a confidence cost"
        )

        local segmented = Semantic.SurfaceRecovery.Generate(
            Semantic.Normalizer.Normalize("hellothere"),
            {}
        )
        assertEqual(#segmented, 1, "unique single-token segmentation")
        assertEqual(
            segmented[1].recoveredNormalizedText,
            "hello there",
            "segmented surface"
        )
        assertEqual(segmented[1].kind, "segmentation", "segmentation kind")

        local benign = Semantic.Parser.ParseCandidates("shellow", {})
        assertEqual(benign.selected, nil, "benign unknown token remains unknown")

        print("psychopatz semantic surface recovery: ok")
    end)

    T.test("social_lifecycle_semantic_projection", function()
        package.path = "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }

        local nowMs = 1000
        getTimeInMillis = function()
            nowMs = nowMs + 1
            return nowMs
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        local SocialQuery = Actors.SocialQuery
        local Interaction = Actors.Interaction
        local GC = Actors.GC

        assert(SocialQuery ~= nil, "Actors.SocialQuery must be exported")
        SocialQuery.ResetDiagnostics()

        local registry = Actors.NewRegistry()
        Actors.DefaultRegistry = registry

        local worldHours = 250

        -- Speaking NPC Alice + 4 target lifecycle classes:
        --   1. liveTarget (LIVE)
        --   2. recentDeadTarget (RETIRED within 72h -> recentlyDead = true)
        --   3. historicalNamedTarget (RETIRED > 72h -> HISTORICAL_NAMED)
        --   4. purgedLabeledTarget (FORGOTTEN after GC -> LABEL_ONLY)
        --   5. purgedAnonTarget (FORGOTTEN after GC with no label -> ANONYMOUS)
        assert(registry:Create({
            actorId = "npc:live_target",
            identitySeed = "live-target",
            identity = { displayName = "Marcus Vale", role = "scout" },
        }))
        assert(registry:Create({
            actorId = "npc:recent_dead",
            identitySeed = "recent-dead",
            identity = { displayName = "Clara Reed", role = "medic" },
        }))
        assert(registry:Create({
            actorId = "npc:historical_named",
            identitySeed = "historical-named",
            identity = { displayName = "Victor Shaw", role = "trader" },
        }))
        assert(registry:Create({
            actorId = "npc:purged_labeled",
            identitySeed = "purged-labeled",
            identity = { displayName = "Helena Cross", role = "companion" },
        }))
        assert(registry:Create({
            actorId = "npc:purged_anon",
            identitySeed = "purged-anon",
            identity = { displayName = "Anonymous Drifter", role = "stranger" },
        }))

        local mems = {
            {
                id = "mem:live:1",
                aboutKey = "npc:live_target",
                eventType = "helped_in_combat",
                retentionClass = "LONG",
                refStrength = "WEAK",
                salience = 55,
                confidence = 0.9,
                sourceMode = "direct",
                createdAt = worldHours - 2,
            },
            {
                id = "mem:recent:1",
                aboutKey = "npc:recent_dead",
                eventType = "saved_from_incapacitation",
                retentionClass = "ANCHOR",
                refStrength = "STRONG",
                salience = 95,
                confidence = 1.0,
                sourceMode = "direct",
                createdAt = worldHours - 5,
            },
            {
                id = "mem:hist:1",
                aboutKey = "npc:historical_named",
                eventType = "betrayed_player",
                retentionClass = "ANCHOR",
                refStrength = "STRONG",
                salience = 90,
                confidence = 0.95,
                sourceMode = "witnessed",
                createdAt = worldHours - 140,
            },
            {
                id = "mem:label:1",
                aboutKey = "npc:purged_labeled",
                eventType = "shared_ration",
                retentionClass = "LONG",
                refStrength = "LABEL_ONLY",
                salience = 60,
                confidence = 0.85,
                sourceMode = "direct",
                degradedLabel = "former_companion",
                createdAt = worldHours - 200,
            },
            {
                id = "mem:anon:1",
                aboutKey = "npc:purged_anon",
                eventType = "saw_passing",
                retentionClass = "LONG",
                refStrength = "WEAK",
                salience = 30,
                confidence = 0.7,
                sourceMode = "hearsay",
                createdAt = worldHours - 200,
            },
        }
        for idx = 1, 10 do
            mems[#mems + 1] = {
                id = "mem:extra:" .. tostring(idx),
                aboutKey = "npc:live_target",
                eventType = "casual_chat",
                retentionClass = "SHORT",
                refStrength = "WEAK",
                salience = 20 + idx,
                confidence = 0.8,
                sourceMode = "direct",
                createdAt = worldHours - 1,
            }
        end

        local speaker = assert(registry:Create({
            actorId = "npc:speaker_alice",
            identitySeed = "speaker-alice",
            identity = { displayName = "Alice Vance", role = "guard" },
            social = Social.NewState({
                relationships = {
                    ["npc:live_target"] = {
                        target = "npc:live_target",
                        approval = 35,
                        respect = 20,
                        familiarity = 40,
                        revision = 3,
                    },
                    ["npc:recent_dead"] = {
                        target = "npc:recent_dead",
                        approval = 60,
                        respect = 50,
                        familiarity = 70,
                        revision = 2,
                    },
                    ["npc:historical_named"] = {
                        target = "npc:historical_named",
                        approval = -75,
                        respect = -40,
                        familiarity = 50,
                        revision = 4,
                    },
                    ["npc:purged_labeled"] = {
                        target = "npc:purged_labeled",
                        approval = 25,
                        respect = 15,
                        familiarity = 30,
                        historicalLabel = "former_companion",
                        revision = 1,
                    },
                    ["npc:purged_anon"] = {
                        target = "npc:purged_anon",
                        approval = 0,
                        respect = 0,
                        familiarity = 5,
                        revision = 1,
                    },
                },
                memoryBank = mems,
            }),
        }))

        -- Retire historicalNamed (120h ago -> not recentlyDead), recentDead (4h ago -> recentlyDead),
        -- purgedLabeled & purgedAnon (200h ago -> will be purged by GC)
        assert(registry:Retire("npc:historical_named", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 120,
            graceHours = 12,
            label = "Victor Shaw",
            role = "trader",
        }))
        assert(registry:Retire("npc:recent_dead", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 4,
            graceHours = 48,
            label = "Clara Reed",
            role = "medic",
        }))
        assert(registry:Retire("npc:purged_labeled", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 200,
            graceHours = 12,
            label = "Helena Cross",
            role = "companion",
        }))
        assert(registry:Retire("npc:purged_anon", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours - 200,
            graceHours = 12,
            label = "Anonymous Drifter",
            role = "stranger",
        }))

        -- Sweep GC: unpinned weak tombstones purge to FORGOTTEN, STRONG tombstones stay RETIRED
        local sweepResult = assert(GC.RunFull(registry, {
            authority = "server",
            now = worldHours,
        }))
        assert(sweepResult.completed == true)
        assert(registry:GetLifecycleState("npc:purged_labeled") == "FORGOTTEN")
        assert(registry:GetLifecycleState("npc:purged_anon") == "FORGOTTEN")
        assert(registry:GetLifecycleState("npc:recent_dead") == "RETIRED")
        assert(registry:GetLifecycleState("npc:historical_named") == "RETIRED")

        -- Verify ResolveAttitude bug fix on GetHotRelationshipSnapshot + zero GC during clicks
        local genBeforeClick = (registry.gcMeta and registry.gcMeta.generation) or 0

        local hotLive = assert(SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:live_target", { now = worldHours }
        ))
        assert(hotLive.targetIdentity.referenceMode == "LIVE_ENTITY")
        assert(hotLive.targetIdentity.displayName == "Marcus Vale")
        assert(hotLive.hotSnapshot.attitude == "fondness",
            "ResolveAttitude must read relationship.approval/respect rather than table")
        assert(hotLive.hotSnapshot.relationshipRevision == 3)
        assert(hotLive.hotSnapshot.socialRevision >= 0)
        assert(hotLive.revisions.lifecycleRevision == 1)

        local hotRecent = assert(SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:recent_dead", { now = worldHours }
        ))
        assert(hotRecent.targetIdentity.status == "RETIRED")
        assert(hotRecent.targetIdentity.referenceMode == "HISTORICAL_NAMED")
        assert(hotRecent.targetIdentity.recentlyDead == true)
        assert(hotRecent.targetIdentity.displayName == "Clara Reed")
        -- Zero internal tombstone leakage
        assert(hotRecent.targetIdentity.graceHours == nil)
        assert(hotRecent.targetIdentity.purgeEligibleAt == nil)
        assert(hotRecent.targetIdentity.aliases == nil)

        local hotHistorical = assert(SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:historical_named", { now = worldHours }
        ))
        assert(hotHistorical.targetIdentity.status == "RETIRED")
        assert(hotHistorical.targetIdentity.referenceMode == "HISTORICAL_NAMED")
        assert(hotHistorical.targetIdentity.recentlyDead == false)
        assert(hotHistorical.targetIdentity.displayName == "Victor Shaw")

        local hotLabeled = assert(SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:purged_labeled", {
                now = worldHours,
                degradedLabel = "former_companion",
            }
        ))
        assert(hotLabeled.targetIdentity.status == "FORGOTTEN")
        assert(hotLabeled.targetIdentity.referenceMode == "LABEL_ONLY")
        assert(hotLabeled.targetIdentity.displayName == nil)
        assert(hotLabeled.targetIdentity.degradedLabel == "former_companion")

        -- Also verify ExecutePlan surfaces GC-degraded LABEL_ONLY memory when aboutKey was stripped
        local degradedPlanRes = assert(SocialQuery.ExecutePlan(registry, "npc:speaker_alice", {
            eventTypes = { "shared_ration" },
            maxMemories = 4,
        }, { now = worldHours }))
        assert(#degradedPlanRes.memories == 1, "degraded LABEL_ONLY memory survives purge cleanly")
        assert(degradedPlanRes.memories[1].targetReference.status == "FORGOTTEN")
        assert(degradedPlanRes.memories[1].targetReference.referenceMode == "LABEL_ONLY")
        assert(degradedPlanRes.memories[1].targetReference.degradedLabel == "former_companion")
        assert(degradedPlanRes.memories[1].targetReference.displayName == nil)

        local hotAnon = assert(SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:purged_anon", { now = worldHours }
        ))
        assert(hotAnon.targetIdentity.status == "FORGOTTEN")
        assert(hotAnon.targetIdentity.referenceMode == "ANONYMOUS")
        assert(hotAnon.targetIdentity.displayName == nil)
        assert(hotAnon.targetIdentity.degradedLabel == "someone")

        -- Confirm ZERO GC ran during hot opens
        local genAfterClick = (registry.gcMeta and registry.gcMeta.generation) or 0
        assert(genAfterClick == genBeforeClick, "hot click must not trigger GC")
        assert(SocialQuery.GetDiagnostics().gcCallsDuringHotOpen == 0)

        -- Bounded SocialQuery.ExecutePlan (clamped to <= 8 even if 999 requested)
        local planRes = assert(SocialQuery.ExecutePlan(registry, "npc:speaker_alice", {
            targetRef = "npc:live_target",
            maxMemories = 999,
        }, { now = worldHours }))
        assert(#planRes.memories <= 8, "ExecutePlan must enforce maxMemories <= 8")
        assert(planRes.totalCandidateCount == 11)
        assert(planRes.memories[1].type == "helped_in_combat")
        assert(planRes.memories[1].graceHours == nil)

        -- Token validation: valid -> accept, mutated social/relationship -> reject, retired speaker -> reject
        assert(SocialQuery.ValidateDecisionToken(registry, hotLive.decisionToken) == true)

        local latestSpeaker = assert(registry:Get("npc:speaker_alice"))
        local updatedSocialState = assert(Social.NewState(latestSpeaker.social))
        assert(Social.MutateRelationship(
            updatedSocialState,
            "npc:live_target",
            function(rel) rel.approval = 45; return rel end,
            "server",
            nil
        ))
        assert(registry:Commit("npc:speaker_alice", { social = updatedSocialState }, latestSpeaker.revision))

        local staleOK, staleReason = SocialQuery.ValidateDecisionToken(registry, hotLive.decisionToken)
        assert(staleOK == false and staleReason == "social_revision_conflict")

        local skipSocialOK, relConflict = SocialQuery.ValidateDecisionToken(
            registry, hotLive.decisionToken, { allowSocialAdvance = true }
        )
        assert(skipSocialOK == false and relConflict == "relationship_revision_conflict")

        -- Interaction.AuthorizeConversation revision & lifecycle checks
        local entryLive = {
            actorID = "npc:live_target",
            revision = 1,
            lifecycleRevision = 1,
            capabilities = { talk = true },
        }
        local talkReq = assert(Interaction.BuildNearbyConversation(entryLive, "player:1", 2))
        local talkOK = assert(Interaction.AuthorizeConversation(talkReq, entryLive, {
            authority = "server",
            registry = registry,
        }))
        assert(talkOK == true)

        talkReq.lifecycleRevision = 99
        local staleReqOK, staleReqReason = Interaction.AuthorizeConversation(talkReq, entryLive, {
            authority = "server",
            registry = registry,
        })
        assert(staleReqOK == false and staleReqReason == "lifecycle_revision_conflict")

        -- Retire speaking actor -> hot open & token validation reject
        assert(registry:Retire("npc:speaker_alice", {
            authority = "server",
            reason = "death",
            retiredAt = worldHours,
        }))
        local deadOpen, deadErr = SocialQuery.OpenInteractionHotContext(
            registry, "npc:speaker_alice", "npc:live_target"
        )
        assert(deadOpen == nil and deadErr == "actor_retired")
        local retiredTokOK, retiredTokErr = SocialQuery.ValidateDecisionToken(registry, hotLive.decisionToken)
        assert(retiredTokOK == false and retiredTokErr == "actor_retired")

        -- Enriched GC.GetDiagnostics checks
        local diag = assert(GC.GetDiagnostics(registry, { now = worldHours }))
        assert(diag.memoryCountsByClass ~= nil and diag.memoryCountsByClass.total == 0)
        assert(diag.edgeCounts ~= nil and diag.edgeCounts.total == 0)
        assert(diag.interactionQuery ~= nil and diag.interactionQuery.hotOpenCount == 6)

        print("PASS psychopatz_social_lifecycle_semantic_projection_smoke")
    end)
end)

return T.finish("convo_engine_semantics.semantic_runtime")
