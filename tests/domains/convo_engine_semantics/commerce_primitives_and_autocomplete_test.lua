-- Phase 1 Core verification: Autocomplete 5,000+ scaling, channel-aware MixedInitiative,
-- TopicRegistry.RegisterHub, WorkingMemory trade focus, ActorRendezvous reservedItems,
-- SocialPromises sourcing + favor discount, and SurfaceLexicon trade keys.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.commerce_primitives_and_autocomplete", function()
    T.test("autocomplete_scales_past_1200_items_and_prioritizes_npc_stock_and_slots", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Autocomplete = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"
        local Slots = require "PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN"
        T.truthy(Slots and type(Slots.LookupWords) == "function", "TradeCommerceSlots_EN loaded")
        local slotSledge = Slots.LookupWords({ "sledge" }, "sledge")
        T.truthy(slotSledge and slotSledge.cat == "Tool", "sledge resolves to Tool slot")
        local slotGenMag = Slots.LookupWords({ "gen", "mag" }, "got any gen mag")
        T.truthy(slotGenMag and slotGenMag.cat == "Literature", "gen mag resolves to Literature slot")
        local slot12g = Slots.LookupWords({ "12g" }, "need 12g")
        T.truthy(slot12g and slot12g.sub == "Ammo", "12g resolves to Ammo slot")

        -- Verify all 12 MarketSense root categories and exact subtype specificity (longest-phrase-first)
        local slotSeafood = Slots.LookupWords({ "seafood" }, "do you have seafood")
        T.truthy(slotSeafood and slotSeafood.cat == "Food" and slotSeafood.tag == "FoodSeafood",
            "seafood resolves strictly to FoodSeafood tag")
        local slotCans = Slots.LookupWords({ "cans", "of", "food" }, "do you have cans of food")
        T.truthy(slotCans and slotCans.id == "canned_food" and slotCans.cat == "Food",
            "cans of food resolves to canned_food slot (not broad Food)")
        local slotMeat = Slots.LookupWords({ "fresh", "meat" }, "got any fresh meat")
        T.truthy(slotMeat and slotMeat.tag == "FoodMeat", "fresh meat resolves to FoodMeat tag")
        local slotCarp = Slots.LookupWords({ "carpentry", "tools" }, "do you carry carpentry tools")
        T.truthy(slotCarp and slotCarp.id == "carpentry" and type(slotCarp.anyTag) == "table" and slotCarp.anyTag[1] == "ToolCarpentry",
            "carpentry tools resolves to carpentry anyTag ToolCarpentry")
        local slotCarParts = Slots.LookupWords({ "car", "parts" }, "got any car parts")
        T.truthy(slotCarParts and slotCarParts.id == "mechanics", "car parts resolves to mechanics slot")
        local slotSkillBooks = Slots.LookupWords({ "skill", "books" }, "got any skill books")
        T.truthy(slotSkillBooks and slotSkillBooks.tag == "SkillBook", "skill books resolves to SkillBook")
        local rootCases = {
            { { "food" }, "food", "Food" },
            { { "weapons" }, "weapons", "Weapon" },
            { { "medical" }, "medical", "Medical" },
            { { "tools" }, "tools", "Tool" },
            { { "clothing" }, "clothing", "Clothing" },
            { { "containers" }, "containers", "Container" },
            { { "resources" }, "resources", "Resource" },
            { { "literature" }, "literature", "Literature" },
            { { "electronics" }, "electronics", "Electronics" },
            { { "building" }, "building", "Building" },
            { { "liquids" }, "liquids", "Liquid" },
            { { "misc" }, "misc", "Misc" },
        }
        for i = 1, #rootCases do
            local rc = rootCases[i]
            local m = Slots.LookupWords(rc[1], "got any " .. rc[2])
            T.truthy(m and m.cat == rc[3], "root category resolves: " .. rc[3])
        end

        -- Populate synthetic 5,200-item MarketSense catalog to prove zero 1200-item truncation cliff.
        local prevMS = _G.MarketSense
        local bigItems = {}
        for i = 1, 5200 do
            local key = string.format("ModPack.Item_%04d", i)
            bigItems[key] = { displayName = string.format("CrateWidget %04d", i) }
        end
        bigItems["ModPack.ZedBreaker"] = { displayName = "Zedbreaker Crowbar" }
        _G.MarketSense = {
            ItemsRegistry = { state = { catalog = { revision = 99, total = 5201, items = bigItems } } },
        }
        Autocomplete.ResetCache()

        Autocomplete.RegisterNpcInventoryProvider("test.mock_trader_stock", function()
            return { "Zedpack Bandage", "Sterile Gauze" }
        end)

        local props = {}
        local function runQuery(raw, lastWord, head)
            props = {}
            local src = Autocomplete.Sources["core.marketsense_items"]
            T.truthy(src and type(src.fn) == "function", "marketsense_items source registered")
            src.fn({
                lowerTrimmed = string.lower(raw),
                lastWord = lastWord,
                headBeforeWord = head,
                expectsItemSlot = false,
                options = {},
                propose = function(label, completion, kind, boost, meta)
                    props[#props + 1] = { label = label, completion = completion, kind = kind, boost = boost, meta = meta }
                end,
            })
        end

        runQuery("hold zed", "zed", "hold ")
        local sawNpcStock, sawTailModItem, sawTailIcon = false, false, false
        for i = 1, #props do
            if props[i].kind == "npc_inventory" and props[i].label == "Zedpack Bandage" then
                sawNpcStock = true
            end
            if string.lower(tostring(props[i].label or "")) == "zedbreaker crowbar" then
                sawTailModItem = true
                if props[i].meta and props[i].meta.iconFullType == "ModPack.ZedBreaker" then
                    sawTailIcon = true
                end
            end
        end
        T.truthy(sawNpcStock, "live NPC stock suggested first on 'hold ' stem")
        T.truthy(sawTailModItem, "item beyond index 1200 discovered via 2-char prefix index")
        T.truthy(sawTailIcon, "tail modded item carries iconFullType for UI icon rendering")

        runQuery("keep an eye out for sled", "sled", "keep an eye out for ")
        local sawSledge = false
        for i = 1, #props do
            if props[i].label == "sledge" or props[i].label == "sledgehammer" then sawSledge = true end
        end
        T.truthy(sawSledge, "compiled PZ shorthand alias suggested on 'keep an eye out for ' stem")

        Autocomplete.UnregisterNpcInventoryProvider("test.mock_trader_stock")
        _G.MarketSense = prevMS
        Autocomplete.ResetCache()
    end)

    T.test("reusable_item_autocorrect_with_icons_and_marketsense_autoregister_mod_items", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" }, { "PsychopatzCore", "client" } })
        local Autocomplete = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"
        local ItemAC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete"
        local Chip = require "PsychopatzCore/UI/Components/PsychopatzAutocompleteChip"

        local prevMS = _G.MarketSense
        local prevSM = _G.getScriptManager
        local prevGetItemTex = _G.getItemTex
        require "PsychopatzCore/UI/Components/PsychopatzImageResolver"

        local catItems = {
            ["Base.Apple"] = { displayName = "Apple", category = "Food", subcategory = "Perishable", sourceModId = "Vanilla", price = 6 },
            ["Base.PieApple"] = { displayName = "Apple Pie", category = "Food", subcategory = "Perishable", sourceModId = "Vanilla", price = 14 },
            ["SapphCooking.CaramelApple"] = { displayName = "Caramel Apple", category = "Food", subcategory = "Snack", sourceModId = "SapphCooking", price = 12 },
            ["Base.Bandage"] = { displayName = "Bandage", category = "Medical", sourceModId = "Vanilla", price = 15 },
        }
        _G.MarketSense = {
            Config = { ItemRegistryRevision = 1 },
            GetCatalogRevision = function() return _G.MarketSense.Config.ItemRegistryRevision end,
            ItemsRegistry = { state = { catalog = { revision = 1, total = 4, items = catItems } } },
        }
        Autocomplete.ResetCache()

        -- 1. Standalone "apple" returns Apple (exact) AND other apple items (Apple Pie, modded Caramel Apple) with icons!
        local appleRes = Autocomplete.Suggest("apple", { limit = 6 })
        local sawExactApple, sawPie, sawModCaramel = false, false, false
        for i = 1, #appleRes do
            local r = appleRes[i]
            if r.fullType == "Base.Apple" and r.iconFullType == "Base.Apple" then sawExactApple = true end
            if r.fullType == "Base.PieApple" and r.iconFullType == "Base.PieApple" then sawPie = true end
            if r.fullType == "SapphCooking.CaramelApple" and r.isModded == true and r.sourceModId == "SapphCooking" then
                sawModCaramel = true
            end
        end
        T.truthy(sawExactApple, "typing 'apple' shows Apple with Base.Apple icon")
        T.truthy(sawPie, "typing 'apple' also shows Apple Pie with Base.PieApple icon")
        T.truthy(sawModCaramel, "typing 'apple' also shows auto-registered modded Caramel Apple with mod metadata")

        -- 2. Typo autocorrect ("do you have aple") corrects to Apple & Caramel Apple with icons
        local typoRes = Autocomplete.Suggest("do you have aple", { limit = 6 })
        local sawTypoApple = false
        for i = 1, #typoRes do
            if typoRes[i].fullType == "Base.Apple" and typoRes[i].iconFullType == "Base.Apple" then
                sawTypoApple = true
            end
        end
        T.truthy(sawTypoApple, "typo 'do you have aple' autocorrects to Apple with iconFullType")

        -- 3. MarketSense live auto-registration of a brand-new modded item (NO displayName field in PZS1 cache!)
        --    automatically invalidates & resolves localized display name via ScriptManager!
        catItems["Brita.M4A1_Sopmod"] = { category = "Weapon", subcategory = "Ranged", sourceModId = "Brita", price = 240 }
        _G.MarketSense.Config.ItemRegistryRevision = 2
        _G.MarketSense.ItemsRegistry.state.catalog.total = 5
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft)
                    if ft == "Brita.M4A1_Sopmod" then
                        return { getDisplayName = function() return "M4A1 SOPMOD Carbine" end }
                    end
                    return nil
                end,
            }
        end
        local modRes = ItemAC.Query("sopmd", { limit = 6 })
        local sawBrita = false
        for i = 1, #modRes do
            if modRes[i].fullType == "Brita.M4A1_Sopmod" and modRes[i].label == "M4A1 SOPMOD Carbine" and modRes[i].isModded == true then
                sawBrita = true
            end
        end
        T.truthy(sawBrita, "MarketSense revision bump auto-indexes newly registered mod item via ScriptManager displayName + fuzzy typo")

        -- 3b. Alphanumeric model-code queries ("m4a1") stay symmetric across mixed-case labels and lowercase input
        local m4Res = Autocomplete.Suggest("do you have m4a1", { limit = 6 })
        local sawM4 = false
        for i = 1, #m4Res do
            if m4Res[i].fullType == "Brita.M4A1_Sopmod" and m4Res[i].replacement == "do you have m4a1 sopmod carbine" then
                sawM4 = true
            end
        end
        T.truthy(sawM4, "alphanumeric model query 'do you have m4a1' resolves Brita M4A1 SOPMOD without splitting letters/digits")

        -- 4. Reusable third-party provider hook
        ItemAC.RegisterProvider("test.custom_items", function(q)
            if string.find("plasma torch", q, 1, true) then
                return { { label = "Plasma Torch", fullType = "CustomMod.PlasmaTorch", category = "Tool", sourceModId = "CustomMod", isModded = true, score = 0.9 } }
            end
            return {}
        end, 60)
        local customRes = ItemAC.Query("plasma", { limit = 4 })
        T.truthy(#customRes >= 1 and customRes[1].fullType == "CustomMod.PlasmaTorch", "custom third-party provider injects icon-ready items")
        ItemAC.UnregisterProvider("test.custom_items")

        -- 5. Reusable PsychopatzAutocompleteChip resolves texture via real PsychopatzImageResolver + getItemTex & draws icon + padded text
        local fakeTex = { getWidth = function() return 32 end, getHeight = function() return 32 end }
        _G.getItemTex = function(ft) return ft == "SapphCooking.CaramelApple" and fakeTex or nil end
        local drawnIcon, drawnTextX = false, nil
        local mockBtn = {
            width = 120, height = 20, title = "", textColor = { r = 1, g = 1, b = 1, a = 1 },
            setTitle = function(self, t) self.title = t end,
            render = function() end,
            drawTextureScaledAspect = function(_, tex) if tex == fakeTex then drawnIcon = true end end,
            drawText = function(_, _, x) drawnTextX = x end,
        }
        local okTex = Chip.Configure(mockBtn, {
            label = "Caramel Apple", replacement = "caramel apple",
            fullType = "SapphCooking.CaramelApple", iconFullType = "SapphCooking.CaramelApple",
            isModded = true, sourceModId = "SapphCooking", kind = "item",
        }, "Caramel Apple")
        T.equal(okTex, true, "Chip.Configure resolves item texture via real ImageResolver")
        T.truthy((mockBtn._autocompleteIconPad or 0) >= 20, "Chip.Configure reserves icon padding width")
        T.truthy(string.find(tostring(mockBtn.tooltip), "Mod: SapphCooking", 1, true), "Chip tooltip displays source mod badge")
        mockBtn:render()
        T.equal(drawnIcon, true, "Chip render draws item icon texture")
        T.truthy(drawnTextX and drawnTextX >= 20, "Chip render shifts text right of icon")

        -- 5b. Live in-stock price & qty badge formatting + green tint on npc_inventory chips
        local stockChipTitle = Autocomplete.FormatChipTitle({ label = "Pie", kind = "npc_inventory", price = 17, qty = 5 }, "pie")
        T.equal(stockChipTitle, "Pie $17 (x5)", "FormatChipTitle displays live price and qty badge for npc_inventory")
        Chip.Configure(mockBtn, { label = "Pie", replacement = "pie", fullType = "Base.Pie", kind = "npc_inventory", price = 17, qty = 5 }, stockChipTitle)
        T.equal(mockBtn._autocompleteInStock, true, "Chip.Configure marks npc_inventory chip as in-stock")
        T.truthy(string.find(tostring(mockBtn.tooltip), "In Stock: $17 x5", 1, true), "In-stock chip tooltip shows live price and qty")
        Chip.Clear(mockBtn)
        T.equal(mockBtn._autocompleteInStock, false, "Chip.Clear resets in-stock flag")

        _G.getItemTex = prevGetItemTex
        _G.MarketSense = prevMS
        _G.getScriptManager = prevSM
        Autocomplete.ResetCache()
    end)

    T.test("mixed_initiative_is_channel_aware_and_supports_proactive_providers", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        local MI = require "PsychopatzCore/ConvoEngine/MixedInitiative"

        local wm = WM.New()
        wm.turnCount = 1
        local radioQ = MI.MaybeFollowUp(wm, { topic = "stock_query" }, { isTrader = true, channel = "radio" })
        T.truthy(type(radioQ) == "string" and string.find(string.lower(radioQ), "pack", 1, true) == nil,
            "radio stock_query never offers to open pack")
        T.truthy(string.find(string.lower(radioQ), "route", 1, true) ~= nil, "radio stock_query pitches route/summon")
        local qud = WM.GetActiveQUD(wm)
        T.equal(qud and qud.kind, "YES_NO", "radio follow-up pushes YES_NO QUD")

        local wm2 = WM.New()
        wm2.turnCount = 1
        local faceQ = MI.MaybeFollowUp(wm2, { topic = "stock_query" }, { isTrader = true, channel = "in_person" })
        T.truthy(type(faceQ) == "string" and string.find(string.lower(faceQ), "pack", 1, true) ~= nil,
            "in_person stock_query offers to open pack")

        -- Provider hook fires when not suppressed, blocked during combat/aversive
        MI.RegisterProvider("test.trade_pitch", {
            owner = "Test",
            priority = 70,
            evaluate = function(_, _, ctx)
                if ctx.wantsPitch == true then
                    return { question = "Got a spare cooler I could buy?", qud = { kind = "YES_NO", topic = "cooler", ttlTurns = 2 } }
                end
                return nil
            end,
        })
        local wm3 = WM.New()
        wm3.turnCount = 5
        T.equal(MI.MaybeFollowUp(wm3, { topic = "stock_query" }, { wantsPitch = true, feelingFamily = "aversive" }), nil,
            "provider suppressed when aversive")
        local pQ = MI.MaybeFollowUp(wm3, { topic = "stock_query" }, { wantsPitch = true, feelingFamily = "baseline" })
        T.equal(pQ, "Got a spare cooler I could buy?", "provider pitch fires when eligible")
        MI.UnregisterProvider("test.trade_pitch")
    end)

    T.test("topic_registry_hub_working_memory_focus_rendezvous_holds_and_sourcing_promises", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        local RV = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
        local Promises = require "PsychopatzCore/Actors/PsychopatzSocialPromises"
        local Surface = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
        require "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins"

        -- 1. RegisterHub auto-hides when empty, shows when child present
        local okHub = TopicRegistry.RegisterHub("test.intel_hub", {
            owner = "TestHub", hubID = "test.intel_hub", label = "Trade & Road Intel >",
        })
        T.truthy(okHub, "RegisterHub succeeds")
        local rowsEmpty = TopicRegistry.ProjectShortcuts({}, { surface = "root", owners = { "TestHub" } })
        T.equal(#rowsEmpty, 0, "empty hub auto-hides")
        TopicRegistry.Register({
            id = "test.intel_child", owner = "TestHub", intent = "QUESTION", topic = "test_intel_child",
            parentHub = "test.intel_hub", choice = { label = "Check road intel" },
            handler = function() return "Clear road." end,
        })
        local rowsRoot = TopicRegistry.ProjectShortcuts({}, { surface = "root", owners = { "TestHub" } })
        T.equal(#rowsRoot, 1, "hub appears at root once child exists")
        T.equal(rowsRoot[1].opensHub, "test.intel_hub", "root row opens hub")
        local rowsInside = TopicRegistry.ProjectShortcuts({}, { surface = "root", activeHub = "test.intel_hub", owners = { "TestHub" } })
        T.equal(#rowsInside, 1, "child appears inside hub")
        TopicRegistry.UnregisterByOwner("TestHub")

        -- 2. WorkingMemory commerce focus follow-ups & OOD resistance
        local wm = WM.New()
        WM.SetTradeFocus(wm, { fullType = "Base.Bandage", displayName = "Bandages", qty = 4, unitPrice = 15, category = "Medical" })
        local traderCtx = { isTrader = true, role = "trader" }
        local rQty = WM.PreResolve(wm, "how many left?", traderCtx)
        T.truthy(rQty and rQty.kind == "carryover_item_qty", "resolves 'how many left?' against activeItemFocus")
        local rAll = WM.PreResolve(wm, "how much for all of them?", traderCtx)
        T.truthy(rAll and rAll.kind == "carryover_item_price" and string.find(rAll.rewrittenText, "Bandages", 1, true), "resolves 'how much for all of them?'")
        local rWhy = WM.PreResolve(wm, "why so expensive?", traderCtx)
        T.truthy(rWhy and rWhy.kind == "carryover_price_explain", "resolves 'why so expensive?'")
        local rSwap = WM.PreResolve(wm, "swap my axe for it?", traderCtx)
        T.truthy(rSwap and rSwap.kind == "carryover_barter_swap" and string.find(rSwap.rewrittenText, "Bandages", 1, true), "resolves 'swap my axe for it?'")
        local rHold = WM.PreResolve(wm, "hold those and head my way", traderCtx)
        T.truthy(rHold and rHold.kind == "carryover_radio_hold", "resolves 'hold those'")
        local rSrc = WM.PreResolve(wm, "keep an eye out for one", traderCtx)
        T.truthy(rSrc and rSrc.kind == "carryover_sourcing", "resolves 'keep an eye out for one'")
        T.equal(WM.PreResolve(wm, "purple elephant saxophone", traderCtx), nil, "OOD gibberish returns nil")

        -- 3. ActorRendezvous reservedItems bounds + MP protection + clean release
        RV.ResetForTests()
        local c = RV.StartContract({
            actorID = "trader_hold_1", targetID = "t1", playerKey = "player:alice", nowHours = 10,
            minExpectedValue = 50,
            reservedItems = {
                { fullType = "Base.Bandage", displayName = "Bandages", qty = 3 },
                { fullType = "Base.ShotgunShells", displayName = "Shotgun Shells", qty = 2 },
                { fullType = "Base.Nails", displayName = "Nails", qty = 1 },
                { fullType = "Base.ExtraIgnored", displayName = "Ignored", qty = 1 },
            },
        })
        T.equal(#c.reservedItems, 3, "reservedItems bounded to max 3")
        T.equal(RV.GetReservedQty("t1", "Base.Bandage", "player:alice"), 0, "summoner can buy own reserved stock")
        T.equal(RV.GetReservedQty("t1", "Base.Bandage", "player:bob"), 3, "other MP player sees reserved lock")
        T.equal(RV.IsItemReserved("t1", "Base.Bandage"), true, "settlement exchange sees reserved lock")
        RV.CancelContract("t1", 11)
        T.equal(RV.GetReservedQty("t1", "Base.Bandage"), 0, "reservedItems released on contract close")

        -- 4. SocialPromises sourcing requests (max 1 active) & discount credit
        local actor = { actorID = "tr_prom_1", quirk = "smoker", social = { relationships = {} } }
        local req1 = Promises.RegisterSourcingRequest(actor, "player:alice", {
            label = "Sledgehammer", fullType = "Base.Sledgehammer", cat = "Tool", nowHours = 20,
        })
        T.truthy(req1 and req1.status == "active", "sourcing request registered")
        local reqBusy, busyErr = Promises.RegisterSourcingRequest(actor, "player:bob", {
            label = "Katana", cat = "Weapon", nowHours = 21,
        })
        T.equal(reqBusy, nil, "max 1 active sourcing request blocks second player")
        T.equal(busyErr, "sourcing_slot_busy", "returns sourcing_slot_busy")
        local okFul, ful = Promises.FulfillSourcingRequest(actor, "player:alice", { foundFullType = "Base.Sledgehammer" })
        T.truthy(okFul and ful.foundLabel == "Sledgehammer", "sourcing request fulfilled and cleared")
        T.equal(Promises.GetSourcingRequest(actor, "player:alice"), nil, "cleared after fulfillment")

        local prom = Promises.OfferMicroFavor(actor, "player:alice", "discount", { nowHours = 25, quirk = "smoker" })
        T.truthy(prom and prom.itemTag == "cigarettes", "smoker quirk micro-favor requests cigarettes")
        local okPf = Promises.FulfillPromise(actor, "player:alice", { nowHours = 26 })
        T.truthy(okPf, "micro-favor fulfilled")
        local bonus = Promises.ConsumeFavorDiscount(actor, "player:alice", 27)
        T.truthy(bonus > 0, "fulfilled discount favor grants real discount bonus")
        T.equal(Promises.ConsumeFavorDiscount(actor, "player:alice", 27), 0, "discount credit consumed once")

        -- 5. SurfaceLexicon tone-locked trade keys (voiceRegister + feelingFamily + bondClass)
        local lineOpsec = Surface.Pick("trade.opsec_deflect", { voiceRegister = "tactical" }, "s1")
        T.truthy(type(lineOpsec) == "string" and lineOpsec ~= "", "trade.opsec_deflect picks tactical line")
        local lineHoldFriend = Surface.Pick("trade.hold_accepted", { bondClass = "friend" }, "s2")
        T.truthy(type(lineHoldFriend) == "string" and lineHoldFriend ~= "", "trade.hold_accepted picks friend line")
        local lineExp = Surface.Expand("{lex.trade.in_stock} bandages.", { bondClass = "family" }, nil, { salt = "s3" })
        T.truthy(string.find(lineExp, "Right here", 1, true) or string.find(lineExp, "Sure do", 1, true),
            "SurfaceLexicon.Expand honors bondClass in toneLockedContext")

        -- 6. RadioEphemeralSignals.OpenInteractiveSession supports handledExternally handoff
        local Ephemeral = require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals"
        Ephemeral.ResetForTests()
        local extHost = { opened = true, kind = "external_convo" }
        Ephemeral.RegisterInteractiveHandler("test.ext_ad", function(sig)
            return { handledExternally = true, host = extHost, seenId = sig.id }
        end)
        local published = Ephemeral.Publish({
            id = "test:ad:ext1", ownerModID = "Test", category = "trader_ad",
            kind = "test.ext_ad", title = "Test Ad", summary = "Fresh bandages",
            lines = { "Packing fresh bandages." }, global = true, ttlHours = 2,
        }, 50)
        T.truthy(published, "ephemeral ad signal published")
        local returnedHost, openErr = Ephemeral.OpenInteractiveSession(published, {}, nil, nil)
        T.equal(openErr, nil, "external interactive handler succeeds without error")
        T.equal(returnedHost, extHost, "external interactive handler host returned cleanly")
        Ephemeral.UnregisterInteractiveHandler("test.ext_ad")
        Ephemeral.ResetForTests()
    end)

    T.test("working_memory_list_cursor_pagination_ordinals_refinement_and_decline", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

        local wm = WM.New()
        local traderCtx = { isTrader = true, traderID = "tr_list_1" }

        -- 0. Inactive list produces ZERO PreResolve hijacking on generic phrases
        T.equal(WM.PreResolve(wm, "what more?", traderCtx), nil, "no list_continue when activeList is nil")
        T.equal(WM.PreResolve(wm, "pass", traderCtx), nil, "no recommend_decline when activeList is nil")

        -- 1. Paginate a 6-item list across 2 pages and exhaust cleanly
        WM.SetActiveList(wm, {
            kind = "stock", label = "items", shownCount = 2, pageSize = 2,
            items = {
                { fullType = "Base.Pie", displayName = "Pie", qty = 5, unitPrice = 17, isPerishable = true },
                { fullType = "Base.TurkeyFillet", displayName = "Turkey Fillet", qty = 2, unitPrice = 14, isPerishable = true },
                { fullType = "Base.Hammer", displayName = "Hammer", qty = 1, unitPrice = 22, isPerishable = false },
                { fullType = "Base.Saw", displayName = "Saw", qty = 1, unitPrice = 28, isPerishable = false },
                { fullType = "Base.NailsBox", displayName = "Nails Box", qty = 3, unitPrice = 12, isPerishable = false },
                { fullType = "Base.Bandage", displayName = "Bandage", qty = 4, unitPrice = 9, isPerishable = false },
            },
        })

        -- 2. Ordinal pickup targets the most recently shown page (page 1: Pie, Turkey Fillet)
        local ordRes = WM.PreResolve(wm, "how much for the second one?", traderCtx)
        T.truthy(ordRes and ordRes.kind == "list_ordinal" and ordRes.topic == "item_price_check", "ordinal resolves to item_price_check")
        T.equal(ordRes.item, "Turkey Fillet", "second one on page 1 picks Turkey Fillet")

        -- 3. Continuation variants resolve cleanly to stock_more
        local moreRes = WM.PreResolve(wm, "what more?", traderCtx)
        T.truthy(moreRes and moreRes.kind == "list_continue" and moreRes.topic == "stock_more", "'what more?' resolves to stock_more")
        local p2, rem2, isLast2 = WM.AdvanceActiveList(wm, 2)
        T.equal(#p2, 2, "page 2 returns 2 items")
        T.equal(p2[1].displayName, "Hammer", "page 2 starts with Hammer")
        T.equal(rem2, 2, "2 items remaining after page 2")
        T.equal(isLast2, false, "not last page yet")

        -- Ordinal on page 2 now resolves against Hammer / Saw!
        local ordP2 = WM.PreResolve(wm, "hold the first one", traderCtx)
        T.truthy(ordP2 and ordP2.topic == "radio_hold" and ordP2.item == "Hammer", "page 2 'first one' resolves to Hammer")

        -- 4. In-list refinement ("anything cheaper?", "anything non perishable?")
        local refCheap = WM.PreResolve(wm, "anything cheaper?", traderCtx)
        T.truthy(refCheap and refCheap.kind == "list_refine" and refCheap.refine == "cheapest", "'anything cheaper?' sets cheapest refine")
        local refShelf = WM.PreResolve(wm, "anything non-perishable?", traderCtx)
        T.truthy(refShelf and refShelf.kind == "list_refine" and refShelf.refine == "non_perishable", "'anything non-perishable?' sets non_perishable refine")

        -- 5. Graceful recommendation decline only fires on kind == "recommend"
        WM.SetActiveList(wm, {
            kind = "recommend", label = "food", category = "Food", requestedQuery = "apple",
            shownCount = 2, pageSize = 3,
            items = {
                { fullType = "Base.Pie", displayName = "Pie", qty = 5, unitPrice = 17 },
                { fullType = "Base.TurkeyFillet", displayName = "Turkey Fillet", qty = 2, unitPrice = 14 },
            },
        })
        local decRes = WM.PreResolve(wm, "nah, only looking for apples", traderCtx)
        T.truthy(decRes and decRes.kind == "recommend_decline" and decRes.declineRecommend == true and decRes.item == "apple",
            "graceful decline fires on recommend list with original requestedQuery")
    end)

    T.test("all_scripts_item_autocomplete_and_resolver_supports_names_short_ids_and_full_types", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local ItemAC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete"

        local prevMS = _G.MarketSense
        local prevSM = _G.getScriptManager

        local function makeScriptItem(ft, dn, cat, modId, obsolete)
            return {
                getFullName = function() return ft end,
                getDisplayName = function() return dn end,
                getDisplayCategory = function() return cat or "Item" end,
                getModID = function() return modId or "pz-vanilla" end,
                getObsolete = function() return obsolete == true end,
            }
        end

        local scriptList = {
            makeScriptItem("Base.Katana", "Katana", "Weapon", "pz-vanilla", false),
            makeScriptItem("MyMod.Katana", "Katana", "Weapon", "MyMod", false),
            makeScriptItem("Base.WalkieTalkie5", "Military Walkie Talkie", "Communications", "pz-vanilla", false),
            makeScriptItem("Base.MoneyBundle", "Bundle of Money", "Junk", "pz-vanilla", false),
            makeScriptItem("Brita.M4A1_Sopmod", "M4A1 SOPMOD Carbine", "Weapon", "Brita", false),
            makeScriptItem("Base.ObsoleteThing", "Obsolete Debug Relic", "Hidden", "pz-vanilla", true),
        }
        local byFT = {}
        for i = 1, #scriptList do byFT[scriptList[i]:getFullName()] = scriptList[i] end

        _G.getScriptManager = function()
            return {
                getAllItems = function()
                    return {
                        size = function() return #scriptList end,
                        get = function(_, idx) return scriptList[idx + 1] end,
                    }
                end,
                getItem = function(_, id) return byFT[id] end,
                FindItem = function(_, id) return byFT[id] end,
            }
        end
        _G.MarketSense = {
            Config = { ItemRegistryRevision = 10 },
            GetCatalogRevision = function() return 10 end,
            ItemsRegistry = {
                state = {
                    catalog = {
                        revision = 10,
                        total = 2,
                        items = {
                            ["Base.Katana"] = { displayName = "Katana", category = "Weapon", sourceModId = "Vanilla", price = 150 },
                            ["Base.MoneyBundle"] = { displayName = "Bundle of Money", category = "Junk", sourceModId = "Vanilla", blacklisted = true },
                        },
                    },
                },
            },
        }
        ItemAC.Invalidate()

        -- 1. ConvoEngine default mode still excludes blacklisted items
        local convoMoney = ItemAC.Query("bundle of money", { limit = 6, includeSlots = false })
        T.equal(#convoMoney, 0, "default ConvoEngine mode still excludes blacklisted items")

        -- 2. Admin all-scripts mode finds blacklisted & modded items and skips obsolete items
        local allMoney = ItemAC.Query("money", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#allMoney >= 1 and allMoney[1].fullType == "Base.MoneyBundle",
            "includeAllScripts discovers blacklisted Base.MoneyBundle by plain word")
        local obsoleteHits = ItemAC.Query("Obsolete Debug", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.equal(#obsoleteHits, 0, "includeAllScripts skips obsolete script items")

        -- 3. Works with display name, multi-word, short script ID, typo, and Module.Prefix
        local byShort = ItemAC.Query("WalkieTalkie5", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#byShort >= 1 and byShort[1].fullType == "Base.WalkieTalkie5",
            "short script ID without Base. matches Base.WalkieTalkie5")
        local byMulti = ItemAC.Query("military walkie", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#byMulti >= 1 and byMulti[1].fullType == "Base.WalkieTalkie5",
            "multi-word display name matches Military Walkie Talkie")
        local byModPrefix = ItemAC.Query("Brita.", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#byModPrefix == 1 and byModPrefix[1].fullType == "Brita.M4A1_Sopmod",
            "module prefix 'Brita.' lists Brita mod items")
        local byFullLower = ItemAC.Query("base.katana", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#byFullLower >= 1 and byFullLower[1].fullType == "Base.Katana",
            "case-insensitive fullType 'base.katana' matches Base.Katana")
        local byTypo = ItemAC.Query("katna", { includeAllScripts = true, includeSlots = false, limit = 6 })
        T.truthy(#byTypo >= 1 and byTypo[1].fullType == "Base.Katana",
            "typo 'katna' autocorrects to Base.Katana")

        -- 4. Deterministic ResolveItemID prefers vanilla on tie and resolves all input formats
        local ftKatana = ItemAC.ResolveItemID("katana")
        T.equal(ftKatana, "Base.Katana", "ResolveItemID('katana') prefers vanilla Base.Katana over modded duplicate")
        T.equal(ItemAC.ResolveItemID("military walkie"), "Base.WalkieTalkie5", "ResolveItemID resolves multi-word display name")
        T.equal(ItemAC.ResolveItemID("WalkieTalkie5"), "Base.WalkieTalkie5", "ResolveItemID resolves bare short script ID")
        T.equal(ItemAC.ResolveItemID("base.moneybundle"), "Base.MoneyBundle", "ResolveItemID resolves case-insensitive fullType")
        T.equal(ItemAC.ResolveItemID("Brita.M4A1_Sopmod"), "Brita.M4A1_Sopmod", "ResolveItemID resolves exact modded fullType")
        T.equal(ItemAC.ResolveItemID("katna"), "Base.Katana", "ResolveItemID resolves typo fallback")
        T.equal(ItemAC.ResolveItemID("nonexistent_xyz_item"), nil, "ResolveItemID returns nil for unknown item")

        _G.MarketSense = prevMS
        _G.getScriptManager = prevSM
        ItemAC.Invalidate()
    end)
end)

T.finish()
