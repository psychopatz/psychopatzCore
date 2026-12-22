-- Consolidated PsychopatzCore domain test suite: convo_engine_semantics/semantic_foundation (3 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.semantic_foundation", function()
    T.test("semantic_foundation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}

        local Foundation = require
            "PsychopatzCore/ConvoEngine/Foundation"
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/Patterns")
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/UI/Dialogue")

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        truthy(Foundation.IsAvailable(), "Core semantic foundation unavailable")
        truthy(#(Foundation.Registry.PATTERNS or {}) > 0,
            "Core foundation did not load generated patterns")

        local unknown = Foundation.GetStaticSuggestions({
            nameKnown = false,
            nicknameKnown = false,
            surnameKnown = false,
            factionKnown = false,
        })
        local hasNickname = false
        local hasSurname = false
        local hasFaction = false
        for _, suggestion in ipairs(unknown) do
            hasNickname = hasNickname or suggestion.id == "question.identity_nickname"
            hasSurname = hasSurname or suggestion.id == "question.identity_surname"
            hasFaction = hasFaction or suggestion.id == "question.identity_faction"
        end
        truthy(hasNickname and hasSurname and hasFaction,
            "identity facet suggestions missing from Core foundation")

        local known = Foundation.GetStaticSuggestions({
            nameKnown = true,
            nicknameKnown = true,
            surnameKnown = true,
            factionKnown = true,
        })
        for _, suggestion in ipairs(known) do
            truthy(suggestion.subject ~= "IDENTITY"
                and suggestion.subject ~= "IDENTITY_NICKNAME"
                and suggestion.subject ~= "IDENTITY_SURNAME"
                and suggestion.subject ~= "IDENTITY_FACTION",
                "known identity facet remained available")
        end

        print("psychopatz_semantic_foundation_smoke: PASS")
    end)

    T.test("semantic_pack_lifecycle", function()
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
            if not value then error((label or "expected truthy") .. " got=" .. tostring(value)) end
        end

        local function falsy(value, label)
            if value then error((label or "expected falsy") .. " got=" .. tostring(value)) end
        end

        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local PackRegistry = Semantics.PackRegistry
        local Registry = Semantics.Registry
        local Parser = Semantics.Parser

        PackRegistry.Reset()
        Registry.Reset()

        -- 1. Define a modular semantic pack with capabilities required
        local testPackSpec = {
            id = "pack_combat_tactics",
            ownerModID = "ProjectHoomans",
            version = 1,
            capabilitiesRequired = { "tactical_orders" },
            concepts = {
                {
                    id = "concept.flank",
                    aliases = { "flank", "flanking maneuver" },
                    priority = 20,
                },
                {
                    id = "concept.suppress",
                    aliases = { "suppress", "covering fire" },
                    priority = 20,
                },
            },
            speechActs = {
                {
                    definition = { id = "act.tactical_order" },
                    metadata = { intent = "order" },
                },
            },
            patterns = {
                {
                    id = "pattern_order_flank",
                    priority = 50,
                    match = {
                        { concept = "concept.flank" },
                    },
                    emit = {
                        speechAct = "act.tactical_order",
                        intent = "flank_target",
                    },
                },
            },
            actionProviders = {
                {
                    id = "provider_tactical_commands",
                    capabilityRequired = "tactical_orders",
                    collect = function(context)
                        return {
                            { id = "action_flank", label = "Flank Left", order = 10 },
                        }
                    end,
                },
            },
            dialogueBlocks = {
                tactical_flank_response = {
                    category = "combat_order",
                    priority = 100,
                    gates = {
                        { field = "relationship.approval", op = ">=", value = 10 },
                    },
                    nodes = {
                        opening = {
                            textKey = "IGUI_Flank_Ack",
                            choices = {},
                        },
                    },
                },
            },
        }

        -- 2. Register pack
        local registeredPack, regErr = PackRegistry.RegisterPack(testPackSpec)
        truthy(registeredPack, regErr)
        equal(#registeredPack.registeredConcepts, 2, "Registered 2 concepts")
        equal(#registeredPack.registeredSpeechActs, 1, "Registered 1 speech act")
        equal(#registeredPack.registeredPatterns, 1, "Registered 1 pattern")
        equal(#registeredPack.registeredActionProviders, 1, "Registered 1 provider")
        equal(#registeredPack.registeredDialogueBlocks, 1, "Registered 1 dialogue block")

        -- 3. Verify presence in semantic registry
        truthy(Registry.GetConcept("concept.flank"), "Concept present")
        truthy(Registry.GetSpeechAct("act.tactical_order"), "Speech act present")
        truthy(Registry.Patterns["pattern_order_flank"], "Pattern present")

        -- 4. Verify parsing with required capability
        local parsedAllowed = Parser.Parse("flank", { capabilities = { tactical_orders = true } })
        truthy(parsedAllowed, "Parses with capability")
        equal(parsedAllowed.speechAct, "act.tactical_order", "Emits speech act")
        equal(parsedAllowed.intent, "flank_target", "Emits intent")

        -- 5. Verify capability gating: parser rejects if required capability is absent
        local parsedDenied = Parser.Parse("flank", { capabilities = { tactical_orders = false } })
        truthy(parsedDenied.confidence == 0, "Parser confidence is 0 without capability")
        truthy(parsedDenied.diagnostics.noMatch, "noMatch is true without capability")
        falsy(parsedDenied.speechAct, "Parser emits no speechAct without required capability")
        falsy(parsedDenied.intent, "Parser emits no intent without required capability")

        -- 6. Verify dialogue block capability gating
        local blockAllowed = PackRegistry.SelectDialogueBlock("combat_order", {
            capabilities = { tactical_orders = true },
            relationship = { approval = 20 },
        })
        truthy(blockAllowed, "Dialogue block selected when capability met")
        equal(blockAllowed.id, "tactical_flank_response")

        local blockDenied = PackRegistry.SelectDialogueBlock("combat_order", {
            capabilities = { tactical_orders = false },
            relationship = { approval = 20 },
        })
        falsy(blockDenied, "Dialogue block excluded when capability missing")

        -- 7. Verify action provider capability gating
        local actionsAllowed = PackRegistry.CollectActions({ capabilities = { tactical_orders = true } })
        equal(#actionsAllowed, 1, "Action collected when capability met")
        equal(actionsAllowed[1].id, "action_flank")

        local actionsDenied = PackRegistry.CollectActions({ capabilities = { tactical_orders = false } })
        equal(#actionsDenied, 0, "Action excluded when capability missing")

        -- 8. UNREGISTER PACK: complete residue-free lifecycle purge
        local unregOk, unregErr = PackRegistry.UnregisterPack("pack_combat_tactics")
        truthy(unregOk, unregErr)

        -- Verify complete purge from Registry
        falsy(Registry.GetConcept("concept.flank"), "Concept purged after unregister")
        falsy(Registry.GetConcept("concept.suppress"), "Concept 2 purged after unregister")
        falsy(Registry.GetSpeechAct("act.tactical_order"), "Speech act purged after unregister")
        falsy(Registry.Patterns["pattern_order_flank"], "Pattern purged after unregister")
        equal(#Registry.LookupAlias("flank"), 0, "Aliases purged after unregister")

        -- Verify complete purge from PackRegistry
        falsy(PackRegistry.GetPack("pack_combat_tactics"), "Pack purged")
        falsy(PackRegistry.GetDialogueBlock("tactical_flank_response"), "Dialogue block purged")
        falsy(PackRegistry.GetActionProvider("provider_tactical_commands"), "Provider purged")

        -- Verify parsing after unregister produces ZERO match (no residual parsing tokens)
        local parsedAfterUnregister = Parser.Parse("flank", { capabilities = { tactical_orders = true } })
        falsy(parsedAfterUnregister.speechAct, "No residual speechAct after unregister")
        truthy(parsedAfterUnregister.diagnostics.noMatch, "noMatch is true after unregister")
        falsy(parsedAfterUnregister.intent, "No intent emitted after unregister")

        -- Verify dialogue block selection returns nothing
        local blockAfterUnregister = PackRegistry.SelectDialogueBlock("combat_order", {
            capabilities = { tactical_orders = true },
            relationship = { approval = 20 },
        })
        falsy(blockAfterUnregister, "No dialogue block after unregister")

        -- 9. Re-registration works cleanly
        local reRegistered = PackRegistry.RegisterPack(testPackSpec)
        truthy(reRegistered, "Re-register succeeds")
        truthy(Registry.GetConcept("concept.flank"), "Concept restored on re-register")
        local parsedRestored = Parser.Parse("flank", { capabilities = { tactical_orders = true } })
        equal(parsedRestored.intent, "flank_target", "Parses again after re-register")

        print("psychopatz_semantic_pack_lifecycle_smoke: PASS")
    end)

    T.test("semantic_pack", function()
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
        local PackRegistry = Semantics.PackRegistry
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ConversationService = require "PsychopatzCore/Conversation/PsychopatzActorConversationService"

        PackRegistry.Reset()
        equal(PackRegistry.GetRevision(), 1, "reset bumped revision")

        -- 1. Register a synthetic DynamicTrading pack
        local dtPack, dtReason = Semantics.RegisterPack({
            id = "pack.DT.trader",
            ownerModID = "DynamicTrading",
            version = 1,
            capabilitiesRequired = { "DT.trade" },
            concepts = {
                {
                    id = "concept.trade.open",
                    aliases = { "trade", "barter", "open shop", "buy and sell" },
                    kind = "intent",
                },
            },
            speechActs = {
                {
                    definition = { id = "act.trade.request", intent = "trade" },
                    metadata = { priority = 80 },
                },
            },
            actionProviders = {
                {
                    id = "DT.trade_action",
                    capabilityRequired = "DT.trade",
                    sourceKind = "dynamic_trading",
                    order = 20,
                    collect = function(ctx)
                        return {
                            {
                                id = "dt_choice_trade",
                                topic = "trade",
                                capabilityRequired = "DT.trade",
                                textKey = "UI_DT_Trade",
                            },
                        }
                    end,
                },
                {
                    id = "dynamictrading.rumor_action",
                    capabilityRequired = "dynamictrading.commercial_info",
                    sourceKind = "dynamic_trading",
                    order = 40,
                    collect = function(ctx)
                        return {
                            {
                                id = "dt_choice_rumor",
                                topic = "rumor",
                                capabilityRequired = "dynamictrading.commercial_info",
                                textKey = "UI_DT_Rumor",
                            },
                        }
                    end,
                },
            },
        })
        truthy(dtPack, dtReason)

        -- 2. Register a synthetic ProjectHoomans pack
        local hoomansPack, hReason = Semantics.RegisterPack({
            id = "pack.projecthoomans.companion",
            ownerModID = "ProjectHoomans",
            version = 1,
            capabilitiesRequired = { "projecthoomans.companion" },
            actionProviders = {
                {
                    id = "projecthoomans.follow_action",
                    capabilityRequired = "projecthoomans.follow",
                    sourceKind = "project_hoomans",
                    order = 10,
                    collect = function(ctx)
                        return {
                            {
                                id = "ph_choice_follow",
                                topic = "companion_follow",
                                capabilityRequired = "projecthoomans.follow",
                                textKey = "UI_PH_Follow",
                            },
                        }
                    end,
                },
            },
        })
        truthy(hoomansPack, hReason)

        -- 3. Diagnostics
        local diag = PackRegistry.GetDiagnostics()
        equal(diag.packCount, 2, "2 packs registered")
        equal(diag.actionProviderCount, 3, "3 action providers registered")

        -- 4. Test capability-gating on CollectActions
        -- Scenario A: DT standalone session (only DT trade capability, NO Hoomans capabilities)
        local dtOnlyActions = Semantics.CollectActions({
            capabilities = {
                ["DT.trade"] = true,
            },
        })
        equal(#dtOnlyActions, 1, "only 1 action in DT-only session")
        equal(dtOnlyActions[1].id, "dt_choice_trade", "DT trade action present")
        -- Verify Hoomans action is completely absent, not merely disabled!
        for _, choice in ipairs(dtOnlyActions) do
            if choice.id == "ph_choice_follow" then
                error("Hoomans action leaked into DT-only session!")
            end
        end

        -- Scenario B: Hoomans-only session (companion capabilities, no DT trade)
        local hoomansOnlyActions = Semantics.CollectActions({
            capabilities = {
                ["projecthoomans.follow"] = true,
                ["projecthoomans.companion"] = true,
            },
        })
        equal(#hoomansOnlyActions, 1, "only 1 action in Hoomans-only session")
        equal(hoomansOnlyActions[1].id, "ph_choice_follow", "Hoomans follow action present")

        -- Scenario C: Combined session with both DT trade and Hoomans follow
        local combinedActions = Semantics.CollectActions({
            capabilities = {
                ["DT.trade"] = true,
                ["dynamictrading.commercial_info"] = true,
                ["projecthoomans.follow"] = true,
            },
        })
        equal(#combinedActions, 3, "all 3 actions present in combined session")
        -- Order check: ph_choice_follow (order 10) -> dt_choice_trade (order 20) -> dt_choice_rumor (order 40)
        equal(combinedActions[1].id, "ph_choice_follow", "first choice by order")
        equal(combinedActions[2].id, "dt_choice_trade", "second choice by order")
        equal(combinedActions[3].id, "dt_choice_rumor", "third choice by order")

        -- 5. Test Relationship-Aware Conversation Service integration
        local registry = Actors.NewRegistry()
        local testActor, createErr = registry:Create({
            actorId = "actor:dt:standalone",
            identitySeed = "seed-dt-pack-test",
            archetypeID = "trader.general",
            providerLease = { leaseID = "lease-dt-1", provider = "DTAbstract", owner = "DynamicTrading" },
        })
        truthy(testActor, createErr)

        -- Set up actor with relationship to player:test:bob
        local committed, commitErr = registry:Commit(testActor.actorId, {
            social = {
                relationships = {
                    ["player:test:bob"] = {
                        approval = 45,
                        respect = 20,
                        familiarity = 30,
                        extensions = {
                            ["DynamicTrading"] = { commercialTrust = "high" },
                        },
                    },
                },
            },
        })
        truthy(committed, commitErr)

        local freshActor = registry:Get(testActor.actorId)
        local service, servErr = ConversationService.New({
            actor = freshActor,
            decide = function(ir, state, context, options)
                -- Verify that relationship was projected into context!
                truthy(context, "context present")
                truthy(context.actor, "context.actor present")
                truthy(context.actor.relationship, "context.actor.relationship projected")
                equal(context.actor.relationship.approval, 45, "relationship approval projected")
                equal(context.actor.relationship.extensions.DynamicTrading.commercialTrust,
                    "high", "relationship DT extension projected")
                return {
                    accepted = true,
                    response = { text = "Welcome back, Bob!" },
                }
            end,
        })
        truthy(service, servErr)

        -- Submit utterance with playerKey and DT capability
        local result = service:Submit("Hello there", {
            playerKey = "player:test:bob",
                capabilities = { ["DT.trade"] = true },
        }, {
            collectActions = true,
        })
        truthy(result, "submit result truthy")
        equal(#result.responses, 1, "one response")
        equal(result.responses[1].text, "Welcome back, Bob!", "response text")
        truthy(result.actions, "actions collected in result")
        equal(#result.actions, 1, "exactly 1 action collected")
        equal(result.actions[1].id, "dt_choice_trade", "DT action in conversation result")

        -- 6. UnregisterPack cleanup
        local unreg, unregReason = Semantics.UnregisterPack("pack.DT.trader")
        truthy(unreg, unregReason)
        local afterUnreg = Semantics.CollectActions({
                capabilities = { ["DT.trade"] = true },
        })
        equal(#afterUnreg, 0, "actions removed when pack unregistered")

        print("psychopatz_semantic_pack_smoke: PASS")
    end)
end)

return T.finish("convo_engine_semantics.semantic_foundation")
