-- Core pure approval/respect relationship graph math and requirement registry.
-- Attitudes are derived labels; they are never persisted as emotion scores.
-- Domain mods (e.g. ProjectHoomans, DynamicTrading) register their own action
-- requirements and optional personality policies here so every conversation
-- overlay and inspector shares one single source of truth.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareActionsInspectFirst(left, right)
    local leftInspect = left.id == "inspect"
    local rightInspect = right.id == "inspect"
    if leftInspect ~= rightInspect then return leftInspect end
    return tostring(left.label or "") < tostring(right.label or "")
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RelationshipGraph = PsychopatzCore.RelationshipGraph or {}

local Graph = PsychopatzCore.RelationshipGraph

Graph.MINIMUM = -100
Graph.MAXIMUM = 100
Graph.NEUTRAL_BAND = 10
Graph.Requirements = Graph.Requirements or {}

local personalityResolver = nil

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        value = tonumber(fallback) or 0
    end
    return value
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, finite(value, 0)))
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local output = {}
    for key, item in pairs(value) do
        output[key] = copy(item)
    end
    return output
end

local function safeID(value)
    return type(value) == "string"
        and value ~= ""
        and #value <= 96
        and string.match(value, "^[%w_%-]+$") ~= nil
end

function Graph.SetPersonalityResolver(fn)
    if fn == nil or type(fn) == "function" then
        personalityResolver = fn
        return true
    end
    return false, "invalid_personality_resolver"
end

function Graph.ResolveNPCPersonality(record)
    if type(personalityResolver) == "function" then
        return personalityResolver(record)
    end
    if type(record) ~= "table" then return {} end
    if type(record.personality) == "table" then return record.personality end
    if type(record.socialProfile) == "table" then
        if type(record.socialProfile.personality) == "table" then
            return record.socialProfile.personality
        end
        return record.socialProfile
    end
    if type(record.social) == "table"
        and type(record.social.personality) == "table"
    then
        return record.social.personality
    end
    return {}
end

function Graph.Clamp(value)
    return clamp(value, Graph.MINIMUM, Graph.MAXIMUM)
end

function Graph.ClassifyAxis(value, neutralBand)
    value = Graph.Clamp(value)
    neutralBand = clamp(neutralBand, 0, 50)
    if neutralBand == 0 then
        neutralBand = Graph.NEUTRAL_BAND
    end
    if value >= neutralBand then return 1 end
    if value <= -neutralBand then return -1 end
    return 0
end

function Graph.ResolveAttitude(approval, respect, neutralBand)
    local approvalAxis = Graph.ClassifyAxis(approval, neutralBand)
    local respectAxis = Graph.ClassifyAxis(respect, neutralBand)
    if approvalAxis > 0 and respectAxis > 0 then return "admire" end
    if approvalAxis > 0 and respectAxis < 0 then return "pity" end
    if approvalAxis < 0 and respectAxis > 0 then return "fear" end
    if approvalAxis < 0 and respectAxis < 0 then return "despise" end
    if approvalAxis > 0 then return "sympathetic" end
    if approvalAxis < 0 then return "dislikes" end
    if respectAxis > 0 then return "impressed" end
    if respectAxis < 0 then return "dismissive" end
    return "indifferent"
end

function Graph.NormalizeRequirement(value, fallbackID)
    local source = type(value) == "table" and value or {}
    local id = safeID(source.id) and source.id
        or safeID(fallbackID) and fallbackID or nil
    if not id then return nil end
    local label = type(source.label) == "string"
        and source.label ~= "" and string.sub(source.label, 1, 96)
        or id
    local description = type(source.description) == "string"
        and string.sub(source.description, 1, 256) or ""
    local minimumApproval = source.minimumApproval ~= nil
        and clamp(source.minimumApproval, -100, 100) or nil
    local minimumRespect = source.minimumRespect ~= nil
        and clamp(source.minimumRespect, -100, 100) or nil
    return {
        id = id,
        label = label,
        description = description,
        enabled = source.enabled ~= false,
        approvalWeight = clamp(source.approvalWeight, -2, 2),
        respectWeight = clamp(source.respectWeight, -2, 2),
        threshold = clamp(source.threshold, -200, 200),
        minimumApproval = minimumApproval,
        minimumRespect = minimumRespect,
        deterministic = source.deterministic == true,
    }
end

