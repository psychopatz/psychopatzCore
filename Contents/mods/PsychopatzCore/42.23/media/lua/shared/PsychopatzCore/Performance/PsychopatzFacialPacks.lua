-- Self-registering facial overlay pack & reflex registries (PC_Registry-backed).
-- Provides built-in PsychopatzCore 3-layer vanilla overlays, automatic SPNCC /
-- SpongieAnimatedFaces interop, mask occlusion checks, and MAKE_UP_LIPS detection.
-- Pure Lua 5.1 / Kahlua2-safe (zero bare table.sort, zero closures in hot paths).

local Registry = require "PsychopatzCore/Collections/PC_Registry"
local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial
local Packs = Facial.Packs or {}
Facial.Packs = Packs

Packs.VERSION = 1

Packs.PackRegistry = Packs.PackRegistry or Registry.New("Performance.Facial.Packs", {
    orderBy = "priority_desc",
    onDuplicate = "replace",
})

Packs.ReflexRegistry = Packs.ReflexRegistry or Registry.New("Performance.Facial.Reflexes", {
    orderBy = "id_asc",
    onDuplicate = "replace",
})

Packs.ActivityRegistry = Packs.ActivityRegistry or Registry.New("Performance.Facial.Activities", {
    orderBy = "id_asc",
    onDuplicate = "replace",
})

Packs._sceneActivities = Packs._sceneActivities or {}
Packs._scenePrefixOrder = Packs._scenePrefixOrder or {}
Packs._scenePrefixes = Packs._scenePrefixes or {}

local SCRATCH_UPPER = { itemType = nil, textureIndex = 0 }
local SCRATCH_BLINK = { itemType = nil, textureIndex = 0 }
local SCRATCH_MOUTH = { itemType = nil, textureIndex = 0, preferWornSlot = false }
local SCRATCH_RESOLVED = { upper = nil, blink = nil, mouth = nil }

local MOUTH_OCCLUDING_HINTS = {
    "gasmask",
    "gas_mask",
    "respirator",
    "balaclava",
    "bandana",
    "maskfull",
    "mask_full",
    "surgicalmask",
    "dustmask",
    "weldingmask",
    "hockeymask",
    "shemagh",
    "scraf_face",
    "scarf_mask",
    "helmet_riot",
    "helmet_hazmat",
    "hazmat",
    "fullhelmet",
    "crashhelmet_full",
}

local EYES_OCCLUDING_HINTS = {
    "weldingmask",
    "blindfold",
    "helmet_hazmat",
    "hazmat",
}

local function safeCall(target, methodName, ...)
    local method = target and target[methodName] or nil
    if type(method) ~= "function" then return false, nil end
    local ok, res = pcall(method, target, ...)
    return ok, res
end

local function containsAnyHint(haystack, hints)
    if type(haystack) ~= "string" or haystack == "" then return false end
    local low = string.lower(haystack)
    for i = 1, #hints do
        if string.find(low, hints[i], 1, true) then
            return true
        end
    end
    return false
end

local function inspectWornItemString(str, flags)
    if type(str) ~= "string" or str == "" then return end
    local low = string.lower(str)
    if string.find(low, "makeup_lips", 1, true) or string.find(low, "make_up_lips", 1, true) then
        flags.hasLipMakeup = true
    end
    if string.find(low, "spncc", 1, true) and string.find(low, "face", 1, true) then
        flags.hasCustomFace = true
    end
    if not flags.mouthOccluded and containsAnyHint(low, MOUTH_OCCLUDING_HINTS) then
        flags.mouthOccluded = true
    end
    if not flags.eyesOccluded and containsAnyHint(low, EYES_OCCLUDING_HINTS) then
        flags.eyesOccluded = true
    end
end

