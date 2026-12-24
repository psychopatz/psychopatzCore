-- Unified, zero-ModData dynamic weather dressing and thermal protection
-- mechanism shared across PsychopatzCore (portraits), ProjectHoomans (live
-- NPCs & physiology), and DynamicTrading (traders & caravans).
--
-- Backed by self-registering LoadoutPools (`weather.rain`, `weather.cold`) so
-- modders can extend or override weather gear per faction/archetype and
-- opt-out MarketSense modded clothing automatically applies.
-- Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"
local LoadoutConfig = require "PsychopatzCore/Actors/PsychopatzLoadoutConfig"
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"
local MarketSenseBridge = require "PsychopatzCore/Actors/PsychopatzLoadoutMarketSenseBridge"

local WeatherDressing = {}

WeatherDressing.BAND_NORMAL = "NORMAL"
WeatherDressing.BAND_RAIN = "RAIN"
WeatherDressing.BAND_COLD = "COLD"
WeatherDressing.BAND_HOT = "HOT"

WeatherDressing.SAMPLE_INTERVAL_MS = 10000

WeatherDressing.CurrentBand = WeatherDressing.BAND_NORMAL
WeatherDressing.WeatherRevision = 1
WeatherDressing.NextSampleAt = 0
WeatherDressing.ClothingProfileCache = {}

WeatherDressing.HOT_HIDE_SLOTS = {
    Jacket = true,
    Jacket_Bulky = true,
    Sweater = true,
    Scarf = true,
    Hands = true,
}

WeatherDressing.WEATHER_SLOTS = {
    Jacket = true,
    Jacket_Bulky = true,
    Sweater = true,
    SweaterHat = true,
    Hat = true,
    Hands = true,
    Scarf = true,
}

local function clamp(value, lo, hi)
    local n = tonumber(value) or lo
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if type(getTimeInMillis) == "function" then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return 0
end

local function readEnvironment(override)
    if type(override) == "table" then
        return {
            temperatureC = tonumber(override.tempC or override.temperatureC) or 18.0,
            rainIntensity = tonumber(override.rain or override.rainIntensity) or 0.0,
            isSnowing = override.isSnowing == true,
            isBlizzard = override.isBlizzard == true,
        }
    end
    local core = rawget(_G, "PsychopatzCore")
    local envSvc = type(core) == "table" and rawget(core, "Environment") or nil
    if type(envSvc) == "table" and type(envSvc.Get) == "function" then
        local snap = envSvc.Get(false)
        if type(snap) == "table" then
            return {
                temperatureC = tonumber(snap.temperatureC) or 18.0,
                rainIntensity = tonumber(snap.rainIntensity) or 0.0,
                isSnowing = snap.isSnowing == true,
                isBlizzard = snap.isBlizzard == true,
            }
        end
    end
    local cm = type(getClimateManager) == "function" and getClimateManager() or nil
    return {
        temperatureC = (cm and cm.getTemperature and tonumber(cm:getTemperature())) or 18.0,
        rainIntensity = (cm and cm.getRainIntensity and tonumber(cm:getRainIntensity())) or 0.0,
        isSnowing = (cm and cm.isSnowing and cm:isSnowing() == true) or false,
        isBlizzard = false,
    }
end

-- Samples world weather with hysteresis. Explicitly maps snow/blizzard to COLD.
function WeatherDressing.SampleWeather(now, override)
    now = nowMs(now)
    if not override and now > 0 and now < WeatherDressing.NextSampleAt then
        return WeatherDressing.CurrentBand, WeatherDressing.WeatherRevision
    end
    if not override then
        WeatherDressing.NextSampleAt = now + WeatherDressing.SAMPLE_INTERVAL_MS
    end
    local snap = readEnvironment(override)
    local tempC = snap.temperatureC
    local rain = snap.rainIntensity
    local prev = WeatherDressing.CurrentBand
    local nextBand = WeatherDressing.BAND_NORMAL

    if snap.isBlizzard or snap.isSnowing then
        nextBand = WeatherDressing.BAND_COLD
    elseif prev == WeatherDressing.BAND_COLD and tempC < 11.0 then
        nextBand = WeatherDressing.BAND_COLD
    elseif tempC <= 8.0 then
        nextBand = WeatherDressing.BAND_COLD
    elseif prev == WeatherDressing.BAND_RAIN and rain > 0.12 then
        nextBand = WeatherDressing.BAND_RAIN
    elseif rain >= 0.25 then
        nextBand = WeatherDressing.BAND_RAIN
    elseif prev == WeatherDressing.BAND_HOT and tempC > 25.0 then
        nextBand = WeatherDressing.BAND_HOT
    elseif tempC >= 28.0 then
        nextBand = WeatherDressing.BAND_HOT
    end

    if nextBand ~= prev then
        WeatherDressing.CurrentBand = nextBand
        WeatherDressing.WeatherRevision = WeatherDressing.WeatherRevision + 1
    end
    return WeatherDressing.CurrentBand, WeatherDressing.WeatherRevision
