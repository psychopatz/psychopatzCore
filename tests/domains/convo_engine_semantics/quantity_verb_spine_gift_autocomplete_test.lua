-- Core linguistic spine tests: PsychopatzSemanticQuantity, verb_lexemes -> VerbForms,
-- concept-bound VerbFrameParser & fuzzy shield, unified ClauseSplitter/DialogueTurn,
-- spoken GiftOffer + ItemMatcher, capability-gated Autocomplete, FactResponders & RingCache.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function mockInvPlayer(entries)
    local items = {}
    for i = 1, #entries do
        local e = entries[i]
        local id = e.id or (100 + i)
        items[i] = {
            getID = function() return id end,
            getDisplayName = function() return e.name end,
            getName = function() return e.name end,
            getFullType = function() return e.fullType or ("Base." .. e.name:gsub("%s+", "")) end,
            getType = function() return e.name:gsub("%s+", "") end,
            getCategory = function() return e.category or "Item" end,
            getDisplayCategory = function() return e.category or "Item" end,
            IsFood = function() return e.isFood == true or e.category == "Food" end,
            isRotten = function() return e.isRotten == true end,
            isFresh = function() return e.isRotten ~= true end,
            isPoison = function() return e.isPoison == true end,
            isTaintedWater = function() return e.isTainted == true end,
        }
    end
    local list = { size = function() return #items end, get = function(_, idx) return items[idx + 1] end }
    return { getInventory = function() return { getItems = function() return list end } end }
end

T.suite("convo_engine_semantics.quantity_verb_spine_gift_autocomplete", function()
    T.test("quantity_parser_units_and_singularization", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Q = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"

        local p1 = Q.Parse("2 apples")
        T.equal(p1.numeric, 2, "digit quantity 2")
        T.equal(p1.singular, "apple", "apples singularized")

        local p2 = Q.Parse("a couple of bandages")
        T.equal(p2.numeric, 2, "a couple of -> 2")
        T.equal(p2.singular, "bandage", "bandages singularized")

        local p3 = Q.Parse("half a dozen bullets")
        T.equal(p3.numeric, 6, "half a dozen -> 6")
        T.equal(p3.singular, "bullet", "bullets singularized")

        local p4 = Q.Parse("3 cans of beans")
        T.equal(p4.numeric, 3, "3 cans -> 3")
        T.equal(p4.unit, "can", "container unit can")
        T.equal(p4.item, "beans", "beans preserved")

        local p5 = Q.Parse("a dozen boxes of berries")
        T.equal(p5.numeric, 12, "a dozen -> 12")
        T.equal(p5.unit, "box", "container unit box")
        T.equal(p5.singular, "berry", "berries -> berry")

        local p6 = Q.Parse("all my knives")
        T.equal(p6.isAll, true, "all my -> all")
        T.equal(p6.singular, "knife", "knives -> knife")

        local p7 = Q.Parse("a pair of boxes")
        T.equal(p7.numeric, 2, "a pair of -> 2")
        T.equal(p7.singular, "box", "boxes -> box")
    end)

    T.test("verb_lexemes_fuzzy_shield_and_unified_clause_splitter", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Lex = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
        local Splitter = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClauseSplitter"
        local Turn = require "PsychopatzCore/ConvoEngine/DialogueTurn"
        local VF = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser"

        T.truthy(Lex.LookupToken("verb_lexemes", "ransack", "EN") ~= nil, "verb_lexemes compiled into LexiconRegistry")
        T.truthy(Sem.Registry.VerbForms["ransack"] ~= nil, "verb_lexemes synced into Registry.VerbForms")
        T.equal(VF.Frames.MOVE.spatialAction, "MOVE_TO", "MOVE spatialAction is non-blocking MOVE_TO")

        -- Preposition / <=4-char shield: 'near' must NEVER fuzzy-match 'wear' -> EQUIP
        local s1 = Splitter.ParseScript("go near the trash bin and stay there", Sem.Parser, {})
        T.equal(#s1.steps, 2, "splits verb-gated 'and stay there' into 2 clauses")
        T.equal(s1.steps[1].action, "MOVE_TO", "clause 1 is MOVE_TO, not EQUIP")
        T.equal(s1.steps[2].action, "WAIT_AT", "clause 2 is WAIT_AT")
        T.equal(s1.steps[2].target, "trash bin", "spatial 'there' resolves to trash bin")

        -- Verb-gated 'and' preserves noun phrases
        local spNames = Splitter.Split("Meghan and Rory", {})
        T.equal(#spNames.clauses, 1, "preserves 'Meghan and Rory'")
        local spFood = Splitter.Split("grab food and water", {})
        T.equal(#spFood.clauses, 1, "preserves 'food and water'")
        local _, turnKind = Turn.Parse("grab food and water", Sem.Parser.ParseCandidates, {})
        T.equal(turnKind, "single_clause", "DialogueTurn delegates to ClauseSplitter and preserves food and water")

        -- Self-correction & exclusion
        local sCorr = Splitter.Split("loot the fridge, wait, no, guard the back door", {})
        T.equal(sCorr.selfCorrected, true, "wait, no triggers self-correction")
        T.equal(#sCorr.clauses, 1, "replaced prior clause")
        T.equal(sCorr.clauses[1].text, "guard the back door", "kept corrected clause")

        local sExcl = Splitter.Split("grab everything in the fridge except rotten food", {})
        T.equal(sExcl.clauses[1].excludeFilter, "rotten food", "extracts excludeFilter")
    end)

    T.test("spoken_gift_pipeline_and_item_matcher", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local GiftOffer = require "PsychopatzCore/Actors/PsychopatzGiftOffer"
        local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
        Feeling.Reset()

        -- Container fetch must stay REQUEST/FETCH, never OFFER/GIFT
        local fetchIR = Sem.Parser.Parse("take apples from the fridge", {})
        T.equal(fetchIR.intent, "REQUEST", "take from container stays REQUEST")
        T.equal(GiftOffer.IsGiftIR(fetchIR), false, "take from container is not a gift")

        local actor = { id = "npc_gift_core", name = "Lena", personality = { compassion = 65 } }
        local pExact = mockInvPlayer({
            { id = 1, name = "Apple", category = "Food", isFood = true },
            { id = 2, name = "Apple", category = "Food", isFood = true },
        })
        local e1 = GiftOffer.EvaluateTurn("Heres an apple especially for you", Sem.Parser.Parse("Heres an apple especially for you", {}), pExact, "in_person", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(e1.status, "exact", "Heres an apple exact match")
        T.equal(e1.acceptedQty, 1, "accepted qty 1")

        local ePartial = GiftOffer.EvaluateTurn("Here are 2 apples for you", Sem.Parser.Parse("Here are 2 apples for you", {}), mockInvPlayer({ { id = 1, name = "Apple", category = "Food", isFood = true } }), "in_person", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(ePartial.status, "partial", "1 of 2 returns partial")
        T.equal(ePartial.requestedQty, 2, "requestedQty 2")
        T.equal(ePartial.acceptedQty, 1, "acceptedQty 1")

        local eEmpty = GiftOffer.EvaluateTurn("Here are 2 apples for you", Sem.Parser.Parse("Here are 2 apples for you", {}), mockInvPlayer({}), "in_person", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(eEmpty.status, "empty", "0 stock returns empty")

        local pAmbig = mockInvPlayer({
            { id = 10, name = "Red Apple", fullType = "Base.RedApple", category = "Food" },
            { id = 11, name = "Green Apple", fullType = "Base.GreenApple", category = "Food" },
        })
        local eAmbig = GiftOffer.EvaluateTurn("Here are 2 apples for you", Sem.Parser.Parse("Here are 2 apples for you", {}), pAmbig, "in_person", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(eAmbig.status, "ambiguous", "tied distinct types return ambiguous")
        T.truthy(type(eAmbig.chips) == "table" and #eAmbig.chips >= 2, "ambiguous chips returned")
        T.equal(eAmbig.chips[1].requestedQty, 2, "chips preserve requestedQty")

        local padTbl = { v = 0, a = 15, d = 0 }
        local eRot = GiftOffer.EvaluateTurn("Here's an apple for you", Sem.Parser.Parse("Here's an apple for you", {}), mockInvPlayer({ { id = 1, name = "Apple", category = "Food", isFood = true, isRotten = true } }), "in_person", { parser = Sem.Parser, actor = actor, pad = padTbl, bypassCache = true })
        T.equal(eRot.status, "backfire", "rotten apple backfires")
        T.equal(eRot.feeling, "disgust", "rotten backfire triggers disgust")
        T.truthy(padTbl.v < 0, "rotten backfire drops PAD V")

        local eRadio = GiftOffer.EvaluateTurn("Here's an apple for you", Sem.Parser.Parse("Here's an apple for you", {}), pExact, "radio", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(eRadio.status, "radio_blocked", "radio deflects physical gift")

        local eComp = GiftOffer.EvaluateTurn("Sorry I yelled, here's 2 apples for you", Sem.Parser.Parse("Sorry I yelled, here's 2 apples for you", {}), pExact, "in_person", { parser = Sem.Parser, actor = actor, bypassCache = true })
        T.equal(eComp.status, "exact", "compound apology+gift accepted")
        T.equal(eComp.isPeaceOffering, true, "compound peace offering flagged")
        T.equal(eComp.acceptedQty, 2, "compound gift quantity preserved")
    end)

    T.test("capabilities_fact_responders_autocomplete_and_ring_cache", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "PsychopatzCore/Definitions/Intents/SocialIntents_EN"
        require "PsychopatzCore/Definitions/Intents/Packs/SpatialAndNavigation_EN"
        local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
        local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
        local AC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"
        local ActionContract = require "PsychopatzCore/ConvoEngine/ActionContract"

        local caps = Channel.ResolveForContext({
            channelMedium = "radio",
            capabilities = { "DT.Trade", "HOOMANS.COMPANION_ORDERS", "Core.Social" },
        })
        T.equal(caps["dt.trade"], true, "normalized lowercase dt.trade")
        T.equal(caps["core.social"], true, "normalized lowercase core.social")
        T.equal(caps["hoomans.companion_orders"], nil, "radio channel strips in_person companion_orders")

        T.truthy(TurnPipeline.RegisterFactResponder("test.custom_fact", {
            owner = "TestSuite", priority = 95,
            matches = function(ir) return ir.action == "TEST_PING" end,
            respond = function() return "Custom responder alive." end,
        }), "custom fact responder registers")
        T.equal(TurnPipeline.ResolveGroundedFactReply({ action = "TEST_PING" }, {}), "Custom responder alive.", "custom fact responder fires")
        TurnPipeline.UnregisterFactResponder("test.custom_fact")

        AC.RegisterParticipantProvider("test.participants", function()
            return { { id = "p1", name = "Meghan Reyes", firstName = "Meghan" } }
        end)
        local parts = AC.CollectParticipants({})
        T.truthy(#parts >= 1 and parts[1].firstName == "Meghan", "participant provider registered without PNC coupling")
        AC.UnregisterParticipantProvider("test.participants")

        -- Verify ActionContract uses PC_RingCache bounded map
        T.truthy(ActionContract.InstanceRing ~= nil and type(ActionContract.InstanceRing.Put) == "function", "ActionContract uses PC_RingCache")
    end)
end)

T.finish()
