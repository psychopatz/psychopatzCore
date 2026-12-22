-- Unified disclosure-gate math for PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- Computes effective familiarity for personal disclosure gates (surname, full name,
-- base region, etc.) so open traits like Forthcoming (+20) unlock gates honestly
-- without bypassing the gate contract.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.DisclosureTraits = PsychopatzCore.DisclosureTraits or {}

local Disclosure = PsychopatzCore.DisclosureTraits

Disclosure.FORTHCOMING_BONUS = 20
Disclosure.GUARDED_PENALTY = 10

local FORTHCOMING_IDS = {
    forthcoming = true,
    pnc_forthcoming = true,
    dt_trusting = true,
    core_trusting = true,
    core_forthcoming = true,
    trusting = true,
}

local GUARDED_IDS = {
    guarded = true,
    withdrawn = true,
    pnc_withdrawn = true,
    dt_suspicious = true,
    core_suspicious = true,
    suspicious = true,
}

local function iterTraits(traits, fn)
    if type(traits) ~= "table" then return end
    for k, v in pairs(traits) do
        local id = nil
        if type(k) == "number" and type(v) == "string" then
            id = string.lower(v)
        elseif v == true and type(k) == "string" then
            id = string.lower(k)
        elseif type(v) == "table" and type(v.id) == "string" then
            id = string.lower(v.id)
        end
        if id and id ~= "" then fn(id) end
    end
end

-- Returns (effectiveFamiliarity, delta, hasForthcoming, hasGuarded).
function Disclosure.EffectiveFamiliarity(rawFamiliarity, traits)
    local base = math.max(0, tonumber(rawFamiliarity) or 0)
    local delta = 0
    local hasForthcoming = false
    local hasGuarded = false

    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    local usedCatalogBonus = false

    iterTraits(traits, function(id)
        local def = actorTraits and type(actorTraits.GetDefinition) == "function"
            and actorTraits.GetDefinition(id) or nil
        if type(def) == "table" and type(def.effects) == "table"
            and type(def.effects.disclosure) == "table"
            and tonumber(def.effects.disclosure.familiarityBonus) ~= nil
        then
            delta = delta + tonumber(def.effects.disclosure.familiarityBonus)
            usedCatalogBonus = true
            if tonumber(def.effects.disclosure.familiarityBonus) > 0 then
                hasForthcoming = true
            elseif tonumber(def.effects.disclosure.familiarityBonus) < 0 then
                hasGuarded = true
            end
        elseif FORTHCOMING_IDS[id] then
            if not hasForthcoming then
                hasForthcoming = true
                delta = delta + Disclosure.FORTHCOMING_BONUS
            end
        elseif GUARDED_IDS[id] then
            if not hasGuarded then
                hasGuarded = true
                delta = delta - Disclosure.GUARDED_PENALTY
            end
        end
    end)

    -- Guarded/withdrawn penalty still applies if Forthcoming wasn't triggered via catalog.
    if usedCatalogBonus and hasForthcoming and not hasGuarded then
        iterTraits(traits, function(id)
            if GUARDED_IDS[id] and not hasGuarded then
                hasGuarded = true
                delta = delta - Disclosure.GUARDED_PENALTY
            end
        end)
    end

    local effective = math.max(0, base + delta)
    return effective, delta, hasForthcoming, hasGuarded
end

-- Returns multiplier for opportunistic bonus-fact volunteering on first meeting.
function Disclosure.VolunteerChanceBonus(traits)
    local _, _, hasForthcoming, hasGuarded = Disclosure.EffectiveFamiliarity(0, traits)
    if hasForthcoming and not hasGuarded then return 25 end
    if hasGuarded and not hasForthcoming then return -15 end
    return 0
end

return Disclosure
