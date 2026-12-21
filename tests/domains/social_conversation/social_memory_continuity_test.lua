-- Consolidated PsychopatzCore domain test suite: social_conversation/social_memory_continuity (17 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_memory_continuity", function()
    T.test("actor_conversation_input", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_client")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(_, value, fallback)
                        return value.fallback or fallback or value.key
                    end,
                },
            },
        }

        local widget = {}
        package.preload[
            "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"
        ] = function()
            PsychopatzConversationMsgInput = {
                new = function(_, x, y, width, height, options)
                    widget = {
                        x = x,
                        y = y,
                        width = width,
                        height = height,
                        options = options,
                    }
                    return widget
                end,
            }
            return PsychopatzConversationMsgInput
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Input = require
            "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput"

        local serviceCalls = 0
        local resultHooks = 0
        local history = {}
        local queued = {}
        local choices = {
            { id = "trade", text = "Trade" },
        }

        local view = {
            spec = {
                actorConversation = {
                    createService = function()
                        serviceCalls = serviceCalls + 1
                        return {
                            Submit = function(_, value, context, options)
                                equal(value, "where are you heading", "utterance")
                                equal(context.traderID, "trader:input", "context")
                                equal(options.mode, "test", "options")
                                return {
                                    accepted = true,
                                    actorID = "actor:input",
                                    parts = {},
                                    responses = {
                                        { text = "Rosewood Outpost." },
                                    },
                                }
                            end,
                        }
                    end,
                    buildContext = function()
                        return { traderID = "trader:input" }
                    end,
                    buildOptions = function()
                        return { mode = "test" }
                    end,
                    onResult = function(_, value, result)
                        equal(value, "where are you heading", "result input")
                        truthy(result.accepted, "result hook result")
                        resultHooks = resultHooks + 1
                    end,
                },
            },
            session = {
                busy = false,
                currentNode = { choices = choices },
                append = function(_, speaker, value, metadata)
                    history[#history + 1] = {
                        speaker = speaker,
                        value = value,
                        metadata = metadata,
                    }
                    return history[#history]
                end,
                queueMessage = function(_, speaker, value, metadata)
                    queued[#queued + 1] = {
                        speaker = speaker,
                        value = value,
                        metadata = metadata,
                    }
                end,
            },
            isConversationInteractive = function()
                return true
            end,
        }

        local state = Input.GetState(view)
        truthy(state.visible, "input visible")
        truthy(state.enabled, "input enabled")

        local created = Input.CreatePart(
            { x = 4, y = 8, width = 320, height = 90 },
            { definition = { partID = "msgInput" } }
        )
        equal(created, widget, "input widget created")
        equal(widget.x, 4, "widget x")
        equal(widget.options.partID, "msgInput", "widget part id")
        equal(widget.options.maxInputLength, 4000, "bounded input length")

        local accepted, reason = Input.Submit(
            view, "where are you heading", created)
        truthy(accepted, reason)
        equal(serviceCalls, 1, "service created once")
        equal(resultHooks, 1, "result hook invoked")
        equal(#history, 1, "player input appended")
        equal(history[1].speaker, "player", "history speaker")
        equal(#queued, 1, "response queued")
        equal(queued[1].speaker, "npc", "response speaker")
        equal(queued[1].value.text, "Rosewood Outpost.", "response payload")
        equal(view.session.pendingChoices, choices, "choices restored")
        equal(view.session.actorConversationPending, nil, "pending flag cleared")

        view.session.actorConversationPending = true
        local blocked, blockedReason = Input.Submit(view, "hello", created)
        equal(blocked, false, "pending submission blocked")
        equal(blockedReason, "actor_conversation_pending", "pending reason")

        print("psychopatz_actor_conversation_input_smoke: PASS")
    end)

    T.test("actor_conversation_landing", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Landing = require
            "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        Semantics.PackRegistry.Reset()
        local registered, reason = Semantics.RegisterPack({
            id = "pack.core.landing.smoke",
            ownerModID = "Smoke",
            version = 1,
            actionProviders = {
                {
                    id = "smoke.trade_action",
                    sourceKind = "smoke",
                    capabilityRequired = "smoke.trade",
                    order = 20,
                    collect = function()
                        return {
                            {
                                id = "smoke.trade",
                                sourceKind = "smoke",
                                fallbackText = "Trade",
                                order = 20,
                            },
                        }
                    end,
                },
            },
            dialogueBlocks = {
                {
                    id = "smoke.greeting",
                    category = "greeting",
                    priority = 100,
                    gates = {},
                    entryNode = "opening",
                    nodes = {
                        opening = {
                            textKey = "UI_Smoke_Greeting",
                            fallback = "Welcome, traveler.",
                        },
                    },
                },
            },
        })
        truthy(registered, reason)

        local built = Landing.Build({
            context = {
                actorID = "actor:smoke",
                capabilities = { ["smoke.trade"] = true },
                strictCapabilities = true,
            },
            greetingFallback = "Fallback greeting",
            actionFilter = function(action)
                return action.sourceKind == "smoke"
            end,
            actionChoice = function(action)
                return { id = action.id, text = action.fallbackText .. " now" }
            end,
            choices = {
                { id = "goodbye", text = "Goodbye.", close = true },
            },
        })

        equal(built.start, "landing", "Core landing uses one stable entry node")
        equal(built.nodes.landing.npc.text,
            "Welcome, traveler.",
            "Core landing uses the selected semantic greeting fallback")
        equal(#built.actions, 1,
            "Core landing collects capability-authorized actions")
        local builtChoices = type(built.nodes.landing.choices) == "function"
            and built.nodes.landing.choices(nil, nil)
            or built.nodes.landing.choices
        equal(type(built.nodes.landing.choices), "function",
            "Core landing keeps choices dynamically evaluated")
        equal(builtChoices[1].id, "smoke.trade",
            "Core landing places provider actions in the native choice list")
        equal(builtChoices[1].next, "landing",
            "Core landing returns actions to the shared landing")
        equal(builtChoices[2].id, "goodbye",
            "Core landing preserves adopter-authored static choices")

        local noCapability = Landing.Build({
            context = { capabilities = {}, strictCapabilities = true },
            actionFilter = function() return true end,
        })
        equal(#noCapability.actions, 0,
            "Core landing does not expose unauthorized provider actions")
        truthy(noCapability.nodes.landing,
            "Core landing remains usable when optional actions are unavailable")

        print("psychopatz_actor_conversation_landing_smoke: PASS")
    end)

    T.test("actor_conversation_restore", function()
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

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorService = require
            "PsychopatzCore/Conversation/PsychopatzActorConversationService"
        local Router = require "PsychopatzCore/ConvoEngine/DialogueRouter"
        local State = require "PsychopatzCore/ConvoEngine/DialogueState"

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:c5:conversation-restore",
            identitySeed = "c5-conversation-seed",
        })
        truthy(actor, actorReason)

        local source = ActorService.New({
            actor = actor,
            router = Router.New({
                state = State.New({
                    pendingQuestion = { id = "question:home", topic = "residence" },
                    pendingRequest = { id = "request:water", topic = "water" },
                    recentSemanticEvents = {
                        { sequence = 1, topic = "residence", rawText = "where do you live" },
                        { sequence = 2, topic = "water", rawText = "can you help" },
                    },
                }),
            }),
            conversationID = "c5-restore-source",
        })
        local snapshot = source:Snapshot()
        local restored = ActorService.New({
            actor = actor,
            router = Router.New(),
            conversationID = "c5-restore-target",
        })
        local restoredSnapshot, restoreReason = restored:Restore(snapshot)
        truthy(restoredSnapshot, restoreReason)
        equal(restoredSnapshot.actorID, actor.actorId, "restore actor binding")
        equal(restoredSnapshot.conversationID, "c5-restore-source",
            "restore keeps bounded conversation identity")
        equal(restoredSnapshot.state.pendingQuestion.id, "question:home",
            "restore keeps pending question")
        equal(restoredSnapshot.state.pendingRequest.id, "request:water",
            "restore keeps pending request")
        equal(#restoredSnapshot.state.recentSemanticEvents, 2,
            "restore keeps bounded event history")

        local other = registry:Create({
            actorId = "npc:c5:conversation-other",
            identitySeed = "c5-other-seed",
        })
        local otherService = ActorService.New({ actor = other, router = Router.New() })
        local mismatched, mismatchReason = otherService:Restore(snapshot)
        equal(mismatched, nil, "restore cannot cross actor identity")
        equal(mismatchReason, "conversation_actor_mismatch",
            "restore actor mismatch reason")

        print("psychopatz_actor_conversation_restore_smoke: PASS")
    end)

    T.test("actor_conversation_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
        local Service = require
            "PsychopatzCore/Conversation/PsychopatzActorConversationService"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        Semantics.Registry.Reset()
        truthy(Semantics.Registry.RegisterPattern({
            id = "service.answer",
            match = { { kind = "literal", value = "answer" } },
            emit = { intent = "INFORM", speechAct = "INFORM", subject = "ANSWER" },
        }))
        truthy(Semantics.Registry.RegisterPattern({
            id = "service.question",
            match = { { kind = "literal", value = "question" } },
            emit = { intent = "QUESTION", speechAct = "QUESTION", subject = "TOPIC" },
        }))

        local actor = {
            actorId = "actor:conversation:one",
            identity = { displayName = "Offline Actor" },
            persona = { backstory = { selections = {
                hometown = { id = "hometown.rosewood", version = 1 },
            } } },
            social = { personality = { patience = 0.8 }, relationships = {} },
            knowledge = Knowledge.NewState({
                byPlayer = {
                    ["player:alice"] = {
                        facts = {
                            ["history.hometown"] = {
                                status = "confirmed",
                                value = "hometown.rosewood",
                                confidence = 1,
                                evidence = {
                                    { id = "evidence:home", sourceType = "conversation" },
                                },
                            },
                        },
                    },
                },
            }),
        }

        local service, serviceReason = Service.New({
            actor = actor,
            stateSpec = { maxEvents = 4 },
            policy = {
                Decide = function(ir)
                    if ir.intent == "QUESTION" then
                        return {
                            branch = "QUESTION_RECEIVED",
                            response = {
                                key = "service.question",
                                fallback = "What would you like to know?",
                            },
                        }
                    end
                    return {
                        branch = "ANSWER_RECEIVED",
                        response = {
                            key = "service.answer",
                            fallback = "Thank you.",
                        },
                    }
                end,
            },
            localize = function(key, _, language, fallback)
                if key == "service.question" and language == "TL" then
                    return "Ano ang gusto mong malaman?"
                end
                return fallback
            end,
        })
        truthy(service, serviceReason)

        local injectedRouter = {
            state = service.router.state,
            Process = function() return { accepted = true } end,
            ParseCandidates = function(_, text, options)
                return service.router:ParseCandidates(text, options)
            end,
        }
        local injected = Service.New({ actor = actor, router = injectedRouter })
        truthy(injected, "injected router service")
        equal(injected.router, injectedRouter, "production router is retained")
        local injectedTurn, injectedReason = injected:ParseTurn("answer, question")
        truthy(injectedTurn, injectedReason)
        equal(injectedTurn.compound, true, "injected router uses Core turn parser")

        local called = false
        truthy(service:RegisterCapability("test:notify", function()
            called = true
            return { accepted = true }
        end))
        equal(service:GetCapability("test:notify").id, "test:notify",
            "registered capability")

        local clientCapability, clientCapabilityReason = service:InvokeCapability(
            "test:notify", {}, {}, "client")
        equal(clientCapability, nil, "client capability invocation rejected")
        equal(clientCapabilityReason, "server_authority_required",
            "capability authority")
        local capabilityResult, capabilityReason = service:InvokeCapability(
            "test:notify", {}, {}, "server")
        truthy(capabilityResult, capabilityReason)
        truthy(called, "server capability was not invoked")

        local compound, compoundReason = service:Submit(
            "answer, question", {}, { language = "TL", enableFuzzy = false })
        truthy(compound, compoundReason)
        equal(compound.compound, true, "compound turn preserved")
        equal(#compound.parts, 2, "multiple speech acts processed")
        equal(#compound.responses, 2, "responses planned for each speech act")
        equal(compound.responses[2].text, "Ano ang gusto mong malaman?",
            "response localization")
        equal(compound.parts[1].decision.branch, "ANSWER_RECEIVED",
            "first speech act decision")
        equal(compound.parts[2].decision.branch, "QUESTION_RECEIVED",
            "second speech act decision")
        truthy(compound.pendingQuestion, "question obligation retained")
        equal(#compound.state.recentSemanticEvents, 2,
            "bounded semantic event history")

        local fact, factReason = service:GetKnowledge(
            "alice", "history.hometown", "server")
        truthy(fact, factReason)
        equal(fact.value, "hometown.rosewood", "grounded personal fact")
        local clientFact, clientFactReason = service:GetKnowledge(
            "alice", "history.hometown", "client")
        equal(clientFact, nil, "client Knowledge read rejected")
        equal(clientFactReason, "server_authority_required", "Knowledge read authority")

        local snapshot = service:Snapshot()
        equal(snapshot.actorID, actor.actorId, "actor identity in bounded snapshot")
        truthy(snapshot.state.pendingQuestion, "pending question in snapshot")
        equal(snapshot.state.actor, nil, "snapshot contains no duplicated actor biography")

        print("psychopatz_actor_conversation_service_smoke: PASS")
    end)

    T.test("actor_social_authority", function()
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

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Authority = Actors.SocialAuthority

        truthy(Authority, "social authority exported")
        local registry = Actors.NewRegistry()
        local core = { Actors = { DefaultRegistry = registry } }
        local actor, actorReason = registry:Create({
            actorId = "npc:authority:one",
            identitySeed = "authority-seed",
        })
        truthy(actor, actorReason)

        local initial, initialReason = Authority.GetSocial(actor.actorId, core)
        truthy(initial, initialReason)
        local committed, commitReason = Authority.MutateRelationship(
            actor.actorId,
            "player:char:one",
            function(relationship)
                relationship.approval = 24
                relationship.respect = 9
                relationship.familiarity = 3
                return relationship
            end,
            core,
            actor.revision,
            0
        )
        truthy(committed, commitReason)
        local relationship = Authority.GetSocial(actor.actorId, core)
        relationship = relationship and relationship.relationships["player:char:one"]
        truthy(relationship, "relationship committed through authority")
        equal(relationship.approval, 24, "authority approval")
        equal(relationship.respect, 9, "authority respect")
        equal(relationship.familiarity, 3, "authority familiarity")

        local stale, staleReason = Authority.MutateRelationship(
            actor.actorId,
            "player:char:one",
            function(value)
                value.approval = 90
                return value
            end,
            core,
            actor.revision,
            relationship.revision
        )
        equal(stale, nil, "stale actor revision rejected")
        equal(staleReason, "revision_conflict", "stale actor revision reason")

        local current = registry:Get(actor.actorId)
        local eventActor, eventReason = Authority.RecordAuthorizedEvent(
            actor.actorId,
            {
                targetKey = "player:char:one",
                eventID = "event:authority-trade",
                type = "trade_completed",
                approvalDelta = 5,
                authority = "server",
                authorized = true,
            },
            core,
            current.revision
        )
        truthy(eventActor, eventReason)
        local afterEvent = Authority.GetSocial(actor.actorId, core)
        equal(afterEvent.relationships["player:char:one"].approval, 29,
            "authorized event approval")

        local peeked = registry:Peek(actor.actorId)
        truthy(peeked and peeked.world, "Registry:Peek returns internal actor view")
        local mutablePatchWorld = { location = { position = { x = 42, y = 84, z = 0 } } }
        local slimCommit = registry:Commit(actor.actorId, { world = mutablePatchWorld },
            peeked.revision, { returnClone = false })
        truthy(slimCommit and slimCommit.revision == peeked.revision + 1 and slimCommit.social == nil,
            "Commit returnClone=false returns compact ack")
        mutablePatchWorld.location.position.x = 777
        local fetched = registry:Get(actor.actorId)
        fetched.world.location.position.x = 999
        equal(registry:Peek(actor.actorId).world.location.position.x, 42,
            "Commit clones patched domain and Get returns isolated clone")
        equal(registry:Peek(actor.actorId).social.relationships["player:char:one"].approval, 29,
            "Commit preserves untouched social graph intact")

        local nextSocial = Authority.GetSocial(actor.actorId, core)
        nextSocial.morale = 12
        local revBeforeSocial = registry:Peek(actor.actorId).revision
        local slimSocialCommit, slimSocialErr = Authority.CommitSocial(
            actor.actorId, nextSocial, core, revBeforeSocial, { returnClone = false }
        )
        truthy(slimSocialCommit and slimSocialCommit.revision == revBeforeSocial + 1
            and slimSocialCommit.social == nil,
            slimSocialErr or "CommitSocial returnClone=false returns compact ack")
        local rejectedSocial, rejectedSocialReason = Authority.CommitSocial(
            actor.actorId, "not-a-table", core, slimSocialCommit.revision, { returnClone = false }
        )
        equal(rejectedSocial, nil, "CommitSocial rejects invalid social state")
        truthy(rejectedSocialReason ~= nil, "CommitSocial invalid social provides reason")

        print("psychopatz_actor_social_authority_smoke: PASS")
    end)

    T.test("conversation_capability_isolation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Service = require "PsychopatzCore/Conversation/PsychopatzActorConversationService"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        Semantics.Registry.Reset()

        -- 1. Register Core conversation pack
        Semantics.RegisterPack({
            id = "pack.core.conversation",
            ownerModID = "PsychopatzCore",
            capabilitiesRequired = { "core.conversation" },
            concepts = {
                { id = "core.concept.greeting", aliases = { "hello", "hi", "greetings" } },
            },
            speechActs = {
                { definition = { id = "act.core.greeting", intent = "GREET" } },
            },
            patterns = {
                {
                    id = "core.pattern.greeting",
                    capabilitiesRequired = { "core.conversation" },
                    match = { { concept = "core.concept.greeting" } },
                    emit = { intent = "GREET", speechAct = "act.core.greeting" },
                },
            },
            dialogueBlocks = {
                {
                    id = "core_block_greeting",
                    capabilitiesRequired = { "core.conversation" },
                    gates = {},
                    entryNode = "node_greet",
                    nodes = {
                        node_greet = { textKey = "UI_Core_Greeting", choices = {} },
                    },
                },
            },
        })

        -- 2. Register Dynamic Trading pack (capabilitiesRequired = "DT.trade")
        Semantics.RegisterPack({
            id = "pack.DT.trade",
            ownerModID = "DynamicTrading",
            capabilitiesRequired = { "DT.trade" },
            concepts = {
                { id = "dt.concept.trade", aliases = { "trade", "barter", "deal" } },
            },
            speechActs = {
                { definition = { id = "act.dt.trade", intent = "TRADE" } },
            },
            patterns = {
                {
                    id = "dt.pattern.trade",
                    capabilitiesRequired = { "DT.trade" },
                    match = { { concept = "dt.concept.trade" } },
                    emit = { intent = "TRADE", speechAct = "act.dt.trade" },
                },
            },
            dialogueBlocks = {
                {
                    id = "dt_block_trade",
                    capabilitiesRequired = { "DT.trade" },
                    gates = {},
                    entryNode = "node_trade",
                    nodes = {
                        node_trade = { textKey = "UI_DT_Trade", choices = {} },
                    },
                },
            },
        })

        -- 3. Register Project Hoomans pack (capabilitiesRequired = "hoomans.command")
        Semantics.RegisterPack({
            id = "pack.projecthoomans.social",
            ownerModID = "ProjectHoomans",
            capabilitiesRequired = { "hoomans.command" },
            concepts = {
                { id = "hoomans.concept.follow", aliases = { "follow me", "come with me" } },
            },
            speechActs = {
                { definition = { id = "act.hoomans.command", intent = "COMMAND" } },
            },
            patterns = {
                {
                    id = "hoomans.pattern.follow",
                    capabilitiesRequired = { "hoomans.command" },
                    match = { { concept = "hoomans.concept.follow" } },
                    emit = { intent = "COMMAND", speechAct = "act.hoomans.command", goal = "FOLLOW" },
                },
            },
            dialogueBlocks = {
                {
                    id = "hoomans_block_follow",
                    capabilitiesRequired = { "hoomans.command" },
                    gates = {},
                    entryNode = "node_follow",
                    nodes = {
                        node_follow = { textKey = "UI_Hoomans_Follow", choices = {} },
                    },
                },
            },
        })

        local testActor = {
            actorId = "actor:isolation:test",
            identity = { displayName = "Isolation Tester" },
            social = { personality = {}, relationships = {} },
        }

        local convService = Service.New({
            actor = testActor,
            stateSpec = { maxEvents = 8 },
        })

        print("=== Test 1: DT-only capability conversation cannot parse Hoomans COMMAND ===")
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade" },
                targetKey = "player:user:Tester",
            }
            local res, why = convService:Submit("follow me", dtContext)
            -- Must NOT parse as Hoomans COMMAND
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            if ir and ir.intent == "COMMAND" then
                error("FAIL: Hoomans COMMAND grammar leaked into DT-only conversation!")
            end
            print("PASS: 'follow me' was not parsed as Hoomans COMMAND in DT-only conversation")
        end

        print("=== Test 2: DT-only capability conversation allows DT trade grammar ===")
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade" },
                targetKey = "player:user:Tester",
            }
            local res, why = convService:Submit("trade", dtContext)
            truthy(res and res.accepted, "Submit('trade') accepted")
            local ir = res.parts and res.parts[1] and res.parts[1].ir
            truthy(ir, "IR produced for trade")
            equal(ir.intent, "TRADE", "Trade intent matched in DT-capable conversation")
            print("PASS: 'trade' parsed successfully in DT-capable conversation")
        end

        print("=== Test 3: Hoomans-only capability conversation cannot parse DT trade ===")
        do
            local hoomansContext = {
                capabilities = { "core.conversation", "hoomans.command" },
                targetKey = "player:user:Tester",
            }
            local res, why = convService:Submit("trade", hoomansContext)
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            if ir and ir.intent == "TRADE" then
                error("FAIL: DT trade grammar leaked into Hoomans-only conversation!")
            end
            print("PASS: 'trade' was not parsed in Hoomans-only conversation")
        end

        print("=== Test 4: Hoomans-capable conversation parses Hoomans COMMAND ===")
        do
            local hoomansContext = {
                capabilities = { "core.conversation", "hoomans.command" },
                targetKey = "player:user:Tester",
            }
            local res, why = convService:Submit("follow me", hoomansContext)
            truthy(res and res.accepted, "Submit('follow me') accepted")
            local ir = res.parts and res.parts[1] and res.parts[1].ir
            truthy(ir, "IR produced for follow me")
            equal(ir.intent, "COMMAND", "Command intent matched in Hoomans-capable conversation")
            equal(ir.speechAct, "act.hoomans.command", "SpeechAct is act.hoomans.command")
            print("PASS: 'follow me' parsed as COMMAND in Hoomans-capable conversation")
        end

        print("=== Test 5: Compound turn cannot smuggle forbidden adopter clause ===")
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade" },
                targetKey = "player:user:Tester",
            }
            -- User attempts compound utterance with one allowed clause ("trade") and one forbidden ("follow me")
            local res, why = convService:Submit("trade; follow me", dtContext)
            -- The forbidden clause cannot be matched as COMMAND
            if res and res.parts then
                for _, part in ipairs(res.parts) do
                    local ir = part.ir
                    if ir and ir.intent == "COMMAND" then
                        error("FAIL: Compound turn smuggled forbidden COMMAND clause!")
                    end
                end
            end
            print("PASS: Compound turn with forbidden clause did not execute forbidden COMMAND")
        end

        print("=== Test 6: Explicit caller options cannot broaden effective capabilities ===")
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade" },
                targetKey = "player:user:Tester",
            }
            -- Caller passes malicious or overly broad options.capabilities attempting to unlock hoomans.command
            local bypassOptions = {
                capabilities = { ["hoomans.command"] = true, ["DT.trade"] = true },
            }
            local res, why = convService:Submit("follow me", dtContext, bypassOptions)
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            if ir and ir.intent == "COMMAND" then
                error("FAIL: Explicit caller options broadened privileges beyond effective context!")
            end
            print("PASS: Explicit caller options could not broaden privileges beyond effective context")
        end

        print("=== Test 7: Unregister/re-register remains residue-free ===")
        do
            Semantics.UnregisterPack("pack.DT.trade")
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade" },
                targetKey = "player:user:Tester",
            }
            local res, why = convService:Submit("trade", dtContext)
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            falsy(ir and ir.intent == "TRADE", "Unregistered DT pack leaves no trade grammar residue")
            print("PASS: Unregistered pack left no residue")
        end

        print("psychopatz_conversation_capability_isolation_smoke: PASS")
    end)

    T.test("npc_social", function()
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

        local function nilReason(value, expected, label)
            equal(value, nil, label)
            equal(select(2, value), expected, label .. " reason")
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social

        equal(Social.NormalizeTargetKey("npc:merchant:one"), "npc:merchant:one",
            "NPC target key")
        equal(Social.NormalizeTargetKey("Alice"), nil, "username-only target rejected")

        local state, stateReason = Social.NewState({
            personality = { patience = 0.7, greed = 0.2 },
            relationships = {
                ["npc:merchant:one"] = {
                    approval = 12,
                    respect = 4,
                    familiarity = 8,
                    revision = 3,
                    memories = {
                        { id = "memory:prior", type = "trade", createdAt = 11 },
                    },
                },
                ["player:char:one"] = { approval = -5, respect = 2 },
            },
            recentEventIDs = { "event:prior" },
        })
        truthy(state, stateReason)
        local relationship = Social.Get(state, "npc:merchant:one")
        equal(relationship.approval, 12, "approval restored")
        equal(relationship.memories[1].aboutKey, "npc:merchant:one",
            "memory target restored")

        local unauthorized, unauthorizedReason = Social.RecordAuthorizedEvent(state, {
            targetKey = "npc:merchant:one",
            eventID = "event:client-forged",
            approvalDelta = 100,
            authority = "client",
            authorized = false,
        })
        equal(unauthorized, nil, "unauthorized event rejected")
        equal(unauthorizedReason, "server_authority_required",
            "unauthorized reason")

        local applied, appliedReason = Social.RecordAuthorizedEvent(state, {
            targetKey = "npc:merchant:one",
            eventID = "event:server-trade",
            type = "trade_completed",
            approvalDelta = 7,
            respectDelta = 3,
            familiarityDelta = 9,
            createdAt = 42,
            authority = "server",
            authorized = true,
            tags = { merchant = true },
        })
        truthy(applied, appliedReason)
        local afterEvent = Social.Get(applied, "npc:merchant:one")
        equal(afterEvent.approval, 19, "authorized approval delta")
        equal(afterEvent.respect, 7, "authorized respect delta")
        equal(afterEvent.familiarity, 17, "authorized familiarity delta")
        equal(afterEvent.memories[#afterEvent.memories].id, "event:server-trade",
            "event memory recorded")

        local duplicate, duplicateReason = Social.RecordAuthorizedEvent(applied, {
            targetKey = "npc:merchant:one",
            eventID = "event:server-trade",
            approvalDelta = 100,
            authority = "server",
            authorized = true,
        })
        equal(duplicate, nil, "duplicate event rejected")
        equal(duplicateReason, "duplicate_event", "duplicate event reason")
        equal(Social.Get(applied, "npc:merchant:one").approval, 19,
            "duplicate event did not mutate score")

        local personality, personalityReason = Social.SetPersonality(applied,
            { patience = 0.9 }, "client")
        equal(personality, nil, "client personality mutation rejected")
        equal(personalityReason, "server_authority_required", "personality authority")
        local revised, revisedReason = Social.SetPersonality(applied,
            { patience = 0.9 }, "server", applied.revision)
        truthy(revised, revisedReason)
        equal(revised.personality.patience, 0.9, "server personality mutation")

        local actorRegistry = Actors.NewRegistry()
        local actor, actorReason = actorRegistry:Create({
            actorId = "npc:social:actor",
            identitySeed = "social-seed",
            social = revised,
        })
        truthy(actor, actorReason)
        local saved, saveReason = actorRegistry:Save()
        truthy(saved, saveReason)
        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "social registry reload")
        local restored = fresh:Get("npc:social:actor")
        truthy(restored, "social actor reload")
        local restoredRelationship = Social.Get(restored.social, "npc:merchant:one")
        equal(restoredRelationship.approval, 19, "social approval survives reload")
        equal(restoredRelationship.memories[#restoredRelationship.memories].id,
            "event:server-trade", "social memory survives reload")
        equal(restored.social.personality.patience, 0.9,
            "social personality survives reload")

        local invalid, invalidReason = Social.NewState({
            relationships = { Alice = { approval = 1 } },
        })
        equal(invalid, nil, "invalid relationship target rejected")
        equal(invalidReason, "relationship_target_invalid",
            "invalid relationship reason")

        print("psychopatz_npc_social_smoke: PASS")
    end)

    T.test("social_autonomy_seam", function()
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

        local function containsReason(reasons, expectedReason)
            for _, r in ipairs(reasons or {}) do
                if r == expectedReason then return true end
            end
            return false
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        local Authority = Actors.SocialAuthority

        local reg = Actors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Actors.DefaultRegistry = reg

        local targetKey = "player:sp_slot_1:char_p8"
        local function seedHistory(actorId, personality, sourceMode)
            local actor = assert(reg:Create({
                actorId = actorId,
                identitySeed = actorId,
                social = Social.NewState({ personality = personality }),
            }))
            actor = assert(Authority.RecordAuthorizedEvent(actorId, {
                targetKey = targetKey,
                eventID = "ev:p8:trade:" .. actorId,
                type = "commercial_trade",
                retentionClass = Social.RETENTION_LONG,
                salience = 105,
                approvalDelta = 2,
                respectDelta = 1,
                familiarityDelta = 4,
                createdAt = 150,
                worldAgeHours = 150,
                sourceMode = "direct",
                authority = "server",
                authorized = true,
            }, PsychopatzCore, actor.revision))
            actor = assert(Authority.RecordAuthorizedEvent(actorId, {
                targetKey = targetKey,
                eventID = "ev:p8:betrayal:" .. actorId,
                type = "betrayal",
                retentionClass = Social.RETENTION_ANCHOR,
                salience = 250,
                approvalDelta = -35,
                respectDelta = -20,
                familiarityDelta = 2,
                createdAt = 180,
                worldAgeHours = 180,
                sourceMode = sourceMode or "direct",
                confidence = sourceMode == "hearsay" and 0.55 or 1.0,
                authority = "server",
                authorized = true,
            }, PsychopatzCore, actor.revision))
            return assert(reg:Get(actorId))
        end

        local cautiousBefore = seedHistory("actor:p8:cautious", {
            caution = 0.9,
            forgiveness = 0.8,
            aggression = 0.1,
            sociability = 0.6,
            greed = 0.3,
        }, "direct")

        local aggressiveBefore = seedHistory("actor:p8:aggressive", {
            caution = 0.1,
            forgiveness = 0.1,
            aggression = 0.95,
            sociability = 0.3,
            greed = 0.7,
        }, "direct")

        local hearsayBefore = seedHistory("actor:p8:hearsay", {
            caution = 0.7,
            forgiveness = 0.5,
            aggression = 0.2,
            sociability = 0.5,
        }, "hearsay")

        -- Verify initial equality of objective relationship history between direct actors
        local cRelBefore = assert(Social.Get(cautiousBefore.social, targetKey))
        local aRelBefore = assert(Social.Get(aggressiveBefore.social, targetKey))
        equal(cRelBefore.approval, aRelBefore.approval, "identical approval history across personalities")
        equal(#cRelBefore.memories, 2, "2 active memories before evaluation")

        -- 0. Verify Core Social exposes only action-neutral decision features (no action-scoring policy)
        equal(Social.EvaluateAutonomyCandidates, nil, "Social.EvaluateAutonomyCandidates removed")
        equal(Authority.EvaluateAutonomyCandidates, nil, "Authority.EvaluateAutonomyCandidates removed")

        local forbiddenActions = { "TALK", "TRADE", "HELP", "AVOID", "CONFRONT", "REPORT", "RETALIATE" }
        for _, relPath in ipairs({
            ROOT .. "PsychopatzCore/Actors/PsychopatzSocialProjections.lua",
            ROOT .. "PsychopatzCore/Actors/PsychopatzSocial.lua",
            ROOT .. "PsychopatzCore/Actors/PsychopatzActorSocialAuthority.lua",
            ROOT .. "PsychopatzCore/Actors/PsychopatzSocialRetention.lua",
        }) do
            local fh = assert(io.open(relPath, "r"))
            local src = fh:read("*a")
            fh:close()
            for _, actionName in ipairs(forbiddenActions) do
                equal(string.find(src, '"' .. actionName .. '"', 1, true), nil,
                    relPath .. " must not contain action literal " .. actionName)
            end
        end

        -- Synthetic EXTERNAL consumer weights candidate actions solely from action-neutral Core features
        local function clamp01(v)
            return math.max(-1, math.min(1, tonumber(v) or 0))
        end

        local function externalEvaluateCandidates(proj, candidates)
            local pers = proj.personality or {}
            local aggression = tonumber(pers.aggression) or 0.3
            local forgiveness = tonumber(pers.forgiveness) or 0.5
            local caution = tonumber(pers.caution) or 0.5
            local sociability = tonumber(pers.sociability) or 0.5
            local greed = tonumber(pers.greed) or 0.5

            local trustNorm = clamp01((tonumber(proj.trustSignal) or 0) / 100)
            local grievanceNorm = math.max(0, math.min(1, (tonumber(proj.grievancePressure) or 0) / 50))
            local assistanceNorm = math.max(0, math.min(1, (tonumber(proj.assistanceHistory) or 0) / 50))
            local famNorm = math.max(0, math.min(1, (tonumber(proj.familiaritySignal) or 0) / 100))
            local provConf = math.max(0, math.min(1, tonumber(proj.provenanceConfidence) or 0))

            local results = {}
            for _, cand in ipairs(candidates) do
                local bias = 0
                local reasons = {}
                if cand == "TALK" then
                    bias = clamp01((trustNorm * 0.45) + (sociability * 0.3) + (famNorm * 0.2)
                        - (grievanceNorm * (0.6 - 0.3 * forgiveness)))
                elseif cand == "TRADE" then
                    bias = clamp01((trustNorm * 0.4) + (famNorm * 0.25) + ((1 - greed) * 0.1)
                        + (assistanceNorm * 0.2) - (grievanceNorm * 0.55))
                elseif cand == "HELP" then
                    bias = clamp01((trustNorm * 0.5) + (assistanceNorm * 0.35) + (forgiveness * 0.15)
                        - (grievanceNorm * 0.7))
                elseif cand == "AVOID" then
                    bias = clamp01((grievanceNorm * (0.45 + 0.4 * caution))
                        - (trustNorm * 0.4) - (aggression * 0.25))
                    if caution >= 0.6 and proj.grievancePressure > 0 then
                        reasons[#reasons + 1] = "cautious_grievance"
                    end
                elseif cand == "CONFRONT" or cand == "RETALIATE" then
                    bias = clamp01((grievanceNorm * (0.4 + 0.5 * aggression) * (1.2 - 0.5 * forgiveness))
                        - (trustNorm * 0.35) - (caution * 0.2))
                    if aggression >= 0.6 and proj.grievancePressure > 0 then
                        reasons[#reasons + 1] = "aggressive_grievance"
                    end
                elseif cand == "REPORT" then
                    bias = clamp01((grievanceNorm * 0.55 * provConf) + (caution * 0.25) - (trustNorm * 0.25))
                    if proj.hearsayOnly or proj.hearsayEvidenceCount > 0 then
                        reasons[#reasons + 1] = "hearsay_corroboration_needed"
                    end
                end
                if proj.anchorCount > 0 then reasons[#reasons + 1] = "anchor_memory_present" end
                results[cand] = {
                    candidate = cand,
                    viabilityBias = bias,
                    reasons = reasons,
                }
            end
            return results
        end

        local unknownProj = assert(Authority.QueryCandidateProjection(
            cautiousBefore.actorId, "player:sp_slot_1:unknown", { worldAgeHours = 200 }, PsychopatzCore
        ))
        equal(unknownProj.exists, false, "unknown target projection returns exists=false")
        equal(unknownProj.trustSignal, 0, "unknown target trustSignal is 0")
        equal(unknownProj.directWitness, false, "unknown target directWitness is false")

        local cautiousProj = assert(Authority.QueryCandidateProjection(
            cautiousBefore.actorId, targetKey, { worldAgeHours = 200 }, PsychopatzCore
        ))
        local aggressiveProj = assert(Authority.QueryCandidateProjection(
            aggressiveBefore.actorId, targetKey, { worldAgeHours = 200 }, PsychopatzCore
        ))
        local hearsayProj = assert(Authority.QueryCandidateProjection(
            hearsayBefore.actorId, targetKey, { worldAgeHours = 200 }, PsychopatzCore
        ))

        -- Determinism check across repeated calls with identical state and worldAgeHours
        local cautiousProjRepeat = assert(Authority.QueryCandidateProjection(
            cautiousBefore.actorId, targetKey, { worldAgeHours = 200 }, PsychopatzCore
        ))
        equal(cautiousProjRepeat.trustSignal, cautiousProj.trustSignal, "deterministic trustSignal")
        equal(cautiousProjRepeat.cautionSignal, cautiousProj.cautionSignal, "deterministic cautionSignal")
        equal(cautiousProjRepeat.relationshipRevision, cautiousProj.revision, "relationshipRevision matches revision")
        equal(cautiousProj.features.grievancePressure, cautiousProj.grievancePressure, "nested features match top-level")

        -- 1. Non-mutating, non-commanding contract
        equal(cautiousProj.schemaVersion, 1, "projection schemaVersion == 1")
        equal(cautiousProj.exists, true, "projection reports existing relationship")

        local cautiousAfter = assert(reg:Get(cautiousBefore.actorId))
        local aggressiveAfter = assert(reg:Get(aggressiveBefore.actorId))
        equal(cautiousAfter.revision, cautiousBefore.revision, "actor revision unchanged after projection query")
        equal(cautiousAfter.social.revision, cautiousBefore.social.revision, "social revision unchanged after query")
        equal(aggressiveAfter.revision, aggressiveBefore.revision, "aggressive actor revision unchanged")
        equal(aggressiveAfter.social.revision, aggressiveBefore.social.revision, "aggressive social revision unchanged")

        local candidates = { "TALK", "TRADE", "HELP", "AVOID", "CONFRONT", "REPORT", "RETALIATE" }
        local cautiousEval = externalEvaluateCandidates(cautiousProj, candidates)
        local aggressiveEval = externalEvaluateCandidates(aggressiveProj, candidates)
        local hearsayEval = externalEvaluateCandidates(hearsayProj, candidates)

        -- 2. Provenance and grievance signals surfaced cleanly without raw ModData
        truthy(cautiousProj.grievancePressure > 0, "grievancePressure surfaced")
        equal(cautiousProj.directWitness, true, "direct betrayal flagged as directWitness")
        equal(cautiousProj.hearsayOnly, false, "direct betrayal is not hearsayOnly")
        equal(cautiousProj.provenanceConfidence, 1.0, "direct history keeps full provenanceConfidence")
        truthy(containsReason(cautiousEval.AVOID.reasons, "cautious_grievance"), "cautious consumer derives avoid reason")
        truthy(containsReason(cautiousEval.AVOID.reasons, "anchor_memory_present"), "anchor evidence surfaced")
        truthy(containsReason(aggressiveEval.RETALIATE.reasons, "aggressive_grievance"),
            "aggressive consumer derives retaliate reason")

        -- 3. External consumer + Core personality inputs shift candidate rankings for identical history
        truthy(cautiousEval.AVOID.viabilityBias > cautiousEval.RETALIATE.viabilityBias,
            "cautious actor favors AVOID over RETALIATE given identical betrayal")
        truthy(aggressiveEval.RETALIATE.viabilityBias > cautiousEval.RETALIATE.viabilityBias,
            "aggressive actor weights RETALIATE higher than cautious actor")
        truthy(aggressiveEval.CONFRONT.viabilityBias > cautiousEval.CONFRONT.viabilityBias,
            "aggressive actor weights CONFRONT higher than cautious actor")

        -- 4. Mixed hearsay weakens provenanceConfidence, and pure-hearsay flags hearsayOnly
        equal(hearsayProj.directWitness, true, "hearsay actor also has direct trade witness")
        equal(hearsayProj.hearsayOnly, false, "mixed direct+hearsay is not hearsayOnly")
        truthy(hearsayProj.hearsayEvidenceCount == 1, "hearsay betrayal counted")
        truthy(hearsayProj.provenanceConfidence < 1.0, "hearsay weakens provenanceConfidence")
        truthy(containsReason(hearsayEval.REPORT.reasons, "hearsay_corroboration_needed"),
            "hearsay betrayal requests corroboration for REPORT")

        local pureHearsayActor = assert(reg:Create({
            actorId = "actor:p8:pure_hearsay",
            identitySeed = "actor:p8:pure_hearsay",
            social = Social.NewState({ personality = { caution = 0.7 } }),
        }))
        pureHearsayActor = assert(Authority.RecordAuthorizedEvent(pureHearsayActor.actorId, {
            targetKey = targetKey,
            eventID = "ev:p8:rumor:only",
            type = "betrayal",
            retentionClass = Social.RETENTION_ANCHOR,
            salience = 250,
            approvalDelta = -35,
            respectDelta = -20,
            familiarityDelta = 2,
            createdAt = 180,
            worldAgeHours = 180,
            sourceMode = "hearsay",
            confidence = 0.55,
            authority = "server",
            authorized = true,
        }, PsychopatzCore, pureHearsayActor.revision))
        local pureHearsayProj = assert(Authority.QueryCandidateProjection(
            pureHearsayActor.actorId, targetKey, { worldAgeHours = 200 }, PsychopatzCore
        ))
        equal(pureHearsayProj.directWitness, false, "pure hearsay actor is not directWitness")
        equal(pureHearsayProj.hearsayOnly, true, "pure hearsay actor flagged hearsayOnly")
        equal(pureHearsayProj.provenanceConfidence, 0.55, "pure hearsay provenanceConfidence == 0.55")

        print("PASS psychopatz_social_autonomy_seam_smoke")
    end)

    T.test("social_extension", function()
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

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social

        -- 1. Create state with top-level and relationship extensions
        local state, stateReason = Social.NewState({
            personality = { patience = 0.5 },
            extensions = {
                ["ProjectHoomans"] = { morale = 45, conduct = { infractions = 0 } },
                ["DynamicTrading"] = { commercialReputation = 80 },
            },
            relationships = {
                ["npc:merchant:one"] = {
                    approval = 20,
                    respect = 10,
                    familiarity = 15,
                    extensions = {
                        ["ProjectHoomans"] = {
                            bond = { class = "friend", stage = "established" },
                            cooldowns = { proposal = 120 },
                        },
                        ["DynamicTrading"] = {
                            commercialReliability = 95,
                            totalTrades = 12,
                        },
                    },
                },
            },
        })
        truthy(state, stateReason)

        -- Verify extensions preserved in NewState
        local topHoomans = Social.GetExtension(state, nil, "ProjectHoomans")
        truthy(topHoomans, "top-level ProjectHoomans extension found")
        equal(topHoomans.morale, 45, "morale preserved")
        local topDT = Social.GetExtension(state, "", "DynamicTrading")
        truthy(topDT, "top-level DynamicTrading extension found")
        equal(topDT.commercialReputation, 80, "reputation preserved")

        local relHoomans = Social.GetExtension(state, "npc:merchant:one", "ProjectHoomans")
        truthy(relHoomans, "relationship ProjectHoomans extension found")
        equal(relHoomans.bond.class, "friend", "bond class preserved")
        local relDT = Social.GetExtension(state, "npc:merchant:one", "DynamicTrading")
        truthy(relDT, "relationship DynamicTrading extension found")
        equal(relDT.totalTrades, 12, "trades preserved")

        -- 2. Authority requirement for SetExtension
        local clientAttempt, clientReason = Social.SetExtension(
            state,
            "npc:merchant:one",
            "DynamicTrading",
            { totalTrades = 13 },
            "client"
        )
        equal(clientAttempt, nil, "client authority rejected")
        equal(clientReason, "server_authority_required", "reason server_authority_required")

        -- 3. Valid server SetExtension
        local initialRev = state.revision
        local updated, updateReason = Social.SetExtension(
            state,
            "npc:merchant:one",
            "DynamicTrading",
            { totalTrades = 13, commercialReliability = 96 },
            "server",
            initialRev
        )
        truthy(updated, updateReason)
        equal(updated.revision, initialRev + 1, "state revision incremented")
        local updatedRelDT = Social.GetExtension(updated, "npc:merchant:one", "DynamicTrading")
        equal(updatedRelDT.totalTrades, 13, "trades updated to 13")
        -- Verify other adopter's extension was NOT clobbered
        local untouchedHoomans = Social.GetExtension(updated, "npc:merchant:one", "ProjectHoomans")
        equal(untouchedHoomans.bond.class, "friend", "Hoomans extension untouched")

        -- 4. RecordAuthorizedEvent does NOT erase extensions
        local eventApplied, eventReason = Social.RecordAuthorizedEvent(updated, {
            targetKey = "npc:merchant:one",
            eventID = "event:trade:001",
            approvalDelta = 5,
            respectDelta = 2,
            familiarityDelta = 1,
            authority = "server",
            authorized = true,
        })
        truthy(eventApplied, eventReason)
        local relAfterEvent = Social.Get(eventApplied, "npc:merchant:one")
        equal(relAfterEvent.approval, 25, "approval delta applied")
        truthy(relAfterEvent.extensions, "extensions table preserved on relationship")
        truthy(relAfterEvent.extensions.ProjectHoomans, "Hoomans extension preserved after event")
        equal(relAfterEvent.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond intact")
        truthy(relAfterEvent.extensions.DynamicTrading, "DT extension preserved after event")
        equal(relAfterEvent.extensions.DynamicTrading.totalTrades, 13, "DT trades intact")

        -- 5. Export to payload and validation
        local payload, payloadReason = Social.ToPayload(eventApplied)
        truthy(payload, payloadReason)
        local validated, valReason = Social.Validate(payload)
        truthy(validated, valReason)
        equal(payload.extensions.ProjectHoomans.morale, 45, "payload top-level extension intact")
        equal(payload.relationships["npc:merchant:one"].extensions.ProjectHoomans.bond.class,
            "friend", "payload relationship extension intact")

        -- 6. Extension deletion by passing payload = nil
        local deleted, delReason = Social.SetExtension(
            eventApplied,
            "npc:merchant:one",
            "DynamicTrading",
            nil,
            "server"
        )
        truthy(deleted, delReason)
        local missingExt = Social.GetExtension(deleted, "npc:merchant:one", "DynamicTrading")
        equal(missingExt, nil, "extension removed")
        local stillThereHoomans = Social.GetExtension(deleted, "npc:merchant:one", "ProjectHoomans")
        truthy(stillThereHoomans, "other extension still present")

        print("psychopatz_social_extension_smoke: PASS")
    end)

    T.test("social_flavor_lanes", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("common_shared")
        local CLIENT = T.layerRoot("common_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function truthy(value, label)
            if not value then
                error((label or "truthy") .. ": expected truthy", 2)
            end
        end

        local function falsy(value, label)
            if value then
                error((label or "falsy") .. ": expected falsy, got=" .. tostring(value), 2)
            end
        end

        local now = 10000
        local tickHandlers = {}
        getTimeInMillis = function() return now end
        getTimestampMs = function() return now end
        getCurrentSaveName = function() return "social-flavor-lanes-test" end
        getText = function(key) return key end
        Events = {
            OnTick = {
                Add = function(callback)
                    tickHandlers[#tickHandlers + 1] = callback
                end,
            },
        }

        local bridgeReady = false
        PsychopatzCore = {
            Conversation = {},
            VoiceGateway = {
                LIFECYCLE_EVENT_TYPE = "PsychopatzCore.Voice.Lifecycle",
                IsBridgeReady = function() return bridgeReady end,
            },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"

        local published = {}
        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            published[#published + 1] = message
        end, "social-flavor-lanes-smoke")

        -- 1. SceneID and ThreadID do not collide (same string ID, speaker, and family).
        Client.Reset()
        local okBeat, reasonBeat = Client.Enqueue({
            eventID = "beat:collision:1",
            lane = "beat",
            threadID = "shared-id-1",
            speakerID = "npc-alpha",
            family = "shared_fam",
            priority = 62,
            text = "Looks like trouble over there.",
            memoryEligible = true,
            presentationState = { conversationUI = true },
            cooldowns = { familyMs = 8000, speakerMs = 8000, ambientMs = 8000, mergeWindowMs = 0 },
        })
        truthy(okBeat, "beat enqueued: " .. tostring(reasonBeat))
        local pumpedBeat = Client.Pump(now)
        truthy(pumpedBeat, "beat pumped")
        equal(#published, 1, "beat published")
        equal(published[1].source.lane, "beat", "beat source lane")
        equal(published[1].source.threadID, "shared-id-1", "beat source threadID")
        equal(published[1].source.sceneID, nil, "beat source has no sceneID")
        equal(published[1].presentationState.conversationUI, false,
            "transient beat never enters conversation UI history")
        equal(published[1].source.contextEligible, false,
            "transient beat never marks contextEligible")
        equal(published[1].source.excludeFromLLM, true,
            "transient beat excludes from LLM memory")

        now = now + 2600
        local okScene, reasonScene = Client.Enqueue({
            eventID = "scene:collision:1",
            threadID = "shared-id-1",
            context = { sceneID = "shared-id-1" },
            speakerID = "npc-alpha",
            family = "shared_fam",
            priority = 55,
            text = "We need to talk about supplies.",
            presentationState = { conversationUI = true },
            cooldowns = { familyMs = 2000, speakerMs = 1500, ambientMs = 800, mergeWindowMs = 0 },
        })
        truthy(okScene, "scene with matching string ID is not blocked by beat cooldowns: " .. tostring(reasonScene))
        local pumpedScene = Client.Pump(now)
        truthy(pumpedScene, "scene pumped cleanly")
        equal(#published, 2, "scene published")
        equal(published[2].source.lane, "scene", "context.sceneID routes to scene lane")
        equal(published[2].source.sceneID, "shared-id-1", "scene source sceneID preserved")
        equal(published[2].source.threadID, nil, "scene source has no threadID")
        equal(published[2].presentationState.conversationUI, true,
            "scene preserves conversationUI presentation")

        local lanesAfterCollision = Client.GetLaneSnapshot(now)
        truthy(lanesAfterCollision.activeScenes["shared-id-1"] ~= nil,
            "activeScenes tracks shared-id-1 independently")
        truthy(lanesAfterCollision.activeThreads["shared-id-1"] ~= nil,
            "activeThreads retains shared-id-1 without overwriting or colliding with scene")

        -- 2. Priority floor protects active interactive Scene turn from transient barks,
        --    while urgent alerts can still preempt.
        Client.Reset()
        published = {}
        now = 50000
        truthy(Client.Enqueue({
            eventID = "scene:floor:1",
            sceneID = "scene-floor",
            speakerID = "npc-1",
            family = "semantic_scene",
            priority = 55,
            holdMs = 2400,
            text = "Listen closely, here is the plan.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue scene turn 1")
        truthy(Client.Pump(now), "deliver scene turn 1")
        equal(#published, 1, "scene turn 1 published")

        now = now + 400
        truthy(Client.Enqueue({
            eventID = "beat:preempt:attempt",
            threadID = "beat-99",
            speakerID = "npc-2",
            family = "combat_ally_warn",
            priority = 68,
            interrupt = true,
            text = "Movement by the fence!",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue transient beat bark")
        truthy(Client.Enqueue({
            eventID = "farewell:preempt:attempt",
            speakerID = "npc-3",
            family = "conversation_farewell",
            priority = 72,
            interrupt = true,
            text = "Catch you later.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue farewell bark")
        truthy(Client.Enqueue({
            eventID = "ambient:llm:attempt",
            speakerID = "npc-4",
            family = "ambient_chatter",
            llmEligible = true,
            text = "Quiet night.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue low-authority llmEligible ambient chatter")
        falsy(Client.Pump(now), "lower-authority barks cannot preempt active scene turn")
        equal(#published, 1, "active scene turn remains uninterrupted")

        -- Enqueue second scene turn (priority 55) while priority-68 beat is waiting;
        -- once floor expires, scene turn must outrank the beat bark via SCENE_PRIORITY_FLOOR.
        truthy(Client.Enqueue({
            eventID = "scene:floor:2",
            sceneID = "scene-floor",
            speakerID = "npc-1",
            family = "semantic_scene",
            priority = 55,
            holdMs = 2400,
            text = "First we check the perimeter.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue scene turn 2")
        now = now + 2600
        truthy(Client.Pump(now), "pump after scene turn 1 floor expires")
        equal(#published, 2, "second publication occurs")
        equal(published[2].source.eventID, "scene:floor:2",
            "queued scene turn outranks queued priority-68 beat and priority-72 farewell")

        -- Urgent alert (urgent=true or priority >= sceneFloor with interrupt) preempts active scene.
        now = now + 200
        truthy(Client.Enqueue({
            eventID = "urgent:medical:1",
            threadID = "urgent-med",
            speakerID = "npc-2",
            family = "medical_emergency",
            priority = 85,
            urgent = true,
            interrupt = true,
            text = "I am bleeding out, need a bandage now!",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue urgent medical alert")
        truthy(Client.Pump(now), "urgent alert preempts active scene turn")
        equal(#published, 3, "urgent alert published immediately")
        equal(published[3].source.eventID, "urgent:medical:1", "urgent alert took floor")

        -- 3. Bounded expiry and cleanup of transient threadID state.
        Client.Reset()
        published = {}
        now = 100000
        local totalThreads = Client.MAX_ACTIVE_THREADS + 8
        for idx = 1, totalThreads do
            now = now + 3000
            local tid = "transient-thread-" .. tostring(idx)
            truthy(Client.Enqueue({
                eventID = "ev:" .. tid,
                lane = "beat",
                threadID = tid,
                speakerID = "npc-" .. tostring(idx),
                family = "world_beat",
                priority = 40,
                ttlMs = 3000,
                threadTTLMs = 5000,
                text = "Thread line " .. tostring(idx),
                cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
            }), "enqueue transient thread " .. tostring(idx))
            truthy(Client.Pump(now), "pump transient thread " .. tostring(idx))
        end
        local boundedSnapshot = Client.GetLaneSnapshot(now)
        truthy(boundedSnapshot.activeThreadCount <= Client.MAX_ACTIVE_THREADS,
            "transient thread map stays bounded at MAX_ACTIVE_THREADS")
        now = now + 6000
        local expiredSnapshot = Client.GetLaneSnapshot(now)
        equal(expiredSnapshot.activeThreadCount, 0,
            "all transient threadID entries expire cleanly after TTL")
        equal(expiredSnapshot.activeThreadID, nil,
            "activeThreadID clears on expiry")

        -- 4. Single queue + TTS lifecycle continuity preserved.
        Client.Reset()
        published = {}
        bridgeReady = true
        now = 200000
        equal(#tickHandlers, 1, "single client OnTick handler registered")
        truthy(Client.Enqueue({
            eventID = "tts:scene:1",
            sceneID = "tts-scene",
            conversationID = "scene:tts-scene",
            speakerID = "npc-tts",
            family = "semantic_scene",
            priority = 55,
            text = "Stay close while we sweep the hallway.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue TTS scene turn")
        truthy(Client.Enqueue({
            eventID = "tts:scene:2",
            sceneID = "tts-scene",
            conversationID = "scene:tts-scene",
            speakerID = "npc-tts-2",
            family = "semantic_scene",
            priority = 55,
            text = "Right behind you.",
            cooldowns = { familyMs = 0, speakerMs = 0, ambientMs = 0, mergeWindowMs = 0 },
        }), "enqueue second TTS scene turn into same single queue")
        equal(#Client.GetQueueSnapshot(), 2, "single queue holds both scene turns")
        truthy(Client.Pump(now), "publish first TTS scene turn")
        equal(#published, 1, "first TTS scene turn published")
        equal(published[1].conversationID, "scene:tts-scene",
            "custom scene conversationID preserved for TTS")

        now = now + 2600
        falsy(Client.Pump(now), "TTS floor extends beyond readable hold until speechFinished")
        EventBus.emit("PsychopatzCore.Voice.Lifecycle", {
            event = "speechFinished",
            utterance_id = published[1].messageID,
            conversation_id = "scene:tts-scene",
            speaker_id = "npc-tts",
        })
        falsy(Client.Pump(now), "TTS_FINISH_GAP_MS gap respected right after speechFinished")
        now = now + Client.TTS_FINISH_GAP_MS
        truthy(Client.Pump(now), "second scene turn publishes once TTS finish gap elapses")
        equal(#published, 2, "second TTS turn delivered sequentially via single queue")

        print("psychopatz_social_flavor_lanes_smoke: ok")
    end)

    T.test("social_memory_bank_migration", function()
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

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
        }

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
        local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
        local Authority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
        local GC = require "PsychopatzCore/Actors/PsychopatzActorGC"
        local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        -- 1. Legacy v2 per-relationship migration (5 contacts x 30 = 150 memories -> bounded memoryBank)
        local legacyRels = {}
        for c = 1, 5 do
            local ck = "player:mig:char" .. c
            local mems = {}
            for m = 1, 30 do
                mems[m] = {
                    id = string.format("legacy:%d:%d", c, m),
                    type = "help_" .. m,
                    retentionClass = "LONG",
                    salience = 100 + (m % 20),
                    approvalEffect = 2,
                    respectEffect = 1,
                    createdAt = 10 + m,
                }
            end
            legacyRels[ck] = {
                targetKey = ck,
                approval = 60,
                respect = 30,
                familiarity = 40,
                baselineApproval = 0,
                baselineRespect = 0,
                revision = 10,
                memories = mems,
            }
        end

        local seedReg = Actors.NewRegistry()
        local seedActor = assert(seedReg:Create({
            actorId = "actor:l3:legacy_migrated",
            identitySeed = "l3-leg",
        }))
        local compactLegacyActor = assert(Persistence.EncodeActor(seedActor))
        compactLegacyActor.social = {
            schemaVersion = 2,
            revision = 5,
            personality = { sociability = 0.7 },
            personalityOverrides = {},
            recentEventIDs = {},
            relationships = legacyRels,
            aliases = {},
            extensions = {},
        }

        local legacyWrapper = {
            schema = Persistence.SCHEMA,
            schemaVersion = Persistence.SCHEMA_VERSION_V2,
            revision = 3,
            actors = { compactLegacyActor },
            aliasMap = {},
            tombstones = {},
        }
        local legacyJson = assert(Json.Encode(legacyWrapper, Persistence.REGISTRY_JSON_LIMITS))
        local migReg = Actors.NewRegistry()
        local loadOk, loadReason = migReg:Load(legacyJson)
        truthy(loadOk, "legacy v2 registry loads cleanly: " .. tostring(loadReason))

        local migratedActor = assert(migReg:Get("actor:l3:legacy_migrated"))
        equal(migratedActor.social.schemaVersion, Social.SCHEMA_VERSION, "social upgraded to schemaVersion 3")
        truthy(type(migratedActor.social.memoryBank) == "table", "memoryBank populated")
        truthy(#migratedActor.social.memoryBank <= Social.MAX_LONG_MEMORIES,
            "150 legacy LONG memories collapsed to MAX_LONG_MEMORIES (56)")

        local baselinePromotedTotal = 0
        for c = 1, 5 do
            local ck = "player:mig:char" .. c
            equal(migratedActor.social.relationships[ck].memories, nil,
                "migrated relationship omits embedded memories")
            baselinePromotedTotal = baselinePromotedTotal
                + (tonumber(migratedActor.social.relationships[ck].baselineApproval) or 0)
        end
        truthy(baselinePromotedTotal > 0,
            "evicted legacy memories promoted deltas into target relationship baselines")

        local validMig, validMigErr = Social.Validate(migratedActor.social)
        truthy(validMig, "migrated state validates cleanly: " .. tostring(validMigErr))

        -- Validation fail-closed checks
        local badRelMem = Social.NewState()
        badRelMem.relationships["npc:bad:1"] = {
            targetKey = "npc:bad:1",
            approval = 0,
            respect = 0,
            familiarity = 0,
            revision = 0,
            memories = { { id = "bad:1" } },
        }
        local okBad1, errBad1 = Social.Validate(badRelMem)
        equal(okBad1, false)
        equal(errBad1, "relationship_memories_forbidden", "Validate forbids rel.memories")

        local badScene = Social.NewState()
        badScene.memoryBank[1] = { id = "scene:1", retentionClass = "SCENE", aboutKey = "npc:a:1" }
        local okBad2, errBad2 = Social.Validate(badScene)
        equal(okBad2, false)
        equal(errBad2, "memory_bank_scene_forbidden", "Validate forbids SCENE in memoryBank")

        local badDup = Social.NewState()
        badDup.memoryBank[1] = { id = "dup:1", retentionClass = "LONG", refStrength = "WEAK", aboutKey = "npc:a:1" }
        badDup.memoryBank[2] = { id = "dup:1", retentionClass = "LONG", refStrength = "WEAK", aboutKey = "npc:a:2" }
        local okBad3, errBad3 = Social.Validate(badDup)
        equal(okBad3, false)
        equal(errBad3, "memory_bank_duplicate_id", "Validate forbids duplicate memory ids")

        local badStrength = Social.NewState()
        badStrength.memoryBank[1] = { id = "rs:1", retentionClass = "LONG", refStrength = "INVALID", aboutKey = "npc:a:1" }
        local okBad4, errBad4 = Social.Validate(badStrength)
        equal(okBad4, false)
        equal(errBad4, "memory_bank_ref_strength_invalid", "Validate forbids unknown refStrength")

        local badOverflow = Social.NewState()
        for i = 1, Social.MAX_ANCHOR_MEMORIES + 1 do
            badOverflow.memoryBank[i] = {
                id = "anc:" .. i,
                retentionClass = "ANCHOR",
                refStrength = "STRONG",
                aboutKey = "npc:a:1",
            }
        end
        local okBad5, errBad5 = Social.Validate(badOverflow)
        equal(okBad5, false)
        equal(errBad5, "memory_bank_bucket_limit_exceeded", "Validate enforces anchor bucket limit")

        -- 2. 100-contact high-activity actor (100 contacts x 64 events = 6,400 events)
        local highReg = Actors.NewRegistry()
        local highActor = assert(highReg:Create({
            actorId = "actor:l3:high_contact",
            identitySeed = "l3-high",
        }))
        local state100 = Social.NewState()
        for c = 1, 100 do
            local ck = string.format("npc:hc:%03d", c)
            for m = 1, 64 do
                local cls = (m <= 16) and Social.RETENTION_SHORT or Social.RETENTION_LONG
                local rs = Social.REF_WEAK
                if m == 64 and c <= 12 then
                    cls = Social.RETENTION_ANCHOR
                    rs = Social.REF_STRONG
                end
                state100 = assert(Social.RecordAuthorizedEvent(state100, {
                    targetKey = ck,
                    eventID = string.format("hc:%d:%d", c, m),
                    type = "evt_" .. (m % 8),
                    retentionClass = cls,
                    refStrength = rs,
                    salience = 90 + (m % 15) + ((cls == Social.RETENTION_ANCHOR) and 110 or 0),
                    approvalDelta = 1,
                    familiarityDelta = 1,
                    createdAt = (c * 100) + m,
                    authority = "server",
                    authorized = true,
                    consolidate = false,
                }))
            end
        end
        highActor = assert(Authority.CommitSocial(
            highActor.actorId,
            state100,
            { Actors = { DefaultRegistry = highReg } },
            highActor.revision
        ))
        truthy(#highActor.social.memoryBank <= Social.MAX_ACTOR_MEMORIES,
            "100-contact actor memoryBank bounded <= 96 (actual=" .. tostring(#highActor.social.memoryBank) .. ")")

        local saved100 = assert(highReg:Save())
        local bytes100 = #saved100
        print(string.format("[L3 footprint] 100-contact 6400-event actor save = %d bytes (L0 baseline was 1606721 bytes)", bytes100))
        truthy(bytes100 < 50000,
            "100-contact actor save strictly < 50KB (actual=" .. tostring(bytes100) .. "B)")

        -- 3. FIFO-bounded ephemeral memory index cache (zero persisted keys)
        for idx = 1, Social.MAX_MEMORY_INDEX_CACHE + 8 do
            local sTemp = Social.NewState()
            sTemp = assert(Social.RecordAuthorizedEvent(sTemp, {
                targetKey = "npc:idx:" .. idx,
                eventID = "ev:idx:" .. idx,
                type = (idx % 2 == 0) and "trade_done" or "gift_given",
                retentionClass = Social.RETENTION_LONG,
                approvalDelta = 2,
                createdAt = idx,
                authority = "server",
                authorized = true,
            }))
            local byT = Social.GetMemoriesForTarget(sTemp, "npc:idx:" .. idx)
            local byC = Social.GetMemoriesByClass(sTemp, Social.RETENTION_LONG)
            local byE = Social.GetMemoriesByEvent(sTemp, (idx % 2 == 0) and "trade_done" or "gift_given")
            equal(#byT, 1, "index query byTarget returns 1")
            equal(#byC, 1, "index query byClass returns 1")
            equal(#byE, 1, "index query byEvent returns 1")
        end
        local idxStats = Social.GetMemoryIndexStats()
        equal(idxStats.cachedStates, Social.MAX_MEMORY_INDEX_CACHE,
            "FIFO cache capped at MAX_MEMORY_INDEX_CACHE (32)")
        equal(idxStats.persistedKeysAdded, false, "zero persisted index keys added to social state")
        equal(string.find(saved100, "\"byTarget\""), nil, "serialized JSON omits index keys")

        -- 4. Summary, hot snapshot, RemoveMemory, CompactHistoricalEdge, PruneDefaultEdges
        local apiState = Social.NewState()
        apiState = assert(Social.RecordAuthorizedEvent(apiState, {
            targetKey = "npc:api:friend",
            eventID = "ev:api:1",
            type = "saved_life",
            retentionClass = Social.RETENTION_ANCHOR,
            refStrength = Social.REF_STRONG,
            salience = 220,
            approvalDelta = 40,
            respectDelta = 20,
            familiarityDelta = 25,
            cooldownHours = 12,
            createdAt = 100,
            worldAgeHours = 100,
            authority = "server",
            authorized = true,
        }))
        apiState = assert(Social.RecordAuthorizedEvent(apiState, {
            targetKey = "npc:api:acquaintance",
            eventID = "ev:api:2",
            type = "greeting",
            retentionClass = Social.RETENTION_SHORT,
            refStrength = Social.REF_WEAK,
            approvalDelta = 0,
            respectDelta = 0,
            familiarityDelta = 2,
            createdAt = 100,
            authority = "server",
            authorized = true,
        }))
        local stats = assert(Social.GetActorMemoryStats(apiState))
        equal(stats.total, 2, "stats total")
        equal(stats.byClass.ANCHOR, 1, "stats anchor count")
        equal(stats.byClass.SHORT, 1, "stats short count")
        equal(stats.byRefStrength.STRONG, 1, "stats STRONG count")
        equal(stats.byRefStrength.WEAK, 1, "stats WEAK count")

        local sumOnly = assert(Social.GetRelationshipSummary(apiState, "npc:api:friend"))
        equal(sumOnly.memories, nil, "GetRelationshipSummary omits memories")
        local hotSnap = assert(Social.GetHotRelationshipSnapshot(apiState, "npc:api:friend"))
        equal(hotSnap.exists, true)
        equal(hotSnap.memoryCount, 1)
        equal(hotSnap.strongMemoryCount, 1)
        equal(hotSnap.recentMemories[1].id, "ev:api:1")

        local cliRem, cliRemErr = Social.RemoveMemory(apiState, "ev:api:2", "client")
        equal(cliRem, nil)
        equal(cliRemErr, "server_authority_required", "client RemoveMemory rejected")
        truthy(Social.RemoveMemory(apiState, "ev:api:2", "server"), "server RemoveMemory removes SHORT entry")
        equal(Social.PruneDefaultEdges(apiState), 1, "PruneDefaultEdges drops default zero-delta acquaintance edge")
        equal(apiState.relationships["npc:api:acquaintance"], nil, "acquaintance edge pruned")
        truthy(apiState.relationships["npc:api:friend"] ~= nil, "significant friend edge preserved")

        local compactedRel = assert(Social.CompactHistoricalEdge(apiState, "npc:api:friend", {
            lifecycleStatus = "TOMBSTONE",
            lifecycleRevision = 4,
            displayLabel = "Doc Hale",
            kind = "npc",
            reasonClass = "combat_death",
            retiredAt = 150,
        }))
        equal(compactedRel.historical, true, "CompactHistoricalEdge marks edge historical")
        equal(compactedRel.targetLifecycleStatus, "TOMBSTONE", "lifecycleStatus set")
        equal(compactedRel.targetLifecycleRevision, 4, "lifecycleRevision set")
        equal(compactedRel.historicalLabel, "Doc Hale", "historicalLabel bounded")
        equal(apiState.relationships["npc:api:friend"].cooldowns, nil, "runtime cooldowns stripped on historical edge")
        equal(apiState.relationships["npc:api:friend"].saturation, nil, "runtime saturation stripped on historical edge")

        -- 5. GC integration: refStrength distinguishes STRONG ANCHOR vs WEAK ANCHOR vs WEAK SHORT + roleRefs
        local gcReg = Actors.NewRegistry()
        local deadStrong = assert(gcReg:Create({ actorId = "actor:l3:dead_strong", identitySeed = "ds" }))
        local deadWeakAnchor = assert(gcReg:Create({ actorId = "actor:l3:dead_weak_anchor", identitySeed = "dwa" }))
        local deadWeakShort = assert(gcReg:Create({ actorId = "actor:l3:dead_weak_short", identitySeed = "dws" }))
        local deadSubjectStrong = assert(gcReg:Create({ actorId = "actor:l3:dead_subj_strong", identitySeed = "dss" }))
        local deadRoleWeak = assert(gcReg:Create({ actorId = "actor:l3:dead_role_weak", identitySeed = "drw" }))

        local keeper = assert(gcReg:Create({ actorId = "actor:l3:keeper", identitySeed = "kp" }))
        local ks = Social.NewState()
        ks = assert(Social.RecordAuthorizedEvent(ks, {
            targetKey = "actor:l3:dead_strong",
            eventID = "ev:gc:strong",
            type = "betrayal",
            retentionClass = Social.RETENTION_ANCHOR,
            refStrength = Social.REF_STRONG,
            salience = 230,
            approvalDelta = -60,
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        ks = assert(Social.RecordAuthorizedEvent(ks, {
            targetKey = "actor:l3:dead_weak_anchor",
            eventID = "ev:gc:weak_anchor",
            type = "solemn_memorial",
            retentionClass = Social.RETENTION_ANCHOR,
            refStrength = Social.REF_WEAK,
            salience = 210,
            approvalDelta = 10,
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        ks = assert(Social.RecordAuthorizedEvent(ks, {
            targetKey = "actor:l3:dead_weak_short",
            eventID = "ev:gc:weak_short",
            type = "small_talk",
            retentionClass = Social.RETENTION_SHORT,
            refStrength = Social.REF_WEAK,
            approvalDelta = 2,
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        ks = assert(Social.RecordAuthorizedEvent(ks, {
            targetKey = "actor:l3:dead_strong",
            eventID = "ev:gc:roles",
            type = "witnessed_crime",
            retentionClass = Social.RETENTION_ANCHOR,
            refStrength = Social.REF_STRONG,
            subjectKey = "actor:l3:dead_subj_strong",
            roleRefs = {
                witness = { ref = "actor:l3:dead_role_weak", refStrength = "WEAK", label = "Witness Lee" },
            },
            salience = 225,
            approvalDelta = -20,
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        keeper = assert(Authority.CommitSocial(
            keeper.actorId,
            ks,
            { Actors = { DefaultRegistry = gcReg } },
            keeper.revision
        ))

        assert(gcReg:Retire(deadStrong.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(gcReg:Retire(deadWeakAnchor.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(gcReg:Retire(deadWeakShort.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(gcReg:Retire(deadSubjectStrong.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(gcReg:Retire(deadRoleWeak.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))

        local gcRes = assert(GC.RunFull(gcReg, { authority = "server", now = 200 }))
        equal(gcRes.purgedCount, 3, "deadWeakAnchor, deadWeakShort, deadRoleWeak purged; strong targets retained")
        truthy(gcReg:GetTombstone(deadStrong.actorId), "STRONG ANCHOR retains deadStrong tombstone")
        truthy(gcReg:GetTombstone(deadSubjectStrong.actorId), "STRONG subjectKey retains deadSubjectStrong tombstone")
        equal(gcReg:GetTombstone(deadWeakAnchor.actorId), nil, "WEAK ANCHOR does NOT pin deadWeakAnchor forever")
        equal(gcReg:GetTombstone(deadWeakShort.actorId), nil, "WEAK SHORT does NOT pin deadWeakShort")
        equal(gcReg:GetTombstone(deadRoleWeak.actorId), nil, "WEAK roleRef does NOT pin deadRoleWeak")

        local keeperAfter = assert(gcReg:Get(keeper.actorId))
        equal(keeperAfter.social.relationships["actor:l3:dead_weak_short"], nil,
            "OnBeforePurge removes weak dead edge")
        local foundWeakAnchorMem, foundWeakShortMem, foundRolesMem = nil, false, nil
        for _, mem in ipairs(keeperAfter.social.memoryBank) do
            if mem.id == "ev:gc:weak_anchor" then foundWeakAnchorMem = mem end
            if mem.id == "ev:gc:weak_short" then foundWeakShortMem = true end
            if mem.id == "ev:gc:roles" then foundRolesMem = mem end
        end
        truthy(foundWeakAnchorMem, "degraded ANCHOR narrative consequence preserved in memoryBank")
        equal(foundWeakAnchorMem.aboutKey, nil, "weak anchor aboutKey degraded to nil")
        equal(foundWeakAnchorMem.aboutDegraded, true, "aboutDegraded flag recorded")
        equal(foundWeakAnchorMem.refStrength, Social.REF_LABEL_ONLY, "refStrength downgraded to LABEL_ONLY")
        equal(foundWeakShortMem, false, "trivial SHORT weak memory removed from memoryBank on purge")
        truthy(foundRolesMem and foundRolesMem.roleRefs.witness.ref == nil
            and foundRolesMem.roleRefs.witness.label == "Witness Lee",
            "WEAK roleRef degraded to label-only on purge")

        -- Authority RemoveMemory + _G.next=nil Save/Load roundtrip parity
        local authTest = assert(gcReg:Create({ actorId = "actor:l3:auth_mem", identitySeed = "am" }))
        local committed = assert(Authority.RecordAuthorizedEvent(authTest.actorId, {
            targetKey = "player:acc:uuid1",
            eventID = "ev:auth:rm1",
            type = "chat",
            retentionClass = Social.RETENTION_LONG,
            refStrength = Social.REF_WEAK,
            approvalDelta = 5,
            createdAt = 10,
            authority = "server",
            authorized = true,
        }, { Actors = { DefaultRegistry = gcReg } }, authTest.revision))
        local hotBefore = assert(Authority.GetHotRelationshipSnapshot(
            authTest.actorId, "player:acc:uuid1", {}, { Actors = { DefaultRegistry = gcReg } }))
        equal(hotBefore.memoryCount, 1)
        assert(Authority.RemoveMemory(authTest.actorId, "ev:auth:rm1",
            { Actors = { DefaultRegistry = gcReg } }, committed.revision))
        local hotAfter = assert(Authority.GetHotRelationshipSnapshot(
            authTest.actorId, "player:acc:uuid1", {}, { Actors = { DefaultRegistry = gcReg } }))
        equal(hotAfter.memoryCount, 0, "Authority.RemoveMemory removed memory")

        local realNext = _G.next
        _G.next = nil
        local okSave, savedRoundtrip = pcall(function()
            return gcReg:Save()
        end)
        _G.next = realNext
        truthy(okSave and type(savedRoundtrip) == "string",
            "Registry:Save works cleanly under _G.next = nil: " .. tostring(savedRoundtrip))

        local reloaded = Actors.NewRegistry()
        local rOk, rErr = reloaded:Load(savedRoundtrip)
        truthy(rOk, "reloaded L3 registry: " .. tostring(rErr))
        local rk = assert(reloaded:Get(keeper.actorId))
        equal(rk.social.schemaVersion, 3, "reloaded keeper keeps schemaVersion 3")
        truthy(#rk.social.memoryBank >= 2, "reloaded memoryBank preserves surviving & degraded consequences")

        print("psychopatz_social_memory_bank_migration_smoke: PASS")
    end)

    T.test("social_mp_continuity_matrix", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CORE_ROOT = T.layerRoot("common_shared")
        local CORE_42_ROOT = T.layerRoot("runtime_shared")
        package.path = CORE_ROOT .. "?.lua;" .. CORE_42_ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            transmit = function() end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        local serverFlag = true
        local clientFlag = false
        isServer = function() return serverFlag end
        isClient = function() return clientFlag end

        local worldHours = 100
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local Social = Actors.Social
        local Authority = Actors.SocialAuthority
        local PlayerIdentity = Actors.PlayerIdentity
        local Projection = Actors.Projection
        local Provider = Actors.Provider
        local SocialPolicy = Actors.SocialPolicy
        SocialPolicy.RegisterRegistry(require "PsychopatzCore/SocialPolicy/Registry")

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.RuntimeRole = RuntimeRole

        -- =========================================================================
        -- MATRIX 1: Core-only (PNC = nil, DTCommon = nil)
        -- =========================================================================
        equal(PNC, nil, "Matrix 1 requires PNC == nil")
        equal(DTCommon, nil, "Matrix 1 requires DTCommon == nil")

        local reg = Actors.NewRegistry()
        Actors.DefaultRegistry = reg
        Actors.RuntimeStore.Attach(reg)

        local coreActor = assert(reg:Create({
            actorId = "actor:p7:core_only",
            identitySeed = "p7-core-only",
            world = { mode = "anchor", anchor = { x = 1000, y = 2000, z = 0 } },
            providerLease = { leaseID = "lease:p7:core", provider = "PsychopatzCore", owner = "PsychopatzCore", state = "abstract" },
        }))
        local initialRevision = coreActor.revision
        equal(initialRevision, 1, "initial core actor revision is 1")

        -- Pure client rejects every authoritative social mutation
        serverFlag = false
        clientFlag = true
        equal(RuntimeRole.AllowsServerCode(), false, "pure client disallows server social authority")

        local mutRes, mutReason = Authority.RecordAuthorizedEvent(coreActor.actorId, {
            targetKey = "player:acc:char_1",
            eventID = "ev:p7:client_attempt",
            type = "favor",
            approvalDelta = 10,
            authority = "server",
            authorized = true,
        }, PsychopatzCore, coreActor.revision)
        equal(mutRes, nil, "client RecordAuthorizedEvent rejected")
        equal(mutReason, "server_authority_required", "client RecordAuthorizedEvent rejection reason")

        local patchRes, patchReason = Authority.SetPersonality(coreActor.actorId, { greed = 0.9 }, PsychopatzCore, coreActor.revision)
        equal(patchRes, nil, "client SetPersonality rejected")
        equal(patchReason, "server_authority_required", "client SetPersonality reason")

        local extRes, extReason = Authority.SetExtension(coreActor.actorId, "player:acc:char_1", "Ext", { flag = true }, PsychopatzCore, coreActor.revision)
        equal(extRes, nil, "client SetExtension rejected")
        equal(extReason, "server_authority_required", "client SetExtension reason")
        equal(Authority.MigrateAliases, nil, "retired Authority.MigrateAliases absent")

        local afterClientGet = assert(reg:Get(coreActor.actorId))
        equal(afterClientGet.revision, initialRevision, "rejected client mutations do not advance actor revision")
        equal(afterClientGet.social.revision, 0, "rejected client mutations do not advance social revision")

        -- Server authorized event commit + replay idempotency + private-state projection omission
        serverFlag = true
        clientFlag = false
        local committedCore = assert(Authority.RecordAuthorizedEvent(coreActor.actorId, {
            targetKey = "player:acc:char_1",
            eventID = "ev:p7:core:1",
            type = "favor",
            approvalDelta = 8,
            respectDelta = 4,
            familiarityDelta = 3,
            createdAt = worldHours,
            worldAgeHours = worldHours,
            authority = "server",
            authorized = true,
        }, PsychopatzCore, afterClientGet.revision))

        local revAfterFirst = committedCore.social.revision
        truthy(revAfterFirst >= 1, "server authorized commit increments social revision")

        local replayRes, replayReason = Authority.RecordAuthorizedEvent(committedCore.actorId, {
            targetKey = "player:acc:char_1",
            eventID = "ev:p7:core:1",
            type = "favor",
            approvalDelta = 8,
            createdAt = worldHours,
            authority = "server",
            authorized = true,
        }, PsychopatzCore, committedCore.revision)
        equal(replayRes, nil, "replayed eventID rejected")
        equal(replayReason, "duplicate_event", "replayed eventID reason")

        local projected = assert(Projection.ProjectActor(committedCore, worldHours, { position = { x = 1000, y = 2000, z = 0 } }))
        equal(projected.actorID, coreActor.actorId, "client projection keeps canonical actorID")
        equal(projected.social, nil, "client actor projection omits private social graph")
        equal(projected.relationships, nil, "client actor projection omits raw relationships")
        equal(projected.memories, nil, "client actor projection omits raw memories")

        -- =========================================================================
        -- MATRIX 2: Core + DTCommon + DTAbstract (PNC = nil)
        -- =========================================================================
        local DT_COMMON_SHARED = "../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime() .. "/media/lua/shared/"
        local DT_COMMON_COMMON = "../DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/"
        local DT_HOOMANS_SERVER = "../DynamicTrading/Contents/mods/DTHoomans/" .. T.runtime() .. "/media/lua/server/"
        package.path = DT_COMMON_COMMON .. "?.lua;" .. DT_COMMON_SHARED .. "?.lua;" .. DT_HOOMANS_SERVER .. "?.lua;" .. package.path

        local dtPolicyReg = require "DTCommon/SocialPolicy/Registry"
        SocialPolicy.RegisterRegistry(dtPolicyReg)

        local function dtFile(rel)
            return "../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime() .. "/media/lua/shared/" .. rel
        end
        dofile(dtFile("DTCommon/00_DTCommon_Init.lua"))
        dofile(dtFile("DTCommon/DTCommon_Storage.lua"))
        dofile(dtFile("DTCommon/DTCommon_TraderSupport.lua"))
        dofile(dtFile("DTCommon/DTCommon_TraderStock.lua"))
        dofile(dtFile("DTCommon/DTCommon_CoreActorPolicy.lua"))
        dofile(dtFile("DTCommon/DTCommon_MarketPricing.lua"))
        dofile(dtFile("DTCommon/DTCommon_TraderRegistry.lua"))

        equal(PNC, nil, "Matrix 2 keeps PNC == nil")

        local mpPlayerModData = { PNC_CharacterUUID = "char_mp_p7" }
        PlayerIdentity.RegisterIssuedIdentity("char_mp_p7", "SurvivorP7", { source = "p7_matrix" })
        local mpPlayer = {
            getUsername = function() return "SurvivorP7" end,
            getOnlineID = function() return 41 end,
            getModData = function() return mpPlayerModData end,
        }
        local canonicalPlayerKey = assert(PlayerIdentity.GetTargetKey(mpPlayer))

        local sharedTraderActor = assert(reg:Create({
            actorId = "actor:p7:shared_trader",
            identitySeed = "p7-shared-trader",
            world = { mode = "anchor", anchor = { x = 1500, y = 2500, z = 0 } },
            providerLease = {
                leaseID = "lease:p7:shared_trader",
                provider = "DTAbstract",
                owner = "dtcommon:trader_world",
                state = "abstract",
            },
            social = Social.NewState({ personality = { greed = 0.25, sociability = 0.8, forgiveness = 0.7 } }),
        }))

        local traderID, traderRec = DTCommon.TraderService.Create({
            traderID = "trader:p7:shared",
            displayName = "Morgan P7",
            archetype = "General",
            stock = { ["Base.WaterBottle"] = 4 },
            budget = 250,
            actorID = sharedTraderActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        truthy(traderID == "trader:p7:shared" and traderRec, "DT trader created with canonical Core actorID")
        traderRec.ca = traderRec.ca or {}
        traderRec.ca.returnProviderID = "DTAbstract"

        -- Pure client cannot emit trade social event
        serverFlag = false
        clientFlag = true
        local dtClientRes, dtClientReason = DTCommon.CoreActorPolicy.RecordTradeEvent(traderRec, mpPlayer, {
            requestID = "p7-client-forged",
            totalValue = 120,
        })
        equal(dtClientRes, nil, "DT trade social mutation rejected on pure client")
        equal(dtClientReason, "server_authority_required", "DT client rejection preserves server_authority_required")

        -- Server records remote abstract radio trade while PNC == nil
        serverFlag = true
        clientFlag = false
        local sAfterTrade1 = assert(DTCommon.CoreActorPolicy.RecordTradeEvent(traderRec, mpPlayer, {
            requestID = "p7-dt-1",
            totalValue = 220,
            createdAt = worldHours,
        }))
        local dtReplay, dtReplayReason = DTCommon.CoreActorPolicy.RecordTradeEvent(traderRec, mpPlayer, {
            requestID = "p7-dt-1",
            totalValue = 220,
            createdAt = worldHours,
        })
        equal(dtReplay, nil, "DT trade requestID replay rejected")
        equal(dtReplayReason, "duplicate_event", "DT trade replay reason")

        local priceCtxDT = DTCommon.MarketPricing.BuildContext(traderRec, mpPlayer)
        truthy(priceCtxDT.relationshipRevision >= 1, "DT Pricing.BuildContext reflects server-recorded Core social revision")
        truthy(priceCtxDT.totalTrades == 1, "DT Pricing.BuildContext sees exact trade count without PNC")

        -- =========================================================================
        -- MATRIX 3: Core + Project Hoomans reconnect & alias convergence
        -- =========================================================================
        local savedDT = DTCommon
        DTCommon = nil

        local PNC_SHARED = "../ProjectHoomans/Contents/mods/ProjectHoomans/" .. T.runtime() .. "/media/lua/shared/"
        local PNC_COMMON = "../ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/"
        package.path = PNC_COMMON .. "?.lua;" .. PNC_SHARED .. "?.lua;" .. package.path

        SocialPolicy.RegisterRegistry(require "PNC/SocialPolicy/Registry")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_EntityRef.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipMath.lua")
        dofile(PNC_SHARED .. "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")

        local reconnectActor = assert(reg:Create({
            actorId = "actor:p7:hoomans_reconnect",
            identitySeed = "p7-reconnect",
            social = Social.NewState({
                relationships = {
                    [canonicalPlayerKey] = {
                        approval = 14,
                        respect = 6,
                        familiarity = 9,
                        revision = 2,
                        memories = {
                            {
                                id = "mem:p7:canonical",
                                type = "treated_wound",
                                retentionClass = Social.RETENTION_LONG,
                                salience = 150,
                                createdAt = 50,
                                approvalEffect = 5,
                                respectEffect = 2,
                            },
                        },
                    },
                },
            }),
        }))

        -- Player reconnects with new onlineID = 88 while retaining issued char_mp_p7 UUID
        local reconnectedPlayer = {
            getUsername = function() return "SurvivorP7" end,
            getOnlineID = function() return 88 end,
            getModData = function() return mpPlayerModData end,
        }
        local reconnectKey = assert(PlayerIdentity.GetTargetKey(reconnectedPlayer))
        equal(reconnectKey, canonicalPlayerKey, "reconnect resolves same canonical UUID target key despite onlineID change")

        local canonicalRel = assert(Social.Get(reconnectActor.social, reconnectKey))
        equal(canonicalRel.approval, 14, "canonical UUID relationship approval preserved across reconnect")
        equal(#canonicalRel.memories, 1, "canonical memory preserved across reconnect")

        -- =========================================================================
        -- MATRIX 4: Combined Core + ProjectHoomans + DTCommon + DTAbstract + DTHoomans
        -- =========================================================================
        DTCommon = savedDT
        dofile("../DynamicTrading/Contents/mods/DTHoomans/" .. T.runtime() .. "/media/lua/server/DTHoomans/DTHoomans_ProviderRuntime.lua")

        local hoomansRecords = {}
        PNC.Registry = {
            Get = function(id) return hoomansRecords[id] end,
            AddRecord = function(rec)
                hoomansRecords[rec.id or rec.coreActorID] = rec
                return true
            end,
            GetLiveZombie = function() return nil end,
            MarkDirty = function() end,
        }
        PNC.Persistence.CoreProvider = {
            Dematerialize = function(actor, _, options)
                local demat, dReason = Provider.Dematerialize(actor, {
                    provider = options and options.provider or "DTHoomans",
                    owner = options and options.owner or "dthoomans:runtime",
                    now = options and options.now or worldHours,
                })
                if not demat then return nil, dReason end
                return { actor = demat }
            end,
        }

        -- Transition trader: DTAbstract -> DTHoomans (materialized)
        worldHours = worldHours + 2
        local preMatActor = assert(reg:Get(sharedTraderActor.actorId))
        local revBeforeMat = preMatActor.social.revision
        local switchedToHoomans = assert(Provider.Switch(preMatActor, {
            provider = "DTHoomans",
            owner = "dthoomans:runtime",
            handoffFrom = "dtcommon:trader_world",
            now = worldHours,
        }))
        local materializedActor = assert(Provider.Materialize(switchedToHoomans, {
            provider = "DTHoomans",
            owner = "dthoomans:runtime",
            bodyID = "zombie:p7:trader",
            now = worldHours,
        }))
        local committedMat = assert(reg:Commit(sharedTraderActor.actorId, {
            providerLease = materializedActor.providerLease,
        }, preMatActor.revision))
        equal(committedMat.actorId, "actor:p7:shared_trader", "canonical actorId preserved across materialization")

        -- Materialize Hoomans view of actor social and add a Hoomans event
        hoomansRecords[committedMat.actorId] = {
            id = committedMat.actorId,
            coreActorID = committedMat.actorId,
            social = PNC.Persistence.CoreSocial.FromCoreSocial(committedMat.social),
        }
        local hRel = hoomansRecords[committedMat.actorId].social.relationships[canonicalPlayerKey]
        truthy(hRel ~= nil, "materialized Hoomans record sees DTAbstract trade relationship")
        hRel.approval = hRel.approval + 6
        hRel.respect = hRel.respect + 4
        hRel.memories[#hRel.memories + 1] = {
            id = "hoomans:p7:escort",
            eventID = "hoomans:p7:escort",
            type = "treated_wound",
            retentionClass = Social.RETENTION_LONG,
            salience = 160,
            createdAt = worldHours,
            approvalEffect = 6,
            respectEffect = 4,
            strength = 1.0,
        }
        hRel.revision = (tonumber(hRel.revision) or 0) + 1
        hoomansRecords[committedMat.actorId].social.recentEventIDs = hoomansRecords[committedMat.actorId].social.recentEventIDs or {}
        hoomansRecords[committedMat.actorId].social.recentEventIDs[#hoomansRecords[committedMat.actorId].social.recentEventIDs + 1] = "hoomans:p7:escort"

        -- Dematerialize back to DTAbstract via DTHoomans.ProviderRuntime (triggers PNC.Persistence.CoreSocial.SyncToCore)
        worldHours = worldHours + 2
        local dematResult, dematErr = DTHoomans.ProviderRuntime.DematerializeTrader(traderID, {
            returnProviderID = "DTAbstract",
            now = worldHours,
        })
        truthy(dematResult, dematErr)

        local afterDematActor = assert(reg:Get(sharedTraderActor.actorId))
        equal(afterDematActor.actorId, "actor:p7:shared_trader", "canonical actorId preserved across dematerialization")
        equal(afterDematActor.providerLease.provider, "DTAbstract", "providerLease returned cleanly to DTAbstract")
        truthy(afterDematActor.social.revision > revBeforeMat, "social.revision strictly advanced after Hoomans->DTAbstract dematerialization")

        -- Record another abstract radio trade after dematerialization
        worldHours = worldHours + 1
        local afterPostDematSocial = assert(DTCommon.CoreActorPolicy.RecordTradeEvent(traderRec, mpPlayer, {
            requestID = "p7-dt-2",
            totalValue = 180,
            createdAt = worldHours,
        }))
        local finalActor = assert(reg:Get(sharedTraderActor.actorId))
        truthy(finalActor.social.revision > afterDematActor.social.revision, "post-dematerialization trade increments social.revision monotonically")

        local finalRel = assert(Social.Get(afterPostDematSocial, canonicalPlayerKey))
        truthy(finalRel.extensions and finalRel.extensions.DynamicTrading
            and finalRel.extensions.DynamicTrading.totalTrades == 2,
            "DynamicTrading totalTrades preserved accurately across DTAbstract -> DTHoomans -> DTAbstract")

        local foundDT, foundHoomans = false, false
        for _, mem in ipairs(finalRel.memories or {}) do
            if mem.type == "trade.fair_high_value" or mem.id == "dt:trade:p7-dt-1" or mem.lastEventID == "dt:trade:p7-dt-2" then
                foundDT = true
            end
            if mem.id == "hoomans:p7:escort" then
                foundHoomans = true
            end
        end
        truthy(foundDT and foundHoomans, "both DT and Hoomans memories coexist on the same Core relationship after full round-trip")

        -- Save and reload registry preserves everything identically
        local savedBlob = assert(reg:Save())
        local reloadedReg = Actors.NewRegistry()
        local loadOk, loadReason = reloadedReg:Load(savedBlob)
        truthy(loadOk, loadReason)
        local reloadedActor = assert(reloadedReg:Get(sharedTraderActor.actorId))
        equal(reloadedActor.social.revision, finalActor.social.revision, "reloaded social revision matches saved state")
        local reloadedRel = assert(Social.Get(reloadedActor.social, canonicalPlayerKey))
        equal(reloadedRel.extensions.DynamicTrading.totalTrades, 2, "reloaded DynamicTrading extension preserved")
        equal(reloadedRel.approval, finalRel.approval, "reloaded combined approval preserved")

        PNC = nil
        DTCommon = nil
        DTHoomans = nil

        print("PASS psychopatz_social_mp_continuity_matrix_smoke")
    end)

    T.test("social_policy_reference_strength", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CORE_ROOT = T.layerRoot("common_shared")
        local HOOM_ROOT = "../ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/"
        local DT_ROOT = "../DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/"
        package.path = CORE_ROOT .. "?.lua;" .. HOOM_ROOT .. "?.lua;" .. DT_ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
        }

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
        local SocialPolicy = require "PsychopatzCore/Actors/PsychopatzSocialPolicy"
        local Authority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
        local GC = require "PsychopatzCore/Actors/PsychopatzActorGC"

        require "PNC/SocialPolicy/Registry"
        require "DTCommon/SocialPolicy/Registry"

        -- 1. Verify compiled policy metadata across Core, ProjectHoomans, and DTCommon
        local greetingSpec = assert(SocialPolicy.Resolve("social.greeting"))
        equal(greetingSpec.refStrength, "WEAK", "Core greeting refStrength")
        equal(greetingSpec.references.degradeOnPurge, "DROP", "Core greeting degradeOnPurge")

        local assistanceSpec = assert(SocialPolicy.Resolve("social.assistance"))
        equal(assistanceSpec.refStrength, "WEAK", "Core assistance refStrength")
        equal(assistanceSpec.sourceRefStrength, "WEAK", "Core assistance sourceRefStrength")
        equal(assistanceSpec.references.degradeOnPurge, "LABEL_ONLY", "Core assistance degradeOnPurge")

        local betrayalSpec = assert(SocialPolicy.Resolve("social.betrayal_anchor"))
        equal(betrayalSpec.refStrength, "STRONG", "Core betrayal refStrength")
        equal(betrayalSpec.sourceRefStrength, "WEAK", "Core betrayal sourceRefStrength")
        equal(betrayalSpec.references.maxStrongRefs, 1, "Core betrayal maxStrongRefs")
        equal(betrayalSpec.references.degradeOnPurge, "KEEP_HISTORICAL", "Core betrayal degradeOnPurge")

        local woundSpec = assert(SocialPolicy.Resolve("treated_wound"))
        equal(woundSpec.refStrength, "WEAK", "Hoomans treated_wound refStrength")

        local friendshipSpec = assert(SocialPolicy.Resolve("friendship_established"))
        equal(friendshipSpec.refStrength, "STRONG", "Hoomans friendship_established refStrength")
        equal(friendshipSpec.sourceRefStrength, "WEAK", "Hoomans friendship sourceRefStrength")

        local tradeSpec = assert(SocialPolicy.Resolve("commercial_trade"))
        equal(tradeSpec.refStrength, "WEAK", "DT commercial_trade refStrength")
        equal(tradeSpec.references.degradeOnPurge, "LABEL_ONLY", "DT commercial_trade degradeOnPurge")

        local dtBetraySpec = assert(SocialPolicy.Resolve("trade.betrayal_or_hostile"))
        equal(dtBetraySpec.refStrength, "STRONG", "DT betrayal refStrength")
        equal(dtBetraySpec.sourceRefStrength, "WEAK", "DT betrayal sourceRefStrength")

        -- 2. RecordAuthorizedEvent inherits refStrength and sourceRefStrength from policy + invalid fails closed
        local state = Social.NewState()
        state = assert(Social.RecordAuthorizedEvent(state, {
            targetKey = "player:acc1:cust1",
            eventID = "ev:pol:trade1",
            type = "commercial_trade",
            sourceMode = "direct",
            createdAt = 10,
            authority = "server",
            authorized = true,
        }))
        equal(state.memoryBank[1].refStrength, "WEAK", "commercial_trade memory inherits policy refStrength=WEAK")

        local badState, badReason = Social.RecordAuthorizedEvent(state, {
            targetKey = "player:acc1:cust1",
            eventID = "ev:pol:bad",
            type = "commercial_trade",
            refStrength = "BOGUS",
            createdAt = 11,
            authority = "server",
            authorized = true,
        })
        equal(badState, nil, "invalid explicit refStrength rejected")
        equal(badReason, "ref_strength_invalid", "invalid refStrength failure reason")

        -- 3. GC enforces compiled policy reference strengths
        local reg = Actors.NewRegistry()
        local deadCustomer = assert(reg:Create({ actorId = "actor:l4:dead_cust", identitySeed = "dc" }))
        local deadBetrayer = assert(reg:Create({ actorId = "actor:l4:dead_betrayer", identitySeed = "db" }))
        local deadInformant = assert(reg:Create({ actorId = "actor:l4:dead_informant", identitySeed = "di" }))
        local observer = assert(reg:Create({ actorId = "actor:l4:observer", identitySeed = "obs" }))

        local obsSocial = Social.NewState()
        obsSocial = assert(Social.RecordAuthorizedEvent(obsSocial, {
            targetKey = deadCustomer.actorId,
            eventID = "ev:l4:trade",
            type = "commercial_trade",
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        obsSocial = assert(Social.RecordAuthorizedEvent(obsSocial, {
            targetKey = deadBetrayer.actorId,
            eventID = "ev:l4:betray",
            type = "social.betrayal_anchor",
            sourceMode = "hearsay",
            sourceKey = deadInformant.actorId,
            createdAt = 50,
            authority = "server",
            authorized = true,
        }))
        observer = assert(Authority.CommitSocial(
            observer.actorId,
            obsSocial,
            { Actors = { DefaultRegistry = reg } },
            observer.revision
        ))

        assert(reg:Retire(deadCustomer.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(reg:Retire(deadBetrayer.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(reg:Retire(deadInformant.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))

        local gcRes = assert(GC.RunFull(reg, { authority = "server", now = 200 }))
        equal(gcRes.purgedCount, 2, "deadCustomer (WEAK trade) and deadInformant (WEAK source) purged; deadBetrayer retained")
        truthy(reg:GetTombstone(deadBetrayer.actorId), "STRONG betrayal policy retains deadBetrayer")
        equal(reg:GetTombstone(deadCustomer.actorId), nil, "WEAK commercial_trade does NOT pin deadCustomer")
        equal(reg:GetTombstone(deadInformant.actorId), nil, "WEAK sourceRefStrength does NOT pin deadInformant")

        local updatedObserver = assert(reg:Get(observer.actorId))
        equal(updatedObserver.social.relationships[deadCustomer.actorId], nil,
            "deadCustomer weak trade edge compacted on purge")
        equal(#updatedObserver.social.memoryBank, 1, "only betrayal anchor remains after weak trade purged")
        equal(updatedObserver.social.memoryBank[1].id, "ev:l4:betray")
        equal(updatedObserver.social.memoryBank[1].sourceKey, nil, "weak informant sourceKey degraded on purge")
        equal(updatedObserver.social.memoryBank[1].sourceDegraded, true, "sourceDegraded set on informant purge")

        print("psychopatz_social_policy_reference_strength_smoke: PASS")
    end)

    T.test("social_retention_consolidation", function()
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

        local function near(actual, expected, eps, label)
            if math.abs((tonumber(actual) or 0) - expected) > (eps or 0.001) then
                error((label or "near") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        local Authority = Actors.SocialAuthority
        local Persistence = Actors.Persistence
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        -- 1. ParseTargetKey across actor/npc/player/steam
        local pActor = Social.ParseTargetKey("actor:dt:world:7")
        truthy(pActor and pActor.kind == "actor" and pActor.id == "dt:world:7", "parse actor key")
        local pPlayer3 = Social.ParseTargetKey("player:sp_slot_1:char_abc")
        truthy(pPlayer3 and pPlayer3.kind == "player" and pPlayer3.accountIdentity == "sp_slot_1"
            and pPlayer3.characterUUID == "char_abc", "parse 3-segment player key")
        local pPlayer2 = Social.ParseTargetKey("player:online:9")
        truthy(pPlayer2 and pPlayer2.kind == "player", "parse legacy 2/3 segment player key")
        equal(Social.ParseTargetKey("   "), nil, "whitespace target rejected")

        -- 2. Default-omission invariant preserved
        local reg = Actors.NewRegistry()
        local emptyActor = assert(reg:Create({ actorId = "actor:p2:empty", identitySeed = "p2-empty" }))
        local compactEmpty = assert(Persistence.EncodeActor(emptyActor))
        equal(compactEmpty.social, nil, "default social still omitted in compact persistence")

        -- 3. SCENE retention never persists
        local s = Social.NewState({ personality = { forgiveness = 0.2, sociability = 0.8 } })
        s = assert(Social.RecordAuthorizedEvent(s, {
            targetKey = "player:acc1:char1",
            eventID = "ev:scene:1",
            type = "ambient_greeting",
            retentionClass = Social.RETENTION_SCENE,
            approvalDelta = 2,
            familiarityDelta = 1,
            createdAt = 10,
            authority = "server",
            authorized = true,
        }))
        local rel1 = Social.Get(s, "player:acc1:char1")
        equal(rel1.approval, 2, "SCENE delta applied to relationship score")
        equal(#rel1.memories, 0, "SCENE memory never persisted in relationship.memories")

        -- 4. Consolidation of repeated equivalent events within cap
        for i = 1, 25 do
            s = assert(Social.RecordAuthorizedEvent(s, {
                targetKey = "player:acc1:char1",
                eventID = "ev:trade:" .. i,
                type = "commercial_trade",
                retentionClass = Social.RETENTION_LONG,
                consolidationFamily = "dt:trade:routine",
                maxConsolidatedApproval = 10,
                maxConsolidatedFamiliarity = 15,
                approvalDelta = 1,
                respectDelta = 0,
                familiarityDelta = 1,
                createdAt = 20 + i,
                salience = 110,
                authority = "server",
                authorized = true,
                tags = { trade = true },
            }))
        end
        local relConsol = Social.Get(s, "player:acc1:char1")
        equal(#relConsol.memories, 1, "25 repeated trades consolidated into 1 memory slot")
        equal(relConsol.memories[1].count, 25, "consolidated count tracked")
        equal(relConsol.memories[1].firstCreatedAt, 21, "firstCreatedAt preserved")
        equal(relConsol.memories[1].createdAt, 45, "latest createdAt updated")
        equal(relConsol.approval, 12, "consolidated approval capped (+2 SCENE + 10 cap = 12)")
        equal(relConsol.familiarity, 16, "consolidated familiarity capped (+1 SCENE + 15 cap = 16)")

        -- 5. SHORT lazy decay with zero per-tick loop + RecalculateRelationship
        s = assert(Social.RecordAuthorizedEvent(s, {
            targetKey = "player:acc2:char2",
            eventID = "ev:short:1",
            type = "minor_insult",
            retentionClass = Social.RETENTION_SHORT,
            approvalDelta = -10,
            respectDelta = -5,
            familiarityDelta = 2,
            createdAt = 100,
            decayPerDay = 1.0,
            salience = 90,
            authority = "server",
            authorized = true,
        }))
        local memShort = Social.Get(s, "player:acc2:char2").memories[1]
        near(Social.CalculateMemoryStrength(memShort, 112), 0.5, 0.001, "12h decay = 0.5 strength")
        near(Social.CalculateMemoryStrength(memShort, 124), 0.0, 0.001, "24h decay = 0.0 expired")
        local projAt12 = Social.QueryCandidateProjection(s, "player:acc2:char2", { worldAgeHours = 112 })
        equal(projAt12.activeMemoryCount, 1, "active at 12h")
        local projAt24 = Social.QueryCandidateProjection(s, "player:acc2:char2", { worldAgeHours = 124 })
        equal(projAt24.activeMemoryCount, 0, "lazily expired at 24h on query without mutating store")

        -- 6. ANCHOR cap (MAX_ANCHOR_MEMORIES = 16) deterministic salience replacement/demotion
        for i = 1, Social.MAX_ANCHOR_MEMORIES + 2 do
            s = assert(Social.RecordAuthorizedEvent(s, {
                targetKey = "player:acc3:char3",
                eventID = "ev:anchor:" .. i,
                type = "major_event",
                retentionClass = Social.RETENTION_ANCHOR,
                salience = 180 + (i * 2),
                approvalDelta = 5,
                createdAt = 200 + i,
                authority = "server",
                authorized = true,
            }))
        end
        local relAnchor = Social.Get(s, "player:acc3:char3")
        local anchorCount, longCount = 0, 0
        for _, m in ipairs(relAnchor.memories) do
            if m.retentionClass == Social.RETENTION_ANCHOR then anchorCount = anchorCount + 1 end
            if m.retentionClass == Social.RETENTION_LONG then longCount = longCount + 1 end
        end
        equal(anchorCount, Social.MAX_ANCHOR_MEMORIES, "anchor hard cap enforced at MAX_ANCHOR_MEMORIES")
        equal(longCount, 2, "2 weakest anchors deterministically demoted to LONG")

        -- 7. Provenance modes: direct vs witnessed vs hearsay
        s = assert(Social.RecordAuthorizedEvent(s, {
            targetKey = "player:acc4:char4",
            eventID = "ev:hearsay:1",
            type = "betrayal_rumor",
            retentionClass = Social.RETENTION_LONG,
            sourceMode = "hearsay",
            knowledgeSource = "told_by_trusted_person",
            sourceKey = "npc:informant_1",
            approvalDelta = -10,
            createdAt = 300,
            authority = "server",
            authorized = true,
        }))
        local projHearsay = Social.QueryCandidateProjection(s, "player:acc4:char4", { worldAgeHours = 301 })
        equal(projHearsay.hearsayEvidenceCount, 1, "hearsay provenance counted")
        equal(projHearsay.memories[1].sourceMode, "hearsay", "sourceMode preserved")
        equal(projHearsay.memories[1].sourceKey, "npc:informant_1", "sourceKey preserved")
        near(projHearsay.memories[1].confidence, 0.75, 0.001, "hearsay confidence attenuated")

        -- 8. Personality modulation when enabled
        local unforgiving = Social.NewState({ personality = { forgiveness = 0.0, sociability = 0.5 } })
        local forgiving = Social.NewState({ personality = { forgiveness = 1.0, sociability = 0.5 } })
        local evBase = {
            targetKey = "player:acc5:char5",
            eventID = "ev:insult:mod",
            type = "insult",
            retentionClass = Social.RETENTION_SHORT,
            approvalDelta = -10,
            decayPerDay = 1.0,
            createdAt = 400,
            applyPersonality = true,
            authority = "server",
            authorized = true,
        }
        unforgiving = assert(Social.RecordAuthorizedEvent(unforgiving, evBase))
        forgiving = assert(Social.RecordAuthorizedEvent(forgiving, evBase))
        truthy(Social.Get(unforgiving, "player:acc5:char5").approval < Social.Get(forgiving, "player:acc5:char5").approval,
            "low forgiveness takes harsher approval hit than high forgiveness")

        -- 9. Authority wrappers + roundtrip persistence
        local authActor = assert(reg:Create({ actorId = "actor:p2:auth", identitySeed = "p2-auth" }))
        local committed = assert(Authority.RecordAuthorizedEvent("actor:p2:auth", {
            targetKey = "player:acc1:char1",
            eventID = "ev:auth:1",
            type = "commercial_trade",
            retentionClass = Social.RETENTION_LONG,
            consolidationFamily = "dt:trade:routine",
            approvalDelta = 3,
            familiarityDelta = 2,
            createdAt = 500,
            authority = "server",
            authorized = true,
        }, { Actors = { DefaultRegistry = reg } }, authActor.revision))
        local projAuth = assert(Authority.QueryCandidateProjection("actor:p2:auth", "player:acc1:char1",
            { worldAgeHours = 500 }, { Actors = { DefaultRegistry = reg } }))
        equal(projAuth.approval, 3, "Authority.QueryCandidateProjection returns committed score")
        equal(Social.EvaluateAutonomyCandidates, nil, "Social.EvaluateAutonomyCandidates removed")
        equal(Authority.EvaluateAutonomyCandidates, nil, "Authority.EvaluateAutonomyCandidates removed")
        truthy(projAuth.trustSignal > 0, "action-neutral trustSignal positive for cooperative partner")
        truthy(projAuth.familiaritySignal > 0, "action-neutral familiaritySignal positive")
        equal(projAuth.directWitness, true, "direct witness provenance flagged")
        equal(projAuth.features.trustSignal, projAuth.trustSignal, "nested features mirror trustSignal")

        local savedJson = assert(reg:Save())
        local reloaded = Actors.NewRegistry()
        truthy(reloaded:Load(savedJson), "reload saved social state")
        local reloadedActor = assert(reloaded:Get("actor:p2:auth"))
        local reloadedRel = assert(Social.Get(reloadedActor.social, "player:acc1:char1"))
        equal(reloadedRel.memories[1].consolidationKey, "dt:trade:routine:player:acc1:char1:direct",
            "consolidationKey survives compact save/reload")
        equal(reloadedRel.memories[1].retentionClass, Social.RETENTION_LONG, "retentionClass survives save/reload")

        print("psychopatz_social_retention_consolidation_smoke: PASS")
    end)

    T.test("social_scale_stress", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local mem = T.installMemoryStorage()

        local ROOT = T.layerRoot("common_shared")
        local ROOT_42 = T.layerRoot("runtime_shared")
        package.path = ROOT .. "?.lua;" .. ROOT_42 .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        isServer = function() return true end
        isClient = function() return false end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
        local Persistence = Actors.Persistence
        local RuntimeStore = Actors.RuntimeStore
        local corePolicyReg = require "PsychopatzCore/SocialPolicy/Registry"
        Actors.SocialPolicy.RegisterRegistry(corePolicyReg)

        local startClock = os.clock()
        local reg = Actors.NewRegistry()
        local zeroEdgeCount = 800
        local socialActorCount = 80
        local abstractTraderCount = 120
        local totalExpected = zeroEdgeCount + socialActorCount + abstractTraderCount
        local compactOmittedCount = 0

        -- 1. Build 800 zero-edge actors and prove compact persistence omits payload.social
        for i = 1, zeroEdgeCount do
            local id = "actor:scale:zero:" .. i
            local actor = assert(reg:Create({
                actorId = id,
                identitySeed = "zero-" .. i,
                providerLease = { leaseID = "lease:z:" .. i, provider = "PsychopatzCore", owner = "PsychopatzCore", state = "abstract" },
            }))
            local encoded = assert(Persistence.EncodeActor(actor))
            if encoded.social == nil then
                compactOmittedCount = compactOmittedCount + 1
            end
        end
        equal(compactOmittedCount, zeroEdgeCount, "all 800 zero-edge actors omit payload.social")

        -- 2. Build 80 general social actors with sparse edges + 120 abstract traders
        local targetPlayer = "player:sp_slot_1:char_scale"
        for i = 1, socialActorCount do
            local s = Social.NewState({ personality = { sociability = 0.65, forgiveness = 0.55 } })
            s = assert(Social.RecordAuthorizedEvent(s, {
                targetKey = targetPlayer,
                eventID = "ev:scale:soc:" .. i,
                type = "social.assistance",
                policy = corePolicyReg.Resolve("social.assistance"),
                createdAt = 100 + i,
                worldAgeHours = 100 + i,
                authority = "server",
                authorized = true,
            }))
            assert(reg:Create({
                actorId = "actor:scale:soc:" .. i,
                identitySeed = "soc-" .. i,
                social = s,
            }))
        end

        for i = 1, abstractTraderCount do
            local s = Social.NewState({ personality = { greed = 0.4, sociability = 0.7 } })
            s = assert(Social.RecordAuthorizedEvent(s, {
                targetKey = targetPlayer,
                eventID = "ev:scale:dt:" .. i,
                type = "commercial_trade",
                retentionClass = Retention.LONG,
                consolidationFamily = "dt:trade:routine",
                maxConsolidatedApproval = 15,
                maxConsolidatedFamiliarity = 25,
                approvalDelta = 2,
                familiarityDelta = 2,
                salience = 105,
                createdAt = 200 + i,
                worldAgeHours = 200 + i,
                authority = "server",
                authorized = true,
            }))
            assert(reg:Create({
                actorId = "actor:scale:trader:" .. i,
                identitySeed = "tr-" .. i,
                providerLease = { leaseID = "lease:tr:" .. i, provider = "DTAbstract", owner = "dtcommon:trader_world", state = "abstract" },
                social = s,
            }))
        end

        equal(reg:Count(), totalExpected, "registry holds 1000 actors cleanly")

        -- 3. Stress 500 repeated same-pair events across SCENE + 2 consolidation families
        local stressState = Social.NewState({ personality = { greed = 0.2, sociability = 0.8 } })
        for i = 1, 250 do
            stressState = assert(Social.RecordAuthorizedEvent(stressState, {
                targetKey = targetPlayer,
                eventID = "ev:stress:routine:" .. i,
                type = "commercial_trade",
                retentionClass = Retention.LONG,
                consolidationFamily = "dt:trade:routine",
                maxConsolidatedApproval = 15,
                maxConsolidatedFamiliarity = 25,
                approvalDelta = 1,
                familiarityDelta = 1,
                salience = 105,
                createdAt = 500 + i,
                worldAgeHours = 500 + i,
                authority = "server",
                authorized = true,
            }))
        end
        for i = 1, 150 do
            stressState = assert(Social.RecordAuthorizedEvent(stressState, {
                targetKey = targetPlayer,
                eventID = "ev:stress:scene:" .. i,
                type = "social.greeting",
                retentionClass = Retention.SCENE,
                approvalDelta = 0,
                familiarityDelta = 1,
                createdAt = 800 + i,
                worldAgeHours = 800 + i,
                authority = "server",
                authorized = true,
            }))
        end
        for i = 1, 100 do
            stressState = assert(Social.RecordAuthorizedEvent(stressState, {
                targetKey = targetPlayer,
                eventID = "ev:stress:high:" .. i,
                type = "trade.fair_high_value",
                retentionClass = Retention.LONG,
                consolidationFamily = "dt:trade:high_value",
                maxConsolidatedApproval = 25,
                maxConsolidatedRespect = 15,
                maxConsolidatedFamiliarity = 25,
                approvalDelta = 2,
                respectDelta = 1,
                familiarityDelta = 2,
                salience = 145,
                createdAt = 1000 + i,
                worldAgeHours = 1000 + i,
                authority = "server",
                authorized = true,
            }))
        end

        local stressRel = assert(Social.Get(stressState, targetPlayer))
        truthy(#stressRel.memories <= Retention.MAX_MEMORIES and #stressRel.memories == 2,
            "500 repeated same-pair events collapse cleanly into 2 consolidated memory slots")
        local stressProj = assert(Social.QueryCandidateProjection(stressState, targetPlayer, { worldAgeHours = 1100 }))
        equal(stressProj.consolidatedEpisodeCount, 350, "consolidatedEpisodeCount tracks 250 + 100 persistent episodes")

        -- 4. Bucket caps (SHORT <= 24, LONG <= 56, ANCHOR <= 16, total <= 96) + 365-day lazy decay
        local bucketState = Social.NewState()
        for i = 1, 30 do
            bucketState = assert(Social.RecordAuthorizedEvent(bucketState, {
                targetKey = targetPlayer,
                eventID = "ev:bucket:short:" .. i,
                type = "minor_sparring",
                retentionClass = Retention.SHORT,
                salience = 90 + (i % 10),
                decayPerDay = 1.0,
                approvalDelta = 1,
                createdAt = 100,
                worldAgeHours = 100,
                authority = "server",
                authorized = true,
            }))
        end
        for i = 1, 65 do
            bucketState = assert(Social.RecordAuthorizedEvent(bucketState, {
                targetKey = targetPlayer,
                eventID = "ev:bucket:long:" .. i,
                type = "long_note_" .. i,
                retentionClass = Retention.LONG,
                salience = 100 + (i % 20),
                decayPerDay = 0.05,
                approvalDelta = 1,
                createdAt = 100,
                worldAgeHours = 100,
                authority = "server",
                authorized = true,
            }))
        end
        for i = 1, 20 do
            bucketState = assert(Social.RecordAuthorizedEvent(bucketState, {
                targetKey = targetPlayer,
                eventID = "ev:bucket:anchor:" .. i,
                type = "anchor_milestone_" .. i,
                retentionClass = Retention.ANCHOR,
                salience = 190 + i * 2,
                approvalDelta = -3,
                respectDelta = -1,
                createdAt = 100,
                worldAgeHours = 100,
                authority = "server",
                authorized = true,
            }))
        end

        local bucketRel = assert(Social.Get(bucketState, targetPlayer))
        local nAnchor, nShort, nLong = 0, 0, 0
        for _, mem in ipairs(bucketRel.memories or {}) do
            local cls = Retention.EffectiveClass(mem)
            if cls == Retention.ANCHOR then
                nAnchor = nAnchor + 1
            elseif cls == Retention.SHORT then
                nShort = nShort + 1
            else
                nLong = nLong + 1
            end
        end
        truthy(#bucketRel.memories <= Retention.MAX_ACTOR_MEMORIES, "total memories never exceed MAX_ACTOR_MEMORIES (96)")
        truthy(#bucketState.memoryBank <= Retention.MAX_ACTOR_MEMORIES, "actor memoryBank never exceeds 96")
        equal(bucketState.relationships[targetPlayer].memories, nil, "stored relationship omits embedded memories")
        truthy(nAnchor <= Retention.MAX_ANCHOR_MEMORIES, "anchor memories never exceed MAX_ANCHOR_MEMORIES (16)")
        truthy(nShort <= Retention.MAX_SHORT_MEMORIES, "short memories never exceed MAX_SHORT_MEMORIES (24)")
        truthy(nLong <= Retention.MAX_LONG_MEMORIES, "long memories never exceed MAX_LONG_MEMORIES (56)")

        local multiContact = Social.NewState()
        for c = 1, 30 do
            local ck = "npc:scale:c" .. c
            for e = 1, 5 do
                multiContact = assert(Social.RecordAuthorizedEvent(multiContact, {
                    targetKey = ck,
                    eventID = string.format("ev:mc:%d:%d", c, e),
                    type = "mc_event_" .. e,
                    retentionClass = Retention.LONG,
                    approvalDelta = 1,
                    createdAt = 100 + e,
                    authority = "server",
                    authorized = true,
                }))
            end
        end
        truthy(#multiContact.memoryBank <= Retention.MAX_ACTOR_MEMORIES,
            "multi-contact memoryBank stays capped at MAX_ACTOR_MEMORIES (96) across 150 distinct events")

        -- Advance 365 days lazily without any per-tick loop
        local yearLaterHours = 100 + (365 * 24)
        local yearProj = assert(Social.QueryCandidateProjection(bucketState, targetPlayer, { worldAgeHours = yearLaterHours }))
        equal(yearProj.activeMemoryCount, nAnchor, "365-day lazy decay expires all SHORT/LONG while retaining ANCHOR")
        local prunedRel = assert(Social.RecalculateRelationship(bucketState, targetPlayer, yearLaterHours))
        equal(#prunedRel.memories, nAnchor, "RecalculateRelationship prunes expired SHORT/LONG cleanly")

        -- 5. Compiled policy observer fanout cap <= 8 & hearsay attenuation check
        for eventID, spec in pairs(corePolicyReg.events or {}) do
            if type(spec.maxObservers) == "number" then
                truthy(spec.maxObservers <= 8, "compiled policy observer cap bounded <= 8 for " .. eventID)
            end
        end
        local directState = Social.NewState()
        directState = assert(Social.RecordAuthorizedEvent(directState, {
            targetKey = targetPlayer,
            eventID = "ev:prov:direct",
            type = "betrayal",
            retentionClass = Retention.LONG,
            approvalDelta = -20,
            createdAt = 100,
            sourceMode = "direct",
            authority = "server",
            authorized = true,
        }))
        local hearsayState = Social.NewState()
        hearsayState = assert(Social.RecordAuthorizedEvent(hearsayState, {
            targetKey = targetPlayer,
            eventID = "ev:prov:hearsay",
            type = "betrayal",
            retentionClass = Retention.LONG,
            approvalDelta = -20,
            createdAt = 100,
            sourceMode = "hearsay",
            authority = "server",
            authorized = true,
        }))
        local directProj = assert(Social.QueryCandidateProjection(directState, targetPlayer, { worldAgeHours = 100 }))
        local hearsayProj = assert(Social.QueryCandidateProjection(hearsayState, targetPlayer, { worldAgeHours = 100 }))
        truthy(hearsayProj.grievanceScore < directProj.grievanceScore, "hearsay attenuates grievanceScore relative to direct witness")
        equal(hearsayProj.hearsayEvidenceCount, 1, "hearsay provenance counted explicitly")

        -- 6. RuntimeStore bucketed binary save/load round-trip across all 1000 actors
        RuntimeStore.Attach(reg)
        local savedOk, savedErr = RuntimeStore.Save()
        truthy(savedOk, savedErr)
        local shardCount = 0
        for path in pairs(mem.files) do
            if string.find(path, "/core/actors_", 1, true) then
                shardCount = shardCount + 1
            end
        end
        truthy(shardCount >= 16,
            "1000-actor registry distributes across sharded cold/hot binary buckets")

        local freshReg = Actors.NewRegistry()
        RuntimeStore.Attach(freshReg)
        local loadedOk, loadedErr = RuntimeStore.Load(false)
        truthy(loadedOk, loadedErr)
        equal(freshReg:Count(), totalExpected, "sharded Load restores all 1000 actors")
        local sampleTrader = assert(freshReg:Get("actor:scale:trader:120"))
        equal(sampleTrader.providerLease.provider, "DTAbstract", "reloaded abstract trader keeps DTAbstract lease")
        local sampleProj = assert(Social.QueryCandidateProjection(sampleTrader.social, targetPlayer, { worldAgeHours = 320 }))
        equal(sampleProj.exists, true, "reloaded abstract trader preserves social projection")

        local elapsedSec = os.clock() - startClock
        print(string.format(
            "PASS psychopatz_social_scale_stress_smoke actors=%d shards=%d elapsed=%.3fs",
            totalExpected, shardCount, elapsedSec
        ))
    end)

    T.test("social_single_persistence_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CORE_COMMON = T.layerRoot("common_shared")
        local CORE_42 = T.layerRoot("runtime_shared")
        local HOOMANS_REPO = os.getenv("PZ_TEST_HOOMANS_REPOSITORY") or "../ProjectHoomans"
        local DT_REPO = os.getenv("PZ_TEST_DT_REPOSITORY") or "../DynamicTrading"

        local PNC_SHARED = HOOMANS_REPO .. "/Contents/mods/ProjectHoomans/" .. T.runtime() .. "/media/lua/shared/"
        local PNC_COMMON = HOOMANS_REPO .. "/Contents/mods/ProjectHoomans/common/media/lua/shared/"
        local PNC_SERVER = HOOMANS_REPO .. "/Contents/mods/ProjectHoomans/" .. T.runtime() .. "/media/lua/server/"
        local DT_SHARED = DT_REPO .. "/Contents/mods/DTCommon/" .. T.runtime() .. "/media/lua/shared/"
        local DT_COMMON = DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/"
        local DT_HOOMANS_SERVER = DT_REPO .. "/Contents/mods/DTHoomans/" .. T.runtime() .. "/media/lua/server/"

        package.path = CORE_COMMON .. "?.lua;"
            .. CORE_42 .. "?.lua;"
            .. PNC_COMMON .. "?.lua;"
            .. PNC_SHARED .. "?.lua;"
            .. PNC_SERVER .. "?.lua;"
            .. DT_COMMON .. "?.lua;"
            .. DT_SHARED .. "?.lua;"
            .. DT_HOOMANS_SERVER .. "?.lua;"
            .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function countOccurrences(haystack, needle)
            local count = 0
            local startIdx = 1
            while true do
                local pos = string.find(haystack, needle, startIdx, true)
                if not pos then break end
                count = count + 1
                startIdx = pos + #needle
            end
            return count
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key) return modDataStore[key] end,
            transmit = function() end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        isServer = function() return true end
        isClient = function() return false end

        local worldHours = 200
        getGameTime = function()
            return {
                getYear = function() return 1993 end,
                getMonth = function() return 7 end,
                getDay = function() return 15 end,
                getWorldAgeHours = function() return worldHours end,
            }
        end
        getTimeInMillis = function() return math.floor(worldHours * 3600000) end
        ZombRand = function(maxVal)
            return math.max(0, math.floor((tonumber(maxVal) or 1) / 2))
        end

        -- Core dependencies
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        local PlayerIdentity = Actors.PlayerIdentity
        local SocialPolicy = Actors.SocialPolicy
        local Provider = Actors.Provider

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.RuntimeRole = RuntimeRole
        SocialPolicy.RegisterRegistry(require "PsychopatzCore/SocialPolicy/Registry")

        -- ProjectHoomans dependencies
        PNC = {
            Translation = {
                GetKey = function(_, fallback) return fallback or "" end,
                TrFormat = function(_, fallback) return fallback or "" end,
            },
        }
        dofile(PNC_SHARED .. "PNC/Core/Base/PNC_Core.lua")
        dofile(PNC_SHARED .. "PNC/Core/Base/PNC_Constants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Identity/PNC_PlayerCharacterConstants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Identity/PNC_Identity.lua")
        PNC.Identity.ApplyRecordIdentity = function(record, definition)
            record.identitySeed = tonumber(definition.identitySeed) or record.identitySeed or 42
            record.identity = definition.identity or record.identity or { seed = record.identitySeed, survivor = {} }
            record.name = definition.displayName or definition.name or record.id
            record.archetypeID = definition.archetypeID or "General"
            record.isFemale = definition.isFemale == true
        end
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_EntityRef.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialProfileConstants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialProfileGenerator.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialProfileTypes.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialTraits.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialProfileMath.lua")
        dofile(PNC_SHARED .. "PNC/Core/Conduct/PNC_ConductConstants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Conduct/PNC_ConductTypes.lua")
        dofile(PNC_SHARED .. "PNC/Core/Conduct/PNC_ConductMath.lua")
        dofile(PNC_SHARED .. "PNC/Core/Conduct/PNC_ConductDefinitions.lua")
        dofile(PNC_SHARED .. "PNC/Core/Identity/PNC_PlayerCharacterTypes.lua")
        dofile(PNC_SHARED .. "PNC/Core/Travel/PNC_Travel.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipStates.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipMath.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_SocialEventDefinitions.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipGraph.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_RelationshipPresentation.lua")
        dofile(PNC_SHARED .. "PNC/Core/Base/PNC_Types.lua")
        dofile(PNC_SHARED .. "PNC/Core/Relationships/PNC_Relationships.lua")
        dofile(PNC_SHARED .. "PNC/Core/Persistence/PNC_Persistence.lua")

        SocialPolicy.RegisterRegistry(require "PNC/SocialPolicy/Registry")
        dofile(PNC_SHARED .. "PNC/ConvoEngine/Interaction/Relations.lua")
        dofile(PNC_SHARED .. "PNC/ConvoEngine/Interaction/Evidence.lua")
        dofile(PNC_SHARED .. "PNC/Conversation/Memory/PNC_ConversationMemory.lua")

        local hoomansRecords = {}
        PNC.Registry = {
            Data = hoomansRecords,
            Get = function(id) return hoomansRecords[tostring(id)] end,
            AddRecord = function(rec)
                hoomansRecords[tostring(rec.id)] = rec
                return true
            end,
            RemoveRecord = function(id)
                hoomansRecords[tostring(id)] = nil
                return true
            end,
            GetLiveZombie = function() return nil end,
            MarkDirty = function() end,
        }

        local Lifecycle = dofile(PNC_SHARED .. "PNC/ConvoEngine/Interaction/Lifecycle.lua")
        local lifecycleStore = Lifecycle.New({ worldHour = worldHours })
        PNC.Semantics = { InteractionLifecycle = Lifecycle }
        PNC.Conversation = PNC.Conversation or {}
        PNC.Conversation.InteractionLifecyclePersistence = {
            RegisterSharedEvent = function(event) return Lifecycle.RegisterSharedEvent(lifecycleStore, event) end,
            Apply = function(envelope, options) return Lifecycle.Apply(lifecycleStore, envelope, options) end,
            RecordNPCSpeech = function(spec) return Lifecycle.RecordNPCSpeech(lifecycleStore, spec) end,
        }

        dofile(PNC_SERVER .. "PNC/Player/PNC_PlayerCharacterDebug.lua")
        dofile(PNC_SERVER .. "PNC/Player/PNC_PlayerCharacterService.lua")
        PNC.PlayerCharacters.Load()
        dofile(PNC_SERVER .. "PNC/Social/PNC_ConductService.lua")
        dofile(PNC_SERVER .. "PNC/Social/PNC_RelationshipService.lua")
        dofile(PNC_SERVER .. "PNC/Social/PNC_SocialEventService.lua")

        -- DynamicTrading dependencies
        SocialPolicy.RegisterRegistry(require "DTCommon/SocialPolicy/Registry")
        dofile(DT_SHARED .. "DTCommon/00_DTCommon_Init.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_Storage.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_TraderSupport.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_TraderStock.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_CoreActorPolicy.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_MarketPricing.lua")
        dofile(DT_SHARED .. "DTCommon/DTCommon_TraderRegistry.lua")
        dofile(DT_HOOMANS_SERVER .. "DTHoomans/DTHoomans_ProviderRuntime.lua")

        -- 1. Setup canonical Core registry, player identity, and DTAbstract trader -> DTHoomans materialization
        local reg = Actors.NewRegistry()
        Actors.DefaultRegistry = reg

        local playerModData = { PNC_CharacterUUID = "char_p10_proof" }
        PlayerIdentity.RegisterIssuedIdentity("char_p10_proof", "SurvivorP10", { source = "p10_proof" })
        local player = {
            getUsername = function() return "SurvivorP10" end,
            getOnlineID = function() return 17 end,
            getModData = function() return playerModData end,
        }
        local playerKey = assert(PlayerIdentity.GetTargetKey(player))
        PNC.PlayerCharacters.EnsureIdentity(player, { worldAgeHours = worldHours })

        local actorID = "actor_p10_combined_npc"
        local coreActor = assert(reg:Create({
            actorId = actorID,
            identitySeed = "p10-combined-seed",
            world = { mode = "anchor", anchor = { x = 1200, y = 2400, z = 0 } },
            providerLease = {
                leaseID = "lease:p10:combined",
                provider = "DTAbstract",
                owner = "dtcommon:trader_world",
                state = "abstract",
            },
            social = Social.NewState({ personality = { greed = 0.25, sociability = 0.85, forgiveness = 0.7 } }),
        }))

        local traderID, traderRec = DTCommon.TraderService.Create({
            traderID = "trader:p10:combined",
            displayName = "Morgan P10",
            archetype = "General",
            stock = { ["Base.WaterBottle"] = 4 },
            budget = 250,
            actorID = actorID,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        truthy(traderID and traderRec, "DT trader created")
        traderRec.ca.returnProviderID = "DTAbstract"

        -- DTAbstract trade while abstract
        local afterTradeSocial = assert(DTCommon.CoreActorPolicy.RecordTradeEvent(traderRec, player, {
            requestID = "p10-dt-trade-1",
            totalValue = 250,
            createdAt = worldHours,
        }))

        -- Transition DTAbstract -> DTHoomans and instantiate Hoomans NPC record backed by Core actor
        local beforeSwitch = assert(reg:Get(actorID))
        local switched = assert(Provider.Switch(beforeSwitch, {
            provider = "DTHoomans",
            owner = "dthoomans:runtime",
            handoffFrom = "dtcommon:trader_world",
            now = worldHours,
        }))
        local materialized = assert(Provider.Materialize(switched, {
            provider = "DTHoomans",
            owner = "dthoomans:runtime",
            bodyID = "zombie:p10:1",
            now = worldHours,
        }))
        assert(reg:Commit(actorID, { providerLease = materialized.providerLease }, beforeSwitch.revision))

        local hoomansRecord = assert(PNC.Types.NewRecord({
            id = actorID,
            coreActorID = actorID,
            displayName = "Morgan P10",
            identitySeed = 731,
            archetypeID = "General",
            tacticalClass = "neutral",
            x = 1200,
            y = 2400,
            z = 0,
            equipment = { worn = {}, attached = {} },
        }))
        hoomansRecords[actorID] = hoomansRecord
        PNC.Persistence.CoreSocial.SyncFromCore(hoomansRecord, PsychopatzCore)

        -- Apply Hoomans baseline, SocialEvent (which updates Conduct + RelationshipService), durable bond, interaction, morale
        worldHours = worldHours + 2
        assert(PNC.Relationships.SetInitialBaseline(actorID, playerKey, { approval = 5, respect = 3 }, worldHours))

        local emitResult = assert(PNC.SocialEvents.Emit({
            id = "social:p10:hoomans_treat",
            type = "treated_wound",
            actorKey = playerKey,
            targetKey = PNC.EntityRef.ForNPC(actorID),
            occurredAt = worldHours,
            sourceSystem = "wounds",
            context = {},
        }))
        truthy(emitResult and emitResult.ok, emitResult and emitResult.reason or "SocialEvents.Emit failed")
        truthy((tonumber(emitResult.memoriesCreated) or 0) >= 1, "SocialEvents.Emit persisted relationship memory")

        assert(PNC.Conduct.AddEvidence(PNC.EntityRef.ForNPC(actorID), {
            id = "conduct:p10:npc_helper",
            eventID = "social:p10:npc_helper",
            eventType = "treated_wound",
            actorKey = PNC.EntityRef.ForNPC(actorID),
            subjectKey = playerKey,
            createdAt = worldHours,
            lastEvaluatedAt = worldHours,
            effects = { generosity = 6 },
            strength = 1,
        }))
        assert(PNC.Relationships.SetDurableBond(actorID, playerKey, { class = "friend" }, worldHours, "relationship_milestone"))
        assert(PNC.Relationships.RecordInteraction(actorID, playerKey, {
            eventID = "p10:conv:1",
            interactionType = "conversation",
            worldAgeHours = worldHours,
            applied = true,
        }))
        hoomansRecord.social.morale = 14
        hoomansRecord.social.moraleBaseline = 3
        assert(PNC.Persistence.CoreSocial.SyncToCore(hoomansRecord, PsychopatzCore))

        -- 2. Serialize BOTH Core registry and Hoomans NPC record to JSON and verify single persistence
        local coreSavedActor = assert(reg:Get(actorID))
        local coreJson = assert(Actors.Persistence.SerializeRegistry({ coreSavedActor }, reg.revision))
        local pncPayload = assert(PNC.Persistence.SerializeRecord(hoomansRecord))
        local pncJson = assert(Json.Encode(pncPayload))

        equal(pncPayload.social.authority, "core", "PNC payload social uses core authority envelope")
        equal(pncPayload.social.relationships, nil, "PNC payload omits generic relationships")
        equal(pncPayload.social.recentEventIDs, nil, "PNC payload omits generic recentEventIDs")
        equal(pncPayload.social.personality, nil, "PNC payload omits generic personality")
        equal(pncPayload.social.revision, nil, "PNC payload omits generic social revision")

        -- Generic memory records appear in Core JSON ONLY, never in PNC JSON relationships/memories
        local hoomansMemID = "memory:social:p10:hoomans_treat:" .. actorID .. ":target"
        equal(countOccurrences(coreJson, "dt:trade:p10-dt-trade-1") >= 1, true, "DT memory persisted in Core JSON")
        equal(countOccurrences(pncJson, "dt:trade:p10-dt-trade-1"), 0, "DT memory NOT persisted in PNC JSON")
        equal(countOccurrences(coreJson, hoomansMemID) >= 1, true, "Hoomans memory persisted in Core JSON")
        equal(countOccurrences(pncJson, "\"memories\":"), 0, "PNC JSON has no persisted memories array")
        truthy(pncPayload.social.relationshipExtensions[playerKey].interactionJournal ~= nil,
            "PNC interactionJournal retained as Hoomans-owned extension")

        -- Generic relationship storage keys appear in Core JSON only, 0 times in PNC JSON
        for _, genericKey in ipairs({
            "\"baselineApproval\"",
            "\"baselineRespect\"",
            "\"approvalEffect\"",
            "\"respectEffect\"",
            "\"retentionClass\"",
            "\"consolidationKey\"",
            "\"knowledgeSource\"",
            "\"recentEventIDs\"",
        }) do
            truthy(countOccurrences(coreJson, genericKey) >= 1, genericKey .. " persisted in Core JSON")
            equal(countOccurrences(pncJson, genericKey), 0, genericKey .. " NOT persisted in PNC JSON")
        end

        -- PNC-specific extensions survive in PNC JSON
        equal(pncPayload.social.morale, 14, "PNC morale preserved")
        equal(pncPayload.social.moraleBaseline, 3, "PNC moraleBaseline preserved")
        truthy(pncPayload.social.conduct and #pncPayload.social.conduct.evidence >= 1, "PNC conduct evidence preserved")
        equal(pncPayload.social.conduct.scores, nil, "derived conduct scores omitted from save")
        equal(pncPayload.social.relationshipExtensions[playerKey].bond.class, "friend", "PNC bond preserved")
        truthy(#pncPayload.social.relationshipExtensions[playerKey].interactionJournal >= 1,
            "PNC interactionJournal preserved")

        -- 3. Reload into fresh Core + Hoomans registries (and verify stripped Core extension still reconstructs via PNC envelope)
        local decodedCore = Json.Decode(coreJson, Actors.Persistence.REGISTRY_JSON_LIMITS)
        decodedCore.actors[1].social.extensions.ProjectHoomans = nil
        for _, rel in pairs(decodedCore.actors[1].social.relationships or {}) do
            if rel.extensions then rel.extensions.ProjectHoomans = nil end
        end
        local strippedCoreJson = assert(Json.Encode(decodedCore, Actors.Persistence.REGISTRY_JSON_LIMITS))

        local freshReg = Actors.NewRegistry()
        truthy(freshReg:Load(strippedCoreJson), "Fresh Core registry loads stripped Core save")
        Actors.DefaultRegistry = freshReg

        hoomansRecords[actorID] = nil
        local reloadedHoomans = assert(PNC.Persistence.DeserializeRecord(pncPayload, actorID))
        hoomansRecords[actorID] = reloadedHoomans

        local reloadedRel = assert(PNC.Relationships.Get(actorID, playerKey))
        equal(reloadedRel.baselineApproval, 5, "Reloaded baselineApproval matches Core")
        equal(reloadedRel.bond.class, "friend", "Reloaded bond reconstructed from PNC extension")
        truthy(#reloadedRel.interactionJournal >= 1, "Reloaded interactionJournal reconstructed from PNC extension")
        truthy(#reloadedRel.memories >= 2, "Reloaded memories include both DT and Hoomans entries")
        equal(reloadedHoomans.social.morale, 14, "Reloaded morale preserved")

        local conductAfterReload = assert(PNC.Conduct.GetForEntity(playerKey))
        truthy(conductAfterReload and #conductAfterReload.evidence >= 1, "Player conduct remains intact")

        -- Presentation, semantic evidence, and DTAbstract dematerialization continuity
        local pres = PNC.RelationshipPresentation.Summarize(reloadedRel, true)
        equal(pres.exists, true, "Presentation summary works after reload")
        equal(pres.approval, reloadedRel.approval, "Presentation approval matches Core")

        local evidenceRows = PNC.Relationships.QuerySemanticEvidence(actorID, playerKey, actorID, worldHours + 1, {})
        truthy(#evidenceRows >= 2, "Semantic evidence sees both DT and Hoomans Core memories after reload")

        PNC.Persistence.CoreProvider = {
            Dematerialize = function(actor, _, options)
                local demat, dReason = Provider.Dematerialize(actor, {
                    provider = options and options.provider or "DTHoomans",
                    owner = options and options.owner or "dthoomans:runtime",
                    now = options and options.now or worldHours,
                })
                if not demat then return nil, dReason end
                return { actor = demat }
            end,
        }
        local dematActor, dematErr = DTHoomans.ProviderRuntime.DematerializeTrader(traderID, {
            returnProviderID = "DTAbstract",
            now = worldHours + 1,
        })
        truthy(dematActor, dematErr)
        local postDematRel = assert(Social.Get(assert(freshReg:Get(actorID)).social, playerKey))
        truthy(#postDematRel.memories >= 2, "DTAbstract dematerialization preserves both DT and Hoomans social history")
        truthy(postDematRel.extensions.DynamicTrading and postDematRel.extensions.DynamicTrading.totalTrades == 1,
            "DynamicTrading extension preserved across dematerialization")

        equal(PNC.Persistence.CoreSocial.MigrateLegacyRecordToCore, nil,
            "retired legacy social migrator absent")

        print("PASS psychopatz_social_single_persistence_authority_smoke")
    end)

    T.test("social_thought_stacking", function()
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

        local function near(actual, expected, eps, label)
            if math.abs((tonumber(actual) or 0) - expected) > (eps or 0.001) then
                error((label or "near") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social

        -- 1. stackedEffectMultiplier diminishes repeated consolidated memory deltas; stackLimit caps stacks
        local state = Social.NewState({ personality = { forgiveness = 0.0, sociability = 0.0 } })
        local target = "player:acc1:char_stack"

        local function recordPraise(idx, extra)
            local ev = {
                targetKey = target,
                eventID = "ev:stack:" .. tostring(idx),
                type = "social.stacked_praise",
                retentionClass = Social.RETENTION_SHORT,
                consolidationFamily = "praise",
                salience = 120,
                approvalDelta = 8,
                respectDelta = 4,
                familiarityDelta = 2,
                stackLimit = 3,
                stackedEffectMultiplier = 0.5,
                createdAt = 10 + idx,
                worldAgeHours = 10 + idx,
                authority = "server",
                authorized = true,
            }
            if type(extra) == "table" then
                for k, v in pairs(extra) do ev[k] = v end
            end
            local updated, err = Social.RecordAuthorizedEvent(state, ev)
            truthy(updated, "RecordAuthorizedEvent failed: " .. tostring(err))
            state = updated
        end

        -- Stack 1: full 8 approval
        recordPraise(1)
        local rel = Social.Get(state, target)
        near(rel.approval, 8.0, 0.001, "stack 1 applies full approval")
        equal(rel.memories[1].count, 1, "stack 1 count=1")

        -- Stack 2: 8 * 0.5^1 = 4 -> total 12
        recordPraise(2)
        rel = Social.Get(state, target)
        near(rel.approval, 12.0, 0.001, "stack 2 applies 0.5x diminished delta")
        equal(rel.memories[1].count, 2, "stack 2 count=2")

        -- Stack 3: 8 * 0.5^2 = 2 -> total 14
        recordPraise(3)
        rel = Social.Get(state, target)
        near(rel.approval, 14.0, 0.001, "stack 3 applies 0.25x diminished delta")
        equal(rel.memories[1].count, 3, "stack 3 count=3")

        -- Stack 4: capped at stackLimit=3 -> 0 extra delta, count remains 3
        recordPraise(4)
        rel = Social.Get(state, target)
        near(rel.approval, 14.0, 0.001, "stack 4 hits stackLimit=3 and adds 0 delta")
        equal(rel.memories[1].count, 3, "stack 4 preserves count=3 cap")

        -- 2. nullifyingTraits skips mutation & memory insertion while still deduping eventID
        local nullifiedState = Social.NewState({
            personality = { traits = { "Cynical" } },
        })
        local nullTarget = "player:acc1:char_null"
        local afterNull, nullErr = Social.RecordAuthorizedEvent(nullifiedState, {
            targetKey = nullTarget,
            eventID = "ev:null:1",
            type = "social.stacked_praise",
            retentionClass = Social.RETENTION_SHORT,
            approvalDelta = 10,
            nullifyingTraits = { "Callous", "cynical" },
            createdAt = 50,
            worldAgeHours = 50,
            authority = "server",
            authorized = true,
        })
        truthy(afterNull, "nullified event returns state cleanly: " .. tostring(nullErr))
        equal(Social.Get(afterNull, nullTarget), nil,
            "nullifyingTraits prevents relationship/memory creation")
        local _, dupErr = Social.RecordAuthorizedEvent(afterNull, {
            targetKey = nullTarget,
            eventID = "ev:null:1",
            type = "social.stacked_praise",
            retentionClass = Social.RETENTION_SHORT,
            approvalDelta = 10,
            createdAt = 51,
            worldAgeHours = 51,
            authority = "server",
            authorized = true,
        })
        equal(dupErr, "duplicate_event", "nullified event still records dedupe eventID")

        -- Also test event.actorTraits pathway
        local afterActorTrait, actorErr = Social.RecordAuthorizedEvent(Social.NewState({}), {
            targetKey = nullTarget,
            eventID = "ev:null:actor:1",
            type = "social.stacked_praise",
            retentionClass = Social.RETENTION_SHORT,
            approvalDelta = 10,
            nullifyingTraits = { "Callous" },
            actorTraits = { Callous = true },
            createdAt = 60,
            worldAgeHours = 60,
            authority = "server",
            authorized = true,
        })
        truthy(afterActorTrait, "actorTraits nullification returns state: " .. tostring(actorErr))
        equal(Social.Get(afterActorTrait, nullTarget), nil,
            "event.actorTraits triggers nullification")

        print("PASS psychopatz_social_thought_stacking_smoke")
    end)
end)

return T.finish("social_conversation.social_memory_continuity")
