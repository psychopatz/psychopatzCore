local Support = require
    "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_DescriptorSupport"
local VisualState = require
    "PsychopatzCore/Inventory/PsychopatzItemVisualState"

local safeCall = Support.SafeCall

local function createSurvivorDescriptor(isFemale)
    local ok
    local descriptor
    if not SurvivorFactory or not SurvivorFactory.CreateSurvivor then return nil end
    if SurvivorType and SurvivorType.Neutral then
        ok, descriptor = pcall(SurvivorFactory.CreateSurvivor, SurvivorType.Neutral, isFemale == true)
        if ok and descriptor then return descriptor end
    end
    ok, descriptor = pcall(SurvivorFactory.CreateSurvivor)
    return ok and descriptor or nil
end

local function applyColor(humanVisual, color)
    if not humanVisual or type(color) ~= "table" or not ImmutableColor then return end
    local immutable = ImmutableColor.new(
        tonumber(color.r) or 0.2,
        tonumber(color.g) or 0.1,
        tonumber(color.b) or 0.1,
        tonumber(color.a) or 1
    )
    if not immutable then return end
    safeCall(humanVisual, "setHairColor", immutable)
    safeCall(humanVisual, "setBeardColor", immutable)
end

local function applySkinColor(humanVisual, color)
    if not humanVisual or type(color) ~= "table" or not ImmutableColor then
        return
    end
    local immutable = ImmutableColor.new(
        tonumber(color.r) or 0.2,
        tonumber(color.g) or 0.1,
        tonumber(color.b) or 0.1,
        tonumber(color.a) or 1
    )
    if immutable then safeCall(humanVisual, "setSkinColor", immutable) end
end

