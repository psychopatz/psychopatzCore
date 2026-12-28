-- Declarative registry for portable social acts (insult, threat, apology,
-- compliment, thank, gift, complaint, self-reflection) and adopter consequence
-- hooks. Adding a new social act = 1 RegisterAct entry + 1 Dialogue pool.
-- Adding a new mod consequence = 1 RegisterConsequenceHook listener.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Registry = PsychopatzCore.ConvoEngine.SocialActRegistry or {}
PsychopatzCore.ConvoEngine.SocialActRegistry = Registry

local Util = require "PsychopatzCore/Collections/PC_Util"

Registry.ACTS = Registry.ACTS or {}
Registry.HOOKS = Registry.HOOKS or {}
Registry._hookOrder = Registry._hookOrder or {}

local function normalizeID(id)
    id = tostring(id or "")
    id = string.gsub(id, "^%s+", "")
    id = string.gsub(id, "%s+$", "")
    return string.upper(id)
end

local function compareHook(a, b)
    local oa = tonumber(a.order) or 50
    local ob = tonumber(b.order) or 50
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

function Registry.RegisterAct(actID, spec)
    local id = normalizeID(actID)
    if id == "" or type(spec) ~= "table" then return false, "invalid_social_act" end
    local entry = {
        id = id,
        poolID = tostring(spec.poolID or ("social.act." .. string.lower(id))),
        memoryType = tostring(spec.memoryType or ("social_" .. string.lower(id))),
        valence = tostring(spec.valence or "neutral"),
        approvalDelta = tonumber(spec.approvalDelta) or 0,
        respectDelta = tonumber(spec.respectDelta) or 0,
        familiarityDelta = tonumber(spec.familiarityDelta) or 0,
        moraleDelta = tonumber(spec.moraleDelta) or 0,
        hostilityDelta = tonumber(spec.hostilityDelta) or 0,
        cooldownHours = math.max(0, tonumber(spec.cooldownHours) or 0.05),
        saturationMax = tonumber(spec.saturationMax) or 40,
        decayPerDay = tonumber(spec.decayPerDay) or 0.15,
        permanent = spec.permanent == true,
        shareable = spec.shareable == true,
        directed = spec.directed ~= false,
        requiredCapability = spec.requiredCapability,
        escalationThreshold = tonumber(spec.escalationThreshold) or 0,
        resetsHostility = spec.resetsHostility == true,
    }
    Registry.ACTS[id] = entry
    return true, entry
end

function Registry.Get(actID)
    return Registry.ACTS[normalizeID(actID)]
end

