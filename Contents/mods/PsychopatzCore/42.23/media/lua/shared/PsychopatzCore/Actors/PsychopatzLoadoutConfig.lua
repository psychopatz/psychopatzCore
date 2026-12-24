-- Core-owned loadout sandbox configuration, chance curves, and wild-only
-- creation-time world-age buckets shared by all Psychopatz mods.
-- Kahlua2-safe Lua 5.1.

local Config = {}

Config.DEFAULT_MELEE_CHANCE = 70
Config.DEFAULT_RANGED_CHANCE = 20
Config.DEFAULT_USE_MODDED = true
Config.DEFAULT_MODDED_MIX_PERCENT = 35

Config.EARLY_MAX_HOURS = 14 * 24 -- Days 0..14
Config.MID_MAX_HOURS = 60 * 24   -- Days 15..60; > 60d = late

Config.WORLD_AGE_CONDITION = {
    early = { min = 0.80, max = 1.00 },
    mid   = { min = 0.55, max = 0.90 },
    late  = { min = 0.40, max = 0.80 },
}

local testOverrides = nil

local function clamp(value, lo, hi)
    local n = tonumber(value) or lo
    if n ~= n or n == math.huge or n == -math.huge then return lo end
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function coreSandboxVars()
    local sv = rawget(_G, "SandboxVars")
    if type(sv) == "table" and type(sv.PsychopatzCore) == "table" then
        return sv.PsychopatzCore
    end
    return nil
end

local function readNumber(key, fallback, lo, hi)
    if type(testOverrides) == "table" and testOverrides[key] ~= nil then
        return clamp(testOverrides[key], lo, hi)
    end
    local vars = coreSandboxVars()
    if vars and vars[key] ~= nil then
        return clamp(vars[key], lo, hi)
    end
    return clamp(fallback, lo, hi)
end

local function readBoolean(key, fallback)
    if type(testOverrides) == "table" and testOverrides[key] ~= nil then
        return testOverrides[key] == true
    end
    local vars = coreSandboxVars()
    if vars and vars[key] ~= nil then
        return vars[key] == true
    end
    return fallback == true
end

function Config.SetTestOverrides(overrides)
    if type(overrides) == "table" then
        testOverrides = {}
        for k, v in pairs(overrides) do
            testOverrides[k] = v
        end
    else
        testOverrides = nil
    end
end

function Config.ResetTestOverrides()
    testOverrides = nil
end

function Config.GetMeleeWeaponSpawnChance()
    return readNumber("NPCMeleeWeaponSpawnChance", Config.DEFAULT_MELEE_CHANCE, 0, 100)
end

function Config.GetRangedWeaponSpawnChance()
    return readNumber("NPCRangedWeaponSpawnChance", Config.DEFAULT_RANGED_CHANCE, 0, 100)
end

function Config.UseModdedNPCLoadouts()
    return readBoolean("UseModdedNPCLoadouts", Config.DEFAULT_USE_MODDED)
end

function Config.GetModdedNPCLoadoutMixPercent()
    return readNumber("ModdedNPCLoadoutMixPercent", Config.DEFAULT_MODDED_MIX_PERCENT, 0, 100)
end

function Config.GetSandboxBaseChance(slotKey)
    local key = tostring(slotKey or "")
    if key == "meleeWeapon" then
        return Config.GetMeleeWeaponSpawnChance()
    end
    if key == "rangedWeapon" then
        return Config.GetRangedWeaponSpawnChance()
    end
    return 100
end

function Config.GetWorldAgeHours()
    local core = rawget(_G, "PsychopatzCore")
    local env = type(core) == "table" and rawget(core, "Environment") or nil
    if type(env) == "table" and type(env.GetWorldAgeHours) == "function" then
        local hours = tonumber(env.GetWorldAgeHours())
        if hours and hours == hours and hours >= 0 then
            return hours
        end
    end
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, hours = pcall(gt.getWorldAgeHours, gt)
            hours = okH and tonumber(hours) or nil
            if hours and hours == hours and hours >= 0 then
                return hours
            end
        end
    end
    return 0
end

