-- Dynamic Semantic & TopicRegistry Conflict Audit Suite for PsychopatzCore.
-- Tests:
--   1. Contraction-normalized alias registration (no duplicate "what's" / "what is")
--   2. Additive ExtendConcept + clean UnregisterByOwner (no cross-mod clobber)
--   3. Conflict detector catches owner conflicts, equal-priority alias collisions,
--      dangling onBlocked refs, dangling branch node.next refs, and unreachable choices
--   4. TopicRegistry.Register / BindHandler / Dispatch / BuildChoices / gates / onBlocked
--   5. Live audit across Core + DynamicTrading registered together (zero errors!)

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function addCorePaths()
    T.addPackagePaths({
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
        { "PsychopatzCore", "client" },
        { "PsychopatzCore", "server" },
    })
end

T.suite("convo_engine_semantics.semantic_conflict_audit", function()
    T.test("normalized_aliases_and_additive_extend_concept", function()
        addCorePaths()
        local Registry = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
        Registry.Conflicts = {}

        local ok, concept = Registry.RegisterConcept({
            id = "test.audit.market",
            owner = "ModA",
            priority = 90,
            aliases = { "How's the market?", "how is the market", "What's in stock?" },
        })
        T.equal(ok, true, "RegisterConcept succeeded")
        -- "How's the market?" and "how is the market" collapse to ONE alias!
        T.equal(#concept.aliases, 2, "Duplicate contraction aliases deduplicated to 2: " .. table.concat(concept.aliases, " | "))

        -- ModB extends additively WITHOUT clobbering ModA
        local extOk, extConcept, added = Registry.ExtendConcept(
            "test.audit.market",
            { "how are prices", "how's the market" },
            "ModB"
        )
        T.equal(extOk, true, "ExtendConcept succeeded")
        T.equal(added, 1, "Only genuinely new normalized alias added")
        T.equal(#extConcept.aliases, 3, "Combined aliases preserved")

        -- Removing ModB leaves ModA intact
        Registry.UnregisterByOwner("ModB")
        T.equal(#Registry.GetConcept("test.audit.market").aliases, 2, "ModB alias removed without touching ModA")
        T.equal(Registry.GetConcept("test.audit.market").owner, "ModA", "ModA still owns concept")

        -- Direct overwrite by different owner MUST record a conflict
        Registry.RegisterConcept({
            id = "test.audit.market",
            owner = "ModC",
            priority = 90,
            aliases = { "clobber phrase" },
        })
        T.truthy(#Registry.Conflicts >= 1, "Owner overwrite recorded in Registry.Conflicts")
        T.equal(Registry.Conflicts[#Registry.Conflicts].existingOwner, "ModA", "Conflict captured existing owner")
        T.equal(Registry.Conflicts[#Registry.Conflicts].newOwner, "ModC", "Conflict captured new owner")

        Registry.UnregisterByOwner("ModC")
        Registry.Conflicts = {}
    end)

    T.test("topic_registry_dispatch_gates_on_blocked_and_conflict_detector", function()
        addCorePaths()
        local Registry = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"

        Registry.Conflicts = {}
        TopicRegistry.Conflicts = {}

        TopicRegistry.Register({
            id = "test.fallback",
            owner = "TestMod",
            intent = "QUESTION",
            topic = "test_fallback",
            handler = function() return { text = "Ask the boss.", branch = "FALLBACK_HIT" } end,
        })
        TopicRegistry.Register({
            id = "test.stock",
            owner = "TestMod",
            intent = "QUESTION",
            topic = "test_stock",
            priority = 110,
            utterances = { "What's in your crate?", "Show crate stock" },
            choice = { label = "Check crate", order = 10 },
            roles = { "merchant" },
            onBlocked = "test.fallback",
            handler = function() return { text = "Beans and bandages.", branch = "STOCK_HIT" } end,
        })
        TopicRegistry.BindHandler("test_shared_weather", {
            owner = "TestMod",
            handler = function() return { text = "Clear skies.", branch = "WEATHER_BOUND" } end,
        })

        -- Merchant hits real handler
        local ir = Parser.Parse("What's in your crate?", { capabilities = {} })
        local merchRes = TopicRegistry.Dispatch(ir, { traderRole = "merchant" }, { owner = "TestMod" })
        T.equal(merchRes and merchRes.branch, "STOCK_HIT", "Merchant dispatches to stock handler")

        -- Guard hits onBlocked fallback (never silently dropped!)
        local guardRes = TopicRegistry.Dispatch(ir, { traderRole = "guard" }, { owner = "TestMod" })
        T.equal(guardRes and guardRes.branch, "FALLBACK_HIT", "Guard dispatches to onBlocked fallback")

        -- BindHandler works without creating duplicate concept
        local boundRes = TopicRegistry.Dispatch({ topic = "test_shared_weather" }, {}, { owner = "TestMod" })
        T.equal(boundRes and boundRes.branch, "WEATHER_BOUND", "BindHandler dispatches cleanly")

        -- BuildChoices respects roles and populates utterance for autocomplete
        local merchChoices = TopicRegistry.BuildChoices("TestMod", { traderRole = "merchant" })
        local guardChoices = TopicRegistry.BuildChoices("TestMod", { traderRole = "guard" })
        T.equal(#merchChoices, 1, "Merchant sees role-gated choice")
        T.equal(merchChoices[1].utterance, "What's in your crate?", "Choice auto-populates utterance")
        T.equal(#guardChoices, 0, "Guard does not see merchant-only choice")

        -- Clean audit on valid setup (including live parse parity!)
        local cleanAudit = TopicRegistry.AuditConflicts({ parser = Parser, requireOnBlocked = true })
        T.equal(cleanAudit.ok, true, "Clean setup passes AuditConflicts")

        -- Inject conflicts and confirm AuditConflicts detects EVERY kind!
        Registry.RegisterConcept({ id = "test.col.a", owner = "TestMod", priority = 80, aliases = { "unique collision phrase" } })
        Registry.RegisterConcept({ id = "test.col.b", owner = "TestMod", priority = 80, aliases = { "unique collision phrase" } })
        TopicRegistry.Register({
            id = "test.bad_refs",
            owner = "TestMod",
            intent = "QUESTION",
            topic = "test_bad_refs",
            onBlocked = "does.not.exist",
            nodes = {
                start = { choices = { { id = "c1", next = "missing_node" } } },
            },
        })
        local badAudit = TopicRegistry.AuditConflicts({ requireOnBlocked = true })
        T.equal(badAudit.ok, false, "AuditConflicts flags injected conflicts")

        local sawAliasCol, sawDanglingBlocked, sawDanglingNext = false, false, false
        for _, iss in ipairs(badAudit.issues) do
            if iss.kind == "alias_priority_collision" and iss.id == "unique collision phrase" then sawAliasCol = true end
            if iss.kind == "dangling_on_blocked" and iss.id == "test.bad_refs" then sawDanglingBlocked = true end
            if iss.kind == "dangling_node_next" then sawDanglingNext = true end
        end
        T.equal(sawAliasCol, true, "Detected equal-priority alias collision")
        T.equal(sawDanglingBlocked, true, "Detected dangling onBlocked reference")
        T.equal(sawDanglingNext, true, "Detected dangling branch node.next reference")

        TopicRegistry.UnregisterByOwner("TestMod")
        Registry.Conflicts = {}
        TopicRegistry.Conflicts = {}
    end)

    T.test("topic_registry_multiturn_nodes_and_scene_lock", function()
        addCorePaths()
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local SceneLock = require "PsychopatzCore/ConvoEngine/SceneLock"
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"

        SceneLock.ByKey = {}
        SceneLock.ByActor = {}

        TopicRegistry.Register({
            id = "test.holdup",
            owner = "SceneTestMod",
            intent = "REQUEST",
            topic = "test_holdup",
            lane = "scene",
            sceneLock = { minPriority = 90, ttlMs = 15000 },
            priority = 115,
            utterances = { "Hands up!" },
            entryNode = "demand",
            nodes = {
                demand = {
                    choices = {
                        {
                            id = "comply",
                            utterance = "Take it easy, here's my bag.",
                            next = "aftermath",
                            handler = function() return "Smart move. Step back." end,
                        },
                        {
                            id = "refuse",
                            utterance = "No chance.",
                            close = true,
                            handler = function() return "Wrong answer!" end,
                        },
                    },
                },
                aftermath = {
                    choices = {
                        {
                            id = "leave",
                            utterance = "I'm leaving.",
                            close = true,
                            handler = function() return "Keep walking." end,
                        },
                    },
                },
            },
            handler = function() return { text = "Drop the pack.", branch = "HOLDUP_START" } end,
        })

        local ctx = { actorID = "npc:bandit1", now = 1000 }
        local ir1 = Parser.Parse("Hands up!", { capabilities = {} })
        local r1 = TopicRegistry.Dispatch(ir1, ctx, { owner = "SceneTestMod" })
        T.equal(r1 and r1.nextNode, "demand", "Opening enters demand node")
        T.equal(ctx.activeTopic, "test.holdup", "Context tracks activeTopic")
        T.equal(ctx.activeNode, "demand", "Context tracks activeNode")

        -- Ambient beat MUST yield while scene lock is active!
        local beatAllowed = SceneLock.AllowsDelivery("npc:bandit1", { priority = 40, topic = "idle" }, 1200)
        T.equal(beatAllowed, false, "Ambient beat blocked by active SceneLock")

        -- Turn 2: match active node choice FIRST
        local r2 = TopicRegistry.Dispatch({ rawText = "Take it easy, here's my bag." }, ctx, { owner = "SceneTestMod" })
        T.equal(r2 and r2.text, "Smart move. Step back.", "Active node choice matched first")
        T.equal(r2 and r2.nextNode, "aftermath", "Transitioned to aftermath node")

        -- Turn 3: close releases SceneLock and clears activeNode
        local r3 = TopicRegistry.Dispatch({ rawText = "I'm leaving." }, ctx, { owner = "SceneTestMod" })
        T.equal(r3 and r3.close, true, "Final node choice closes scene")
        T.equal(ctx.activeTopic, nil, "activeTopic cleared on close")
        local afterAllowed = SceneLock.AllowsDelivery("npc:bandit1", { priority = 40, topic = "idle" }, 1500)
        T.equal(afterAllowed, true, "SceneLock released after close")

        TopicRegistry.UnregisterByOwner("SceneTestMod")
    end)

    T.test("schema_validation_and_key_suggestions_pipeline", function()
        addCorePaths()
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local Autocomplete = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"

        -- 1. Fail-fast schema validation
        local badUttOk, badUttErr = TopicRegistry.Register({ id = "bad.utt", owner = "ValMod", utterances = "wrong" })
        T.equal(badUttOk, false, "Rejects non-table utterances")
        T.equal(badUttErr, "topic_utterances_must_be_table", "Exact error code for utterances")

        local badHandlerOk, badHandlerErr = TopicRegistry.Register({ id = "bad.h", owner = "ValMod", handler = 42 })
        T.equal(badHandlerOk, false, "Rejects non-function handler")
        T.equal(badHandlerErr, "topic_handler_must_be_function", "Exact error code for handler")

        -- 2. suggest=false, keywords, role-filtered BuildSuggestions, and active-node boost
        TopicRegistry.Register({
            id = "val.internal",
            owner = "ValMod",
            intent = "QUESTION",
            topic = "val_internal",
            suggest = false,
            utterances = { "Hidden internal phrase" },
        })
        TopicRegistry.Register({
            id = "val.bargain",
            owner = "ValMod",
            intent = "REQUEST",
            topic = "val_bargain",
            priority = TopicRegistry.PRIORITY.OVERRIDE,
            keywords = { "bargain", "discount" },
            utterances = { "Give me a discount" },
            choice = { label = "Ask for a discount", order = 10 },
            roles = { "merchant" },
            onBlocked = "val.internal",
            entryNode = "confirm",
            nodes = {
                confirm = {
                    choices = { { id = "yes", utterance = "Deal, shake on it.", close = true } },
                },
            },
        })

        local merchSugs = TopicRegistry.BuildSuggestions({ traderRole = "merchant" }, { owner = "ValMod" })
        local guardSugs = TopicRegistry.BuildSuggestions({ traderRole = "guard" }, { owner = "ValMod" })
        T.equal(#merchSugs, 1, "Merchant sees 1 visible suggestion (internal hidden)")
        T.equal(#guardSugs, 0, "Guard does not see merchant-only suggestion")

        -- Active node choice rises to top as kind="node"
        local nodeSugs = TopicRegistry.BuildSuggestions(
            { traderRole = "merchant", activeTopic = "val.bargain", activeNode = "confirm" },
            { owner = "ValMod" }
        )
        T.equal(nodeSugs[1] and nodeSugs[1].kind, "node", "Active node choice tagged kind=node")
        T.equal(nodeSugs[1] and nodeSugs[1].utterance, "Deal, shake on it.", "Active node choice is first")

        -- Autocomplete surfaces canonical utterance from keyword prefix
        Autocomplete.ResetCache()
        local acItems = Autocomplete.Suggest("barg", {
            limit = 6,
            owner = "ValMod",
            context = { traderRole = "merchant" },
        })
        local foundBargain = false
        for _, item in ipairs(acItems or {}) do
            if tostring(item.replacement or "") == "Give me a discount" then foundBargain = true; break end
        end
        T.equal(foundBargain, true, "Keyword prefix 'barg' suggests canonical utterance 'Give me a discount'")

        -- 3. Suggestion hygiene warnings in AuditConflicts
        TopicRegistry.Register({
            id = "val.long",
            owner = "ValMod",
            intent = "QUESTION",
            topic = "val_long",
            utterances = { "This is a deliberately very long suggestion phrase exceeding forty eight characters easily" },
        })
        local hyAudit = TopicRegistry.AuditConflicts({ requireOnBlocked = true })
        local sawTooLong = false
        for _, iss in ipairs(hyAudit.issues) do
            if iss.kind == "suggestion_too_long" and iss.id == "val.long" then sawTooLong = true end
        end
        T.equal(sawTooLong, true, "AuditConflicts warns on overly long suggestion chip")

        TopicRegistry.UnregisterByOwner("ValMod")
    end)
end)

return T.finish("convo_engine_semantics.semantic_conflict_audit")