end

function WeatherDressing.GetBand()
    return WeatherDressing.CurrentBand, WeatherDressing.WeatherRevision
end

function WeatherDressing.IsRaining(now, override)
    local band = WeatherDressing.SampleWeather(now, override)
    return band == WeatherDressing.BAND_RAIN
end

-- Lazy-cached clothing thermal/rain/armor profile per item fullType.
function WeatherDressing.GetClothingProfile(fullType)
    local key = Util.text(fullType, nil)
    if not key then return nil end
    local cached = WeatherDressing.ClothingProfileCache[key]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end

    local scriptItem = MarketSenseBridge.FindScriptItem(key)
    if not scriptItem then
        WeatherDressing.ClothingProfileCache[key] = false
        return nil
    end
    local slot = Factory.ResolveBodyLocation(key) or ""
    local profile = {
        fullType = key,
        slot = slot,
        insulation = (type(scriptItem.getInsulation) == "function"
            and tonumber(scriptItem:getInsulation())) or 0,
        waterRes = (type(scriptItem.getWaterResistance) == "function"
            and tonumber(scriptItem:getWaterResistance())) or 0,
        biteDefense = (type(scriptItem.getBiteDefense) == "function"
            and tonumber(scriptItem:getBiteDefense())) or 0,
        scratchDefense = (type(scriptItem.getScratchDefense) == "function"
            and tonumber(scriptItem:getScratchDefense())) or 0,
    }
    WeatherDressing.ClothingProfileCache[key] = profile
    return profile
end

function WeatherDressing.ItemMatchesBand(profile, band)
    if type(profile) ~= "table" or not WeatherDressing.WEATHER_SLOTS[profile.slot] then
        return false, 0
    end
    if band == WeatherDressing.BAND_RAIN then
        return profile.waterRes >= 0.45, profile.waterRes
    elseif band == WeatherDressing.BAND_COLD then
        return profile.insulation >= 0.45, profile.insulation
    end
    return false, 0
end

-- Aggregates real clothing insulation & water resistance (0..1) from an actor's
-- worn items plus any active ephemeral weatherOverlay. Used by physiology
-- thermoregulation so winter coats and rain ponchos mechanically protect NPCs.
local SLOT_THERMAL_WEIGHT = {
    Jacket = 0.34,
    Jacket_Bulky = 0.36,
    Sweater = 0.24,
    SweaterHat = 0.26,
    Shirt = 0.14,
    Tshirt = 0.08,
    TorsoExtraVest = 0.14,
    Pants = 0.22,
    ShortPants = 0.08,
    Dress = 0.18,
    FullSuit = 0.42,
    Shoes = 0.10,
    Hat = 0.12,
    Hands = 0.08,
    Scarf = 0.10,
}