-- Inspect a character, SurvivorDesc, ItemVisuals list, or plain worn-slot table.
-- Returns { mouthOccluded, eyesOccluded, hasLipMakeup, hasCustomFace, spnccFaceType, spnccTone }.
function Packs.InspectOcclusion(source, outFlags)
    local flags = type(outFlags) == "table" and outFlags or {}
    flags.mouthOccluded = false
    flags.eyesOccluded = false
    flags.hasLipMakeup = false
    flags.hasCustomFace = false
    flags.spnccFaceType = nil
    flags.spnccTone = nil

    if not source then return flags end

    -- 1. Check SPNCC custom face slot directly if SPNCC is loaded
    local spncc = rawget(_G, "SPNCC")
    local spnccFaceLoc = type(spncc) == "table" and type(spncc.ItemBodyLocation) == "table"
        and spncc.ItemBodyLocation.Face or nil
    if spnccFaceLoc and type(source.getWornItem) == "function" then
        local okF, faceItem = safeCall(source, "getWornItem", spnccFaceLoc)
        if okF and faceItem then
            flags.hasCustomFace = true
            local okFT, ft = safeCall(faceItem, "getFullType")
            if okFT and ft then flags.spnccFaceType = tostring(ft) end
            local okVis, vis = safeCall(faceItem, "getVisual")
            if okVis and vis then
                local okBT, bt = safeCall(vis, "getBaseTexture")
                if okBT and tonumber(bt) ~= nil then
                    flags.spnccTone = tonumber(bt)
                end
            end
        end
    end

    -- 2. Inspect WornItems (Java container)
    local wornItems = nil
    if type(source.getWornItems) == "function" then
        local okW, wi = safeCall(source, "getWornItems")
        if okW and wi then wornItems = wi end
    elseif type(source.size) == "function" and type(source.get) == "function" then
        wornItems = source
    end

    if wornItems and type(wornItems.size) == "function" and type(wornItems.get) == "function" then
        local okSz, count = safeCall(wornItems, "size")
        count = okSz and tonumber(count) or 0
        for i = 0, count - 1 do
            local okG, entry = safeCall(wornItems, "get", i)
            if okG and entry then
                local okLoc, loc = safeCall(entry, "getLocation")
                if okLoc and loc then inspectWornItemString(tostring(loc), flags) end
                local itemObj = entry
                if type(entry.getItem) == "function" then
                    local okIt, it = safeCall(entry, "getItem")
                    if okIt and it then itemObj = it end
                end
                local okFT, ft = safeCall(itemObj, "getFullType")
                if okFT and ft then inspectWornItemString(tostring(ft), flags) end
                local okIT, itName = safeCall(itemObj, "getItemType")
                if okIT and itName then inspectWornItemString(tostring(itName), flags) end
                local okBL, bl = safeCall(itemObj, "getBodyLocation")
                if okBL and bl then inspectWornItemString(tostring(bl), flags) end
            end
        end
        return flags
    end

    -- 3. Inspect plain Lua worn table ({ [slot] = fullType })
    if type(source) == "table" then
        local wornTbl = type(source.equipment) == "table" and type(source.equipment.worn) == "table"
            and source.equipment.worn or source
        for slot, val in pairs(wornTbl) do
            inspectWornItemString(tostring(slot), flags)
            if type(val) == "string" then
                inspectWornItemString(val, flags)
            elseif type(val) == "table" then
                inspectWornItemString(tostring(val.fullType or val.type or ""), flags)
            end
        end
    end

    return flags
end

function Packs.RegisterPack(id, spec, opts)
    return Packs.PackRegistry:Register(id, spec, opts)
end

function Packs.RegisterReflex(id, spec, opts)
    return Packs.ReflexRegistry:Register(id, spec, opts)
end

function Packs.GetReflex(id)
    if type(id) ~= "string" or id == "" then return nil end
    return Packs.ReflexRegistry:Get(string.lower(id))
end

function Packs.RegisterActivity(id, spec, opts)
    return Packs.ActivityRegistry:Register(id, spec, opts)
end

function Packs.GetActivity(id)
    if type(id) ~= "string" or id == "" then return nil end
    return Packs.ActivityRegistry:Get(string.lower(id))
