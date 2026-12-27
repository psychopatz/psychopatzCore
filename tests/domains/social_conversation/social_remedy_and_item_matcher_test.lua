local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeList(items)
    return {
        size = function() return #items end,
        get = function(_, idx) return items[idx + 1] end,
        _items = items,
    }
end

local function makeContainer(items)
    local c = { _items = items }
    function c:getItems() return makeList(self._items) end
    function c:Remove(item)
        for i = #self._items, 1, -1 do
            if self._items[i] == item then
                table.remove(self._items, i)
                return true
            end
        end
        return false
    end
    function c:DoRemoveItem(item) return self:Remove(item) end
    return c
end

local function makeItem(spec)
    spec = spec or {}
    local fc = nil
    if spec.fluid then
        fc = {
            getAmount = function() return spec.fluidAmount or 1.0 end,
            getPrimaryFluid = function()
                return {
                    getFluidTypeString = function() return spec.fluid end,
                }
            end,
        }
    end
    local subInv = spec.bagItems and makeContainer(spec.bagItems) or nil
    return {
        getID = function() return spec.id end,
        getFullType = function() return spec.fullType or "Base.Item" end,
        getDisplayName = function() return spec.displayName or "Item" end,
        getName = function() return spec.displayName or "Item" end,
        getCustomName = function() return spec.customName end,
        getFluidContainer = function() return fc end,
        getInventory = function() return subInv end,
        isFavorite = function() return spec.favorite == true end,
        isEquipped = function() return spec.equipped == true end,
        isRotten = function() return spec.rotten == true end,
        isTaintedWater = function() return spec.tainted == true end,
        getPoisonPower = function() return spec.poison and 10 or 0 end,
        isBroken = function() return spec.broken == true end,
        getDisplayCategory = function() return spec.category or "Item" end,
        getType = function() return spec.itemType or "Normal" end,
        hasTag = function(_, tag) return spec.tags and spec.tags[tag] == true or false end,
    }
end

local function makePlayer(items)
    local rootInv = makeContainer(items)
    return {
        getInventory = function() return rootInv end,
        getUsername = function() return "Tester" end,
        getOnlineID = function() return 1 end,
        isEquipped = function(_, item) return item and item.isEquipped and item:isEquipped() == true end,
        isEquippedClothing = function() return false end,
        getPrimaryHandItem = function() return nil end,
        getSecondaryHandItem = function() return nil end,
    }, rootInv
end