local function resolveBodyLocation(location)
    local raw = tostring(location or "")
    if raw == "" then return nil end
    if ItemBodyLocation and ItemBodyLocation.get
        and ResourceLocation and ResourceLocation.of
    then
        local separator = string.find(raw, ":", 1, true)
        if separator and (separator == 1 or separator == #raw) then return nil end
        return ItemBodyLocation.get(ResourceLocation.of(raw))
    end
    -- Fallback for builds where WornItems accepted a raw string location.
    return location
end

local function hashString(raw)
    local h = 5381
    for i = 1, #raw do
        h = (h * 33 + string.byte(raw, i)) % 2147483647
    end
    return math.abs(h)
end

local function hsbToRgb(h, s, v)
    local i = math.floor(h * 6)
    local f = h * 6 - i
    local p = v * (1 - s)
    local q = v * (1 - f * s)
    local t = v * (1 - (1 - f) * s)
    local m = i % 6
    if m == 0 then return v, t, p end
    if m == 1 then return q, v, p end
    if m == 2 then return p, v, t end
    if m == 3 then return p, q, v end
    if m == 4 then return t, p, v end
    return v, p, q
end

-- Items created via Support.CreateItem without an explicit visualState roll
-- OutfitRNG tint/hue/texture values lazily in InventoryItem:getVisual().
-- Lock those randomized clothing properties from the actor's deterministic
-- seed so abstract/weather/evicted portraits keep stable garment colors across
-- hovers, UI surfaces, and reloads.
local function applyDeterministicClothingVisual(item, actorSeed, slot, fullType)
    local okV, visual = safeCall(item, "getVisual")
    if not okV or not visual then return end
    local okC, clothing = safeCall(item, "getClothingItem")
    if not okC or not clothing then return end

    local itemSeed = hashString(
        tostring(actorSeed or 0) .. "|" .. tostring(slot or "") .. "|" .. tostring(fullType or "")
    )

    local okBT, baseTextures = safeCall(clothing, "getBaseTextures")
    if okBT and baseTextures and type(baseTextures.size) == "function" then
        local okSz, count = safeCall(baseTextures, "size")
        count = okSz and tonumber(count) or 0
        if count > 0 then
            safeCall(visual, "setBaseTexture", itemSeed % count)
        end
    end

    local okTC, textureChoices = safeCall(clothing, "getTextureChoices")
    if okTC and textureChoices and type(textureChoices.size) == "function" then
        local okSz, count = safeCall(textureChoices, "size")
        count = okSz and tonumber(count) or 0
        if count > 0 then
            safeCall(visual, "setTextureChoice", math.floor(itemSeed / 11) % count)
        end
    end

    local okRH, allowRandomHue = safeCall(clothing, "getAllowRandomHue")
    if okRH and allowRandomHue == true then
        local hue = ((math.floor(itemSeed / 29) % 201) / 100.0) - 1.0
        safeCall(visual, "setHue", hue)
    end

    local okRT, allowRandomTint = safeCall(clothing, "getAllowRandomTint")
    if okRT and allowRandomTint == true and ImmutableColor then
        local h = (math.floor(itemSeed / 53) % 360) / 360.0
        local s = (math.floor(itemSeed / 97) % 61) / 100.0
        local v = 0.22 + (math.floor(itemSeed / 131) % 68) / 100.0
        local r, g, b = hsbToRgb(h, s, v)
        local tint = ImmutableColor.new(r, g, b, 1)
        if tint then
            safeCall(visual, "setTint", tint)
        end
    end
end

local function addWornItem(wornItems, fullType, explicitLocation, visualState, actorSeed)
    if type(fullType) == "table" then
        explicitLocation = explicitLocation or fullType.wornSlot or fullType.bodyLocation
        fullType = fullType.fullType or fullType.type
    end
    local item = Support.CreateItem(fullType)
    if not wornItems or not item then return false end
    local location = explicitLocation
    if location and location ~= "" then
        location = resolveBodyLocation(location)
    end
    if not location then
        local _, resolved = safeCall(item, "getBodyLocation")
        location = resolved
    end
    location = resolveBodyLocation(location)
    if not location or not wornItems.setItem then return false end
    if type(visualState) == "table" then
        local equipment = PNC and PNC.Equipment or nil
        local applyFn = equipment and equipment.Internal
            and equipment.Internal.applyItemVisualState
            or (VisualState and VisualState.Apply)
        if type(applyFn) == "function" then
            pcall(applyFn, item, visualState)
        end
    elseif actorSeed ~= nil then
        applyDeterministicClothingVisual(item, actorSeed, explicitLocation or location, fullType)
    end
    wornItems:setItem(location, item)
    return true
end

local FALLBACK_FEMALE_HAIR = { "Bob", "Long", "Ponytail", "Short", "Bun" }
local FALLBACK_MALE_HAIR = { "Short", "CrewCut", "Messy", "Parted", "Bald" }
local FALLBACK_HAIR_COLORS = {
    { r = 0.14, g = 0.11, b = 0.09 },
    { r = 0.28, g = 0.19, b = 0.12 },
    { r = 0.48, g = 0.34, b = 0.18 },
    { r = 0.36, g = 0.16, b = 0.10 },
    { r = 0.55, g = 0.54, b = 0.52 },
}

local function deterministicSeed(spec, key)
    local raw = tostring((spec and (spec.actorID or spec.id or spec.name)) or key or "survivor")
    return hashString(raw)
end

local function buildDescriptor(spec)
    local key = Support.Key(spec)
    local cached = Support.Lookup(key)
    if cached then return cached, key end

    local female = spec and spec.isFemale == true
    local descriptor = createSurvivorDescriptor(female)
    if not descriptor then return nil, key end
    local appearance = type(spec and spec.appearance) == "table" and spec.appearance or {}
    local wornSpec = Support.WornItems(spec)
    local wornVisuals = Support.WornVisuals(spec)
    local seed = deterministicSeed(spec, key)
    safeCall(descriptor, "setFemale", female)
    local _, humanVisual = safeCall(descriptor, "getHumanVisual")
    if humanVisual then
        -- Clear random factory body visuals (makeup, scars, freckles, stubble)
        -- so recreated descriptors never morph faces between hovers or reloads.
        local okBv, bv = safeCall(humanVisual, "getBodyVisuals")
        if okBv and bv and type(bv.clear) == "function" then
            safeCall(bv, "clear")
        end
        local skinTexture = appearance.skinTexture or (female and "FemaleBody01" or "MaleBody01")
        local maleTone = string.match(tostring(skinTexture), "^(MaleBody0[1-5])a?$")
        if not female and maleTone and type(appearance.chestHair) == "boolean" then
            skinTexture = maleTone .. (appearance.chestHair and "a" or "")
        end
        safeCall(humanVisual, "setSkinTextureName", skinTexture)
        -- A chosen native texture must not inherit the temporary factory
        -- descriptor's random tint. Legacy/custom RGB remains explicit.
        local tone = tonumber(string.match(tostring(skinTexture), "^FemaleBody0([1-5])$"))
            or tonumber(string.match(tostring(skinTexture), "^MaleBody0([1-5])$"))
            or 1
        if humanVisual.setSkinTextureIndex then humanVisual:setSkinTextureIndex(tone - 1) end
        applySkinColor(humanVisual, appearance.skinColor or { r = 1, g = 1, b = 1 })
        local hairModel = appearance.hairModel
        if not hairModel or hairModel == "" then
            local pool = female and FALLBACK_FEMALE_HAIR or FALLBACK_MALE_HAIR
            hairModel = pool[(seed % #pool) + 1]
        end
        safeCall(humanVisual, "setHairModel", hairModel)
        safeCall(humanVisual, "setBeardModel", spec and spec.isFemale and "" or (appearance.beardModel or ""))
        local hairColor = appearance.hairColor
            or FALLBACK_HAIR_COLORS[((math.floor(seed / 7)) % #FALLBACK_HAIR_COLORS) + 1]
        applyColor(humanVisual, hairColor)
        if humanVisual.addBodyVisualFromItemType then
            if appearance.hairStubble == true then
                humanVisual:addBodyVisualFromItemType(female and "Base.F_Hair_Stubble" or "Base.M_Hair_Stubble")
            end
            if not female and appearance.beardStubble == true then
                humanVisual:addBodyVisualFromItemType("Base.M_Beard_Stubble")
            end
        end
        safeCall(humanVisual, "removeBlood")
        safeCall(humanVisual, "removeDirt")
    end

    local _, wornItems = safeCall(descriptor, "getWornItems")
    if wornItems then
        safeCall(wornItems, "clear")
        -- equipment.worn is the sole garment authority whenever an actor has
        -- an equipment/inventory table (including an empty worn table when
        -- stripped naked). Only fall back to appearance outfit specs when no
        -- equipment table exists at all (pure authoring drafts).
        local hasEquipmentTable = type(spec and spec.equipment) == "table"
        if not hasEquipmentTable then
            if appearance.outfitMode == "item"
                and type(appearance.outfit) == "string"
                and appearance.outfit ~= ""
            then
                safeCall(descriptor, "dressInNamedOutfit", appearance.outfit)
            end
            if type(appearance.outfitItemSpecs) == "table"
                and #appearance.outfitItemSpecs > 0
            then
                for i = 1, #appearance.outfitItemSpecs do
                    local itemSpec = appearance.outfitItemSpecs[i]
                    local itemType = itemSpec and (itemSpec.type or itemSpec.fullType)
                    local itemState = itemSpec and itemSpec.itemState
                    local visualState
                    if PNC and PNC.Equipment
                        and PNC.Equipment.VisualStateFromItemState
                    then
                        visualState = PNC.Equipment.VisualStateFromItemState(
                            itemState, itemType)
                    elseif VisualState and VisualState.Read and itemState then
                        visualState = VisualState.Read(itemState, itemType)
                    end
                    if itemType then
                        addWornItem(wornItems, itemType,
                            itemSpec.wornSlot, visualState, seed)
                    end
                end
            else
                for i = 1, #(type(appearance.outfitItems) == "table"
                    and appearance.outfitItems or {}) do
                    addWornItem(wornItems, appearance.outfitItems[i], nil, nil, seed)
                end
            end
        end
        for location, fullType in pairs(wornSpec) do
            addWornItem(wornItems, fullType, location, wornVisuals[location], seed)
        end
    end
    safeCall(descriptor, "resetModel")
    Support.Store(key, descriptor)
    return descriptor, key
end

local function isRenderableCharacter(character)
    if not character then return false end
    local ok, visual = safeCall(character, "getHumanVisual")
    return ok and visual ~= nil
end

return {
    Model = Support.Model,
    Build = buildDescriptor,
    Key = Support.Key,
    IsRenderableCharacter = isRenderableCharacter,
    CacheSize = Support.Size,
}