function WeatherDressing.ComputeProtection(wornItems, weatherOverlay)
    local effectiveBySlot = {}
    if type(wornItems) == "table" then
        if #wornItems > 0 then
            for i = 1, #wornItems do
                local it = wornItems[i]
                local ft = type(it) == "table" and (it.fullType or it.type) or it
                local slot = (type(it) == "table" and it.wornSlot)
                    or Factory.ResolveBodyLocation(ft)
                if ft and slot then
                    effectiveBySlot[tostring(slot)] = {
                        fullType = tostring(ft),
                        cond = type(it) == "table" and tonumber(it.cond) or nil,
                    }
                end
            end
        else
            for slot, val in pairs(wornItems) do
                if type(val) == "table" then
                    local ft = val.fullType or val.type
                    if ft then
                        effectiveBySlot[tostring(slot)] = {
                            fullType = tostring(ft),
                            cond = tonumber(val.cond),
                        }
                    end
                elseif type(val) == "string" and val ~= "" then
                    effectiveBySlot[tostring(slot)] = { fullType = val }
                end
            end
        end
    end

    if type(weatherOverlay) == "table" then
        if type(weatherOverlay.hideSlots) == "table" then
            for hideSlot, hide in pairs(weatherOverlay.hideSlots) do
                if hide == true then
                    effectiveBySlot[tostring(hideSlot)] = nil
                end
            end
        end
        if type(weatherOverlay.addItems) == "table" then
            for i = 1, #weatherOverlay.addItems do
                local add = weatherOverlay.addItems[i]
                local ft = type(add) == "table" and (add.fullType or add.type) or nil
                local slot = (type(add) == "table" and add.wornSlot)
                    or Factory.ResolveBodyLocation(ft)
                if ft and slot then
                    effectiveBySlot[tostring(slot)] = { fullType = tostring(ft) }
                end
            end
        end
    end

    local totalIns = 0
    local totalWater = 0
    local count = 0
    for slot, item in pairs(effectiveBySlot) do
        local prof = WeatherDressing.GetClothingProfile(item.fullType)
        local weight = SLOT_THERMAL_WEIGHT[slot] or 0.08
        if prof then
            local condFactor = item.cond ~= nil and clamp(item.cond, 0.25, 1.0) or 1.0
            totalIns = totalIns + clamp(prof.insulation, 0, 1) * weight * condFactor
            totalWater = totalWater + clamp(prof.waterRes, 0, 1) * weight * condFactor
            count = count + 1
        end
    end

    -- Fallback baseline when running headless without ScriptManager metadata.
    if count == 0 then
        local hasAny = false
        for _ in pairs(effectiveBySlot) do hasAny = true; break end
        if not hasAny then
            return { insulation = 0.05, waterRes = 0.05 }
        end
        -- Headless synthetic approximation: boost when weather overlay is active.
        if type(weatherOverlay) == "table" and weatherOverlay.band == WeatherDressing.BAND_COLD then
            return { insulation = 0.80, waterRes = 0.50 }
        elseif type(weatherOverlay) == "table" and weatherOverlay.band == WeatherDressing.BAND_RAIN then
            return { insulation = 0.45, waterRes = 0.85 }
        elseif type(weatherOverlay) == "table" and weatherOverlay.band == WeatherDressing.BAND_HOT then
            return { insulation = 0.15, waterRes = 0.15 }
        end
        return { insulation = 0.35, waterRes = 0.20 }
    end

    return {
        insulation = clamp(totalIns * 1.15, 0.05, 0.98),
        waterRes = clamp(totalWater * 1.25, 0.05, 0.98),
    }
end