T.suite("social_conversation.social_remedy_and_item_matcher", function()
    T.test("item_matcher_b42_fluids_nested_bags_and_fuzzy_autocorrect", function()
        T.addPackagePaths()
        local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
        ItemMatcher.ResetCache()

        local cranBottle = makeItem({ id = 101, fullType = "Base.WaterBottleFull", displayName = "Bottle", fluid = "CranberryJuice" })
        local milkBottle = makeItem({ id = 102, fullType = "Base.WaterBottleFull", displayName = "Bottle", fluid = "Milk" })
        local wornShirt = makeItem({ id = 103, fullType = "Base.Shirt", displayName = "Shirt", equipped = true })
        local favKnife = makeItem({ id = 104, fullType = "Base.HuntingKnife", displayName = "Hunting Knife", favorite = true })
        local cash = makeItem({ id = 105, fullType = "Base.Money", displayName = "Money" })
        local appleInBag = makeItem({ id = 106, fullType = "Base.Apple", displayName = "Apple" })
        local backpack = makeItem({ id = 107, fullType = "Base.Bag_DuffelBag", displayName = "Duffel Bag", equipped = true, bagItems = { appleInBag, cranBottle } })

        local player = makePlayer({ backpack, milkBottle, wornShirt, favKnife, cash })
        local eligible = ItemMatcher.ListEligible(player, { bypassCache = true })
        T.equal(#eligible, 3, "skips worn/favorite/currency and includes nested bag items")

        local mCran = ItemMatcher.Match(player, "cranberry juice", { bypassCache = true })
        T.equal(mCran.status, "matched", "matches B42 FluidContainer liquid name")
        T.equal(mCran.itemID, 101, "returns exact itemID for Cranberry Juice bottle (not Milk bottle)")

        local mMilk = ItemMatcher.Match(player, "milk", { bypassCache = true })
        T.equal(mMilk.status, "matched", "matches Milk bottle independently")
        T.equal(mMilk.itemID, 102, "returns exact itemID for Milk bottle")

        local mFuzzy = ItemMatcher.Match(player, "cranbery", { bypassCache = true })
        T.equal(mFuzzy.status, "matched", "fuzzy matches typo 'cranbery' to Cranberry Juice")
        T.equal(mFuzzy.itemID, 101, "fuzzy match resolves exact itemID")

        local suggs = ItemMatcher.SuggestCompletions(player, "cranbery", { bypassCache = true })
        T.truthy(#suggs >= 1, "SuggestCompletions returns autocorrect candidate")
        T.equal(suggs[1].completion, "cranberry juice", "autocorrects 'cranbery' -> 'cranberry juice'")
        T.equal(suggs[1].kind, "autocorrect", "marks suggestion as autocorrect")
    end)

    T.test("gift_offer_classify_and_compound_apology_gift", function()
        T.addPackagePaths()
        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local SocialNLU = require "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU"
        local GiftOffer = require "PsychopatzCore/Actors/PsychopatzGiftOffer"
        SocialNLU.Register(true)

        local ir1 = Semantic.Parser.Parse("here have some apple")
        local c1 = GiftOffer.Classify(ir1)
        T.truthy(c1 ~= nil, "classifies 'here have some apple' as gift offer")
        T.equal(c1.kind, "explicit", "explicit gift mode")
        T.equal(string.lower(c1.query), "apple", "extracts item query")

        local ir2 = Semantic.Parser.Parse("i have a gift for you")
        local c2 = GiftOffer.Classify(ir2)
        T.truthy(c2 ~= nil, "classifies 'i have a gift for you'")
        T.equal(c2.kind, "selection", "selection gift mode")

        local compound = GiftOffer.ParseCompound("sorry I snapped at you, take this cranberry juice", Semantic.Parser)
        T.truthy(compound ~= nil and compound.isCompound == true, "parses compound Apology + Gift utterance")
        T.equal(compound.isPeaceOffering, true, "marks compound utterance as peace offering")
        T.equal(compound.apologyTopic, "profanity", "extracts apologyTopic from first clause")
        T.equal(string.lower(compound.classification.query), "cranberry juice", "extracts gift item from second clause")
    end)

    T.test("social_apology_grievance_outcomes_and_unforgivable_guard", function()
        T.addPackagePaths()
        local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
        local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"

        T.equal(SocialConsequences.IRRITATED, -8, "canonical IRRITATED threshold")
        T.equal(SocialConsequences.CUTOFF, -20, "canonical CUTOFF threshold")
        T.equal(SocialConsequences.ENEMY, -35, "canonical ENEMY threshold")
        T.equal(SocialConsequences.ResolveStandingTier(-22, false), "cutoff", "standing tier cutoff at -22")
        T.equal(SocialConsequences.ResolveStandingTier(-36, false), "enemy", "standing tier enemy at -36")

        local actorNeutral = { actorId = "npc:clean", social = { relationships = {} } }
        local evalNone = SocialApology.Evaluate(actorNeutral, nil, "general", { targetKey = "player:local" })
        T.equal(evalNone.outcome, "no_grievance", "no_grievance when clean")
        T.equal(evalNone.approvalDelta, 0, "anti-sorry-spam gives 0 approval")

        local actorInsulted = {
            actorId = "npc:insulted",
            social = {
                relationships = {
                    ["player:local"] = {
                        approval = -12,
                        hostilityCount = 1,
                        memories = { { type = "social_insult", createdAt = 10 } },
                    },
                },
            },
        }
        local evalSpec = SocialApology.Evaluate(actorInsulted, nil, "profanity", { targetKey = "player:local", baseApproval = 6 })
        T.equal(evalSpec.outcome, "matched_specific", "matched_specific when apologizing for profanity")
        T.equal(evalSpec.approvalDelta, 9, "1.5x approval bonus on matched_specific")
        T.equal(evalSpec.topic, "apology_profanity", "offense-specific dialogue topic")

        local actorAssaulted = {
            actorId = "npc:assaulted",
            social = {
                relationships = {
                    ["player:local"] = {
                        approval = -25,
                        hostilityCount = 2,
                        memories = { { type = "assault", createdAt = 12 } },
                    },
                },
            },
        }
        local evalMismatch = SocialApology.Evaluate(actorAssaulted, nil, "general", { targetKey = "player:local", fedUp = true })
        T.equal(evalMismatch.outcome, "generic_mismatch", "casual sorry for severe assault triggers generic_mismatch")
        T.equal(evalMismatch.canClearFedUp, false, "generic_mismatch cannot clear fedUp")

        local evalSevere = SocialApology.Evaluate(actorAssaulted, nil, "assault", { targetKey = "player:local", fedUp = true })
        T.equal(evalSevere.outcome, "needs_gift_or_deed", "severe offense requires gift or deed")
        T.equal(evalSevere.needsGift, true, "flags needsGift = true")

        local actorKinHarmed = {
            actorId = "npc:grieving",
            social = {
                relationships = {
                    ["npc:brother"] = {
                        bond = { class = "family", kind = "brother", meta = { killedBy = "player:local" } },
                    },
                },
            },
        }
        local evalUnforg = SocialApology.Evaluate(actorKinHarmed, nil, "assault", { targetKey = "player:local" })
        T.equal(evalUnforg.outcome, "unforgivable", "killed bonded kin is permanently unforgivable")
        T.equal(evalUnforg.approvalDelta, 0, "unforgivable gives 0 approval")
        T.equal(evalUnforg.canReconcile, false, "unforgivable cannot reconcile")
    end)

    T.test("actor_social_server_gift_handler_exact_item_and_radio_block", function()
        T.addPackagePaths()
        _G.isServer = function() return false end
        _G.isClient = function() return false end
        _G.Events = _G.Events or {
            OnClientCommand = { Add = function() end },
            OnServerCommand = { Add = function() end },
        }
        local SocialServer = require "PsychopatzCore/Actors/PsychopatzActorSocialServer"
        local apple = makeItem({ id = 501, fullType = "Base.Apple", displayName = "Apple" })
        local rottenApple = makeItem({ id = 502, fullType = "Base.Apple", displayName = "Rotten Apple", rotten = true })
        local player, rootInv = makePlayer({ apple, rottenApple })

        -- Radio block
        local okRadio, reasonRadio = SocialServer.HandleGiftOffer(player, {
            requestID = "g_radio_1", actorID = "actor:test_gift", itemType = "Base.Apple", itemID = 501, mode = "radio",
        })
        T.equal(okRadio, false, "radio blocks gift offer")
        T.equal(reasonRadio, "physical_gift_unavailable", "radio block reason")

        -- Spoiled gift backfires without removing item or reconciling
        SocialServer.FallbackSocial["actor:test_gift"] = {
            relationships = { ["player:local"] = { approval = -25, hostilityCount = 3 } },
        }
        local okRot, evRot = SocialServer.HandleGiftOffer(player, {
            requestID = "g_rot_1", actorID = "actor:test_gift", itemType = "Base.Apple", itemID = 502, mode = "in_person", fedUp = true,
        })
        T.equal(okRot, false, "rotten gift backfires")
        T.equal(evRot.disposition, "backfire", "rotten disposition is backfire")
        T.equal(evRot.reconciled, false, "rotten gift never reconciles")
        T.equal(#rootInv._items, 2, "rotten gift is not accepted")

        -- Good gift removes exact itemID 501
        SocialServer.FallbackSocial["actor:test_gift"] = {
            relationships = { ["player:local"] = { approval = -22, hostilityCount = 2 } },
        }
        local okGood, evGood = SocialServer.HandleGiftOffer(player, {
            requestID = "g_good_1", actorID = "actor:test_gift", itemType = "Base.Apple", itemID = 501, mode = "in_person", isPeaceOffering = true, fedUp = true,
        })
        T.equal(okGood, true, "good gift accepted")
        T.equal(evGood.reconciled, true, "peace offering crossing above -20 reconciles")
        T.equal(#rootInv._items, 1, "exact matched item removed from inventory")
        T.equal(rootInv._items[1]:getID(), 502, "only exact itemID 501 was removed, 502 remains")

        -- Pluggable handler dispatch
        local handlerCalled = false
        SocialServer.RegisterGiftHandler("test.override", {
            priority = 200,
            matches = function(aid) return aid == "actor:custom_handler" end,
            execute = function()
                handlerCalled = true
                return true, { accepted = true, reconciled = true, responseText = "Handled!" }
            end,
        })
        local okH, evH = SocialServer.HandleGiftOffer(player, {
            requestID = "g_plug_1", actorID = "actor:custom_handler", itemType = "Base.Apple", itemID = 502, mode = "in_person",
        })
        T.equal(handlerCalled, true, "pluggable gift handler invoked")
        T.equal(okH and evH.reconciled, true, "pluggable handler result propagated")
        SocialServer.UnregisterGiftHandler("test.override")
    end)

    T.test("trade_window_sidebar_hydrates_frame1_mood_from_snapshot", function()
        T.addPackagePaths()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.UI = PsychopatzCore.UI or {}
        PsychopatzCore.UI.TradeWindow = PsychopatzCore.UI.TradeWindow or { Internal = {} }
        local Sidebar = require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Sidebar"

        local win = {
            npcId = "actor:mood_trader",
            transferEndpoint = {
                snapshot = {
                    demeanor = {
                        feeling = "annoyed",
                        feelingFamily = "aversive",
                        approval = -12,
                        annoyed = true,
                        fedUp = false,
                        hostilityCount = 1,
                    },
                },
            },
        }
        Sidebar.BindTarget(win, {})
        T.truthy(type(win._liveSocialState) == "table", "Sidebar.BindTarget hydrates _liveSocialState from snapshot.demeanor")
        T.equal(win._liveSocialState.feeling, "annoyed", "frame-1 feeling hydrated accurately")
        T.equal(win._liveSocialState.annoyed, true, "frame-1 annoyed flag hydrated accurately")
    end)
end)

return T.finish("social_conversation.social_remedy_and_item_matcher")
