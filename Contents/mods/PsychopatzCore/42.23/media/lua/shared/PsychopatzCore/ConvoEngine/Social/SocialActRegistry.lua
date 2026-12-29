-- Declarative registry for portable social acts (insult, vile_harassment, threat,
-- apology, compliment, thank, gift, complaint, self-reflection) and adopter consequence
-- hooks. Adding a new social act = 1 RegisterAct entry + 1 Dialogue pool.
-- Adding a new mod consequence = 1 RegisterConsequenceHook listener.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Registry = PsychopatzCore.ConvoEngine.SocialActRegistry or {}
PsychopatzCore.ConvoEngine.SocialActRegistry = Registry

local Util = require "PsychopatzCore/Collections/PC_Util"
local registerDefaults = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry_Defaults"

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

local function slotValue(slots, key)
    if type(slots) ~= "table" then return nil end
    local v = slots[key]
    if type(v) == "table" then return v.value end
    return v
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
    local insultKind = string.lower(tostring(slotValue(ir.slots, "insultKind") or ""))
    if insultKind == "hate_speech" then return Registry.Get("HATE_SPEECH") end
    if insultKind == "vile_harassment" then return Registry.Get("VILE_HARASSMENT") end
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

if type(registerDefaults) == "function" then
    registerDefaults(Registry)
end

return Registry