function Graph.RegisterRequirement(id, value)
    local normalized = Graph.NormalizeRequirement(value, id)
    if not normalized then return false, "invalid_requirement" end
    Graph.Requirements[normalized.id] = normalized
    return true, "registered"
end

function Graph.GetRequirement(id)
    local value = Graph.Requirements[tostring(id or "")]
    return value and copy(value) or nil
end

function Graph.ListRequirements()
    local output = {}
    for _, requirement in pairs(Graph.Requirements) do
        output[#output + 1] = copy(requirement)
    end
    PC_Util.sort(output, compareActionsInspectFirst)
    return output
end

local function normalizeModifiers(values)
    local output = {}
    for index, value in ipairs(type(values) == "table" and values or {}) do
        if type(value) == "table" then
            local amount = finite(value.value, 0)
            output[#output + 1] = {
                id = safeID(value.id) and value.id
                    or "modifier_" .. tostring(index),
                label = type(value.label) == "string"
                    and string.sub(value.label, 1, 128)
                    or "Context modifier",
                value = amount,
                tone = value.tone == "negative"
                    and "negative" or amount < 0
                    and "negative" or "positive",
            }
        end
    end
    return output
end

function Graph.Evaluate(approval, respect, requirement, context)
    approval = Graph.Clamp(approval)
    respect = Graph.Clamp(respect)
    requirement = type(requirement) == "string"
        and Graph.GetRequirement(requirement)
        or Graph.NormalizeRequirement(requirement, requirement and requirement.id)
    requirement = requirement or Graph.GetRequirement("inspect")
    context = type(context) == "table" and context or {}
    local modifiers = normalizeModifiers(context.modifiers)
    local contextBonus = finite(context.bonus, 0)
    for _, modifier in ipairs(modifiers) do
        contextBonus = contextBonus + modifier.value
    end
    local baseScore =
        approval * requirement.approvalWeight
        + respect * requirement.respectWeight
    local finalScore = baseScore + contextBonus
    local meetsMinimums = (requirement.minimumApproval == nil
            or approval >= requirement.minimumApproval)
        and (requirement.minimumRespect == nil
            or respect >= requirement.minimumRespect)
    return {
        approval = approval,
        respect = respect,
        attitude = Graph.ResolveAttitude(approval, respect, context.neutralBand),
        requirement = requirement,
        modifiers = modifiers,
        baseScore = baseScore,
        contextBonus = contextBonus,
        finalScore = finalScore,
        threshold = requirement.threshold,
        margin = finalScore - requirement.threshold,
        meetsMinimums = meetsMinimums,
        insideSuccessRegion = requirement.enabled
            and finalScore >= requirement.threshold
            and meetsMinimums or false,
    }
end

function Graph.RelationshipToNormalized(approval, respect)
    return {
        x = (Graph.Clamp(respect) - Graph.MINIMUM)
            / (Graph.MAXIMUM - Graph.MINIMUM),
        y = (Graph.MAXIMUM - Graph.Clamp(approval))
            / (Graph.MAXIMUM - Graph.MINIMUM),
    }
end

function Graph.RelationshipToScreen(approval, respect, x, y, width, height)
    local point = Graph.RelationshipToNormalized(approval, respect)
    return finite(x, 0) + point.x * math.max(0, finite(width, 0)),
        finite(y, 0) + point.y * math.max(0, finite(height, 0))
end

function Graph.BoundaryApprovalAtRespect(respect, requirement, contextBonus)
    requirement = type(requirement) == "string"
        and Graph.GetRequirement(requirement)
        or Graph.NormalizeRequirement(requirement, requirement and requirement.id)
    if not requirement
        or requirement.enabled == false
        or math.abs(requirement.approvalWeight) < 0.0001
    then
        return nil
    end
    respect = Graph.Clamp(respect)
    if requirement.minimumRespect ~= nil
        and respect < requirement.minimumRespect
    then
        return nil
    end
    local boundary = (
        requirement.threshold
        - finite(contextBonus, 0)
        - requirement.respectWeight * respect
    ) / requirement.approvalWeight
    if requirement.minimumApproval ~= nil then
        boundary = math.max(boundary, requirement.minimumApproval)
    end
    return boundary
end

-- Neutral Core-only baseline requirement; domain mods register action checks.
if not Graph.GetRequirement("inspect") then
    Graph.RegisterRequirement("inspect", {
        id = "inspect",
        label = "Relationship only",
        description = "Shows the current directed relationship.",
        enabled = false,
    })
end

return Graph