end

function Packs.ListActivities()
    return Packs.ActivityRegistry:List()
end

-- Map an animation sceneId (exact or prefix ending with '*') to a facial activity or reflex.
-- Example: RegisterSceneActivity("survival.eat.inventory", "eat")
--          RegisterSceneActivity("survival.drink.*", "drink")
function Packs.RegisterSceneActivity(scenePattern, activityID)
    local pat = string.lower(tostring(scenePattern or ""))
    local act = string.lower(tostring(activityID or ""))
    if pat == "" or act == "" then return false end
    if string.sub(pat, #pat, #pat) == "*" then
        local pref = string.sub(pat, 1, #pat - 1)
        if not Packs._scenePrefixes[pref] then
            Packs._scenePrefixOrder[#Packs._scenePrefixOrder + 1] = pref
        end
        Packs._scenePrefixes[pref] = act
    else
        Packs._sceneActivities[pat] = act
    end
    return true
end

function Packs.ResolveSceneActivity(sceneId)
    if type(sceneId) ~= "string" or sceneId == "" then return nil end
    local key = string.lower(sceneId)
    local exact = Packs._sceneActivities[key]
    if exact then return exact end
    local order = Packs._scenePrefixOrder
    for i = 1, #order do
        local pref = order[i]
        if string.sub(key, 1, #pref) == pref then
            return Packs._scenePrefixes[pref]
        end
    end
    return nil
end

function Packs.ListPacks()
    return Packs.PackRegistry:List()
end

function Packs.ListReflexes()
    return Packs.ReflexRegistry:List()
end

-- Resolve active facial overlay descriptors for an actor given desired layer variants.
-- ctx = { isFemale, toneIndex, upper, blink, mouth, occlusion }
-- Returns up to 3 resolved layer entries in draw order: { upper = {...}|nil, blink = {...}|nil, mouth = {...}|nil }
function Packs.ResolveOverlays(ctx)
    if type(ctx) ~= "table" then return nil end
    local list = Packs.PackRegistry:List()
    for i = 1, #list do
        local pack = list[i]
        if pack and type(pack.resolve) == "function" then
            local matches = true
            if type(pack.canHandle) == "function" then
                local okM, resM = pcall(pack.canHandle, ctx)
                matches = okM and resM == true
            end
            if matches then
                local okR, resolved = pcall(pack.resolve, ctx)
                if okR and type(resolved) == "table" then
                    return resolved, pack.id
                end
            end
        end
    end
    return nil, nil
end

-- Built-in Pack 1: Optional SPNCC custom-face interop (highest priority ONLY when actor wears an SPNCC face).
local cachedSpnccData = nil
local cachedSpnccChecked = false

local function getSpnccData()
    if cachedSpnccChecked then return cachedSpnccData or nil end
    cachedSpnccChecked = true
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and type(mods.contains) == "function" and mods:contains("SPNCC") then
        local ok, data = pcall(require, "CharacterCustomisation/SPNCC_Data")
        if ok and type(data) == "table" then
            cachedSpnccData = data
            return data
        end
    end
    cachedSpnccData = false
    return nil
end

Packs.RegisterPack("compat.spncc", {
    priority = 90,
    owner = "core",
    canHandle = function(ctx)
        local occ = ctx.occlusion
        if not occ or occ.hasCustomFace ~= true or not occ.spnccFaceType then
            return false
        end
        return getSpnccData() ~= nil
    end,
    resolve = function(ctx)
        local data = getSpnccData()
        if not data then return nil end
        local occ = ctx.occlusion
        local faceType = occ and occ.spnccFaceType or nil
        local tone = (occ and tonumber(occ.spnccTone)) or Catalog.NormalizeToneIndex(ctx.toneIndex)
        local out = { upper = nil, blink = nil, mouth = nil }
        -- Never paint PC_FaceUpper over custom SPNCC face art!
        if ctx.blink and not (occ and occ.eyesOccluded) then
            local blinkItem = type(data.EyeBlink) == "table" and data.EyeBlink[faceType] or nil
            if blinkItem then
                out.blink = { itemType = blinkItem, textureIndex = tone }
            end
        end
        local mouthOpen = ctx.mouth ~= nil and ctx.mouth ~= "neutral" and ctx.mouth ~= "flat"
            and ctx.mouth ~= "smile" and ctx.mouth ~= "smirk" and ctx.mouth ~= "frown" and ctx.mouth ~= "scowl"
        if mouthOpen and not (occ and occ.mouthOccluded) then
            local mouthItem = type(data.MouthOpen) == "table" and data.MouthOpen[faceType] or nil
            if mouthItem then
                out.mouth = { itemType = mouthItem, textureIndex = tone }
            end
        end
        return out
    end,
}, { owner = "core" })

-- Built-in Pack 2: PsychopatzCore 3-layer original vanilla overlays (default for all vanilla faces).
Packs.RegisterPack("core.vanilla_3layer", {
    priority = 50,
    owner = "core",
    canHandle = function(ctx)
        return not (ctx.occlusion and ctx.occlusion.hasCustomFace == true)
    end,
    resolve = function(ctx)
        local isFemale = ctx.isFemale == true
        local tone = Catalog.NormalizeToneIndex(ctx.toneIndex)
        local occ = ctx.occlusion
        SCRATCH_RESOLVED.upper = nil
        SCRATCH_RESOLVED.blink = nil
        SCRATCH_RESOLVED.mouth = nil

        if ctx.upper and not (occ and occ.eyesOccluded) then
            local idx = Catalog.GetTextureIndex("upper", ctx.upper, tone)
            local itemType = Catalog.GetItemType(isFemale, "upper")
            if idx ~= nil and itemType then
                SCRATCH_UPPER.itemType = itemType
                SCRATCH_UPPER.textureIndex = idx
                SCRATCH_RESOLVED.upper = SCRATCH_UPPER
            end
        end

        if ctx.blink and not (occ and occ.eyesOccluded) then
            local idx = Catalog.GetTextureIndex("blink", ctx.blink, tone)
            local itemType = Catalog.GetItemType(isFemale, "blink")
            if idx ~= nil and itemType then
                SCRATCH_BLINK.itemType = itemType
                SCRATCH_BLINK.textureIndex = idx
                SCRATCH_RESOLVED.blink = SCRATCH_BLINK
            end
        end

        if ctx.mouth and not (occ and occ.mouthOccluded) then
            local idx = Catalog.GetTextureIndex("mouth", ctx.mouth, tone)
            local itemType = Catalog.GetItemType(isFemale, "mouth")
            if idx ~= nil and itemType then
                SCRATCH_MOUTH.itemType = itemType
                SCRATCH_MOUTH.textureIndex = idx
                SCRATCH_MOUTH.preferWornSlot = occ and occ.hasLipMakeup == true
                SCRATCH_RESOLVED.mouth = SCRATCH_MOUTH
            end
        end

        return SCRATCH_RESOLVED
    end,
}, { owner = "core" })

-- Seed all 12 built-in multi-beat physical & vocal reflexes into ReflexRegistry.
for _, key in ipairs({
    "yawn", "sneeze", "cough", "pain", "shout", "gasp",
    "cry", "laugh", "kiss", "gag", "shiver", "sleep",
}) do
    local def = Catalog.BUILTIN_REFLEXES[key]
    if def then
        Packs.RegisterReflex(def.id, def, { owner = "core" })
    end
end

-- Seed all 4 built-in consumable activities into ActivityRegistry.
for _, key in ipairs({ "eat", "drink", "smoke", "pills" }) do
    local def = Catalog.BUILTIN_ACTIVITIES[key]
    if def then
        Packs.RegisterActivity(def.id, def, { owner = "core" })
    end
end

return Packs