function Registry.List()
    local out = {}
    local keys = Util.sortedKeys(Registry.ACTS)
    for i = 1, #keys do
        out[#out + 1] = Registry.ACTS[keys[i]]
    end
    return out
end

function Registry.IsRegistered(actID)
    return Registry.Get(actID) ~= nil
end

function Registry.ResolveFromIR(ir)
    if type(ir) ~= "table" then return nil end
    local socialCtx = type(ir.socialContext) == "table" and ir.socialContext or nil
    if socialCtx and socialCtx.selfDirected == true then
        return Registry.Get("SELF_REFLECTION")
    end
    if socialCtx and socialCtx.worldDirected == true then
        return Registry.Get("COMPLAIN")
    end
    local speechAct = ir.speechAct and normalizeID(ir.speechAct) or ""
    if speechAct ~= "" and Registry.ACTS[speechAct] then
        return Registry.ACTS[speechAct]
    end
    local intent = ir.intent and normalizeID(ir.intent) or ""
    if intent ~= "" and Registry.ACTS[intent] then
        return Registry.ACTS[intent]
    end
    if intent == "OFFER" and tostring(ir.action or "") == "GIFT" then
        return Registry.Get("GIFT")
    end
    return nil
end

function Registry.RegisterConsequenceHook(hookID, handler, options)
    hookID = tostring(hookID or "")
    if hookID == "" or type(handler) ~= "function" then
        return false, "invalid_consequence_hook"
    end
    options = type(options) == "table" and options or {}
    local entry = {
        id = hookID,
        order = tonumber(options.order) or 50,
        acts = options.acts,
        handler = handler,
    }
    local isNew = (Registry.HOOKS[hookID] == nil)
    Registry.HOOKS[hookID] = entry
    if isNew then
        Registry._hookOrder[#Registry._hookOrder + 1] = entry
    else
        for i = 1, #Registry._hookOrder do
            if Registry._hookOrder[i].id == hookID then
                Registry._hookOrder[i] = entry
                break
            end
        end
    end
    Util.sort(Registry._hookOrder, compareHook)
    return true, hookID
end

function Registry.UnregisterConsequenceHook(hookID)
    hookID = tostring(hookID or "")
    if not Registry.HOOKS[hookID] then return false end
    Registry.HOOKS[hookID] = nil
    for i = #Registry._hookOrder, 1, -1 do
        if Registry._hookOrder[i].id == hookID then
            table.remove(Registry._hookOrder, i)
            break
        end
    end
    return true
end

function Registry.EmitApplied(event)
    if type(event) ~= "table" then return {} end
    local actID = normalizeID(event.actID)
    local outcomes = {}
    for i = 1, #Registry._hookOrder do
        local hook = Registry._hookOrder[i]
        local allowed = true
        if type(hook.acts) == "table" then
            allowed = hook.acts[actID] == true
        end
        if allowed then
            local ok, res = pcall(hook.handler, event)
            if ok and type(res) == "table" then
                outcomes[#outcomes + 1] = res
            end
        end
    end
    return outcomes
end

local function registerDefaults()
    Registry.RegisterAct("INSULT", {
        poolID = "social.act.insult",
        memoryType = "social_insult",
        valence = "negative",
        approvalDelta = -8,
        respectDelta = -6,
        familiarityDelta = 1,
        moraleDelta = -2,
        hostilityDelta = 1,
        cooldownHours = 0.02,
        saturationMax = 60,
        decayPerDay = 0.12,
        escalationThreshold = 3,
    })
    Registry.RegisterAct("HATE_SPEECH", {
        poolID = "social.act.hate_speech",
        memoryType = "social_hate_speech",
        valence = "negative",
        approvalDelta = -14,
        respectDelta = -10,
        familiarityDelta = 1,
        moraleDelta = -4,
        hostilityDelta = 2,
        cooldownHours = 0.0,
        saturationMax = 100,
        decayPerDay = 0.04,
        permanent = true,
        shareable = true,
        escalationThreshold = 1,
    })
    Registry.RegisterAct("SWEAR_VENT", {
        poolID = "social.act.swear_vent",
        memoryType = "social_swear_vent",
        valence = "neutral",
        approvalDelta = 0,
        respectDelta = 0,
        familiarityDelta = 0,
        moraleDelta = 0,
        directed = false,
        cooldownHours = 0.2,
        saturationMax = 5,
    })
    Registry.RegisterAct("HOSTILE_REMARK", {
        poolID = "social.act.hostile_remark",
        memoryType = "social_hostile_remark",
        valence = "negative",
        approvalDelta = -6,
        respectDelta = -4,
        familiarityDelta = 1,
        moraleDelta = -1,
        hostilityDelta = 1,
        cooldownHours = 0.02,
        saturationMax = 50,
        decayPerDay = 0.14,
        escalationThreshold = 3,
    })
    Registry.RegisterAct("THREATEN", {
        poolID = "social.act.threaten",
        memoryType = "social_threat",
        valence = "negative",
        approvalDelta = -18,
        respectDelta = -10,
        familiarityDelta = 2,
        moraleDelta = -5,
        hostilityDelta = 2,
        cooldownHours = 0.0,
        saturationMax = 100,
        decayPerDay = 0.06,
        permanent = true,
        shareable = true,
        escalationThreshold = 2,
    })
    Registry.RegisterAct("APOLOGIZE", {
        poolID = "social.act.apologize",
        memoryType = "social_apology",
        valence = "positive",
        approvalDelta = 5,
        respectDelta = 2,
        familiarityDelta = 1,
        moraleDelta = 1,
        hostilityDelta = -1,
        cooldownHours = 0.15,
        saturationMax = 15,
        decayPerDay = 0.25,
        resetsHostility = true,
    })
    Registry.RegisterAct("COMPLIMENT", {
        poolID = "social.act.compliment",
        memoryType = "social_compliment",
        valence = "positive",
        approvalDelta = 4,
        respectDelta = 2,
        familiarityDelta = 1,
        moraleDelta = 2,
        cooldownHours = 0.25,
        saturationMax = 20,
        decayPerDay = 0.20,
    })
    Registry.RegisterAct("THANK", {
        poolID = "social.act.thank",
        memoryType = "social_thanks",
        valence = "positive",
        approvalDelta = 2,
        respectDelta = 1,
        familiarityDelta = 0.5,
        moraleDelta = 1,
        cooldownHours = 0.15,
        saturationMax = 10,
        decayPerDay = 0.25,
    })
    Registry.RegisterAct("GIFT", {
        poolID = "social.act.gift",
        memoryType = "social_gift",
        valence = "positive",
        approvalDelta = 8,
        respectDelta = 4,
        familiarityDelta = 3,
        moraleDelta = 4,
        cooldownHours = 0.05,
        saturationMax = 40,
        decayPerDay = 0.08,
        shareable = true,
        requiredCapability = "physicalGift",
    })
    Registry.RegisterAct("COMPLAIN", {
        poolID = "social.act.complain",
        memoryType = "social_complaint",
        valence = "neutral",
        approvalDelta = 0,
        respectDelta = 0,
        familiarityDelta = 0.5,
        moraleDelta = 0,
        directed = false,
        cooldownHours = 0.2,
        saturationMax = 5,
    })
    Registry.RegisterAct("SELF_REFLECTION", {
        poolID = "social.act.self_reflection",
        memoryType = "social_self_reflection",
        valence = "neutral",
        approvalDelta = 0,
        respectDelta = 0,
        familiarityDelta = 0.5,
        moraleDelta = 0,
        directed = false,
        cooldownHours = 0.2,
        saturationMax = 5,
    })
    Registry.RegisterAct("FLIRT", {
        poolID = "social.act.flirt",
        memoryType = "social_flirt",
        valence = "positive",
        approvalDelta = 3,
        respectDelta = 0,
        familiarityDelta = 2,
        moraleDelta = 2,
        cooldownHours = 0.2,
        saturationMax = 25,
        decayPerDay = 0.20,
    })
    Registry.RegisterAct("COMFORT", {
        poolID = "social.act.comfort",
        memoryType = "social_comfort",
        valence = "positive",
        approvalDelta = 5,
        respectDelta = 2,
        familiarityDelta = 2,
        moraleDelta = 4,
        cooldownHours = 0.2,
        saturationMax = 30,
        decayPerDay = 0.15,
    })
    Registry.RegisterAct("JOKE", {
        poolID = "social.act.joke",
        memoryType = "social_joke",
        valence = "positive",
        approvalDelta = 2,
        respectDelta = 0,
        familiarityDelta = 1.5,
        moraleDelta = 3,
        cooldownHours = 0.15,
        saturationMax = 20,
        decayPerDay = 0.25,
    })
    Registry.RegisterAct("BRAG", {
        poolID = "social.act.brag",
        memoryType = "social_brag",
        valence = "neutral",
        approvalDelta = 0,
        respectDelta = 1,
        familiarityDelta = 1,
        moraleDelta = 0,
        cooldownHours = 0.25,
        saturationMax = 10,
        decayPerDay = 0.25,
    })
    Registry.RegisterAct("MOCK", {
        poolID = "social.act.mock",
        memoryType = "social_mock",
        valence = "negative",
        approvalDelta = -5,
        respectDelta = -4,
        familiarityDelta = 1,
        moraleDelta = -2,
        hostilityDelta = 1,
        cooldownHours = 0.03,
        saturationMax = 45,
        decayPerDay = 0.15,
        escalationThreshold = 3,
    })
    Registry.RegisterAct("GREET", {
        poolID = "actor.opening.lead",
        memoryType = "social_greet",
        valence = "positive",
        approvalDelta = 0,
        respectDelta = 0,
        familiarityDelta = 1,
        moraleDelta = 0,
        cooldownHours = 0.05,
        saturationMax = 10,
        decayPerDay = 0.25,
    })

    Registry.RegisterAct("CONFESS", {
        poolID = "social.act.confess",
        memoryType = "social_confess",
        valence = "neutral",
        approvalDelta = 1,
        respectDelta = 2,
        familiarityDelta = 2,
        moraleDelta = 0,
        cooldownHours = 0.3,
        saturationMax = 15,
        decayPerDay = 0.15,
    })

    Registry.RegisterAct("EXPRESS_LOVE", {
        poolID = "social.act.express_love",
        memoryType = "affection_love",
        valence = "positive",
        approvalDelta = 4,
        respectDelta = 1,
        familiarityDelta = 2,
        moraleDelta = 3,
        cooldownHours = 0.25,
        saturationMax = 25,
        decayPerDay = 0.12,
    })

    Registry.RegisterAct("MISS_YOU", {
        poolID = "social.act.miss_you",
        memoryType = "affection_reunion",
        valence = "positive",
        approvalDelta = 3,
        respectDelta = 1,
        familiarityDelta = 2,
        moraleDelta = 2,
        cooldownHours = 0.25,
        saturationMax = 20,
        decayPerDay = 0.14,
    })
end

registerDefaults()

return Registry
