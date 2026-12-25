-- Portable food, fluid, and bounded network projection state for inventory items.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"
local Defaults = require "PsychopatzCore/Inventory/PsychopatzItemStateDefaults"

local Portable = {}
local EPSILON = 0.000001
local MAX_FLUIDS = 8
local NETWORK_MAX_STRING_LENGTH = 128
local NETWORK_MAX_FLUID_STRING_LENGTH = 64
local NETWORK_MAX_MODDATA_KEYS = 8
local FOOD_EPSILON = 0.000001
local FOOD_NO_EXPIRY = 1000000000

Portable.Internal = Portable.Internal or {}
local I = Portable.Internal
I.PC_Util = PC_Util
I.Util = Util
I.Defaults = Defaults
I.EPSILON = EPSILON
I.MAX_FLUIDS = MAX_FLUIDS

function I.finiteNumber(value)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then
        return nil
    end
    return value
end

function I.methodValue(object, methodName, fallback)
    local value = Util.call(object, methodName)
    if value == nil then return fallback end
    return value
end

function I.boundedString(value, limit)
    value = tostring(value or "")
    if value == "" then return nil end
    limit = math.max(1, math.floor(tonumber(limit) or NETWORK_MAX_STRING_LENGTH))
    if #value > limit then value = string.sub(value, 1, limit) end
    return value
end

function I.chooseValue(preferred, fallback)
    return preferred == nil and fallback or preferred
end

do local _m = require "PsychopatzCore/Inventory/PsychopatzPortableItemState_Fluid"; _m.attach(Portable) end

local function isFood(item)
    if item and item.isFood == true then return true end
    if Util.call(item, "isFood") == true then return true end
    if Util.call(item, "IsFood") == true then return true end
    if instanceof then
        local ok, value = pcall(instanceof, item, "Food")
        return ok and value == true
    end
    return false
end

local function readFoodValue(item, methodName, fieldName)
    local value = Util.call(item, methodName)
    if value ~= nil then return value end
    return item and item[fieldName] or nil
end

local function worldAgeHours()
    local getGameTime = rawget(_G, "getGameTime")
    local gameTimeClass = rawget(_G, "GameTime")
    local gameTime
    if type(getGameTime) == "function" then
        gameTime = getGameTime()
        if gameTime then
            local value = I.finiteNumber(Util.call(gameTime, "getWorldAgeHours"))
            if value ~= nil then return value end
        end
    end
    if gameTimeClass and type(gameTimeClass.getInstance) == "function" then
        gameTime = gameTimeClass.getInstance()
        if gameTime then
            local value = I.finiteNumber(Util.call(gameTime, "getWorldAgeHours"))
            if value ~= nil then return value end
        end
    end
    return nil
end

Portable.GetWorldAgeHours = worldAgeHours

function Portable.CaptureFood(item)
    if not isFood(item) then return nil end
    local state = {}
    local fields = {
        { "age", "getAge" }, { "cooked", "isCooked" }, { "burnt", "isBurnt" },
        { "frozen", "isFrozen" }, { "freezingTime", "getFreezingTime" },
        { "hungChange", "getHungChange" }, { "thirstChange", "getThirstChange" },
        { "calories", "getCalories" }, { "carbohydrates", "getCarbohydrates" },
        { "proteins", "getProteins" }, { "lipids", "getLipids" },
    }
    local optional = {
        { "dangerousUncooked", "isbDangerousUncooked", nil, true },
        { "poison", "isPoison", "poison", true },
        { "poisonDetectionLevel", "getPoisonDetectionLevel", nil, -1 },
        { "poisonLevelForRecipe", "getPoisonLevelForRecipe", nil, 0 },
        { "poisonPower", "getPoisonPower", nil, 0 },
        { "rottenTime", "getRottenTime", nil, 0 },
        { "cookedInMicrowave", "isCookedInMicrowave", nil, true },
        { "tainted", "isTainted", "isTainted", true },
        { "fertilized", "isFertilized", "fertilized", true },
        { "fertilizedTime", "getFertilizedTime", nil, 0 },
        { "heat", "getHeat", nil, 1 },
        { "lastCookMinute", "getLastCookMinute", nil, 0 },
        { "cookingTime", "getCookingTime", nil, 0 },
        { "foodLastAgedHours", "getFoodLastAgedHours", "foodLastAgedHours", nil },
        { "foodCreatedAtHours", "getFoodCreatedAtHours", "foodCreatedAtHours", nil },
    }
    local captured = false
    local now = worldAgeHours()
    if now ~= nil and type(item.updateAge) == "function" then
        pcall(item.updateAge, item, false)
    end
    for i = 1, #fields do
        local value = Util.call(item, fields[i][2])
        if value ~= nil then
            state[fields[i][1]] = value
            captured = true
        end
    end
    for i = 1, #optional do
        local entry = optional[i]
        local value = readFoodValue(item, entry[2], entry[3])
        if value ~= nil
            and ((entry[4] == true and value == true)
                or (entry[4] ~= true and value ~= entry[4]))
        then
            state[entry[1]] = value
            captured = true
        end
    end
    if now ~= nil then
        state.foodLastAgedHours = now
        captured = true
    end
    return captured and state or nil
