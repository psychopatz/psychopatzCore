-- ConvoEngine: hand-written
-- Core-owned generated semantic foundation.
--
-- This module is deliberately provider-neutral.  Project Hoomans and
-- Dynamic Trading may register additional packs, but neither adopter is
-- required for generic identity, conversation patterns, or static choices.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByOrderThenId(left, right)
    local leftOrder = tonumber(left.order) or 100
    local rightOrder = tonumber(right.order) or 100
    if leftOrder ~= rightOrder then return leftOrder < rightOrder end
    return tostring(left.id) < tostring(right.id)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local ConvoEngine = PsychopatzCore.ConvoEngine
local Foundation = ConvoEngine.Foundation or {}
ConvoEngine.Foundation = Foundation

local Registry = require
    "PsychopatzCore/ConvoEngine/FoundationRegistry"
local SemanticRegistry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"

Foundation.VERSION = 1
Foundation.Registry = Registry
Foundation.PACK_ID = "pack.core.interaction_foundation"

local function clone(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 8 then return nil end
    local output = {}
    for key, item in pairs(value) do
        output[key] = clone(item, depth + 1)
    end
    return output
end

local function nonEmpty(value)
    return value ~= nil and tostring(value) ~= ""
end

function Foundation.Register()
    local registered = 0
    local skipped = 0
    for _, pattern in ipairs(Registry.PATTERNS or {}) do
        if type(pattern) == "table" and type(pattern.id) == "string" then
            if SemanticRegistry.Patterns[pattern.id] == nil then
                local definition = clone(pattern)
                definition.owner = Foundation.PACK_ID
                local ok, reason = SemanticRegistry.RegisterPattern(definition)
                if not ok then return false, reason or pattern.id end
                registered = registered + 1
            else
                skipped = skipped + 1
            end
        end
    end
    Foundation.Registered = true
    Foundation.RegisteredCount = registered
    Foundation.SkippedCount = skipped
    return true
end

local function resolveActorID(context)
    if type(context) ~= "table" then return nil end
    local id = context.npcID or context.actorID
        or (type(context.entry) == "table" and (context.entry.id or context.entry.npcID))
        or (type(context.npc) == "table" and (context.npc.id or context.npc.npcID))
    id = tostring(id or "")
    return id ~= "" and id or nil
end

local function coreKnowledgeFor(context)
    local id = resolveActorID(context)
    if not id then return nil end
    local kc = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if kc and type(kc.Get) == "function" then
        local snap = kc.Get(id)
        if type(snap) == "table" then return snap end
    end
    return nil
end

local function isNonPlaceholder(value)
    if not nonEmpty(value) then return false end
    local lower = string.lower(tostring(value))
    return lower ~= "stranger" and lower ~= "unknown" and lower ~= "unknown survivor"
end

local function identityKnowledge(context)
    context = type(context) == "table" and context or {}
    if type(context.identityKnowledge) == "table" then return context.identityKnowledge end
    if type(context.knowledge) == "table" then return context.knowledge end
    if type(context.npcKnowledge) == "table" then return context.npcKnowledge end
    if type(context.identityState) == "table" then return context.identityState end
    local coreSnap = coreKnowledgeFor(context)
    if type(coreSnap) == "table" then return coreSnap end
    return context
end

local function hasDescriptorFact(knowledge, descriptorID)
    if type(knowledge) ~= "table" or not nonEmpty(descriptorID) then return false end
    descriptorID = tostring(descriptorID)
    local facts = knowledge.facts or knowledge.descriptors
    if type(facts) == "table" and facts[descriptorID] ~= nil then
        return true
    end
    for _, category in ipairs(knowledge.categories or {}) do
        if type(category) == "table" then
            for _, list in ipairs({ category.descriptors, category.facts, category.entries }) do
                if type(list) == "table" then
                    for _, entry in ipairs(list) do
                        if type(entry) == "table"
                            and tostring(entry.descriptorID or entry.id or "") == descriptorID
                            and (entry.status ~= nil or entry.value ~= nil)
                        then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

local function isOwnedCompanionContext(context)
    if type(context) ~= "table" then return false end
    local actor = type(context.actorConversationContext) == "table"
        and context.actorConversationContext or nil
    local roles = actor and type(actor.roles) == "table" and actor.roles or nil
    if roles and roles.companion == true and roles.owned == true
        and roles.authorityEligible == true
    then
        return true
    end
    return false
end

local function checkFacetInTable(knowledge, facet, descriptorID)
    if type(knowledge) ~= "table" then return nil end
    local identity = type(knowledge.identity) == "table" and knowledge.identity or nil
    if facet == "identity" or facet == "name" then
        if knowledge.nameKnown == false then return false end
        if knowledge.nameKnown == true or isNonPlaceholder(knowledge.knownName) then
            return true
        end
        if identity and (isNonPlaceholder(identity.displayName)
            or isNonPlaceholder(identity.firstName)
            or isNonPlaceholder(identity.forename))
        then
            return true
        end
        if hasDescriptorFact(knowledge, "identity.name")
            or hasDescriptorFact(knowledge, "identity.full_name")
            or hasDescriptorFact(knowledge, "identity.forename")
        then
            return true
        end
        return nil
    elseif facet == "nickname" then
        if knowledge.nicknameKnown == false then return false end
        if knowledge.nicknameKnown == true or nonEmpty(knowledge.knownNickname)
            or (identity and nonEmpty(identity.nickname))
        then
            return true
        end
        return hasDescriptorFact(knowledge, "identity.nickname") and true or nil
    elseif facet == "surname" then
        if knowledge.surnameKnown == false then return false end
        if knowledge.surnameKnown == true or nonEmpty(knowledge.knownSurname)
            or (identity and nonEmpty(identity.surname))
        then
            return true
        end
        return hasDescriptorFact(knowledge, "identity.surname") and true or nil
    elseif facet == "faction" or facet == "factionName" then
        if knowledge.factionKnown == false then return false end
        if knowledge.factionKnown == true
            or nonEmpty(knowledge.factionID)
            or nonEmpty(knowledge.factionName)
            or (identity and nonEmpty(identity.factionName))
        then
            return true
        end
        return hasDescriptorFact(knowledge, "identity.faction") and true or nil
    elseif facet == "occupation" or facet == "role" then
        if knowledge.roleKnown == false then return false end
        if knowledge.roleKnown == true
            or nonEmpty(knowledge.knownRoleLabel)
            or nonEmpty(knowledge.knownRoleID)
            or (identity and nonEmpty(identity.occupation))
        then
            return true
        end
        return (hasDescriptorFact(knowledge, "identity.occupation")
            or hasDescriptorFact(knowledge, descriptorID)) and true or nil
    end
    if nonEmpty(descriptorID) and hasDescriptorFact(knowledge, descriptorID) then
        return true
    end
    return nil
end

function Foundation.ResolveKnowledge(context)
    return identityKnowledge(context)
end

function Foundation.IsNameKnown(context)
    context = type(context) == "table" and context or {}
    if context.identityState == "known"
        or context.identityKnown == true
        or context.identityNameKnown == true
        or context.knowsName == true
        or isOwnedCompanionContext(context)
    then
        return true
    end
    local sources = {
        type(context.identityKnowledge) == "table" and context.identityKnowledge or nil,
        type(context.knowledge) == "table" and context.knowledge or nil,
        type(context.npcKnowledge) == "table" and context.npcKnowledge or nil,
        coreKnowledgeFor(context),
        context,
    }
    for i = 1, 5 do
        local res = checkFacetInTable(sources[i], "identity")
        if res ~= nil then return res end
    end
    return false
end

function Foundation.IsFacetKnown(context, facet, descriptorID)
    facet = tostring(facet or "")
    if facet == "identity" or facet == "name" then
        return Foundation.IsNameKnown(context)
    end
    context = type(context) == "table" and context or {}
    local sources = {
        type(context.identityKnowledge) == "table" and context.identityKnowledge or nil,
        type(context.knowledge) == "table" and context.knowledge or nil,
        type(context.npcKnowledge) == "table" and context.npcKnowledge or nil,
        coreKnowledgeFor(context),
        context,
    }
    for i = 1, 5 do
        local res = checkFacetInTable(sources[i], facet, descriptorID)
        if res ~= nil then return res end
    end
    return false
end

local function available(definition, context)
    local subject = tostring(definition.subject or "")
    if subject == "IDENTITY" then
        return not Foundation.IsFacetKnown(context, "identity")
    elseif subject == "IDENTITY_NICKNAME" then
        return not Foundation.IsFacetKnown(context, "nickname")
    elseif subject == "IDENTITY_SURNAME" then
        return not Foundation.IsFacetKnown(context, "surname")
    elseif subject == "IDENTITY_FACTION" then
        return not Foundation.IsFacetKnown(context, "faction")
    elseif subject == "IDENTITY_OCCUPATION" then
        return not Foundation.IsFacetKnown(context, "occupation")
    end
    return true
end

function Foundation.GetStaticSuggestions(context)
    local output = {}
    for _, definition in ipairs(Registry.UI or {}) do
        if type(definition) == "table" and available(definition, context) then
            output[#output + 1] = clone(definition)
        end
    end
    PC_Util.sort(output, compareByOrderThenId)
    return output
end

local function stableIndex(seed, count)
    count = tonumber(count) or 0
    if count <= 0 then return nil end
    seed = tostring(seed or "")
    if seed == "" then return 1 end
    local total = 0
    for index = 1, #seed do
        total = total + (string.byte(seed, index) or 0)
    end
    return (total % count) + 1
end

local function selectedVariant(variants, options)
    if type(variants) ~= "table" or #variants == 0 then return nil end
    options = type(options) == "table" and options or {}
    local index = tonumber(options.index)
    if index == nil then
        index = stableIndex(options.seed, #variants)
    end
    index = math.floor(index or 1)
    if index < 1 then index = 1 end
    return variants[((index - 1) % #variants) + 1]
end

local function selectDialogueVariant(poolID, style, options)
    local dlg = ConvoEngine.Dialogue
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local text, vid = dlg.Select(poolID, type(options) == "table" and options or {}, nil, type(options) == "table" and options.seed or nil)
        if type(text) == "string" and text ~= "" then
            return { id = vid or style or "default", templateID = poolID, fallback = text }
        end
    end
    local catalog = ConvoEngine.ResponseCatalog
    if type(catalog) ~= "table" then return nil end
    local pool = (type(catalog.GetRaw) == "function" and catalog.GetRaw(poolID))
        or (type(catalog.POOLS) == "table" and catalog.POOLS[poolID])
        or nil
    if type(pool) ~= "table" or type(pool.variants) ~= "table" or #pool.variants == 0 then
        return nil
    end
    if style and style ~= "" then
        local wanted = tostring(style)
        for _, v in ipairs(pool.variants) do
            if type(v) == "table" and tostring(v.id or "") == wanted then
                return clone(v)
            end
        end
    end
    return clone(selectedVariant(pool.variants, options))
end

function Foundation.GetResponse(poolID, options)
    poolID = tostring(poolID or "")
    local dlgVariant = selectDialogueVariant(poolID, nil, options)
    if dlgVariant then return dlgVariant end
    for _, pool in ipairs(Registry.RESPONSE_POOLS or {}) do
        if type(pool) == "table" and tostring(pool.id or "") == poolID then
            return clone(selectedVariant(pool.variants, options))
        end
    end
    return nil
end

local function resolvePlanAndOutcome(templateID, options)
    local registry = Registry
    local outcomeName = type(options) == "table" and options.outcome or nil
    local plan = registry.ConvoPlan(templateID)
    if type(plan) == "table" then
        return plan, outcomeName
    end
    if type(registry.ConvoOutcome) == "function" then
        local ref = registry.ConvoOutcome(templateID)
        if type(ref) == "table" and type(ref.plan) == "table" then
            return ref.plan, outcomeName or ref.outcome
        end
    end
    local baseID, suffix = string.match(tostring(templateID or ""), "^(.+)%.([^%.]+)$")
    if baseID and suffix then
        plan = registry.ConvoPlan(baseID)
        local family = type(plan) == "table" and plan.exchangeFamily or nil
        if type(family) == "table" and type(family.replies) == "table"
            and type(family.replies[suffix]) == "table"
        then
            return plan, outcomeName or suffix
        end
    end
    return nil, nil
end

local function selectPlanPhrase(templateID, style, options)
    if type(Registry.ConvoPlan) ~= "function" then return nil end
    local plan, outcomeName = resolvePlanAndOutcome(templateID, options)
    if type(plan) ~= "table" then return nil end
    local family = type(plan.exchangeFamily) == "table" and plan.exchangeFamily or nil
    local entry = nil
    if outcomeName ~= nil and outcomeName ~= "" then
        local branch = type(family) == "table" and type(family.replies) == "table"
            and family.replies[tostring(outcomeName)] or nil
        if type(branch) ~= "table" then return nil end
        if type(branch.say) == "table" and type(branch.say.realizations) == "table" then
            local key = tostring((type(options) == "table" and options.realizationKey) or "1")
            entry = branch.say.realizations[key] or branch.say.realizations["1"]
        elseif type(branch.variants) == "table" then
            entry = { variants = branch.variants }
        end
    else
        local say = (family and family.initiatingSay) or (type(plan.payload) == "table" and plan.payload.say) or nil
        if type(say) ~= "table" or type(say.realizations) ~= "table" then return nil end
        local key = tostring((type(options) == "table" and options.realizationKey) or "1")
        entry = say.realizations[key] or say.realizations["1"]
    end
    if type(entry) ~= "table" or type(entry.variants) ~= "table" then return nil end

    local wanted = tostring(style or "neutral")
    local chosen, neutralVar = nil, nil
    for _, v in ipairs(entry.variants) do
        if type(v) == "table" then
            if tostring(v.id or "") == wanted then chosen = v break end
            if neutralVar == nil and tostring(v.id or "") == "neutral" then neutralVar = v end
        end
    end
    chosen = chosen or neutralVar or entry.variants[1]
    if type(chosen) ~= "table" then return nil end

    local count = tonumber(chosen.variantCount) or 0
    local translations = type(chosen.translations) == "table" and chosen.translations or {}
    local enList = type(translations.EN) == "table" and translations.EN or nil
    local tlList = type(translations.TL) == "table" and translations.TL or nil
    if count <= 0 then
        count = (enList and #enList > 0 and #enList) or (tlList and #tlList > 0 and #tlList) or 0
    end
    local idx = 1
    if count > 0 then
        local explicit = type(options) == "table" and tonumber(options.index) or nil
        idx = explicit or stableIndex(type(options) == "table" and options.seed or "", count) or 1
        idx = ((math.floor(idx) - 1) % count) + 1
    end
    local resolvedKey = chosen.templateID or templateID
    local lookupKey = count > 1 and type(resolvedKey) == "string" and resolvedKey ~= ""
        and (resolvedKey .. "." .. tostring(idx))
        or resolvedKey
    local enText = enList and enList[idx] or chosen.fallback
    local tlText = tlList and (tlList[idx] or tlList[1]) or nil
    local core = PsychopatzCore
    local tr = type(core) == "table" and core.Translation or nil
    if type(tr) == "table" and type(tr.GetKey) == "function" and type(lookupKey) == "string" and lookupKey ~= "" then
        local ok, val = pcall(tr.GetKey, lookupKey, enText)
        if ok and type(val) == "string" and val ~= "" and val ~= lookupKey then
            enText = val
        end
    end
    return {
        id = chosen.id,
        templateID = resolvedKey,
        style = tostring(chosen.id or wanted),
        familyID = plan.id,
        outcome = outcomeName,
        fallback = enText,
        translations = (enList or tlList) and { EN = enText, TL = tlText } or nil,
    }
end

function Foundation.GetPhrase(templateID, style, options)
    local id = tostring(templateID or "")
    local dlgVariant = selectDialogueVariant(id, style, options)
    if dlgVariant then
        return {
            id = dlgVariant.id,
            templateID = dlgVariant.templateID or id,
            style = tostring(dlgVariant.id or style or "neutral"),
            familyID = id,
            fallback = dlgVariant.fallback,
        }
    end
    local family, phrases, selectedStyle = Registry.FamilyFor(
        id,
        style
    )
    if type(phrases) ~= "table" then
        return selectPlanPhrase(tostring(templateID or ""), style, options)
    end
    local phrase = selectedVariant(phrases, options)
    if type(phrase) ~= "table" then
        return selectPlanPhrase(tostring(templateID or ""), style, options)
    end
    local output = clone(phrase)
    output.templateID = output.templateID or templateID
    output.style = selectedStyle
    output.familyID = family and family.id
    return output
end

function Foundation.IsAvailable()
    return Foundation.Registered == true
        and type(Registry) == "table"
end

local function affordanceModule()
    return ConvoEngine.Affordance or require "PsychopatzCore/ConvoEngine/Affordance"
end

function Foundation.GetAffordances(consumer, context, options)
    return affordanceModule().Collect(consumer, context, options)
end

function Foundation.SelectNpcAffordance(context, options)
    return affordanceModule().SelectNpcAffordance(context, options)
end

function Foundation.SelectReplyOutcome(familyOrID, context, options)
    return affordanceModule().SelectReply(familyOrID, context, options)
end

function Foundation.ResolveAfter(familyOrID, outcomeName, context, options)
    return affordanceModule().ResolveAfter(familyOrID, outcomeName, context, options)
end

Foundation.Register()

return Foundation
