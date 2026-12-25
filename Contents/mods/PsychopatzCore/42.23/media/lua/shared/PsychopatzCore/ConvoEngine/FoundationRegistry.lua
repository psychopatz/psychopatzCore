-- PsychopatzCore ConvoEngine foundation registry.
-- Spoken dialogue pools live in Dialogue/Social/*.lua (self-registering).
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local DirectorIndex = require "PsychopatzCore/ConvoEngine/DirectorIndex"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
local Registry = PsychopatzCore.ConvoEngine.Registry or {}
PsychopatzCore.ConvoEngine.Registry = Registry
Registry.OWNER = "PsychopatzCore"
Registry.REGISTRY_NAMESPACE = "PsychopatzCore.ConvoEngine.Registry"
Registry.REGISTRY_MODULE = "PsychopatzCore/ConvoEngine/FoundationRegistry"
Registry.VERSION = 1
Registry.PHRASE_FAMILIES = {}
Registry.PLAYER_CHOICES = {}
Registry.PATTERNS = {}
Registry.RESPONSE_POOLS = {}
Registry.FLOWS = {}
Registry.BEHAVIORS = {}
Registry.BEATS = {}
Registry.DIRECTOR_INDEX = {}
Registry.PACKS = {}
Registry.CONVO_PLANS = {}
Registry.CONVO_RESPONSE_TEMPLATES = {}
Registry.CONVO_REPLY_INDEX = {}
Registry.UI = {}
Registry.PatternRegistry = PC_Registry.GetOrCreate("ConvoEngine.Patterns", {
    onDuplicate = "replace",
    orderBy = "priority_desc",
    indexes = {
        domain = "domain",
        intent = "emit.intent",
    },
})

local function literalTokens(phrase)
    local tokens = {}
    for word in string.gmatch(tostring(phrase or ""), "%S+") do
        tokens[#tokens + 1] = { kind = "literal", value = word }
    end
    return tokens
end

local _seenMod = {}
function Registry.RegisterPatterns(loaded)
    if type(loaded) ~= "table" then return loaded end
    if _seenMod[loaded] then return loaded end
    _seenMod[loaded] = true
    for _, value in ipairs(loaded) do
        Registry.PATTERNS[#Registry.PATTERNS + 1] = value
        if type(value) == "table" and value.id then
            Registry.PatternRegistry:Register(value.id, value, { owner = value.owner })
        end
    end
    return loaded
end

-- Plug-and-play declarative NLU pattern helper for Core and third-party mods.
function Registry.DefinePatterns(spec)
    if type(spec) ~= "table" then return {} end
    local owner = spec.owner or "PsychopatzCore"
    local domain = spec.domain
    local prefix = spec.idPrefix or ""
    local defaultPriority = spec.priority or 120
    local defaultConfidence = spec.confidence or 0.98
    local defaultEmit = spec.emit
    local defaultMeta = spec.metadata
    local built = {}
    for _, row in ipairs(spec.phrases or {}) do
        local isStr = type(row) == "string"
        local suffix = isStr and row or row[1]
        local phraseOrMatch = isStr and row or (row.match or row[2] or row[1])
        local id = (not isStr and row.id) or (prefix .. tostring(suffix))
        local entry = {
            id = id,
            owner = (not isStr and row.owner) or owner,
            domain = (not isStr and row.domain) or domain,
            priority = (not isStr and row.priority) or defaultPriority,
            confidence = (not isStr and row.confidence) or defaultConfidence,
            emit = (not isStr and row.emit) or defaultEmit,
            match = type(phraseOrMatch) == "table" and phraseOrMatch or literalTokens(phraseOrMatch),
            metadata = (not isStr and row.metadata) or defaultMeta,
        }
        built[#built + 1] = entry
    end
    return Registry.RegisterPatterns(built)
end

PsychopatzCore.ConvoEngine.Patterns = PsychopatzCore.ConvoEngine.Patterns or {}
PsychopatzCore.ConvoEngine.Patterns.Define = Registry.DefinePatterns
PsychopatzCore.ConvoEngine.Patterns.Register = Registry.RegisterPatterns
PsychopatzCore.ConvoEngine.Patterns.Registry = Registry.PatternRegistry
local _seenPlanID = {}
local function appendConvoPlans(loaded)
    if type(loaded) ~= "table" then return loaded end
    if _seenMod[loaded] then return loaded end
    _seenMod[loaded] = true
    for _, value in ipairs(loaded) do
        if type(value) == "table" and value.id and not _seenPlanID[tostring(value.id)] then
            _seenPlanID[tostring(value.id)] = true
            Registry.CONVO_PLANS[tostring(value.id)] = value
            local payload = value.payload
            local metadata = type(payload) == "table" and payload.metadata or nil
            local templateID = type(metadata) == "table" and metadata.responseTemplateID or nil
            if type(templateID) == "string" and templateID ~= "" then
                Registry.CONVO_RESPONSE_TEMPLATES[templateID] = true
            end
            if type(value.exchangeFamily) == "table" or (type(payload) == "table" and payload.say ~= nil) then
                Registry.CONVO_RESPONSE_TEMPLATES[tostring(value.id)] = true
            end
            local replies = type(value.exchangeFamily) == "table" and value.exchangeFamily.replies or nil
            if type(replies) == "table" then
                for outcomeName, _ in pairs(replies) do
                    local outcomeTemplateID = tostring(value.id) .. "." .. tostring(outcomeName)
                    Registry.CONVO_RESPONSE_TEMPLATES[outcomeTemplateID] = true
                    Registry.CONVO_REPLY_INDEX[outcomeTemplateID] = {
                        plan = value,
                        outcome = tostring(outcomeName),
                    }
                end
            end
            local outputs = type(payload) == "table" and payload.outputs or nil
            if type(outputs) == "table" then
                for _, output in pairs(outputs) do
                    local outputTemplate = type(output) == "table" and output.contentTemplateID or nil
                    if type(outputTemplate) == "string" and outputTemplate ~= "" then
                        Registry.CONVO_RESPONSE_TEMPLATES[outputTemplate] = true
                    end
                end
            end
            if value.kind == "behavior" or value.kind == "beat" then
                local view = {}
                if type(payload) == "table" then
                    for pk, pv in pairs(payload) do view[pk] = pv end
                end
                view.id = value.id
                if value.owner ~= nil then view.owner = value.owner end
                if value.domain ~= nil then view.domain = value.domain end
                if value.domainPath ~= nil then view.domainPath = value.domainPath end
                if value.when ~= nil then view.when = value.when end
                if value.kind == "behavior" then
                    if view.version == nil then view.version = 1 end
                    if view.mode == nil then view.mode = "beat" end
                    if view.baseRelevance == nil then view.baseRelevance = 0.5 end
                    Registry.BEHAVIORS[#Registry.BEHAVIORS + 1] = view
                else
                    if view.version == nil then view.version = 1 end
                    if view.baseRelevance == nil then view.baseRelevance = 0.5 end
                    if view.cooldownTurns == nil then view.cooldownTurns = 0 end
                    if view.maxTurns == nil then view.maxTurns = 6 end
                    Registry.BEATS[#Registry.BEATS + 1] = view
                end
            end
        end
    end
    return loaded
end
Registry.RegisterConvoPlans = appendConvoPlans
function Registry.RegisterUI(loaded)
    if type(loaded) ~= "table" then return loaded end
    if _seenMod[loaded] then return loaded end
    _seenMod[loaded] = true
    for _, value in ipairs(loaded) do Registry.UI[#Registry.UI + 1] = value end
    return loaded
end
Registry.DirectorIndex = DirectorIndex
require "PsychopatzCore/ConvoEngine/Index/Director"
Registry.DIRECTOR_INDEX = DirectorIndex.View
function Registry.FamilyFor(templateID, style)
    local family = Registry.PHRASE_FAMILIES[tostring(templateID or "")]
    if type(family) ~= "table" then return nil end
    local selectedStyle = tostring(style or "neutral")
    local phrases = family.styles and family.styles[selectedStyle]
    if type(phrases) ~= "table" then
        selectedStyle = "neutral"
        phrases = family.styles and family.styles[selectedStyle]
    end
    return family, type(phrases) == "table" and phrases or nil, selectedStyle
end
function Registry.PlayerChoice(contentID)
    return Registry.PLAYER_CHOICES[tostring(contentID or "")]
end
function Registry.ConvoPlan(planID)
    return Registry.CONVO_PLANS[tostring(planID or "")]
end
function Registry.ConvoOutcome(templateID)
    return Registry.CONVO_REPLY_INDEX[tostring(templateID or "")]
end
return Registry