end

function Portable.ApplyFood(item, state)
    if not isFood(item) or type(state) ~= "table" then return true end
    local methods = {
        age = "setAge", cooked = "setCooked", burnt = "setBurnt",
        frozen = "setFrozen", freezingTime = "setFreezingTime",
        hungChange = "setHungChange", thirstChange = "setThirstChange",
        calories = "setCalories", carbohydrates = "setCarbohydrates",
        proteins = "setProteins", lipids = "setLipids",
        dangerousUncooked = "setbDangerousUncooked",
        poisonDetectionLevel = "setPoisonDetectionLevel",
        poisonLevelForRecipe = "setPoisonLevelForRecipe",
        poisonPower = "setPoisonPower", rottenTime = "setRottenTime",
        cookedInMicrowave = "setCookedInMicrowave",
        tainted = "setTainted", fertilized = "setFertilized",
        fertilizedTime = "setFertilizedTime", heat = "setHeat",
        lastCookMinute = "setLastCookMinute", cookingTime = "setCookingTime",
    }
    for field, method in pairs(methods) do
        local value = state[field]
        if value ~= nil then Util.call(item, method, value) end
    end
    if state.poison ~= nil and item then
        pcall(function() item.poison = state.poison == true end)
    end
    if type(item) == "table" and state.foodLastAgedHours ~= nil then
        item.foodLastAgedHours = state.foodLastAgedHours
    end
    if type(item) == "table" and state.foodCreatedAtHours ~= nil then
        item.foodCreatedAtHours = state.foodCreatedAtHours
    end
    return true
end

function Portable.GetFoodStatus(state, profile)
    if type(state) ~= "table" then state = {} end
    profile = type(profile) == "table" and profile or {}
    local age = math.max(0, I.finiteNumber(state.age) or 0)
    local offAge = I.finiteNumber(profile.offAge)
    local offAgeMax = I.finiteNumber(profile.offAgeMax)
    if offAge and offAge >= FOOD_NO_EXPIRY then offAge = nil end
    if offAgeMax and offAgeMax >= FOOD_NO_EXPIRY then offAgeMax = nil end
    local fertilized = state.fertilized == true
    return {
        age = age,
        fresh = fertilized or offAge == nil or age < offAge,
        stale = not fertilized and offAge ~= nil and age >= offAge
            and (offAgeMax == nil or age < offAgeMax),
        rotten = not fertilized and offAgeMax ~= nil and age >= offAgeMax,
        fertilized = fertilized,
        burnt = state.burnt == true,
    }
end

