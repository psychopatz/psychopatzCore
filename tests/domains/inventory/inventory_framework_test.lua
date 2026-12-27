-- Consolidated PsychopatzCore domain test suite: inventory/inventory_framework (12 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("inventory.inventory_framework", function()
    T.test("actor_inventory_compaction", function()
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

        local ActorInventory =
            require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local ledger = assert(ActorInventory.CreateForActor(
            "inventory:compact:test", "inventory-compact-seed", {}))
        local seedPayload, seedMode = ActorInventory.ToSmallestPayload(ledger)
        truthy(seedPayload, seedMode)
        equal(seedMode, "SEED_ONLY", "untouched baseline is seed-only")
        local seedWire = assert(Json.Encode(seedPayload))
        local seeded = assert(ActorInventory.Decode(assert(Json.Decode(seedWire))))
        equal(seeded:Get(seedPayload.ownerActorId .. ":starter:1").wornSlot,
            "Tshirt", "seed-only outfit still reconstructs")
        equal(assert(Json.Encode(assert(seeded:ToPayload("SEED_ONLY")))), seedWire,
            "untouched outfit retains the same seed-only bytes")

        local added = assert(ledger:Add({
            fullType = "Base.Bandage",
            itemId = "inventory:compact:test:item:10",
            metadata = { source = "found" },
        }))
        truthy(added, "durable item added")
        local deltaPayload, deltaMode = ActorInventory.ToSmallestPayload(ledger)
        truthy(deltaPayload, deltaMode)
        equal(deltaMode, "BASELINE_DELTA",
            "added item cannot collapse to seed-only")

        local decoded = assert(ActorInventory.Decode(deltaPayload))
        truthy(decoded:Get("inventory:compact:test:item:10"),
            "first delta survives decode")
        local second = assert(decoded:Add({
            fullType = "Base.WaterBottleFull",
            metadata = { source = "second" },
        }))
        truthy(second, "second post-decode item added")
        local secondPayload, secondMode = ActorInventory.ToSmallestPayload(decoded)
        truthy(secondPayload, secondMode)
        equal(secondMode, "BASELINE_DELTA",
            "decoded delta remains delta after mutation")

        local reloaded = assert(ActorInventory.Decode(secondPayload))
        truthy(reloaded:Get("inventory:compact:test:item:10"),
            "first delta survives second encode")
        truthy(reloaded:Get(second.itemId),
            "second delta survives second encode")

        -- Removing all durable additions returns exactly to the deterministic
        -- baseline, so the ledger is again safe to collapse to SEED_ONLY.
        truthy(reloaded:Remove("inventory:compact:test:item:10"),
            "remove first added item")
        truthy(reloaded:Remove(second.itemId),
            "remove second added item")
        local collapsed, collapsedMode =
            ActorInventory.ToSmallestPayload(reloaded)
        truthy(collapsed, collapsedMode)
        equal(collapsedMode, "SEED_ONLY",
            "exact baseline can collapse after prior deltas")

        local shirt = assert(ledger:Add({ fullType = "Base.Shirt_FormalWhite" }))
        local hammer = assert(ledger:Add({ fullType = "Base.Hammer" }))
        local radio = assert(ledger:Add({ fullType = "Base.WalkieTalkie1" }))
        assert(ledger:SetEquipmentState({
            worn = { Shirt = shirt.itemId },
            equipped = { primary = hammer.itemId },
            attached = { ["Walkie Belt Right"] = radio.itemId },
        }))
        local outfitPayload, outfitMode = ActorInventory.ToSmallestPayload(ledger)
        equal(outfitMode, "BASELINE_DELTA", "outfit changes retain the compact codec")
        local wire = assert(Json.Encode(outfitPayload))
        local outfit = assert(ActorInventory.Decode(assert(Json.Decode(wire))))
        equal(outfit:Get(shirt.itemId).wornSlot, "Shirt", "worn slot survives replay")
        equal(outfit:Get(hammer.itemId).equippedSlot, "primary", "held slot survives replay")
        equal(outfit:Get(radio.itemId).attachedSlot, "Walkie Belt Right",
            "attachment slot survives replay")
        equal(outfit.revision, ledger.revision, "decode does not advance the revision")
        equal(assert(Json.Encode(assert(outfit:ToPayload("BASELINE_DELTA")))), wire,
            "decode and re-encode preserve compact bytes")
        for _, entry in ipairs(outfit:List()) do
            if entry.itemId ~= shirt.itemId then
                equal(entry.wornSlot, nil, "cleared starter outfit stays unequipped")
            end
        end

        print("psychopatz_actor_inventory_compaction_smoke: PASS")
    end)

    T.test("actor_inventory_large_sort", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local ActorInventory =
            require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local GroupRoute =
            require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"

        -- 1. Verify ActorInventory:List() sorts >550 items cleanly via iterative heapsort.
        local ledger = assert(ActorInventory.CreateForActor(
            "inventory:large:sort", "large-sort-seed", { starterItems = {} }))
        for i = 550, 1, -1 do
            local padded = string.format("item:%04d", i)
            assert(ledger:Add({
                fullType = "Base.Bandage",
                itemId = padded,
            }))
        end

        local listed = ledger:List()
        assert(#listed == 550, "expected 550 items, got " .. tostring(#listed))
        for i = 2, #listed do
            assert(listed[i - 1].itemId < listed[i].itemId,
                "list out of order at " .. tostring(i))
        end
        local smallestPayload, smallestMode = ActorInventory.ToSmallestPayload(ledger)
        assert(smallestPayload ~= nil and smallestMode ~= nil,
            "ToSmallestPayload succeeded on 550 items")

        -- 2. Verify GroupRoute.Normalize populates route.cumulative aligned with points.
        local route = GroupRoute.Normalize({
            { x = 0, y = 0, z = 0 },
            { x = 30, y = 0, z = 0 },
            { x = 30, y = 40, z = 0 },
            { x = 60, y = 40, z = 0 },
        }, { x = 0, y = 0, z = 0 }, { x = 60, y = 40, z = 0 })

        assert(type(route.cumulative) == "table", "route.cumulative populated")
        assert(#route.cumulative == #route.points,
            "cumulative length matches points length")
        assert(route.cumulative[1] == 0, "cumulative[1] == 0")
        assert(math.abs(route.cumulative[2] - 30) < 0.01, "cumulative[2] == 30")
        assert(math.abs(route.cumulative[3] - 70) < 0.01, "cumulative[3] == 70")
        assert(math.abs(route.cumulative[4] - route.totalDistance) < 0.01,
            "final cumulative matches totalDistance")

        print("PASS: psychopatz_actor_inventory_large_sort_smoke")
    end)

    T.test("corpse_items", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT =
            T.layerRoot("runtime_shared")
        local COMMON_ROOT =
            T.layerRoot("common_shared")

        package.path = SHARED_ROOT .. "?.lua;" .. COMMON_ROOT .. "?.lua;"
            .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual")
                    .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local values = {}
        local addCalls = 0
        local packetCalls = 0
        local transmitCalls = 0
        local clientOnly = false
        local server = true
        local container = {}

        function container:getItems()
            return makeList(values)
        end

        function container:AddItem(item)
            addCalls = addCalls + 1
            values[#values + 1] = item
            item.container = self
            return item
        end

        local function makeItem(fullType)
            local modData = {}
            return {
                container = nil,
                getFullType = function() return fullType end,
                getContainer = function(self) return self.container end,
                getModData = function() return modData end,
                setName = function(self, value) self.name = value end,
                setCondition = function(self, value) self.condition = value end,
            }
        end

        isClient = function() return clientOnly end
        isServer = function() return server end
        sendAddItemToContainer = function()
            packetCalls = packetCalls + 1
        end
        instanceItem = function(fullType)
            return makeItem(fullType)
        end

        local CorpseItems =
            require "PsychopatzCore/Inventory/PsychopatzCorpseItems"

        local spec = {
            fullType = "Base.IDcard",
            key = "test:identity:npc_1",
            customName = "ID Card: Test NPC",
            condition = 7,
            modData = {
                OwnerID = "npc_1",
                IsIdentityCard = true,
            },
        }

        local first, firstCreated = CorpseItems.Inject(container, spec)
        local second, secondCreated = CorpseItems.Inject(container, spec)

        assert(first, "first corpse item was not injected")
        assertEqual(first, second, "idempotent injection result")
        assertEqual(firstCreated, true, "first injection created item")
        assertEqual(secondCreated, false, "second injection reused item")
        assertEqual(#values, 1, "deduplicated container size")
        assertEqual(addCalls, 1, "single container mutation")
        assertEqual(packetCalls, 0, "no unsafe per-item corpse packet")
        assertEqual(first.name, "ID Card: Test NPC", "custom item name")
        assertEqual(first.condition, 7, "item condition")
        assertEqual(first:getModData().OwnerID, "npc_1", "custom metadata")
        assertEqual(
            first:getModData()[CorpseItems.INJECTION_KEY_FIELD],
            spec.key,
            "stable injection key"
        )

        local addedLoot = CorpseItems.Insert(container, {
            fullType = "Base.Bandage",
        }, {
            syncItem = true,
        })
        assert(addedLoot, "existing-corpse loot was not inserted")
        assertEqual(#values, 2, "existing-corpse insertion")
        assertEqual(packetCalls, 1, "existing-corpse native add packet")

        local corpse = {
            getContainer = function() return container end,
            transmitCompleteItemToClients = function()
                transmitCalls = transmitCalls + 1
            end,
        }
        local transmitted = CorpseItems.Transmit(corpse)
        assertEqual(transmitted, true, "authority corpse transmit")
        assertEqual(transmitCalls, 1, "single complete-corpse transmit")

        clientOnly = true
        server = false
        local rejected, _, reason = CorpseItems.Inject(container, {
            fullType = "Base.Bandage",
            key = "test:client-rejected",
        })
        assertEqual(rejected, nil, "client mutation rejection")
        assertEqual(reason, "not_authority", "client rejection reason")
        assertEqual(#values, 2, "client did not mutate corpse")

        print("psychopatz_corpse_items_smoke: ok")
    end)

    T.test("inventory_defaults", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local Defaults = Inventory.ItemStateDefaults
        local Portable = Inventory.PortableItemState
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local Types = Inventory.ItemTypeRegistry

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
            return value
        end

        Defaults.RegisterProvider(function(fullType)
            if fullType == "Base.MixedBottle" then
                return {
                    fluidAmount = 1,
                    fluidCapacity = 1,
                    fluidPrimaryType = "Water",
                    fluids = {
                        { type = "Water", amount = 0.6 },
                        { type = "Coffee", amount = 0.4 },
                    },
                }
            end
            if fullType ~= "Base.TestBottle" then return nil end
            return {
                fluidAmount = 1,
                fluidCapacity = 1,
                fluidPrimaryType = "Water",
                fluids = { { type = "Water", amount = 1 } },
                condition = 10,
                usedDelta = 1,
            }
        end, 7)

        local defaultDelta = Defaults.Diff("Base.TestBottle", {
            fluidAmount = 1,
            fluidCapacity = 1,
            fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 1 } },
            condition = 10,
            usedDelta = 1,
        })
        equal(defaultDelta, nil, "definition defaults are not serialized")
        equal(Defaults.Diff("Base.TestBottle", {}), nil,
            "absent fluid state uses the definition default")

        local partial = Defaults.Diff("Base.TestBottle", {
            fluidAmount = 0.5,
            fluidCapacity = 1,
            fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 0.5 } },
        })
        truthy(partial, "partial fluid creates a delta")
        equal(partial.fluidAmount, 0.5, "partial amount is retained")
        equal(partial.fluids, nil, "single-fluid mixture is not duplicated")

        local empty = Defaults.Diff("Base.TestBottle", { fluidAmount = 0 })
        truthy(empty, "empty fluid creates an explicit delta")
        equal(empty.fluidAmount, 0, "zero amount is not treated as missing")

        local effective = Defaults.Apply("Base.TestBottle", empty)
        equal(effective.fluidAmount, 0, "empty override applies")
        equal(effective.fluidPrimaryType, nil, "empty clears inherited primary")
        equal(effective.fluids, nil, "empty clears inherited mixture")

        local itemState = Inventory.resolveItemState({
            type = "Base.TestBottle", itemState = partial,
        })
        equal(itemState.fluidAmount, 0.5, "effective item state resolves")
        equal(itemState.fluidPrimaryType, "Water", "effective primary resolves")

        local singleFromMixed = Defaults.Diff("Base.MixedBottle", {
            fluidAmount = 1,
            fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 1 } },
        })
        truthy(singleFromMixed and singleFromMixed.fluids,
            "single-fluid override of mixed definition was lost")
        equal(singleFromMixed.fluids[1].amount, 1,
            "single-fluid override amount changed")
        local mixedEffective = Defaults.Apply("Base.MixedBottle", singleFromMixed)
        equal(#mixedEffective.fluids, 1,
            "mixed definition did not apply single-fluid override")
        equal(mixedEffective.fluids[1].type, "Water",
            "mixed definition applied the wrong single-fluid override")
        local mixedNetwork = Portable.ProjectNetworkState({
            fluidAmount = 1, fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 1 } },
        }, { fullType = "Base.MixedBottle" })
        equal(#mixedNetwork.fluids, 1,
            "network projection dropped a single-fluid mixed override")

        Types.load(nil)
        Types.scan({ "Base.TestBottle" })
        local defaultItem = {
            fullType = "Base.TestBottle",
            fluidState = {
                fluidAmount = 1, fluidCapacity = 1,
                fluidPrimaryType = "Water",
                fluids = { { type = "Water", amount = 1 } },
            },
        }
        function defaultItem:getFullType() return self.fullType end
        function defaultItem:getActualWeight() return 0.1 end
        function defaultItem:getWeight() return 0.1 end
        local defaultRecord = Inventory.encodeItem(defaultItem, 1)
        truthy(defaultRecord, "default item encodes")
        equal(defaultRecord[C.FLAGS] % (C.FLAG_FLUID * 2) >= C.FLAG_FLUID,
            false, "default fluid codec omits fluid payload")

        local emptyItem = {
            fullType = "Base.TestBottle", fluidState = { fluidAmount = 0 },
        }
        function emptyItem:getFullType() return self.fullType end
        function emptyItem:getActualWeight() return 0.1 end
        function emptyItem:getWeight() return 0.1 end
        local emptyRecord = Inventory.encodeItem(emptyItem, 1)
        truthy(emptyRecord, "empty item encodes")
        truthy(emptyRecord[C.FLAGS] % (C.FLAG_FLUID * 2) >= C.FLAG_FLUID,
            "empty fluid keeps an explicit payload")
        equal(emptyRecord[C.STATE][1].fluidAmount, 0,
            "empty fluid amount is encoded as zero")

        print("psychopatz_inventory_defaults_smoke: PASS")
    end)

    T.test("inventory_display_state", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local Display = require
            "PsychopatzCore/Inventory/PsychopatzInventoryDisplayState"
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
            return value
        end

        local foodFlags = C.FLAG_CONDITION + C.FLAG_FOOD
        local foodRecord = {
            1, 2, foodFlags, C.CODEC_FOOD,
            { 7, { 1.5, true, false, false, 0, -0.2, -0.1,
                32 + 16384 + 32768 + 65536 + 131072 + 262144,
                42, 99, 720, 72, 18, 36 } },
            0.5,
        }
        local foodState, foodKnown = Display.ProjectRecord(foodRecord)
        truthy(foodKnown, "food state known")
        equal(foodState.condition, 7, "food condition")
        equal(foodState.age, 1.5, "food age")
        equal(foodState.cooked, true, "food cooked")
        equal(foodState.rottenTime, 42, "food optional field")
        equal(foodState.foodLastAgedHours, nil, "aging checkpoint omitted")
        equal(foodState.foodCreatedAtHours, 99, "food creation anchor")
        equal(foodState.calories, 720, "food calories")
        equal(foodState.carbohydrates, 72, "food carbohydrates")
        equal(foodState.proteins, 18, "food proteins")
        equal(foodState.lipids, 36, "food lipids")

        local fluidFlags = C.FLAG_CONDITION + C.FLAG_FLUID
        local fluidRecord = {
            2, 1, fluidFlags, C.CODEC_FLUID,
            { 4, {
                fluidAmount = 0.75, fluidCapacity = 1,
                fluidPrimaryType = "Water", fluids = {
                    { type = "Water", amount = 0.5 },
                    { type = "Bleach", amount = 0.25 },
                },
            } },
            0.4,
        }
        local fluidState, fluidKnown = Inventory.projectItemState(fluidRecord)
        truthy(fluidKnown, "fluid state known")
        equal(fluidState.fluidPrimaryType, "Water", "fluid primary")
        equal(#fluidState.fluids, 2, "fluid mixture entries")
        equal(fluidState.fluids[2].type, "Bleach", "fluid mixture type")

        local compactState, compactKnown = Display.StateForRow({
            fullType = "Base.WaterBottle",
            compactItem = { cond = 3, uses = 0.5, fav = true,
                fluidState = { fluidAmount = 0.5, fluidPrimaryType = "Water" } },
        })
        truthy(compactKnown, "compact state known")
        equal(compactState.condition, 3, "compact condition alias")
        equal(compactState.usedDelta, 0.5, "compact uses alias")
        equal(compactState.favorite, true, "compact favorite alias")

        local projected = Display.ProjectNetworkState({
            condition = 4, foodLastAgedHours = 99,
            modData = { serial = "private" },
            fluidAmount = 1,
            fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 1 } },
        })
        equal(projected.condition, 4, "network condition")
        equal(projected.foodLastAgedHours, nil, "network checkpoint omitted")
        equal(projected.modData, nil, "network modData omitted")
        equal(projected.fluids, nil, "redundant single fluid omitted")

        print("psychopatz_inventory_display_state_smoke: PASS")
    end)

    T.test("inventory_framework", function()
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

        local function list(values)
            return { size = function() return #values end,
                get = function(_, index) return values[index + 1] end }
        end

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local Types = Inventory.ItemTypeRegistry
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local Util = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"
        local CodecSupport = require "PsychopatzCore/Inventory/Codecs/PsychopatzItemCodecSupport"

        equal(Util.number(2.5, false), 2.5, "numeric Java-style value remains numeric")
        equal(Util.number(nil, 0), 0, "numeric fallback")

        -- PZ InventoryItem instances are Java-backed objects. Codec restoration must
        -- never fall through to direct Lua-field assignment on non-table objects.
        local foreignObject = io.tmpfile()
        local foreignOK = pcall(CodecSupport.decodeCommon, foreignObject,
            C.FLAG_USED_DELTA, { 0.8125 })
        foreignObject:close()
        truthy(foreignOK, "codec wrote a Lua field onto a non-table object")

        Types.load(nil)
        Types.scan({ "Base.Nails", "Base.Apple", "Base.Axe" })
        equal(Types.getItemFullType, nil, "registry API remains encapsulated")
        equal(Types.getId("Base.Apple", false), 1, "deterministic initial id")
        equal(Types.getId("Base.Axe", false), 2, "sorted initial ids")
        equal(Types.getId("Base.Nails", false), 3, "sorted final id")
        local saved = Types.getData()
        Types.load(saved)
        Types.scan({ "Base.Nails", "Base.Axe", "Mod.Rifle" })
        equal(Types.getId("Base.Apple", false), 1, "removed type remains reserved")
        equal(Types.getId("Mod.Rifle", false), 4, "new type appends")
        Types.scan({ "Base.Apple", "Base.Nails", "Base.Axe", "Mod.Rifle" })
        equal(Types.getId("Base.Apple", false), 1, "returning type keeps id")

        local function makeItem(fullType, options)
            options = options or {}
            local item = {
                fullType = fullType, condition = options.condition,
                conditionMax = options.conditionMax or options.condition,
                usedDelta = options.usedDelta, favorite = options.favorite,
                customName = options.customName, modData = options.modData or {},
                weight = options.weight or 1, age = options.age,
                cooked = options.cooked, ammo = options.ammo,
                wetness = options.wetness,
                parts = options.parts or {},
            }
            function item:getFullType() return self.fullType end
            function item:getCondition() return self.condition end
            function item:getConditionMax() return self.conditionMax end
            function item:setCondition(value) self.condition = value end
            function item:getUsedDelta() return self.usedDelta end
            function item:setUsedDelta(value) self.usedDelta = value end
            function item:IsDrainable() return self.usedDelta ~= nil end
            function item:isFavorite() return self.favorite == true end
            function item:setFavorite(value) self.favorite = value end
            function item:isCustomName() return self.customName ~= nil end
            function item:getName() return self.customName end
            function item:setName(value) self.customName = value end
            function item:getModData() return self.modData end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:setActualWeight(value) self.weight = value end
            -- B42's generic ComboItem exposes these methods even when the item is not
            -- food, a weapon, or clothing. Codec selection must use actual class kind.
            function item:getAge() return self.age or 0 end
            function item:getCurrentAmmoCount() return self.ammo or 0 end
            function item:getWetness() return self.wetness or 0 end
            function item:getAllWeaponParts() return list(self.parts) end
            function item:attachWeaponPart(part) self.parts[#self.parts + 1] = part end
            if options.container then
                item.nested = options.container
                function item:getInventory() return self.nested end
            end
            if options.food then
                item.isFood = true
                function item:getAge() return self.age end
                function item:setAge(value) self.age = value end
                function item:isCooked() return self.cooked == true end
                function item:setCooked(value) self.cooked = value end
                function item:isBurnt() return false end
                function item:setBurnt(value) self.burnt = value end
                function item:isFrozen() return false end
                function item:setFrozen(value) self.frozen = value end
            end
            if options.weapon then
                item.isWeapon = true
                function item:getCurrentAmmoCount() return self.ammo end
                function item:setCurrentAmmoCount(value) self.ammo = value end
            end
            if options.clothing then
                item.isClothing = true
                function item:getWetness() return self.wetness end
                function item:setWetness(value) self.wetness = value end
                function item:getBloodlevel() return self.bloodLevel end
                function item:setBloodLevel(value) self.bloodLevel = value end
                function item:getDirtyness() return self.dirtyness end
                function item:setDirtyness(value) self.dirtyness = value end
            end
            return item
        end

        local function factory(fullType)
            if fullType == "Base.Nails" then return makeItem(fullType, { condition = 10, weight = 0.01 }) end
            if fullType == "Base.Apple" then return makeItem(fullType, { food = true, condition = 10 }) end
            if fullType == "Base.Axe" then return makeItem(fullType, { weapon = true, condition = 10, ammo = 0 }) end
            if fullType == "Base.WaterBottle" then
                return makeItem(fullType, { condition = 10, usedDelta = 1 })
            end
            if fullType == "Base.Shirt" then
                return makeItem(fullType, { condition = 10, clothing = true })
            end
            if fullType == "Base.Bag" then
                local nestedValues = {}
                local nested = { getItems = function() return list(nestedValues) end,
                    AddItem = function(_, value) nestedValues[#nestedValues + 1] = value return value end }
                return makeItem(fullType, { condition = 10, container = nested })
            end
            return makeItem(fullType, { condition = 10 })
        end

        local store = Inventory.createVirtualInventory({ maxWeight = 100000 })
        local nails = makeItem("Base.Nails", { condition = 10, weight = 0.01 })
        truthy(store:add(nails, 9000), "add nails")
        truthy(store:add(nails, 282), "batch nails")
        equal(store:getRecordCount(), 1, "identical records batch")
        equal(store.records[1][C.CODEC_ID], C.CODEC_GENERIC,
            "generic combo item was misclassified by inherited methods")
        equal(store:count("Base.Nails"), 9282, "logical count")
        equal(store:getLogicalItemCount(), 9282, "logical item count")

        local axeGood = makeItem("Base.Axe", { weapon = true, condition = 10, conditionMax = 10, ammo = 0 })
        local axeWorn = makeItem("Base.Axe", { weapon = true, condition = 7,
            conditionMax = 10, ammo = 0, parts = { makeItem("Base.Scope") } })
        truthy(store:add(axeGood), "add good axe")
        truthy(store:add(axeWorn), "add worn axe")
        equal(store:getRecordCount(), 3, "different condition remains separate")

        local unknownA = makeItem("Mod.Rifle", { condition = 5, modData = { serial = "A" } })
        local unknownB = makeItem("Mod.Rifle", { condition = 5, modData = { serial = "B" } })
        truthy(store:add(unknownA), "add unknown A")
        truthy(store:add(unknownB), "add unknown B")
        equal(store:getRecordCount(), 5, "unknown modded items do not merge")

        local token = store:reserve("Base.Nails", 3, "job-a")
        truthy(token, "reserve")
        equal(store:count("Base.Nails"), 9279, "reservation lowers available count")
        truthy(store:releaseReservation(token), "release reservation")
        equal(store:count("Base.Nails"), 9282, "release restores availability")
        token = store:reserve("Base.Nails", 2, "job-b")
        truthy(store:commitReservation(token), "commit reservation")
        equal(store:count("Base.Nails"), 9280, "commit consumes")

        local selectedAxe = store.records[2]
        local selectedToken = store:reserve({
            typeId = selectedAxe[1],
            predicate = function(candidate) return candidate == selectedAxe end,
        }, 1, "job-stateful")
        truthy(selectedToken, "predicate reservation")
        local selectedOK, selectedRecords = store:commitReservation(selectedToken)
        truthy(selectedOK, "predicate reservation commit")
        truthy(selectedRecords and selectedRecords[1], "predicate reservation records")

        local destination = Inventory.createVirtualInventory()
        truthy(Inventory.transfer(store, destination, "Base.Nails", 80,
            { skipAuthorityCheck = true }), "atomic transfer")
        equal(destination:count("Base.Nails"), 80, "destination transfer count")
        equal(store:count("Base.Nails"), 9200, "source transfer count")
        local failing = { add = function() return false, "rejected" end }
        local before = store:count("Base.Nails")
        local ok = Inventory.transfer(store, failing, "Base.Nails", 5,
            { skipAuthorityCheck = true })
        equal(ok, false, "failed transfer")
        equal(store:count("Base.Nails"), before, "failed transfer rolls back")

        local payload = Inventory.Serializer.serialize(store)
        equal(payload[1], C.VIRTUAL_SCHEMA, "virtual schema")
        local loaded = Inventory.Serializer.deserialize(payload)
        truthy(loaded, "deserialize")
        equal(loaded:count("Base.Nails"), store:count("Base.Nails"), "save load count")
        truthy(loaded:validate(), "loaded inventory validates")

        local apple = makeItem("Base.Apple", { food = true, condition = 8,
            conditionMax = 10, age = 2.5, cooked = true, favorite = true })
        local Tester = require "PsychopatzCore/Inventory/Debug/PsychopatzInventoryRoundTripTester"
        truthy(Tester.test(apple, factory), "food round trip")
        truthy(Tester.test(axeWorn, factory), "weapon round trip")
        truthy(Tester.test(makeItem("Base.Nails", { condition = 10, weight = 0.01 }), factory),
            "generic round trip")
        truthy(Tester.test(makeItem("Base.WaterBottle", {
            condition = 10, usedDelta = 0.35 }), factory), "drainable round trip")
        truthy(Tester.test(makeItem("Base.Shirt", {
            condition = 8, conditionMax = 10, clothing = true,
            wetness = 12, bloodLevel = 3 }), factory), "clothing round trip")
        truthy(Tester.test(unknownA, factory), "fallback modded round trip")
        local bagValues = { makeItem("Base.Nails", { condition = 10, weight = 0.01 }) }
        local bagContainer = { getItems = function() return list(bagValues) end,
            AddItem = function(_, value) bagValues[#bagValues + 1] = value return value end }
        local bag = makeItem("Base.Bag", { condition = 10, container = bagContainer })
        truthy(Tester.test(bag, factory), "nested container round trip")

        local customCodecOk = Inventory.registerCodec({
            id = 1001, name = "smoke_charge", priority = 200,
            matches = function(item) return item.charge ~= nil end,
            encode = function(item)
                return { flags = 0, state = { item.charge }, unitWeight = 1,
                    batchable = true }
            end,
            decode = function(item, _, state) item.charge = state[1] return true end,
            getStackKey = function(item) return item.charge end,
        })
        truthy(customCodecOk, "custom codec registration")
        local charged = makeItem("Mod.PowerCell", { condition = 10 })
        charged.charge = 75
        local chargedRecord = Inventory.encodeItem(charged)
        equal(chargedRecord[C.CODEC_ID], 1001, "custom codec selection")
        equal(chargedRecord[C.STACK_DISCRIMINATOR], 75, "custom codec stack key")

        local registryDelta = Inventory.NetworkCodec.encodeRegistryDelta(Types.getData().revision - 1)
        equal(#registryDelta.entries, 1, "incremental registry delta")
        local registryDebug = Types.getDebugSnapshot()
        truthy(registryDebug.registeredCount >= 4, "debug ledger registered count")
        equal(registryDebug.availableCount, 4, "debug ledger available count")
        equal(registryDebug.unavailableCount,
            registryDebug.registeredCount - registryDebug.availableCount,
            "debug ledger unavailable count")
        equal(registryDebug.gapCount, 0, "append-only ledger has no gaps")

        local physicalItems = { apple, axeWorn }
        local container = {}
        function container:getItems() return list(physicalItems) end
        function container:AddItem(item) physicalItems[#physicalItems + 1] = item return item end
        function container:DoRemoveItem(item)
            for i = #physicalItems, 1, -1 do if physicalItems[i] == item then table.remove(physicalItems, i) return end end
        end
        local virtualized = Inventory.virtualize(container)
        truthy(virtualized, "physical to virtual")
        equal(virtualized:getLogicalItemCount(), 2, "physical conversion count")

        -- Physical destinations expose the native capacity APIs through Core.  The
        -- preflight must account for the whole requested quantity and for weight
        -- released by the sell side without mutating the container.
        local capacityItems = {}
        local capacityContainer = { capacity = 2, used = 1 }
        function capacityContainer:getItems() return list(capacityItems) end
        function capacityContainer:getAvailableWeightCapacity()
            return self.capacity - self.used
        end
        function capacityContainer:getCapacityWeight() return self.used end
        function capacityContainer:getMaxWeight() return self.capacity end
        function capacityContainer:isItemAllowed() return true end
        function capacityContainer:hasRoomFor(_, item)
            return self:getAvailableWeightCapacity() >= item:getActualWeight()
        end
        function capacityContainer:AddItem(item)
            capacityItems[#capacityItems + 1] = item
            return item
        end
        function capacityContainer:DoRemoveItem(item)
            for index = #capacityItems, 1, -1 do
                if capacityItems[index] == item then
                    table.remove(capacityItems, index)
                    return
                end
            end
        end
        local capacityPhysical = Inventory.wrapPhysicalInventory(capacityContainer, {
            factory = factory,
        })
        local capacityRecord = Inventory.encodeItem(makeItem("Base.Axe", {
            condition = 10, weight = 1,
        }))
        truthy(capacityPhysical:canAdd(capacityRecord, 1),
            "one item fits physical capacity")
        local tooMany, tooManyReason = capacityPhysical:canAdd(capacityRecord, 2)
        equal(tooMany, false, "whole quantity capacity is prevalidated")
        equal(tooManyReason, "destination_capacity",
            "capacity rejection reason")
        truthy(capacityPhysical:canAdd(capacityRecord, 2, nil, 1),
            "released sell weight makes room for buy quantity")
        equal(#capacityItems, 0, "capacity preflight does not mutate")

        Types.getId("Base.Money", true)
        local nestedItems = {}
        local nestedContainer = {}
        function nestedContainer:getItems() return list(nestedItems) end
        function nestedContainer:AddItem(item)
            nestedItems[#nestedItems + 1] = item
            return item
        end
        function nestedContainer:DoRemoveItem(item)
            for i = #nestedItems, 1, -1 do
                if nestedItems[i] == item then table.remove(nestedItems, i); return end
            end
        end
        local nestedMoney = makeItem("Base.Money", { condition = 10 })
        function nestedMoney:getContainer() return nestedContainer end
        nestedItems[1] = nestedMoney
        local nestedBag = makeItem("Base.Bag", {
            condition = 10, container = nestedContainer,
        })
        local recursiveRootItems = { nestedBag }
        local recursiveRoot = {
            getItems = function() return list(recursiveRootItems) end,
            AddItem = function(_, item)
                recursiveRootItems[#recursiveRootItems + 1] = item
                return item
            end,
        }
        local recursive = Inventory.wrapPhysicalInventory(recursiveRoot, {
            recursive = true,
        })
        equal(recursive:count({ fullType = "Base.Money" }), 1,
            "recursive physical material count")
        local removedOK, removedMoney = recursive:remove({
            fullType = "Base.Money",
        }, 1)
        truthy(removedOK, "recursive physical material removal")
        equal(#nestedItems, 0, "nested source removed")
        truthy(recursive:restoreRemoved(removedMoney), "nested material rollback")
        equal(#nestedItems, 1, "nested source restored")
        local destinationItems = {}
        local destinationContainer = {}
        function destinationContainer:getItems() return list(destinationItems) end
        function destinationContainer:AddItem(item) destinationItems[#destinationItems + 1] = item return item end
        function destinationContainer:DoRemoveItem(item)
            for i = #destinationItems, 1, -1 do if destinationItems[i] == item then table.remove(destinationItems, i) return end end
        end
        truthy(Inventory.materialize(virtualized, destinationContainer, { factory = factory }),
            "virtual to physical")
        equal(#destinationItems, 2, "materialized item count")

        InventoryItemFactory = { CreateItem = function() return nil end }
        instanceItem = factory
        local fallbackDecoded, fallbackReason = Inventory.decodeItem(
            Inventory.encodeItem(makeItem("Base.Apple", {
                food = true, condition = 10,
            }))
        )
        truthy(fallbackDecoded,
            "global instanceItem fallback failed: " .. tostring(fallbackReason))
        equal(fallbackDecoded:getFullType(), "Base.Apple",
            "global instanceItem fallback decoded wrong type")
        InventoryItemFactory = nil
        instanceItem = nil

        -- The engine's Kahlua Java bridge can raise a raw Java exception instead of
        -- returning nil (NullPointerException in ReturnValues.put on a reused
        -- reflection-pool entry). A raising engine factory must degrade to a decode
        -- reason, never propagate into the caller's materialization pass.
        local bridgeRecord = Inventory.encodeItem(makeItem("Base.Apple", {
            food = true, condition = 10,
        }))
        truthy(bridgeRecord, "raising-bridge encode")
        local raisingBridge = function() error("engine bridge failure") end
        InventoryItemFactory = { CreateItem = raisingBridge }
        instanceItem = raisingBridge
        local guardedItem, guardedReason = Inventory.decodeItem(bridgeRecord)
        equal(guardedItem, nil, "raising engine factory must not yield an item")
        equal(guardedReason, "item_type_unavailable", "raising engine factory reason")

        -- A guarded failure must still fall through to the next engine path.
        InventoryItemFactory = { CreateItem = raisingBridge }
        instanceItem = factory
        local recoveredItem = Inventory.decodeItem(bridgeRecord)
        truthy(recoveredItem, "guarded failure must fall through to instanceItem")
        equal(recoveredItem:getFullType(), "Base.Apple", "guarded fallback type")
        InventoryItemFactory = nil
        instanceItem = nil

        -- A type the script manager cannot resolve must never reach the engine:
        -- CreateItem carries eight overloads, and a bridged call that fails overload
        -- resolution corrupts Kahlua's shared MethodArguments pool, which then breaks
        -- unrelated Java calls (item creation) later in the same session.
        local engineCalls = 0
        local countingFactory = function(fullType)
            engineCalls = engineCalls + 1
            return factory(fullType)
        end
        getScriptManager = function() return { FindItem = function() return nil end } end
        InventoryItemFactory = { CreateItem = countingFactory }
        instanceItem = countingFactory
        local absentItem, absentReason = Inventory.decodeItem(bridgeRecord)
        equal(absentItem, nil, "type absent from scripts must not decode")
        equal(absentReason, "item_type_unavailable", "type absent from scripts reason")
        equal(engineCalls, 0, "engine must not be called for a type absent in scripts")

        -- The same record must still materialize while its script does exist.
        getScriptManager = function()
            return { FindItem = function() return { fullType = "Base.Apple" } end }
        end
        local presentItem = Inventory.decodeItem(bridgeRecord)
        truthy(presentItem, "type present in scripts must still materialize")
        equal(presentItem:getFullType(), "Base.Apple", "script-present decode type")
        truthy(engineCalls > 0, "engine must be called for a type present in scripts")
        getScriptManager = nil
        InventoryItemFactory = nil
        instanceItem = nil

        print("psychopatz_inventory_framework_smoke: PASS")
    end)

    T.test("inventory_reversible", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local item = {
            fullType = "Base.Katana",
            condition = 7,
            conditionMax = 10,
            weight = 2,
        }
        function item:getFullType() return self.fullType end
        function item:getCondition() return self.condition end
        function item:getConditionMax() return self.conditionMax end
        function item:getActualWeight() return self.weight end
        function item:getWeight() return self.weight end
        function item:isFavorite() return false end
        function item:isCustomName() return false end
        function item:getModData() return {} end

        local source = Inventory.createVirtualInventory({ maxWeight = 100 })
        local destination = Inventory.createVirtualInventory({ maxWeight = 100 })
        truthy(source:add(item), "source item")

        local moved, handle = Inventory.transfer(
            source,
            destination,
            "Base.Katana",
            1,
            { skipAuthorityCheck = true, reversible = true }
        )
        truthy(moved, "reversible transfer")
        truthy(handle and type(handle.rollback) == "function", "undo handle")
        equal(source:count("Base.Katana"), 0, "source after transfer")
        equal(destination:count("Base.Katana"), 1, "destination after transfer")
        truthy(handle:rollback(), "reversible transfer rollback")
        equal(source:count("Base.Katana"), 1, "source after rollback")
        equal(destination:count("Base.Katana"), 0, "destination after rollback")
        truthy(handle:rollback(), "rollback is idempotent")

        -- A physical destination returns native objects, not item-record tables.  The
        -- reversible path must remove that exact object even when another matching
        -- full type is added afterward.
        local physicalSource = Inventory.createVirtualInventory({ maxWeight = 100 })
        local nativeDestination = { items = {} }
        function nativeDestination:add(record)
            local native = { fullType = record.fullType, marker = #self.items + 1 }
            self.items[#self.items + 1] = native
            return true, native
        end
        function nativeDestination:_nativeRemove(native)
            for index = #self.items, 1, -1 do
                if self.items[index] == native then
                    table.remove(self.items, index)
                    return true
                end
            end
            return false
        end
        truthy(physicalSource:add(item), "physical source item")
        local physicalMoved, physicalHandle = Inventory.transfer(
            physicalSource,
            nativeDestination,
            "Base.Katana",
            1,
            { skipAuthorityCheck = true, reversible = true }
        )
        truthy(physicalMoved, "physical reversible transfer")
        local movedNative = nativeDestination.items[1]
        nativeDestination.items[#nativeDestination.items + 1] = {
            fullType = "Base.Katana", marker = "decoy"
        }
        truthy(physicalHandle:rollback(), "physical rollback")
        equal(#nativeDestination.items, 1, "physical rollback preserves decoy")
        equal(nativeDestination.items[1].marker, "decoy",
            "physical rollback removes exact native object")
        equal(physicalSource:count("Base.Katana"), 1,
            "physical rollback restores source record")
        equal(movedNative.marker, 1, "native object was the moved object")

        print("psychopatz inventory reversible smoke: ok")
    end)

    T.test("inventory_tooltip_layout", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT_ROOT = T.layerRoot("runtime_client")
        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = CLIENT_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;"
            .. package.path

        local Base = {}
        Base.__index = Base

        function Base:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Base:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height }, self)
        end

        function Base:initialise() end
        function Base:setWidth(value) self.width = value end
        function Base:setHeight(value) self.height = value end
        function Base:setVisible() end

        ISPanel = Base
        UIFont = { Small = 1 }
        package.preload["ISUI/ISPanel"] = function() return Base end

        getCore = function()
            return {
                getScreenWidth = function() return 1920 end,
                getScreenHeight = function() return 1080 end,
            }
        end
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, value) return #tostring(value) * 8 end,
                getFontFromEnum = function()
                    return { getLineHeight = function() return 16 end }
                end,
            }
        end

        local Tooltip = require
            "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltip"
        local tooltip = Tooltip:new(0, 0, 1, 1, nil, {})

        tooltip:setModel({ title = "Water Bottle", lines = {
            { label = "Encumbrance", value = "0.1" },
        } })
        local sparseWidth = tooltip.width
        local sparseHeight = tooltip.height

        tooltip:setModel({ title = "Water Bottle (Mixed Liquids)", lines = {
            { section = true, label = "Liquids" },
            { label = "Amount", value = "1.00 / 2.00", progress = 0.5 },
            { label = "Water", value = "1.00" },
            { label = "Coffee", value = "1.00 (50%)", progress = 0.5 },
            { section = true, label = "Food" },
            { label = "Condition", value = "3 / 5", progress = 0.6 },
        } })
        assert(tooltip.width > sparseWidth,
            "tooltip width did not grow with its content")
        assert(tooltip.height > sparseHeight,
            "tooltip height did not grow with its sections")
        assert(tooltip.width <= 520,
            "tooltip ignored its content-width safety cap")

        print("psychopatz_inventory_tooltip_layout_smoke: PASS")
    end)

    T.test("inventory_tooltip_model", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT_ROOT = T.layerRoot("runtime_client")
        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = CLIENT_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;"
            .. package.path

        PsychopatzCore = {}

        local Model = require
            "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipModel"

        local capabilities = {
            food = true,
            clothing = true,
            fluid = true,
            condition = true,
            conditionAlways = true,
            drainable = true,
            ammo = true,
        }

        local model = Model.Build({
            fullType = "Base.Test",
            name = "Test",
            stateful = true,
            tooltipState = {
                condition = 3,
                conditionMax = 5,
                usedDelta = 0.5,
                ammoCount = 2,
                roundChambered = true,
                jammed = true,
                age = 0.5,
                hungChange = -0.2,
                thirstChange = -0.1,
                cooked = true,
                frozen = true,
                freezingTime = 50,
                dangerousUncooked = true,
                tainted = true,
                poison = true,
                poisonPower = 1,
                wetness = 0.2,
                bloodLevel = 0.3,
                dirtyness = 0.4,
                fluidAmount = 1,
                fluidCapacity = 2,
                fluidPrimaryType = "Water",
                fluids = {
                    { type = "Water", amount = 0.5 },
                    { type = "Bleach", amount = 0.5 },
                },
            },
        }, nil, {
            translate = function(_, fallback) return fallback end,
            itemProfileProvider = function()
                return { capabilities = capabilities }
            end,
            foodProfileProvider = function() return {} end,
        })

        assert(model and model.title and model.title:find("Test", 1, true))
        assert(#model.lines > 10)

        local labels = {}
        for _, line in ipairs(model.lines) do labels[line.label] = true end
        assert(labels.Liquids, "fluid section missing")
        assert(labels.Food, "food section missing")
        assert(labels.Clothing, "clothing section missing")
        assert(labels.Condition, "condition line missing")
        assert(labels.Jammed, "ammo line missing")

        print("psychopatz_inventory_tooltip_model_smoke: PASS")
    end)

    T.test("item_type_ledger", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("common_shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = {
            Inventory = {},
            UI = { Theme = {}, Layout = {} },
            DebugHub = {},
            Translation = {
                GetKey = function(key, fallback)
                    return "[translated] " .. tostring(key)
                end,
            },
        }

        local Window = {}
        function Window:derive()
            local child = {}
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        PsychopatzWindow = Window

        local registered
        function PsychopatzCore.DebugHub.RegisterTool(definition)
            registered = definition
            return true
        end

        package.preload["ISUI/ISTextEntryBox"] = function()
            ISTextEntryBox = {}
            return ISTextEntryBox
        end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] = function()
            return PsychopatzCore.DebugHub
        end

        local Types = require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
        Types.load(nil)
        Types.scan({ "Base.Apple", "Base.Nails" })
        dofile(CLIENT
            .. "PsychopatzCore/UI/Inventory/PsychopatzItemTypeLedgerWindow.lua")

        equal(registered.id, "psychopatz.inventory.itemTypeLedger",
            "debug hub ledger registration")
        equal(registered.title, "[translated] UI_PsychopatzDebugHub_ItemTypeLedger_Title",
            "ledger hub title uses Core translation")
        equal(registered.description,
            "[translated] UI_PsychopatzDebugHub_ItemTypeLedger_Description",
            "ledger hub description uses Core translation")
        equal(type(registered.action), "function", "ledger launch action")
        local snapshot = Types.getDebugSnapshot()
        equal(snapshot.registeredCount, 2, "ledger registered count")
        equal(snapshot.availableCount, 2, "ledger available count")
        equal(snapshot.gapCount, 0, "ledger gap count")

        print("psychopatz_item_type_ledger_smoke: PASS")
    end)

    T.test("npc_inventory", function()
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

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local ActorInventory = require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local C = Inventory.Constants

        local function mockWeapon()
            local item = {
                fullType = "Base.Axe", condition = 7, conditionMax = 10,
                customName = "Found Axe", modData = { source = "p2" },
                weight = 2, ammo = 3, isWeapon = true,
            }
            function item:getFullType() return self.fullType end
            function item:getCondition() return self.condition end
            function item:getConditionMax() return self.conditionMax end
            function item:getCurrentAmmoCount() return self.ammo end
            function item:isCustomName() return self.customName ~= nil end
            function item:getName() return self.customName end
            function item:getModData() return self.modData end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:isFavorite() return false end
            return item
        end

        local encoded = Inventory.encodeItem(mockWeapon())
        truthy(encoded, "Core item codec encoded weapon")
        equal(encoded[C.CODEC_ID], C.CODEC_WEAPON, "weapon codec selected")

        local ledger, reason = ActorInventory.new({
            actorId = "pnc:test:inventory",
            seed = "inventory-seed",
            starterItems = {
                { itemId = "pnc:test:inventory:axe", fullType = "Base.Axe",
                    record = encoded, equippedSlot = "primary" },
                { itemId = "pnc:test:inventory:bag", fullType = "Base.Bag",
                    containerId = nil },
            },
        })
        truthy(ledger, reason)
        truthy(ledger:SetContainer("pnc:test:inventory:axe",
            "pnc:test:inventory:bag"), "container reference")
        local updated = mockWeapon()
        updated.condition = 4
        updated.customName = "Worn Axe"
        local updatedRecord = Inventory.encodeItem(updated)
        truthy(ledger:Update("pnc:test:inventory:axe", { record = updatedRecord }),
            "exact item state update")

        local fullPayload = ledger:ToPayload("FULL")
        truthy(fullPayload, "full payload")
        equal(fullPayload.mode, "FULL", "full mode")
        local fullReloaded, fullReason = ActorInventory.Decode(fullPayload)
        truthy(fullReloaded, fullReason)
        equal(fullReloaded:Get("pnc:test:inventory:axe").record[C.QUANTITY],
            encoded[C.QUANTITY], "full quantity")
        equal(fullReloaded:Get("pnc:test:inventory:axe").record[C.STATE][1],
            updatedRecord[C.STATE][1], "full exact item state")
        equal(fullReloaded:Get("pnc:test:inventory:axe").containerId,
            "pnc:test:inventory:bag", "full container reference")

        local deltaPayload = ledger:ToPayload("BASELINE_DELTA")
        truthy(deltaPayload, "baseline delta payload")
        truthy(deltaPayload.baseline.items, "baseline item records")
        truthy(deltaPayload.deltas, "item deltas")
        local deltaReloaded, deltaReason = ActorInventory.Decode(deltaPayload)
        truthy(deltaReloaded, deltaReason)
        equal(deltaReloaded:Get("pnc:test:inventory:axe").record[C.STATE][1],
            updatedRecord[C.STATE][1], "delta exact item state")
        equal(deltaReloaded:Get("pnc:test:inventory:axe").containerId,
            "pnc:test:inventory:bag", "delta container reference")

        local deterministic = ActorInventory.new({
            actorId = "pnc:test:deterministic", seed = "starter-seed",
        })
        local seedPayload, seedReason = deterministic:ToPayload("SEED_ONLY")
        truthy(seedPayload, seedReason)
        local seedReloaded, seedReloadReason = ActorInventory.Decode(seedPayload)
        truthy(seedReloaded, seedReloadReason)
        local seedItems = deterministic:List()
        local restoredSeedItems = seedReloaded:List()
        equal(#restoredSeedItems, #seedItems, "seed starter count")
        for index = 1, #seedItems do
            equal(restoredSeedItems[index].itemId, seedItems[index].itemId,
                "seed stable item id")
            equal(restoredSeedItems[index].fullType, seedItems[index].fullType,
                "seed stable full type")
            equal(restoredSeedItems[index].wornSlot, seedItems[index].wornSlot,
                "seed stable equipment slot")
        end

        local sparse = Json.Decode(Json.Encode({ 1, nil, nil, { attachment = true } }))
        truthy(sparse, "sparse codec state decoded")
        equal(sparse[4].attachment, true, "sparse codec state preserves tail")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        truthy(Actors.Inventory, "public actor inventory API")
        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "pnc:test:actor-inventory",
            identitySeed = "actor-inventory-seed",
        })
        truthy(actor, actorReason)
        truthy(actor.personalInventory, "actor personal inventory")
        equal(actor.personalInventory.stock, nil, "inventory has no merchant stock")
        equal(actor.personalInventory.budget, nil, "inventory has no merchant budget")
        local actorSave = registry:Save()
        local actorFresh = Actors.NewRegistry()
        truthy(actorFresh:Load(actorSave), "actor inventory save reload")
        local actorReloaded = actorFresh:Get("pnc:test:actor-inventory")
        equal(Json.Encode(actorReloaded.personalInventory),
            Json.Encode(actor.personalInventory), "actor inventory payload parity")

        print("psychopatz_npc_inventory_smoke: PASS")
    end)

    T.test("world_inventory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("runtime_shared")
        local SERVER_ROOT = T.layerRoot("runtime_server")
        local COMMON_ROOT = T.layerRoot("common_shared")
        package.path = COMMON_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;"
            .. SERVER_ROOT .. "?.lua;" .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local serverCommandHandler
        Events = {
            OnServerCommand = {
                Add = function(callback) serverCommandHandler = callback end,
            },
        }

        local multiplayerServer = false
        local multiplayerClient = false
        local sentApproval
        local nativeCommand
        local localTeleport
        local player = {
            teleportTo = function(_, x, y, z) localTeleport = { x = x, y = y, z = z } end,
        }

        isServer = function() return multiplayerServer end
        isClient = function() return multiplayerClient end
        isDebugEnabled = function() return true end
        getSpecificPlayer = function() return player end
        sendServerCommand = function(target, module, command, args)
            sentApproval = { target = target, module = module, command = command, args = args }
        end
        SendCommandToServer = function(command) nativeCommand = command end

        local Teleport = require "PsychopatzCore/World/PsychopatzTeleport"
        require "PsychopatzCore/World/PsychopatzTeleportClient"
        assertEqual(Teleport.ToCoordinates(player, 12000.5, 13000.25, 1.9), true, "single-player teleport")
        assertEqual(localTeleport.x, 12000.5, "single-player x")
        assertEqual(localTeleport.z, 1, "single-player z normalized")

        multiplayerServer = true
        assertEqual(Teleport.ToCoordinates(player, 25000.5, 26000.5, 2), true, "server approval")
        assertEqual(sentApproval.target, player, "approval target")
        assertEqual(sentApproval.module, "PsychopatzCore", "approval module")
        assertEqual(sentApproval.command, "TeleportApproved", "approval command")

        multiplayerServer = false
        multiplayerClient = true
        localTeleport = nil
        serverCommandHandler(sentApproval.module, sentApproval.command, sentApproval.args)
        assertEqual(localTeleport and localTeleport.x, 25000.5, "client applies approved teleport x")
        assertEqual(localTeleport and localTeleport.y, 26000.5, "client applies approved teleport y")
        assertEqual(localTeleport and localTeleport.z, 2, "client applies approved teleport z")
        assertEqual(Teleport.ToCoordinates(player, 0 / 0, 1, 0), false, "invalid coordinate rejected")

        local addedPackets = {}
        local removedPackets = {}
        sendAddItemToContainer = function(container, item)
            addedPackets[#addedPackets + 1] = { container = container, item = item }
        end
        sendRemoveItemFromContainer = function(container, item)
            removedPackets[#removedPackets + 1] = { container = container, item = item }
        end

        local nextID = 100
        ImmutableColor = {
            new = function(r, g, b)
                return {
                    getRedFloat = function() return r end,
                    getGreenFloat = function() return g end,
                    getBlueFloat = function() return b end,
                }
            end,
        }
        local function newItem(fullType, container)
            nextID = nextID + 1
            local item = {
                id = nextID,
                fullType = fullType,
                container = container,
                condition = 10,
                attachedSlot = -1,
                attachedSlotType = "Walkie Belt Left",
                attachedToModel = "SmallBeltLeft",
                modelIndex = 0,
                customColor = false,
                colorR = 1,
                colorG = 1,
                colorB = 1,
                syncCount = 0,
                visual = {
                    baseTexture = -1,
                    textureChoice = -1,
                },
            }
            function item:getID() return self.id end
            function item:getFullType() return self.fullType end
            function item:getContainer() return self.container end
            function item:getName() return self.customName or self.fullType end
            function item:isCustomName() return self.customName ~= nil end
            function item:setName(value) self.customName = value end
            function item:isFavorite() return self.favorite == true end
            function item:setFavorite(value) self.favorite = value end
            function item:getCondition() return self.condition end
            function item:IsDrainable() return false end
            function item:setCondition(value) self.condition = value end
            function item:getConditionMax() return 10 end
            function item:setAttachedSlot(value) self.attachedSlot = value end
            function item:setAttachedSlotType(value) self.attachedSlotType = value end
            function item:setAttachedToModel(value) self.attachedToModel = value end
            function item:getModelIndex() return self.modelIndex end
            function item:setModelIndex(value) self.modelIndex = value end
            function item:isCustomColor() return self.customColor end
            function item:setCustomColor(value) self.customColor = value end
            function item:getColorRed() return self.colorR end
            function item:getColorGreen() return self.colorGreen or self.colorG end
            function item:getColorBlue() return self.colorBlue or self.colorB end
            function item:setColorRed(value) self.colorR = value end
            function item:setColorGreen(value) self.colorG = value end
            function item:setColorBlue(value) self.colorB = value end
            function item:syncItemFields() self.syncCount = self.syncCount + 1 end
            function item:getVisual() return self.visual end
            function item:getClothingItem() return {} end
            function item.visual:setBaseTexture(value) self.baseTexture = value end
            function item.visual:getBaseTexture() return self.baseTexture end
            function item.visual:setTextureChoice(value) self.textureChoice = value end
            function item.visual:getTextureChoice() return self.textureChoice end
            function item.visual:setDecal(value) self.decal = value end
            function item.visual:getDecal() return self.decal end
            function item.visual:setTint(value) self.tint = value end
            function item.visual:getTint() return self.tint end
            return item
        end

        local function newContainer()
            local values = {}
            local container = { values = values }
            function container:getItems() return javaList(values) end
            function container:getItemById(id)
                for _, item in ipairs(values) do
                    if item:getID() == id then return item end
                end
                return nil
            end
            function container:AddItems(fullType, count)
                local created = {}
                for _ = 1, count do
                    local item = newItem(fullType, self)
                    values[#values + 1] = item
                    created[#created + 1] = item
                end
                return javaList(created)
            end
            function container:DoRemoveItem(target)
                for index, item in ipairs(values) do
                    if item == target then
                        table.remove(values, index)
                        return
                    end
                end
            end
            return container
        end

        multiplayerClient = false
        multiplayerServer = true
        local ItemTransfer = require "PsychopatzCore/Inventory/PsychopatzItemTransfer"
        local inventory = newContainer()
        function player:getInventory() return inventory end
        function player:getPrimaryHandItem() return self.primary end
        function player:getSecondaryHandItem() return self.secondary end
        function player:setPrimaryHandItem(item) self.primary = item end
        function player:setSecondaryHandItem(item) self.secondary = item end

        local created = ItemTransfer.GiveToPlayer(player, "Base.Axe", 2, {
            condition = 7,
            visualFullType = "Base.Axe",
            visualBaseTexture = 3,
            visualTextureChoice = 6,
            visualDecal = "SpiffoLogo",
            visualTintR = 0.9,
            visualTintG = 0.8,
            visualTintB = 0.1,
            visualModelIndex = 1,
            visualCustomColor = true,
            visualColorR = 0.4,
            visualColorG = 0.5,
            visualColorB = 0.6,
        })
        assertEqual(created:size(), 2, "give count")
        assertEqual(created:get(0).condition, 7, "state applied before sync")
        assertEqual(created:get(0).syncCount, 0,
            "new item sent a premature SyncItemFields packet")
        assertEqual(created:get(0).visual.baseTexture, 3,
            "visual base texture applied before sync")
        assertEqual(created:get(0).visual.textureChoice, 6,
            "visual texture choice applied before sync")
        assertEqual(created:get(0).visual.decal, "SpiffoLogo",
            "visual decal applied before sync")
        assertEqual(created:get(0).visual.tint:getGreenFloat(), 0.8,
            "visual tint applied before sync")
        assertEqual(created:get(0).modelIndex, 1,
            "item model index applied before sync")
        assertEqual(created:get(0).colorG, 0.5,
            "item color applied before sync")
        assertEqual(created:get(0).customColor, true,
            "item custom-color flag applied before sync")
        assertEqual(#addedPackets, 2, "native add packets")

        local first = created:get(0)
        local second = created:get(1)
        assertEqual(ItemTransfer.CaptureState(first).visualDecal,
            "SpiffoLogo", "visual decal captured for transfer")
        assertEqual(ItemTransfer.CaptureState(first).visualModelIndex,
            1, "item model index captured for transfer")
        player.primary = first
        first.attachedSlot = 2
        first.attachedSlotType = "Walkie Belt Left"
        first.attachedToModel = "SmallBeltLeft"
        local beforeDuplicate = #inventory.values
        local duplicate, duplicateReason = ItemTransfer.TakeFromPlayer(player, { first:getID(), first:getID() })
        assertEqual(duplicate, nil, "duplicates rejected")
        assertEqual(duplicateReason, "invalid_item_selection", "duplicate reason")
        assertEqual(#inventory.values, beforeDuplicate, "validation completed before mutation")

        local taken = ItemTransfer.TakeFromPlayer(player, { first:getID(), second:getID() }, {
            expectedFullType = "Base.Axe",
        })
        assertEqual(#taken, 2, "take count")
        assertEqual(player.primary, nil, "held reference cleared")
        assertEqual(first.attachedSlot, -1, "player transfer clears attached slot")
        assertEqual(first.attachedSlotType, nil,
            "player transfer clears attached slot type")
        assertEqual(first.attachedToModel, nil,
            "player transfer clears attached model")
        assertEqual(#inventory.values, 0, "items removed")
        assertEqual(#removedPackets, 2, "native remove packets")

        local bag = newItem("Base.Bag_DuffelBag", inventory)
        local bagInventory = newContainer()
        function bag:getItemContainer() return bagInventory end
        inventory.values[#inventory.values + 1] = bag
        local nested = bagInventory:AddItems("Base.Money", 1):get(0)
        local nestedTaken = ItemTransfer.TakeFromPlayer(player, nested:getID())
        assertEqual(nestedTaken[1], nested, "nested item resolved")
        assertEqual(#bagInventory.values, 0, "nested item removed")
        assertEqual(#inventory.values, 1, "containing bag preserved")

        local resolvedRoot = ItemTransfer.ResolvePlayerContainer(player, "root")
        assertEqual(resolvedRoot, inventory, "root destination resolved")
        local resolvedBag = ItemTransfer.ResolvePlayerContainer(player, bag:getID())
        assertEqual(resolvedBag, bagInventory, "nested destination resolved")
        local nestedCreated = ItemTransfer.GiveToPlayerContainer(
            player, bag:getID(), "Base.Bandage", 1, {
                condition = 6,
                favorite = true,
                customName = "Emergency Bandage",
            }
        )
        assertEqual(nestedCreated:size(), 1, "give to nested container")
        assertEqual(nestedCreated:get(0).condition, 6, "nested state condition")
        assertEqual(nestedCreated:get(0).favorite, true, "nested state favorite")
        assertEqual(nestedCreated:get(0).customName, "Emergency Bandage", "nested custom name")

        local captured = ItemTransfer.CaptureState(nestedCreated:get(0))
        assertEqual(captured.condition, 6, "captured condition")
        assertEqual(captured.favorite, true, "captured favorite")
        assertEqual(captured.customName, "Emergency Bandage", "captured custom name")
        assertEqual(captured.visualFullType, "Base.Bandage",
            "captured visual identity")

        local capturedItem = nestedCreated:get(0)
        function capturedItem:getModData()
            return {
                owner = "Forrest",
                nested = { ignored = true },
            }
        end
        local luaNext = next
        next = nil
        local kahluaCompatible, kahluaState = pcall(ItemTransfer.CaptureState, capturedItem)
        next = luaNext
        assertEqual(kahluaCompatible, true, "capture state avoids unavailable Kahlua next")
        assertEqual(kahluaState.modData.owner, "Forrest", "scalar mod data captured")
        assertEqual(kahluaState.modData.nested, nil, "nested mod data omitted")

        print("psychopatz_world_inventory_smoke: ok")
    end)

    T.test("container_sync_authority", function()
        T.addPackagePaths()
        local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
        local env = Fakes.Install({ isServer = false, isClient = false })
        local ContainerSync = require "PsychopatzCore/Inventory/PsychopatzContainerSync"
        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

        T.equal(Inventory.ContainerSync, ContainerSync, "Inventory re-exports ContainerSync")

        local addedCalls, addedBatchCalls, removedCalls, removedBatchCalls, replacedCalls = 0, 0, 0, 0, 0
        local savedAdd = _G.sendAddItemToContainer
        local savedAddBatch = _G.sendAddItemsToContainer
        local savedRemove = _G.sendRemoveItemFromContainer
        local savedRemoveBatch = _G.sendRemoveItemsFromContainer
        local savedReplace = _G.sendReplaceItemInContainer

        _G.sendAddItemToContainer = function() addedCalls = addedCalls + 1 end
        _G.sendAddItemsToContainer = function() addedBatchCalls = addedBatchCalls + 1 end
        _G.sendRemoveItemFromContainer = function() removedCalls = removedCalls + 1 end
        _G.sendRemoveItemsFromContainer = function() removedBatchCalls = removedBatchCalls + 1 end
        _G.sendReplaceItemInContainer = function() replacedCalls = replacedCalls + 1 end

        local fakeContainer = {
            removed = {},
            DoRemoveItem = function(self, it) self.removed[#self.removed + 1] = it; return true end,
        }
        local fakeItem = { id = "item_1" }
        local fakeItem2 = { id = "item_2" }

        -- 1. Singleplayer: never emits MP container packets
        env.setServerClient(false, false, false)
        T.falsy(ContainerSync.IsMultiplayerServer(), "SP is not MP server")
        T.falsy(ContainerSync.SyncAddedItem(fakeContainer, fakeItem), "SP skips SyncAddedItem")
        T.falsy(ContainerSync.SyncRemovedItem(fakeContainer, fakeItem), "SP skips SyncRemovedItem")
        T.falsy(ContainerSync.SyncReplacedItem(fakeContainer, fakeItem, fakeItem2), "SP skips SyncReplacedItem")
        T.equal(addedCalls + removedCalls + replacedCalls, 0, "SP emits zero MP packets")

        -- 2. Pure MP client (PZ 42.23-RC4 removed GameClient.sendRemoveItemFromContainer): strictly no-op
        env.setServerClient(false, true, false)
        T.falsy(ContainerSync.IsMultiplayerServer(), "pure MP client is not MP server")
        T.falsy(ContainerSync.SyncAddedItem(fakeContainer, fakeItem), "MP client skips SyncAddedItem")
        T.falsy(ContainerSync.SyncRemovedItem(fakeContainer, fakeItem), "MP client skips SyncRemovedItem")
        T.truthy(ContainerSync.RemoveAndSync(fakeContainer, fakeItem, true), "local remove succeeds")
        T.equal(removedCalls, 0, "MP client never calls sendRemoveItemFromContainer")

        -- 3. Dedicated MP server: emits server-authoritative packets
        env.setServerClient(true, false, false)
        T.truthy(ContainerSync.IsMultiplayerServer(), "dedicated server is MP server")
        local okAdd, addReason = ContainerSync.SyncAddedItem(fakeContainer, fakeItem)
        T.truthy(okAdd and addReason == "synced", "MP server emits sendAddItemToContainer")
        local okRem, remReason = ContainerSync.SyncRemovedItem(fakeContainer, fakeItem)
        T.truthy(okRem and remReason == "synced", "MP server emits sendRemoveItemFromContainer")
        T.truthy(ContainerSync.SyncReplacedItem(fakeContainer, fakeItem, fakeItem2), "MP server emits sendReplaceItemInContainer")
        T.truthy(ContainerSync.SyncAddedItems(fakeContainer, Fakes.ArrayList({ fakeItem, fakeItem2 })), "Java ArrayList uses batch add")
        T.truthy(ContainerSync.SyncRemovedItems(fakeContainer, Fakes.ArrayList({ fakeItem, fakeItem2 })), "Java ArrayList uses batch remove")
        T.truthy(ContainerSync.SyncAddedItems(fakeContainer, { fakeItem, fakeItem2 }), "Lua array falls back to per-item add")
        T.equal(addedCalls, 3, "1 single add + 2 Lua-array fallback adds")
        T.equal(addedBatchCalls, 1, "1 Java ArrayList batch add")
        T.equal(removedCalls, 1, "1 single remove")
        T.equal(removedBatchCalls, 1, "1 Java ArrayList batch remove")
        T.equal(replacedCalls, 1, "1 replace")

        -- 4. Transmit failure containment
        _G.sendAddItemToContainer = function() error("packet_boom") end
        local okFail, failReason = ContainerSync.SyncAddedItem(fakeContainer, fakeItem)
        T.falsy(okFail, "pcall contains transmit error")
        T.equal(failReason, "transmit_failed")

        _G.sendAddItemToContainer = savedAdd
        _G.sendAddItemsToContainer = savedAddBatch
        _G.sendRemoveItemFromContainer = savedRemove
        _G.sendRemoveItemsFromContainer = savedRemoveBatch
        _G.sendReplaceItemInContainer = savedReplace
    end)

    T.test("trade_ui_generic_hooks", function()
        T.addPackagePaths()
        local clientRoot = T.layerRoot("runtime_client")
        package.path = clientRoot .. "?.lua;" .. package.path

        local savedUI = _G.PsychopatzCore
        local savedWindow = _G.ISPsychopatzTradeWindow
        local savedISScrollingListBox = _G.ISScrollingListBox
        local savedISButton = _G.ISButton
        local savedLoaded = {
            ["ISUI/ISButton"] = package.loaded["ISUI/ISButton"],
            ["ISUI/ISScrollingListBox"] = package.loaded["ISUI/ISScrollingListBox"],
            ["ISUI/ISContextMenu"] = package.loaded["ISUI/ISContextMenu"],
            ["PsychopatzCore/UI/PsychopatzUI"] = package.loaded["PsychopatzCore/UI/PsychopatzUI"],
            ["PsychopatzCore/UI/Catalog/PsychopatzCatalogHeader"] = package.loaded["PsychopatzCore/UI/Catalog/PsychopatzCatalogHeader"],
            ["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"] = package.loaded["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"],
            ["PsychopatzCore/UI/Inventory/PsychopatzCommandHubOptions"] = package.loaded["PsychopatzCore/UI/PsychopatzCommandHubOptions"],
            ["PsychopatzCore/UI/PsychopatzCommandHubOptions"] = package.loaded["PsychopatzCore/UI/PsychopatzCommandHubOptions"],
            ["PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"] = package.loaded["PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"],
        }

        local function dummyClass(name)
            local cls = { _name = name }
            cls.__index = cls
            function cls:derive(sub)
                local d = { _name = sub }
                d.__index = d
                setmetatable(d, { __index = self })
                return d
            end
            function cls:new()
                return setmetatable({}, self)
            end
            return cls
        end

        package.loaded["ISUI/ISButton"] = {}
        package.loaded["ISUI/ISTextEntryBox"] = {}
        package.loaded["ISUI/ISScrollingListBox"] = {}
        package.loaded["ISUI/ISContextMenu"] = {}
        package.loaded["PsychopatzCore/UI/Catalog/PsychopatzCatalogHeader"] = {}
        package.loaded["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"] = {}
        package.loaded["PsychopatzCore/UI/PsychopatzCommandHubOptions"] = {}
        package.loaded["PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"] = {}
        _G.ISScrollingListBox = dummyClass("ISScrollingListBox")
        _G.PsychopatzCore = {
            UI = {
                Window = dummyClass("Window"),
                Layout = { Ellipsize = function(s) return s end },
                CatalogHeader = {},
                InventoryList = {},
            },
        }
        package.loaded["PsychopatzCore/UI/PsychopatzUI"] = _G.PsychopatzCore.UI
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeEndpoint"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeCatalogList"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeWindow"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Rows"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Sidebar"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Actions"] = nil
        package.loaded["PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Presentation"] = nil
        package.loaded["PsychopatzCore/UI/Inventory/Model/_TradeRows"] = nil
        package.loaded["PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"] = nil

        local Endpoint = require "PsychopatzCore/UI/Trading/PsychopatzTradeEndpoint"
        local ep = Endpoint.New("t:1", {})
        local refusedRow = { unitPrice = 0, refused = true, refusedReason = "Spoiled", catalogCells = {}, catalogColors = {} }
        ep:decorateRow("sell", refusedRow)
        T.truthy(refusedRow.restricted == true, "refused row marked restricted")
        T.equal(refusedRow.catalogCells.unitPrice, "Spoiled", "refused reason shown in unitPrice cell")
        T.equal(refusedRow.catalogColors.unitPrice, "muted", "refused cell marked muted")

        local fallbackRefused = { unitPrice = 0, refused = true }
        ep:decorateRow("sell", fallbackRefused)
        T.equal(fallbackRefused.catalogCells.unitPrice, "Refused", "refused fallback label")

        local normalRow = { unitPrice = 42, priceTagText = "Specialty", catalogCells = {} }
        ep:decorateRow("sell", normalRow)
        T.equal(normalRow.catalogCells.unitPrice, "$42 [Specialty]", "normal priceTagText preserved")

        local Model = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"
        local origBuildPlayerRows = Model.BuildPlayerRows
        Model.BuildPlayerRows = function(_c, _p, _e, _g, _gp, opts)
            local all = {
                { id = "1", fullType = "Base.Apple", name = "Apple", stack = 5 },
                { id = "2", fullType = "Base.Compost", name = "Compost", stack = 1 },
                { id = "3", fullType = "Base.Trash", name = "Trash", stack = 1 },
            }
            local out = {}
            for i = 1, #all do
                if not opts.itemFilter or opts.itemFilter(nil, all[i].fullType, all[i].id) then
                    out[#out + 1] = all[i]
                end
            end
            return out
        end
        local built = Model.BuildTradePlayerRows(nil, nil, nil, nil, {
            quoteForItem = function(item) return item.fullType == "Base.Apple" and 10 or 0 end,
            includeItem = function(_i, ft) return ft == "Base.Compost" end,
        })
        Model.BuildPlayerRows = origBuildPlayerRows
        T.equal(#built, 2, "priced + explicitly included refused row kept, unquoted excluded")
        T.equal(built[1].fullType, "Base.Apple", "priced row present")
        T.equal(built[2].fullType, "Base.Compost", "refused row included via includeItem")

        local TradeWindow = require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow"
        T.truthy(TradeWindow and _G.ISPsychopatzTradeWindow, "TradeWindow loaded")
        local win = setmetatable({
            tradeDraft = { buy = {}, sell = {} },
            collapsedCategories = { buy = {}, sell = {} },
            updateTradeTotalsAndControls = function() end,
        }, { __index = _G.ISPsychopatzTradeWindow })
        local cappedRow = {
            tradeSide = "sell", tradeKey = "k_apple", fullType = "Base.Apple",
            availableQuantity = 5, maxAcceptQty = 2, selectedQuantity = 0,
        }
        T.truthy(win:changeTradeQuantity(cappedRow, 1), "increment 1")
        T.equal(cappedRow.selectedQuantity, 1, "selected 1")
        T.truthy(win:changeTradeQuantity(cappedRow, 5), "increment clamped")
        T.equal(cappedRow.selectedQuantity, 2, "clamped to maxAcceptQty=2")
        T.falsy(cappedRow.catalogControls.action[3].enabled, "plus disabled at maxAcceptQty")
        T.truthy(cappedRow.catalogControls.action[1].enabled, "minus enabled at maxAcceptQty")

        -- Collapsible category grouping: REFUSED collapsed by default, search auto-expands
        local I = TradeWindow.Internal
        local sampleRows = {
            { tradeKey = "k1", name = "Katana", category = "Weapon", unitPrice = 400, availableQuantity = 1 },
            { tradeKey = "k2", name = "Gold Ring", category = "Accessory", unitPrice = 60, availableQuantity = 2, selectedQuantity = 1 },
            { tradeKey = "k3", name = "Cigarette Pack", category = "Junk", refused = true, refusedReason = "Won't buy smokes", availableQuantity = 1 },
        }
        local grouped = I.buildCategorizedDisplayRows(sampleRows, {}, "")
        -- Expected order: Accessory header + Gold Ring, Weapon header + Katana, Refused header (collapsed -> 0 children)
        T.equal(#grouped, 5, "REFUSED category stays collapsed by default (5 rows, not 6)")
        T.equal(grouped[1].categoryHeader, true, "first row is Accessory header")
        T.equal(grouped[1].categoryLabel, "Accessory", "Accessory sorted before Weapon")
        T.equal(grouped[1].queuedCount, 1, "queuedCount tracks selected items in category")
        T.equal(grouped[5].categoryHeader, true, "Refused header sits at bottom")
        T.equal(grouped[5].isRefusedGroup, true, "Refused header flagged as refused group")
        T.equal(grouped[5].expanded, false, "Refused header collapsed by default")

        local expandedRefused = I.buildCategorizedDisplayRows(sampleRows, { __refused__ = false }, "")
        T.equal(#expandedRefused, 6, "expanding Refused reveals refused items")

        local searchMatches = I.buildCategorizedDisplayRows(sampleRows, {}, "smoke")
        T.equal(#searchMatches, 2, "search auto-expands Refused group matching 'smoke'")
        T.equal(searchMatches[2].name, "Cigarette Pack", "matched refused row shown during search")

        -- Wallet & capacity gating on validateCurrentDeal
        local gateWin = setmetatable({
            playerWallet = 50,
            transferEndpoint = { weight = function() return 95, 100 end },
        }, { __index = _G.ISPsychopatzTradeWindow })
        local okWallet, errWallet = gateWin:validateCurrentDeal({
            buyQuantity = 1, sellQuantity = 0, buyTotal = 120, sellTotal = 0, netTotal = 120, buyWeight = 0, sellWeight = 0,
        })
        T.falsy(okWallet, "blocks deal when netTotal > playerWallet")
        T.truthy(string.find(tostring(errWallet or ""), "Need $120 cash", 1, true) ~= nil, "clear wallet shortfall reason")

        local okCap, errCap = gateWin:validateCurrentDeal({
            buyQuantity = 0, sellQuantity = 1, buyTotal = 0, sellTotal = 40, netTotal = -40, buyWeight = 0, sellWeight = 12,
        })
        T.falsy(okCap, "blocks deal when projected weight exceeds trader capacity")
        T.truthy(string.find(tostring(errCap or ""), "pack capacity", 1, true) ~= nil, "clear capacity reason")

        local okEven = gateWin:validateCurrentDeal({
            buyQuantity = 1, sellQuantity = 1, buyTotal = 40, sellTotal = 40, netTotal = 0, buyWeight = 5, sellWeight = 3,
        })
        T.truthy(okEven, "even barter within wallet & pack weight passes validation")

        -- Stock deduplication merges identical fullType + unitPrice + priceTagText rows
        local mergedStock = Model.BuildTradeStockRows({
            { fullType = "Base.Ring_Right_MiddleFinger_Gold", name = "Gold Ring", category = "Accessory", quantity = 1, unitPrice = 98 },
            { fullType = "Base.Ring_Right_MiddleFinger_Gold", name = "Gold Ring", category = "Accessory", quantity = 1, unitPrice = 98 },
            { fullType = "Base.Ring_Right_MiddleFinger_Gold", name = "Gold Ring", category = "Accessory", quantity = 1, unitPrice = 120, priceTagText = "Shortage" },
        })
        T.equal(#mergedStock, 2, "identical Gold Ring stock entries merge while distinct price/tag stays separate")
        local foundMergedQty = 0
        for _, r in ipairs(mergedStock) do
            if r.unitPrice == 98 then foundMergedQty = r.availableQuantity end
        end
        T.equal(foundMergedQty, 2, "merged Gold Ring sums quantity to 2")

        -- Fluid stock rows preserve liquid tooltipState, display liquid names, stay distinct by fluid,
        -- and produce zero 'State unavailable' warnings in InventoryTooltipModel.
        local TooltipModel = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipModel"
        local fluidStock = Model.BuildTradeStockRows({
            {
                fullType = "Base.WaterBottle", name = "Bottle", category = "Food",
                quantity = 1, unitPrice = 22,
                tooltipState = {
                    fluidPrimaryType = "OrangeSoda", fluidAmount = 0.5, fluidCapacity = 0.5,
                    fluids = { { type = "OrangeSoda", amount = 0.5 } },
                },
            },
            {
                fullType = "Base.WaterBottle", name = "Bottle", category = "Food",
                quantity = 2, unitPrice = 22,
                tooltipState = {
                    fluidPrimaryType = "Milk", fluidAmount = 0.5, fluidCapacity = 0.5,
                    fluids = { { type = "Milk", amount = 0.5 } },
                },
            },
            {
                fullType = "Base.Book", name = "Book", category = "Literature",
                quantity = 1, unitPrice = 10,
            },
        })
        T.equal(#fluidStock, 3, "distinct fluid bottles sharing Base.WaterBottle stay separate rows")
        local sawMilk, sawSoda = nil, nil
        for _, r in ipairs(fluidStock) do
            if string.find(r.name, "Milk", 1, true) then sawMilk = r end
            if string.find(r.name, "Orange Soda", 1, true) then sawSoda = r end
        end
        T.truthy(sawMilk ~= nil and sawSoda ~= nil, "fluid bottles display their liquid names instead of bare 'Bottle'")
        local sodaTip = TooltipModel.Build(sawSoda, nil, {})
        local sawUnavailable, sawLiquid = false, false
        for _, line in ipairs((sodaTip and sodaTip.lines) or {}) do
            if tostring(line.value or ""):find("State unavailable", 1, true) then sawUnavailable = true end
            if tostring(line.label or ""):find("Orange Soda", 1, true) or tostring(line.label or ""):find("Amount", 1, true) then
                sawLiquid = true
            end
        end
        T.equal(sawUnavailable, false, "fluid stock tooltip must not show 'State unavailable'")
        T.equal(sawLiquid, true, "fluid stock tooltip shows liquid type & amount")

        -- Dynamic UI scaling: TradeCatalogList scales icons, row heights, and steppers cleanly
        local catList = PsychopatzCore.UI.TradeCatalogList:new(0, 0, 420, 300, nil, "buy")
        catList:applyScale(1.0)
        local baseIcon, baseRowH = catList.iconSize, catList.itemRowHeight
        catList:applyScale(1.6)
        T.truthy(catList.iconSize > baseIcon and catList.itemRowHeight > baseRowH,
            "TradeCatalogList scales icons & row height dynamically for 1440p/4K")

        -- Quick stock filter pills: queued / special / affordable
        local filterSample = {
            { tradeKey = "f1", name = "Bandage", category = "Medical", unitPrice = 15, availableQuantity = 4, selectedQuantity = 1 },
            { tradeKey = "f2", name = "Gold Ring", category = "Accessory", unitPrice = 98, availableQuantity = 2, priceTagText = "Specialty" },
            { tradeKey = "f3", name = "Katana", category = "Weapon", unitPrice = 500, availableQuantity = 1 },
        }
        local qOnly = I.buildCategorizedDisplayRows(filterSample, {}, "", { mode = "queued" })
        T.equal(#qOnly, 2, "queued filter shows only Bandage + Medical header")
        T.equal(qOnly[2].name, "Bandage", "queued filter keeps Bandage")
        local sOnly = I.buildCategorizedDisplayRows(filterSample, {}, "", { mode = "special" })
        T.equal(#sOnly, 2, "special filter shows only Specialty Gold Ring + Accessory header")
        T.equal(sOnly[2].name, "Gold Ring", "special filter keeps Gold Ring")
        local aOnly = I.buildCategorizedDisplayRows(filterSample, {}, "", { mode = "affordable", spendingPower = 120 })
        T.equal(#aOnly, 4, "affordable ($120) keeps Bandage + Gold Ring (excludes $500 Katana)")

        -- Right-click category batch queue / clear
        local catWin = setmetatable({
            tradeDraft = { buy = {}, sell = {} },
            tradePlayerRows = {
                { tradeSide = "sell", tradeKey = "a1", fullType = "Base.Ring1", category = "Accessory", availableQuantity = 2, selectedQuantity = 0 },
                { tradeSide = "sell", tradeKey = "a2", fullType = "Base.Neck1", category = "Accessory", availableQuantity = 1, selectedQuantity = 0 },
                { tradeSide = "sell", tradeKey = "w1", fullType = "Base.Katana", category = "Weapon", availableQuantity = 3, selectedQuantity = 0 },
            },
            updateTradeTotalsAndControls = function() end,
        }, { __index = _G.ISPsychopatzTradeWindow })
        T.truthy(catWin:toggleTradeCategoryQueue("sell", "accessory"), "batch queue Accessory")
        T.equal(catWin.tradePlayerRows[1].selectedQuantity, 2, "Ring1 queued to max 2")
        T.equal(catWin.tradePlayerRows[2].selectedQuantity, 1, "Neck1 queued to max 1")
        T.equal(catWin.tradePlayerRows[3].selectedQuantity, 0, "Weapon untouched")
        T.truthy(catWin:toggleTradeCategoryQueue("sell", "accessory"), "second toggle clears Accessory")
        T.equal(catWin.tradePlayerRows[1].selectedQuantity, 0, "Ring1 cleared")
        T.equal(catWin.tradePlayerRows[2].selectedQuantity, 0, "Neck1 cleared")

        -- Deal-First Haggle preview math + applyHaggleResult + portrait reaction inheritance
        local playedAnims = {}
        local haggleWin = setmetatable({
            npcId = "actor_carrie",
            tradeDraft = { buy = {}, sell = {} },
            haggleHandler = { submitOffer = function() return true end, acceptCounter = function() return true end },
            haggleBarOpen = true,
            portraitPart = {
                portrait = {
                    pulseSpeech = function(_, _t, g) playedAnims[#playedAnims + 1] = tostring(g or "speech") end,
                    playAnimation = function(_, g) playedAnims[#playedAnims + 1] = "anim:" .. tostring(g) end,
                },
            },
            updateTradeTotalsAndControls = function() end,
        }, { __index = _G.ISPsychopatzTradeWindow })
        local buyNet, buySave = haggleWin:computeHaggledNet({ buyTotal = 100, sellTotal = 0, netTotal = 100, grossTotal = 100 }, 0.15)
        T.equal(buyNet, 85, "15% buy haggle reduces $100 net to $85")
        T.equal(buySave, 15, "15% buy haggle saves $15")
        local sellNet, sellBonus = haggleWin:computeHaggledNet({ buyTotal = 0, sellTotal = 100, netTotal = -100, grossTotal = 100 }, 0.10)
        T.equal(sellNet, -110, "10% sell haggle bumps payout to $110")
        T.equal(sellBonus, 10, "10% sell haggle bonus is $10")
        haggleWin:applyHaggleResult({ outcome = "counter", counterDiscount = 0.08, patience = 2, maxPatience = 3, replyText = "Meet me at 8%." })
        T.equal(haggleWin.haggleState.counterDiscount, 0.08, "counter-offer stored on haggleState")
        T.equal(haggleWin.haggleState.patience, 2, "patience decremented on counter")
        haggleWin:applyHaggleResult({ outcome = "accepted", appliedDiscount = 0.10, patience = 2, maxPatience = 3, replyText = "Deal." })
        T.equal(haggleWin.haggleState.activeDiscount, 0.10, "accepted haggle locks 10% discount")
        T.equal(haggleWin.haggleBarOpen, false, "accepted haggle folds inline bar cleanly")
        T.truthy(#playedAnims >= 2, "haggle outcomes trigger live portrait animations")

        local blockedRow = {
            tradeSide = "sell", tradeKey = "k_compost", fullType = "Base.Compost",
            availableQuantity = 3, refused = true, refusedReason = "Not my line", selectedQuantity = 0,
        }
        T.falsy(win:changeTradeQuantity(blockedRow, 1), "refused row rejects increment")
        T.equal(blockedRow.selectedQuantity, 0, "refused row stays at 0")

        -- Moveable / Furniture icon probe must ignore Question_On placeholder
        -- and resolve the real worldObjectSprite (splitIcon / Item_Flatpack).
        local savedGetSM = _G.getScriptManager
        local savedGetTex = _G.getTexture
        local savedIsoSM = _G.IsoSpriteManager
        local questionTex = { getName = function() return "media/inventory/Question_On.png" end }
        local splitSpeakerTex = { getName = function() return "appliances_radio_01_14_Icon" end }
        local speakerWorldTex = {
            getName = function() return "appliances_radio_01_14" end,
            splitIcon = function() return splitSpeakerTex end,
        }
        local flatpackTex = { getName = function() return "Item_Flatpack" end }
        _G.getTexture = function(name)
            if name == "appliances_radio_01_14" then return speakerWorldTex end
            if name == "Item_Flatpack" then return flatpackTex end
            return nil
        end
        _G.IsoSpriteManager = {
            instance = {
                getSprite = function(_, sp)
                    if sp == "furniture_bed_01_0" then
                        return { getSpriteGrid = function() return { count = 2 } end }
                    end
                    return { getSpriteGrid = function() return nil end }
                end,
            },
        }
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft)
                    if ft == "Base.Mov_SpeakerBlack" then
                        return {
                            getDisplayName = function() return "Black Speaker Cabinet" end,
                            getDisplayCategory = function() return "Furniture" end,
                            getNormalTexture = function() return questionTex end,
                            getWorldObjectSprite = function() return "appliances_radio_01_14" end,
                            getActualWeight = function() return 4.0 end,
                        }
                    elseif ft == "Base.Mov_BigBed" then
                        return {
                            getDisplayName = function() return "Double Bed" end,
                            getDisplayCategory = function() return "Furniture" end,
                            getNormalTexture = function() return questionTex end,
                            getWorldObjectSprite = function() return "furniture_bed_01_0" end,
                            getActualWeight = function() return 15.0 end,
                        }
                    end
                    return nil
                end,
            }
        end
        package.loaded["PsychopatzCore/UI/Inventory/Model/_Native"] = nil
        require "PsychopatzCore/UI/Inventory/Model/_Native"
        local speakerProbe = PsychopatzCore.UI.InventoryModel.Probe("Base.Mov_SpeakerBlack")
        T.equal(speakerProbe.texture, splitSpeakerTex, "single-tile furniture resolves splitIcon instead of Question_On")
        local bedProbe = PsychopatzCore.UI.InventoryModel.Probe("Base.Mov_BigBed")
        T.equal(bedProbe.texture, flatpackTex, "multi-tile furniture resolves Item_Flatpack instead of Question_On")
        _G.getScriptManager = savedGetSM
        _G.getTexture = savedGetTex
        _G.IsoSpriteManager = savedIsoSM

        _G.PsychopatzCore = savedUI
        _G.ISPsychopatzTradeWindow = savedWindow
        _G.ISScrollingListBox = savedISScrollingListBox
        _G.ISButton = savedISButton
        for k, v in pairs(savedLoaded) do package.loaded[k] = v end
    end)
end)

return T.finish("inventory.inventory_framework")