local function pickWeatherPoolOverlay(poolID, seed, salt)
    local pool = LoadoutPools.PeekPool(poolID)
    if not pool then
        local okB, Builtins = pcall(require, "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins")
        if okB and type(Builtins) == "table" and type(Builtins.EnsurePools) == "function" then
            Builtins.EnsurePools()
        end
        pool = LoadoutPools.PeekPool(poolID)
    end
    if not pool then return nil end

    -- Optional MarketSense modded outer garment when enabled.
    if pool.marketSense ~= nil then
        local mixPct = LoadoutConfig.GetModdedNPCLoadoutMixPercent()
        local modded = MarketSenseBridge.GetModdedCandidates(pool)
        if #modded > 0 and ((Util.hash(tostring(seed) .. "|" .. salt .. ":msmix") % 100) < mixPct) then
            local idx = (Util.hash(tostring(seed) .. "|" .. salt .. ":ms") % #modded) + 1
            local picked = modded[idx]
            if picked and picked.fullType then
                return {
                    {
                        type = picked.fullType,
                        fullType = picked.fullType,
                        wornSlot = Factory.ResolveBodyLocation(picked.fullType, "Jacket") or "Jacket",
                    },
                }
            end
        end
    end

    local entries = pool.entries or {}
    if #entries == 0 then return nil end
    local total = 0
    for i = 1, #entries do
        total = total + math.max(1, tonumber(entries[i].weight) or 1)
    end
    if total <= 0 then return nil end
    local ticket = Util.hash(tostring(seed) .. "|" .. salt) % total
    local chosen = entries[1]
    for i = 1, #entries do
        ticket = ticket - math.max(1, tonumber(entries[i].weight) or 1)
        if ticket < 0 then chosen = entries[i]; break end
    end
    if type(chosen.items) == "table" and #chosen.items > 0 then
        local out = {}
        for i = 1, #chosen.items do
            local it = chosen.items[i]
            out[#out + 1] = {
                type = it.fullType or it.type,
                fullType = it.fullType or it.type,
                wornSlot = it.wornSlot or Factory.ResolveBodyLocation(it.fullType or it.type),
            }
        end
        return out
    elseif chosen.fullType then
        return {
            {
                type = chosen.fullType,
                fullType = chosen.fullType,
                wornSlot = chosen.wornSlot or Factory.ResolveBodyLocation(chosen.fullType, "Jacket") or "Jacket",
            },
        }
    end
    return nil
end

-- Resolves an ephemeral zero-ModData weather overlay for a non-player-owned actor.
function WeatherDressing.ResolveOverlay(actorOrRecord, band, options)
    options = type(options) == "table" and options or {}
    band = tostring(band or WeatherDressing.CurrentBand or WeatherDressing.BAND_NORMAL)
    if band == WeatherDressing.BAND_NORMAL then
        return nil
    end
    if band == WeatherDressing.BAND_HOT then
        return {
            band = WeatherDressing.BAND_HOT,
            hideSlots = Util.clone(WeatherDressing.HOT_HIDE_SLOTS),
        }
    end

    local identity = type(actorOrRecord) == "table" and actorOrRecord.identity or nil
    local seed = options.seed
        or (type(actorOrRecord) == "table" and actorOrRecord.identitySeed)
        or (type(identity) == "table" and identity.identitySeed)
        or (type(actorOrRecord) == "table" and (actorOrRecord.actorId or actorOrRecord.id))
        or 1

    local swExt = type(actorOrRecord) == "table"
        and type(actorOrRecord.extensions) == "table"
        and actorOrRecord.extensions["PsychopatzCore.SurvivorWorld"] or nil
    local ctx = {
        archetypeID = options.archetypeID
            or (type(actorOrRecord) == "table" and actorOrRecord.archetypeID)
            or (type(identity) == "table" and identity.archetypeID),
        factionType = options.factionType
            or (type(actorOrRecord) == "table" and actorOrRecord.factionArchetypeID)
            or (type(swExt) == "table" and swExt.factionType),
        factionRole = options.factionRole
            or (type(actorOrRecord) == "table" and actorOrRecord.factionRole)
            or (type(swExt) == "table" and swExt.role),
    }

    local poolID = band == WeatherDressing.BAND_RAIN and "weather.rain" or "weather.cold"
    local overrides = LoadoutPools.GetMatchingOverrides(ctx)
    for i = 1, #overrides do
        local w = overrides[i].weather
        if type(w) == "table" then
            if band == WeatherDressing.BAND_RAIN and Util.text(w.rainPool, nil) then
                poolID = w.rainPool
            elseif band == WeatherDressing.BAND_COLD and Util.text(w.coldPool, nil) then
                poolID = w.coldPool
            end
        end
    end

    local addItems = pickWeatherPoolOverlay(poolID, seed, "weather:" .. band)
    if not addItems or #addItems == 0 then return nil end
    return {
        band = band,
        poolID = poolID,
        addItems = addItems,
    }
end

-- Applies an ephemeral weather overlay onto a portrait equipment map without
-- mutating the underlying persisted actor inventory.
function WeatherDressing.ApplyOverlayToEquipment(equipment, overlay)
    if type(equipment) ~= "table" or type(overlay) ~= "table" then
        return equipment
    end
    local out = Util.clone(equipment)
    out.worn = type(out.worn) == "table" and out.worn or {}
    if type(overlay.hideSlots) == "table" then
        for hideSlot, shouldHide in pairs(overlay.hideSlots) do
            if shouldHide == true then
                out.worn[tostring(hideSlot)] = nil
                if type(out.wornVisuals) == "table" then
                    out.wornVisuals[tostring(hideSlot)] = nil
                end
            end
        end
    end
    if type(overlay.addItems) == "table" then
        for i = 1, #overlay.addItems do
            local add = overlay.addItems[i]
            local ft = type(add) == "table" and (add.fullType or add.type) or nil
            local slot = (type(add) == "table" and add.wornSlot)
                or Factory.ResolveBodyLocation(ft)
            if ft and slot then
                out.worn[tostring(slot)] = tostring(ft)
                if type(out.wornVisuals) == "table" then
                    out.wornVisuals[tostring(slot)] = nil
                end
            end
        end
    end
    return out
end

function WeatherDressing.Reset()
    WeatherDressing.CurrentBand = WeatherDressing.BAND_NORMAL
    WeatherDressing.WeatherRevision = 1
    WeatherDressing.NextSampleAt = 0
    WeatherDressing.ClothingProfileCache = {}
end

return WeatherDressing
