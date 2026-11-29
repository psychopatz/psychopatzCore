-- Hand-maintained PsychopatzCore ConvoEngine foundation registry.
-- Spoken dialogue pools live in ConvoBlocks/social/*.convo (loaded by ConvoDSL).
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
local Registry = PsychopatzCore.ConvoEngine.Registry or {}
PsychopatzCore.ConvoEngine.Registry = Registry
Registry.OWNER = "PsychopatzCore"
Registry.REGISTRY_NAMESPACE = "PsychopatzCore.ConvoEngine.Registry"
Registry.REGISTRY_MODULE = "PsychopatzCore/ConvoEngine/FoundationRegistry"
Registry.SCHEMA = "pnc.conversation.model.v1"
Registry.VERSION = 1
Registry.CONTENT_FINGERPRINT = "0c0dd14df241eb4b742a95ede0729f2131a3ac66d66cb1497ea50aff9d9e9e39"
Registry.WHOLE_MODEL_FINGERPRINT = "bb22b990a614888d5403a3113377d52bba82953f9222d69bfc491df6a6db09c2"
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
local function appendContent(loaded)
    if type(loaded) ~= "table" then return end
    for key, value in pairs(loaded) do Registry.PHRASE_FAMILIES[key] = value end
end
local function appendContentChoices(loaded)
    if type(loaded) ~= "table" then return end
    for key, value in pairs(loaded) do Registry.PLAYER_CHOICES[key] = value end
end
local function appendPatterns(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do Registry.PATTERNS[#Registry.PATTERNS + 1] = value end
end
local function appendResponses(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do Registry.RESPONSE_POOLS[#Registry.RESPONSE_POOLS + 1] = value end
end
local function appendFlows(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do Registry.FLOWS[#Registry.FLOWS + 1] = value end
end
local function appendPacks(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do Registry.PACKS[#Registry.PACKS + 1] = value end
end
local function appendConvoPlans(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do
        if type(value) == "table" and value.id then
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
end
local function appendUI(loaded)
    if type(loaded) ~= "table" then return end
    for _, value in ipairs(loaded) do Registry.UI[#Registry.UI + 1] = value end
end
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/Common/GreetingWhatsUp")
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/Common/Identity")
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/Common/IdentityFacets")
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/Common/WeatherNeeds")
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/Common/WellbeingActivity")
appendPatterns(require "PsychopatzCore/ConvoEngine/Patterns/GroundedPersonal")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Beat/Social/Conflict")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Beat/Social/FirstContact")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Beat/Social/Repair")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Behavior/Social/Acknowledgement")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Behavior/Social/Conflict")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Behavior/Social/Context")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Behavior/Social/Repair")
appendConvoPlans(require "PsychopatzCore/ConvoEngine/Behavior/Social/WorldEvents")
appendUI(require "PsychopatzCore/ConvoEngine/UI/Dialogue/CoreCheckIn")
appendUI(require "PsychopatzCore/ConvoEngine/UI/Dialogue/CoreIdentity")
Registry.DIRECTOR_INDEX = require "PsychopatzCore/ConvoEngine/Index/Director"
for key, family in pairs(Registry.PHRASE_FAMILIES) do
    if type(family) == "table" and family.id then Registry.PHRASE_FAMILIES[key] = family end
end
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
function Registry.EnsurePlansLoaded()
    local dsl = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoDSL or nil
    if type(dsl) ~= "table" then
        local okDsl, loaded = pcall(require, "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        if okDsl and type(loaded) == "table" then dsl = loaded end
    end
    if type(dsl) == "table" and type(dsl.EnsureActiveLanguage) == "function" then
        local loader = dsl.Loader
        if not (type(loader) == "table" and loader._inStep == true) then
            dsl.EnsureActiveLanguage()
        end
    end
    local PlanCompiler = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoDSLPlanCompiler or nil
    if type(PlanCompiler) ~= "table" then
        local okPc, loaded = pcall(require, "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_PlanCompiler")
        if okPc and type(loaded) == "table" then PlanCompiler = loaded end
    end
    if type(PlanCompiler) == "table" and type(PlanCompiler.SyncRegistry) == "function" then
        PlanCompiler.SyncRegistry(Registry, "PsychopatzCore")
    end
end
function Registry.ConvoPlan(planID)
    local key = tostring(planID or "")
    local found = Registry.CONVO_PLANS[key]
    if found == nil then
        Registry.EnsurePlansLoaded()
        found = Registry.CONVO_PLANS[key]
    end
    return found
end
function Registry.ConvoOutcome(templateID)
    local key = tostring(templateID or "")
    local found = Registry.CONVO_REPLY_INDEX[key]
    if found == nil then
        Registry.EnsurePlansLoaded()
        found = Registry.CONVO_REPLY_INDEX[key]
    end
    return found
end
return Registry
