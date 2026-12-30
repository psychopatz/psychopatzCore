-- 6-Field Causal Survival Affordance Graph & World-State Coherence slice
-- for AffectiveFallbackScorer (E8B). Kahlua2-safe Lua 5.1; <= 160 LOC.

local AffordancesEN = require "PsychopatzCore/Definitions/Lexicons/SurvivalAffordances_EN"

local AffordanceSlice = {}

local function trimLower(s)
    s = string.lower(tostring(s or ""))
    s = string.gsub(s, "^%s+", "")
    return string.gsub(s, "%s+$", "")
end

local function extractWorldState(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local w = type(ctx.world) == "table" and ctx.world or {}
    local powerOn = ctx.powerOn
    if powerOn == nil then powerOn = ctx.power end
    if powerOn == nil then powerOn = w.powerOn end
    if powerOn == nil then powerOn = w.power end
    local waterOn = ctx.waterOn
    if waterOn == nil then waterOn = ctx.water end
    if waterOn == nil then waterOn = w.waterOn end
    if waterOn == nil then waterOn = w.water end
    local day = tonumber(ctx.day or ctx.worldDay or w.day)
    if day == nil then
        local hrs = tonumber(ctx.worldAgeHours or w.worldAgeHours)
        if hrs ~= nil then day = math.floor(hrs / 24) end
    end
    local weather = string.lower(tostring(ctx.weather or w.weather or ""))
    return {
        powerOn = powerOn, waterOn = waterOn, day = day or 0,
        raining = (ctx.raining == true or w.raining == true or weather == "rain" or weather == "storm"),
        cold = (ctx.cold == true or ctx.snowing == true or w.cold == true or weather == "snow" or weather == "blizzard"),
    }
end

local function formatRooms(rooms)
    if type(rooms) ~= "table" or #rooms == 0 then return nil end
    if #rooms == 1 then return rooms[1] end
    return rooms[1] .. " or " .. rooms[2]
end

local _wordIndex = nil
local function getAffordanceIndex(entries)
    if _wordIndex then return _wordIndex end
    local idx = {}
    for i = 1, #entries do
        local phrase = entries[i].phrase
        local anchor = nil
        for w in string.gmatch(phrase, "%S+") do
            if not anchor or #w > #anchor then anchor = w end
        end
        if anchor then
            local bucket = idx[anchor]
            if not bucket then bucket = {}; idx[anchor] = bucket end
            bucket[#bucket + 1] = entries[i]
        end
    end
    _wordIndex = idx
    return idx
end

function AffordanceSlice.attach(Scorer, cleanTokens, OOD_DOMAIN_WORDS)
    function Scorer.GetActionPrecondition(opName)
        local map = AffordancesEN and AffordancesEN.actionPreconditions or nil
        if type(map) ~= "table" then return nil end
        return map[trimLower(opName)]
    end

    function Scorer.MatchSurvivalAffordance(rawText, normalized, opts)
        local tokens, clean = cleanTokens(rawText)
        opts = type(opts) == "table" and opts or {}
        if #tokens < 2 then return nil end
        if opts.allowQuestions ~= true and Scorer.IsGuardedOOD(rawText, tokens) then return nil end
        if opts.allowQuestions == true then
            for i = 1, #tokens do
                if OOD_DOMAIN_WORDS[string.gsub(tokens[i], "'", "")] then return nil end
            end
        end
        local entries = AffordancesEN and AffordancesEN.entries or nil
        if type(entries) ~= "table" then return nil end
        local idx = getAffordanceIndex(entries)
        local padded = " " .. clean .. " "
        local normStr = type(normalized) == "table" and type(normalized.normalizedText) == "string"
            and string.lower(normalized.normalizedText) or nil
        local normPadded = normStr and (" " .. normStr .. " ") or nil
        for ti = 1, #tokens do
            local bucket = idx[tokens[ti]]
            if bucket then
                for i = 1, #bucket do
                    local e = bucket[i]
                    local needle = " " .. e.phrase .. " "
                    if string.find(padded, needle, 1, true) ~= nil
                        or (normPadded and string.find(normPadded, needle, 1, true) ~= nil)
                    then
                        return {
                            need = e.need, severity = e.severity, matchedPhrase = e.phrase,
                            condition = e.condition, risk = e.risk, remedyItem = e.remedyItem,
                            remedyAction = e.remedyAction, searchRooms = e.searchRooms, skill = e.skill,
                            source = "survival_affordance",
                        }
                    end
                end
            end
        end
        if normStr and normStr ~= clean then
            for w in string.gmatch(normStr, "%S+") do
                local bucket = idx[w]
                if bucket then
                    for i = 1, #bucket do
                        local e = bucket[i]
                        if string.find(normPadded, " " .. e.phrase .. " ", 1, true) ~= nil then
                            return {
                                need = e.need, severity = e.severity, matchedPhrase = e.phrase,
                                condition = e.condition, risk = e.risk, remedyItem = e.remedyItem,
                                remedyAction = e.remedyAction, searchRooms = e.searchRooms, skill = e.skill,
                                source = "survival_affordance",
                            }
                        end
                    end
                end
            end
        end
        return nil
    end

    -- World-state-coherent 6-field causal survival advice generator.
    function Scorer.ComposeCausalAdvice(aff, ctx)
        if type(aff) ~= "table" then return nil, nil end
        local ws = extractWorldState(ctx)
        local rooms = formatRooms(aff.searchRooms)
        local cond = tostring(aff.condition or "")
        local need = tostring(aff.need or "")

        -- World-state coherence #1: power out for 6+ days => fridge food is likely rotten.
        if (cond == "perishable_food_check" or cond == "hunger" or need == "food")
            and ws.powerOn == false and ws.day >= 6
        then
            return "Power's been out too long - anything left in the fridge is likely rotten by now. Stick to canned food and a can opener from pantry shelves.", "power_out_fridge_rotten"
        end

        -- World-state coherence #2: water shut off => shift advice to rain barrels / boiling / bottled.
        if (cond == "dehydration" or need == "water") and ws.waterOn == false then
            return "Water main's dead, so skip the taps - haul clean bottled water or collect from rain barrels and boil it in a cooking pot first.", "water_out_boil_or_rain"
        end

        if cond == "wet_clothes" then
            local coherence = ws.cold and "wet_and_cold_risk" or "wet_clothes_remedy"
            local where = rooms and (" Check a " .. rooms .. " for a " .. tostring(aff.remedyItem or "bath towel") .. ".") or ""
            return "Get under a dry roof and towel off before hypothermia sets in." .. where, coherence
        end

        if cond == "generator_failing" then
            local where = rooms and (" Check a " .. rooms .. " for " .. tostring(aff.remedyItem or "electronic scrap") .. ".") or ""
            return "Shut that generator down before it catches fire - repair it with electronic scrap and top off the tank." .. where, "generator_repair_and_fuel"
        end

        if cond == "deep_wound" or cond == "lodged_bullet" or cond == "lodged_glass" then
            local where = rooms and (" Check the nearest " .. rooms .. ".") or ""
            return "You need " .. tostring(aff.remedyItem or "a sterilized bandage") .. " - "
                .. tostring(aff.remedyAction or "clean and dress it right away") .. "." .. where, "trauma_first_aid"
        end

        if type(aff.remedyAction) == "string" and aff.remedyAction ~= ""
            and type(aff.remedyItem) == "string" and aff.remedyItem ~= ""
        then
            local actCap = string.upper(string.sub(aff.remedyAction, 1, 1)) .. string.sub(aff.remedyAction, 2)
            local where = rooms and (" Look in a " .. rooms .. " for " .. aff.remedyItem .. ".") or ""
            return actCap .. "." .. where, "causal_remedy"
        end
        return nil, nil
    end

    -- World-state coherence warning for live perishable fridge FETCH orders when power has been out >= 6 days.
    function Scorer.ComposeFetchWorldWarning(rawText, ir, ctx)
        local ws = extractWorldState(ctx)
        if ws.powerOn ~= false or (tonumber(ws.day) or 0) < 6 then return nil, nil end
        local low = trimLower(rawText)
        local targetText = ""
        if type(ir) == "table" then
            local src = type(ir.source) == "table" and (ir.source.text or ir.source.value) or ir.source
            local dst = type(ir.destination) == "table" and (ir.destination.text or ir.destination.value) or ir.destination
            local tgt = type(ir.target) == "table" and (ir.target.text or ir.target.value) or ir.target
            targetText = trimLower(tostring(src or "") .. " " .. tostring(dst or "") .. " " .. tostring(tgt or ""))
        end
        local combined = low .. " " .. targetText
        local mentionsFridge = string.find(combined, "fridge", 1, true) ~= nil
            or string.find(combined, "refrigerator", 1, true) ~= nil
            or string.find(combined, "freezer", 1, true) ~= nil
        if not mentionsFridge then return nil, nil end
        local mentionsFoodOrAll = string.find(combined, "food", 1, true) ~= nil
            or string.find(combined, "everything", 1, true) ~= nil
            or string.find(combined, "all", 1, true) ~= nil
            or string.find(combined, "items", 1, true) ~= nil
            or string.find(combined, "supplies", 1, true) ~= nil
            or string.find(combined, "loot", 1, true) ~= nil
        if not mentionsFoodOrAll then return nil, nil end
        return "Power's been out too long - most of what's in that fridge is probably rotten by now. I'll grab whatever's still sealed.", "power_out_fridge_rotten"
    end
end

return AffordanceSlice
