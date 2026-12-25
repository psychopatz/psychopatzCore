-- ConvoEngine: hand-written
-- Core-owned ConvoEngine exchange-family affordance, slot, reply, and continuation evaluator.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local ConvoEngine = PsychopatzCore.ConvoEngine
local Affordance = ConvoEngine.Affordance or {}
ConvoEngine.Affordance = Affordance
local Internal = Affordance.Internal or {}
Affordance.Internal = Internal

local Predicate = Semantics.Predicate
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPredicate"
local TextBinding = ConvoEngine.TextBinding
    or require "PsychopatzCore/ConvoEngine/TextBinding"
local Offer = ConvoEngine.Offer
    or require "PsychopatzCore/ConvoEngine/Offer"

Affordance.VERSION = 1
Affordance.MAX_AFTER_HOPS = 4
Affordance.MAX_RECOMMEND = Offer.MAX_OFFERS or 8
Affordance.DEFAULT_SLOT_LIMIT = 4

function Internal.SortedKeys(tbl)
    local keys = {}
    if type(tbl) ~= "table" then return keys end
    for k in pairs(tbl) do
        keys[#keys + 1] = tostring(k)
    end
    PC_Util.sort(keys, _sortAsc)
    return keys
end

local sortedKeys = Internal.SortedKeys

local function tableHasEntries(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do
        return true
    end
    return false
end

function Internal.CloneShallow(tbl)
    if type(tbl) ~= "table" then return {} end
    local copy = {}
    for k, v in pairs(tbl) do
        copy[k] = v
    end
    return copy
end

local cloneShallow = Internal.CloneShallow

function Internal.ActiveRegistry(options)
    if type(options) == "table" and type(options.registry) == "table" then
        return options.registry
    end
    if type(ConvoEngine.Foundation) == "table" and type(ConvoEngine.Foundation.Registry) == "table" then
        return ConvoEngine.Foundation.Registry
    end
    return require "PsychopatzCore/ConvoEngine/FoundationRegistry"
end

local activeRegistry = Internal.ActiveRegistry

function Internal.ActiveLanguage(options)
    local lang = type(options) == "table" and options.language or nil
    if type(lang) == "string" and lang ~= "" then
        return string.upper(lang)
    end
    return "EN"
end

function Internal.StableIndex(seed, count)
    if count <= 1 then return 1 end
    local text = tostring(seed or "")
    local acc = 0
    for i = 1, #text do
        acc = (acc * 31 + string.byte(text, i)) % 2147483647
    end
    return (acc % count) + 1
end

function Internal.HasConsumer(consumers, wanted)
    if type(consumers) ~= "table" or #consumers == 0 then
        return wanted == "participant" or wanted == "player" or wanted == "npc"
    end
    wanted = tostring(wanted or "participant")
    for _, entry in ipairs(consumers) do
        if entry == wanted then return true end
        if entry == "participant" and (wanted == "player" or wanted == "npc") then
            return true
        end
    end
    return false
end

local hasConsumer = Internal.HasConsumer

function Internal.EvalPredicate(predicate, context)
    if predicate == nil then return true, "unconstrained" end
    local result = Predicate.Evaluate(predicate, context or {})
    return result.allowed == true, result.reason or result.status
end

function Internal.HasAnyGroup(actual, wanted)
    if type(wanted) ~= "table" or #wanted == 0 then return true end
    if type(actual) ~= "table" or #actual == 0 then return false end
    local lookup = {}
    for _, item in ipairs(actual) do
        lookup[tostring(item)] = true
    end
    for _, item in ipairs(wanted) do
        if lookup[tostring(item)] then return true end
    end
    return false
end

function Internal.FindPlan(familyOrID, options)
    if type(familyOrID) == "table" then
        if type(familyOrID.exchangeFamily) == "table" then
            return familyOrID, familyOrID.exchangeFamily
        end
        return familyOrID, familyOrID
    end
    local registry = activeRegistry(options)
    local plan = registry and type(registry.ConvoPlan) == "function"
        and registry.ConvoPlan(tostring(familyOrID or "")) or nil
    local family = type(plan) == "table" and plan.exchangeFamily or nil
    return plan, family
end

function Internal.ActionContractModule()
    if ConvoEngine.ActionContract then
        return ConvoEngine.ActionContract
    end
    return require "PsychopatzCore/ConvoEngine/ActionContract"
end

function Affordance.SupportsConsumer(planOrFamily, consumer)
    local family = type(planOrFamily) == "table"
        and (planOrFamily.exchangeFamily or planOrFamily)
        or nil
    if type(family) ~= "table" or type(family.affordance) ~= "table" then
        return false
    end
    return hasConsumer(family.affordance.consumers, consumer)
end

local function utilityDimensionValue(context, dim)
    if type(context) ~= "table" then return 0 end
    for _, bagName in ipairs({ "utility", "motivation", "traits", "relationship" }) do
        local bag = context[bagName]
        if type(bag) == "table" and type(bag[dim]) == "number" then
            return bag[dim]
        end
    end
    if type(context.npc) == "table" then
        for _, bagName in ipairs({ "utility", "motivation", "traits" }) do
            local bag = context.npc[bagName]
            if type(bag) == "table" and type(bag[dim]) == "number" then
                return bag[dim]
            end
        end
    end
    return 1
end

function Affordance.Score(planOrFamily, context)
    local family = type(planOrFamily) == "table"
        and (planOrFamily.exchangeFamily or planOrFamily)
        or nil
    local aff = type(family) == "table" and family.affordance or nil
    if type(aff) ~= "table" then return 0 end
    local score = tonumber(aff.priority) or 0
    if type(aff.utility) == "table" then
        for _, dim in ipairs(sortedKeys(aff.utility)) do
            local weight = tonumber(aff.utility[dim]) or 0
            local factor = utilityDimensionValue(context, dim)
            score = score + (weight * factor)
        end
    end
    return score
end

local function bindSlotContext(baseContext, slotName, value)
    local ctx = cloneShallow(baseContext)
    local slotMap = cloneShallow(type(baseContext) == "table" and baseContext.slot or nil)
    slotMap[slotName] = value
    ctx.slot = slotMap
    return ctx
end

function Affordance.ExpandSlots(planOrFamily, context)
    local family = type(planOrFamily) == "table"
        and (planOrFamily.exchangeFamily or planOrFamily)
        or nil
    local slots = type(family) == "table" and family.slots
        or (type(planOrFamily) == "table" and planOrFamily.slots)
        or nil
    if not tableHasEntries(slots) then
        return { { context = context or {}, slotBindings = {} } }
    end

    local expanded = { { context = context or {}, slotBindings = {} } }
    for _, slotName in ipairs(sortedKeys(slots)) do
        local slotDef = type(slots[slotName]) == "table" and slots[slotName] or {}
        local bound = type(context) == "table" and type(context.slot) == "table" and context.slot[slotName] or nil
        if bound ~= nil then
            for _, entry in ipairs(expanded) do
                entry.context = bindSlotContext(entry.context, slotName, bound)
                entry.slotBindings[slotName] = bound
            end
        elseif slotDef.suggest == true or (type(slotDef.suggest) == "string" and slotDef.suggest ~= "") then
            local list = type(context) == "table" and type(context.slots) == "table"
                and (context.slots[slotName] or (type(slotDef.suggest) == "string" and context.slots[slotDef.suggest] or nil))
                or (type(context) == "table" and type(context.candidates) == "table" and context.candidates[slotName])
                or nil
            if type(list) ~= "table" or #list == 0 then
                if slotDef.required == true then return {}, "slot_missing:" .. slotName end
                return {}, "slot_suggest_empty:" .. slotName
            end
            local limit = tonumber(slotDef.limit) or Affordance.DEFAULT_SLOT_LIMIT
            local nextExpanded = {}
            for _, baseEntry in ipairs(expanded) do
                for i = 1, math.min(#list, limit) do
                    local candidate = list[i]
                    local nextBindings = cloneShallow(baseEntry.slotBindings)
                    nextBindings[slotName] = candidate
                    nextExpanded[#nextExpanded + 1] = {
                        context = bindSlotContext(baseEntry.context, slotName, candidate),
                        slotBindings = nextBindings,
                    }
                    if #nextExpanded >= Offer.MAX_OFFERS then break end
                end
                if #nextExpanded >= Offer.MAX_OFFERS then break end
            end
            expanded = nextExpanded
        elseif slotDef.required == true then
            return {}, "slot_missing:" .. slotName
        end
    end
    return expanded
end

function Affordance.SelectNpcAffordance(context, options)
    local opts = cloneShallow(options)
    opts.limit = 1
    local list = Affordance.Collect("npc", context, opts)
    return list[1]
end

local _tb = TextBinding
require "PsychopatzCore/ConvoEngine/Affordance_Realization"
require "PsychopatzCore/ConvoEngine/Affordance_Execution"

return Affordance