function Portable.AdvanceFoodState(state, profile, nowHours, policy)
    local now = I.finiteNumber(nowHours)
    if type(state) ~= "table" or type(profile) ~= "table" or profile.food ~= true or now == nil then
        return false, "not_advanceable"
    end
    policy = type(policy) == "table" and policy or {}
    local changed = false
    local age = math.max(0, I.finiteNumber(state.age) or 0)
    if state.age ~= age then state.age, changed = age, true end

    local last = I.finiteNumber(state.foodLastAgedHours)
    if last == nil then
        local created = I.finiteNumber(state.foodCreatedAtHours)
        if created ~= nil then
            state.foodLastAgedHours, state.foodCreatedAtHours, last, changed = created, nil, created, true
        else
            state.foodLastAgedHours = now
            return true, Portable.GetFoodStatus(state, profile)
        end
    end
    if now < last then
        state.foodLastAgedHours = now
        return true, Portable.GetFoodStatus(state, profile)
    end
    local elapsed = now - last
    if elapsed <= FOOD_EPSILON then
        return changed, Portable.GetFoodStatus(state, profile)
    end

    if state.frozen == true and policy.keepFrozen ~= true then
        local freezingTime = I.finiteNumber(state.freezingTime)
        if freezingTime and freezingTime > FOOD_EPSILON then
            local nextFreezingTime = math.max(0,
                freezingTime - elapsed / math.max(FOOD_EPSILON, I.finiteNumber(policy.thawHours) or 1.5) * 100)
            if math.abs(nextFreezingTime - freezingTime) > FOOD_EPSILON then
                state.freezingTime, changed = nextFreezingTime, true
            end
            if nextFreezingTime <= FOOD_EPSILON then state.frozen, changed = false, true end
        end
    end

    local multiplier = math.max(0, I.finiteNumber(policy.rotMultiplier) or I.finiteNumber(profile.rotMultiplier) or 1)
    local speed = math.max(0, I.finiteNumber(policy.foodRotSpeed) or I.finiteNumber(profile.foodRotSpeed) or 1)
    if state.frozen == true then multiplier = 0 end
    local nextAge = age + (elapsed * multiplier * speed / 24)
    if math.abs(nextAge - age) > FOOD_EPSILON then state.age, changed = nextAge, true end
    if state.foodLastAgedHours ~= now then state.foodLastAgedHours, changed = now, true end
    return changed, Portable.GetFoodStatus(state, profile)
end

function Portable.ProjectNetworkState(state, options)
    local output = {}
    options = type(options) == "table" and options or {}
    local exclude = type(options.exclude) == "table" and options.exclude or {}
    local maxString = options.maxStringLength or NETWORK_MAX_STRING_LENGTH
    if type(state) ~= "table" then return output end

    local keepSingleFluid
    if options.fullType then
        local definition, definitionResolved = Defaults.Resolve(options.fullType)
        if definitionResolved then
            definition = Defaults.Compact(definition)
            keepSingleFluid = type(definition.fluids) == "table" and #definition.fluids > 1
        end
    end

    for key, value in pairs(state) do
        if key ~= "modData" and key ~= "fluids" and key ~= "foodLastAgedHours" and not exclude[key] then
            local kind = type(value)
            if kind == "string" then
                value = I.boundedString(value, maxString)
                if value then output[key] = value end
            elseif kind == "number" then
                value = I.finiteNumber(value)
                if value ~= nil then output[key] = value end
            elseif kind == "boolean" then
                output[key] = value
            end
        end
    end

    local primaryType = output.fluidPrimaryType or output.fluidType
    if primaryType then
        output.fluidPrimaryType = I.boundedString(primaryType, NETWORK_MAX_FLUID_STRING_LENGTH)
        output.fluidType = nil
    end
    local entries = I.copyFluidEntries(state.fluids, NETWORK_MAX_FLUID_STRING_LENGTH)
    local amount = I.finiteNumber(output.fluidAmount)
    if #entries > 0
        and not (keepSingleFluid ~= true and #entries == 1
            and entries[1].type == tostring(primaryType or "")
            and amount ~= nil and math.abs(entries[1].amount - amount) <= EPSILON)
    then
        output.fluids = entries
    else
        output.fluids = nil
    end

    if options.includeModData == true and type(state.modData) == "table" then
        local maxModDataKeys = math.max(0, math.floor(tonumber(
            options.maxModDataKeys or NETWORK_MAX_MODDATA_KEYS
        ) or NETWORK_MAX_MODDATA_KEYS))
        local copied = 0
        for modKey, modValue in pairs(state.modData) do
            if copied >= maxModDataKeys then break end
            local kind = type(modValue)
            if kind == "string" then modValue = I.boundedString(modValue, maxString)
            elseif kind == "number" then modValue = I.finiteNumber(modValue)
            elseif kind ~= "boolean" then modValue = nil end
            modKey = I.boundedString(modKey, maxString)
            if modKey and modValue ~= nil then
                output.modData = output.modData or {}
                output.modData[modKey] = modValue
                copied = copied + 1
            end
        end
    end
    return output
end

Portable.NetworkState = Portable.ProjectNetworkState

return Portable