function Config.ResolveWorldAgeBucket(worldAgeHours)
    local hours = tonumber(worldAgeHours)
    if not hours or hours ~= hours or hours < 0 then
        hours = 0
    end
    if hours < Config.EARLY_MAX_HOURS then
        return "early"
    end
    if hours < Config.MID_MAX_HOURS then
        return "mid"
    end
    return "late"
end

function Config.GetConditionRange(bucket)
    local range = Config.WORLD_AGE_CONDITION[tostring(bucket or "early")]
        or Config.WORLD_AGE_CONDITION.early
    return range.min, range.max
end

function Config.GetSeasonName()
    local core = rawget(_G, "PsychopatzCore")
    local env = type(core) == "table" and rawget(core, "Environment") or nil
    if type(env) == "table" and type(env.Get) == "function" then
        local snap = env.Get(false)
        if type(snap) == "table" and type(snap.season) == "string" and snap.season ~= "" then
            return string.lower(snap.season)
        end
    end
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getMonth) == "function" then
            local okM, month = pcall(gt.getMonth, gt)
            month = okM and tonumber(month) or nil
            if month ~= nil then
                if month == 10 or month == 11 or month == 0 or month == 1 then return "winter" end
                if month >= 2 and month <= 4 then return "spring" end
                if month >= 5 and month <= 7 then return "summer" end
                return "autumn"
            end
        end
    end
    return nil
end

-- Resolves a slot chance specification into a 0..100 number.
-- Supports:
--   * nil -> 100 (for regular supplies) or sandbox (when defaultToSandbox=true)
--   * number -> fixed 0..100
--   * "sandbox" -> slot's Core sandbox baseline
--   * table { base="sandbox"|number, mult, add, min, max, respectZero, guaranteed }
-- Extra modifier tables (from faction kitModifiers / traits / events) can be
-- passed via `extraBias = { mult, add, min, max }`.
function Config.ResolveChance(spec, slotKey, extraBias, defaultToSandbox)
    if spec == nil then
        spec = defaultToSandbox and "sandbox" or 100
    end
    local guaranteed = false
    local respectZero = true
    local baseVal
    local mult = 1.0
    local add = 0.0
    local minCap = 0
    local maxCap = 100
    local usesSandbox = false

    if type(spec) == "number" then
        baseVal = clamp(spec, 0, 100)
        respectZero = false
    elseif spec == "sandbox" then
        usesSandbox = true
        baseVal = Config.GetSandboxBaseChance(slotKey)
    elseif type(spec) == "table" then
        guaranteed = spec.guaranteed == true
        if spec.respectZero ~= nil then
            respectZero = spec.respectZero == true
        end
        if spec.base == nil or spec.base == "sandbox" then
            usesSandbox = true
            baseVal = Config.GetSandboxBaseChance(slotKey)
        else
            baseVal = clamp(spec.base, 0, 100)
        end
        if tonumber(spec.mult) ~= nil then mult = tonumber(spec.mult) end
        if tonumber(spec.add) ~= nil then add = tonumber(spec.add) end
        if tonumber(spec.min) ~= nil then minCap = clamp(spec.min, 0, 100) end
        if tonumber(spec.max) ~= nil then maxCap = clamp(spec.max, 0, 100) end
    else
        baseVal = 100
    end

    if type(extraBias) == "table" then
        if tonumber(extraBias.mult) ~= nil then mult = mult * tonumber(extraBias.mult) end
        if tonumber(extraBias.add) ~= nil then add = add + tonumber(extraBias.add) end
        if tonumber(extraBias.min) ~= nil then
            minCap = math.max(minCap, clamp(extraBias.min, 0, 100))
        end
        if tonumber(extraBias.max) ~= nil then
            maxCap = math.min(maxCap, clamp(extraBias.max, 0, 100))
        end
    end

    if guaranteed then
        return clamp(math.max(baseVal * mult + add, minCap), 0, maxCap)
    end
    if usesSandbox and respectZero and baseVal <= 0 then
        return 0
    end
    if maxCap < minCap then maxCap = minCap end
    local computed = baseVal * mult + add
    if computed < minCap then computed = minCap end
    if computed > maxCap then computed = maxCap end
    return clamp(computed, 0, 100)
end

return Config
