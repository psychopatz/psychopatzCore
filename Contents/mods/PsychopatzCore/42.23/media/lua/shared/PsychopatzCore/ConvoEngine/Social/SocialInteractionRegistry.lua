-- Declarative, self-registering registry for relational social interactions
-- (hug, kiss, forehead kiss, express love, and future modder gestures).
-- Backed by PsychopatzCore/Collections/PC_Registry so future gestures drop in
-- as 1 Register() call + 1 pure-data Lua Dialogue pack.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero hot closures).

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local SocialInteractions = PsychopatzCore.ConvoEngine.SocialInteractionRegistry or {}
PsychopatzCore.ConvoEngine.SocialInteractionRegistry = SocialInteractions

SocialInteractions.VERSION = 1
SocialInteractions.DEFAULT_DESPISE_CUTOFF = -20

-- Register affection-specific condition fields on Dialogue (idempotent).
if Dialogue and type(Dialogue.RegisterConditionField) == "function" then
    Dialogue.RegisterConditionField("cancelReason")
    Dialogue.RegisterConditionField("cadenceStage")
    Dialogue.RegisterConditionField("affectionContext")
    Dialogue.RegisterConditionField("witnessBond")
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function normalizeInteraction(entry, key, owner)
    if type(entry) ~= "table" then return nil, "entry_must_be_table" end
    local copy = PC_Util.shallowCopy(entry)
    copy.id = tostring(copy.id or key)
    copy.owner = tostring(copy.owner or owner or "core")
    copy.category = normLower(copy.category or copy.id)
    if copy.action ~= nil then
        copy.action = string.upper(tostring(copy.action))
    end
    if copy.despiseCutoff == nil then
        copy.despiseCutoff = SocialInteractions.DEFAULT_DESPISE_CUTOFF
    else
        copy.despiseCutoff = tonumber(copy.despiseCutoff) or SocialInteractions.DEFAULT_DESPISE_CUTOFF
    end
    copy.requiresPhysicalContact = copy.requiresPhysicalContact == true
    copy.allowedBonds = type(copy.allowedBonds) == "table" and copy.allowedBonds or {}
    copy.forbidBonds = type(copy.forbidBonds) == "table" and copy.forbidBonds or {}
    copy.pools = type(copy.pools) == "table" and copy.pools or {}
    copy.priority = tonumber(copy.priority) or (type(copy.pill) == "table" and tonumber(copy.pill.priority)) or 50
    return copy
end

local function validateInteraction(entry, key)
    if type(entry.id) ~= "string" or entry.id == "" then
        return false, "missing_id"
    end
    if type(entry.category) ~= "string" or entry.category == "" then
        return false, "missing_category"
    end
    return true
end

SocialInteractions._registry = SocialInteractions._registry or PC_Registry.GetOrCreate("SocialInteractions", {
    orderBy = "priority_desc",
    onDuplicate = "replace",
    normalize = normalizeInteraction,
    validate = validateInteraction,
    indexes = {
        action = "action",
        category = "category",
        choreographyEvent = "choreographyEvent",
    },
})

function SocialInteractions.Register(id, def, opts)
    return SocialInteractions._registry:Register(id, def, opts)
end

function SocialInteractions.Define(pack)
    return SocialInteractions._registry:Define(pack)
end

function SocialInteractions.Extend(id, patch, opts)
    return SocialInteractions._registry:Extend(id, patch, opts)
end

function SocialInteractions.Unregister(id)
    return SocialInteractions._registry:Unregister(id)
end

function SocialInteractions.Get(id)
    return SocialInteractions._registry:Get(id)
end

function SocialInteractions.GetOrFallback(id, fallbackId)
    return SocialInteractions._registry:GetOrFallback(id, fallbackId)
end

function SocialInteractions.Has(id)
    return SocialInteractions._registry:Has(id)
end

function SocialInteractions.List()
    return SocialInteractions._registry:List()
end

function SocialInteractions.Ids()
    return SocialInteractions._registry:Ids()
end

function SocialInteractions.Count()
    return SocialInteractions._registry:Count()
end

function SocialInteractions.GetByAction(action)
    if action == nil or action == "" then return nil end
    local bucket = SocialInteractions._registry:ByIndex("action", string.upper(tostring(action)))
    return bucket and bucket[1] or nil
end

function SocialInteractions.GetByCategory(category)
    if category == nil or category == "" then return {} end
    return SocialInteractions._registry:ByIndex("category", normLower(tostring(category)))
end

function SocialInteractions.GetByChoreographyEvent(eventName)
    if eventName == nil or eventName == "" then return nil end
    local bucket = SocialInteractions._registry:ByIndex("choreographyEvent", tostring(eventName))
    return bucket and bucket[1] or nil
end

local function extractRelInfo(rel, ctx)
    rel = type(rel) == "table" and rel or {}
    ctx = type(ctx) == "table" and ctx or {}
    local bond = type(rel.bond) == "table" and rel.bond or (type(ctx.bond) == "table" and ctx.bond or nil)
    local bondClass = normLower(
        (bond and bond.class) or ctx.bondClass or rel.bondClass or "none"
    )
    if bondClass == "" then bondClass = "none" end
    local bondKind = normLower(
        (bond and bond.kind) or ctx.bondKind or rel.bondKind or ""
    )
    local isEstranged = (bond and bond.estranged == true)
        or (rel.isEstranged == true)
        or (ctx.isEstranged == true)
    local approval = tonumber(rel.approval ~= nil and rel.approval or ctx.approval)
    if approval == nil then approval = 0 end
    local state = normLower(rel.state or ctx.relationshipState or "")
    local distressed = ctx.distressed == true
        or ctx.injured == true
        or ctx.panicked == true
        or ctx.grieving == true
        or normLower(ctx.mood or "") == "sad"
        or normLower(ctx.feeling or "") == "sad"
        or normLower(ctx.feeling or "") == "afraid"
    return bondClass, bondKind, isEstranged, approval, state, distressed
end

function SocialInteractions.IsDespised(rel, def, ctx)
    local bondClass, _, isEstranged, approval, state = extractRelInfo(rel, ctx)
    local cutoff = (type(def) == "table" and tonumber(def.despiseCutoff))
        or SocialInteractions.DEFAULT_DESPISE_CUTOFF
    if isEstranged then
        return true, "estranged"
    end
    if bondClass == "enmity" or state == "enemy" then
        return true, "despised"
    end
    if approval <= cutoff then
        return true, "despised"
    end
    return false, nil
end

-- Single-authority eligibility evaluator consumed by UI pills, NLU dispatch,
-- Client Bridge, Server Authority, and AI Director.
function SocialInteractions.Evaluate(id, rel, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local def = type(id) == "table" and id or SocialInteractions.Get(id)
    if not def then
        return {
            allowed = false,
            reason = "unknown_interaction",
            interaction = nil,
            bondClass = "none",
            bondKind = "",
            approval = 0,
            isDespised = false,
            redirectTo = nil,
        }
    end

    local bondClass, bondKind, isEstranged, approval, state, distressed = extractRelInfo(rel, ctx)
    local result = {
        allowed = false,
        reason = "ok",
        interaction = def,
        bondClass = bondClass,
        bondKind = bondKind,
        approval = approval,
        isDespised = false,
        isEstranged = isEstranged,
        redirectTo = nil,
    }

    -- 1. Physical contact vs. channel capability (e.g. radio blocks hugs/kisses)
    if def.requiresPhysicalContact == true then
        local ch = ctx.channel
        if type(ch) == "string" then
            ch = Channel.Resolve({ mode = ch })
        elseif type(ch) ~= "table" and ctx.medium ~= nil then
            ch = Channel.Resolve({ mode = ctx.medium })
        end
        if type(ch) == "table" and not Channel.HasCapability(ch, "physicalContact") then
            result.reason = "channel_no_physical_contact"
            return result
        end
    end

    -- 2. Despise / enmity / estranged hard gate (unless interaction explicitly allows despised verbal reply)
    local despised, despiseReason = SocialInteractions.IsDespised(rel, def, ctx)
    result.isDespised = despised
    if despised and def.allowWhenDespised ~= true then
        result.reason = despiseReason or "despised"
        return result
    end

    -- 3. Explicit forbidden bonds (e.g. family cannot romantic kiss -> optional redirect to forehead kiss)
    if type(def.forbidBonds) == "table" and (def.forbidBonds[bondClass] == true or (bondKind ~= "" and def.forbidBonds[bondKind] == true)) then
        result.reason = "bond_forbidden"
        if type(def.redirectOnForbidBond) == "table" then
            result.redirectTo = def.redirectOnForbidBond[bondClass] or def.redirectOnForbidBond[bondKind]
        elseif type(def.redirectOnForbidBond) == "string" then
            result.redirectTo = def.redirectOnForbidBond
        end
        return result
    end

    -- 4. Bond-class eligibility rule
    local rule = def.allowedBonds[bondKind] or def.allowedBonds[bondClass]
    if rule == nil then
        rule = def.allowedBonds.none
    end
    if rule == nil or rule == false then
        result.reason = "bond_not_allowed"
        return result
    end
    if type(rule) == "table" then
        local minApp = tonumber(rule.minApproval)
        if distressed and tonumber(rule.distressedMinApproval) ~= nil then
            minApp = tonumber(rule.distressedMinApproval)
        end
        if minApp ~= nil and approval < minApp then
            result.reason = "approval_too_low"
            return result
        end
        if tonumber(rule.maxApproval) ~= nil and approval > tonumber(rule.maxApproval) then
            result.reason = "approval_too_high"
            return result
        end
    end

    result.allowed = true
    result.reason = "ok"

    -- 5. Optional interaction-specific evaluator hook (boundary-isolated)
    if type(def.evaluate) == "function" then
        local ok, custom = PC_Util.safeBoundary("social_interaction_eval:" .. def.id, def.evaluate, rel, ctx, result)
        if ok and type(custom) == "table" then
            return custom
        end
    end

    return result
end

function SocialInteractions.PickVariant(id, ctx)
    local def = type(id) == "table" and id or SocialInteractions.Get(id)
    if not def then return nil end
    if type(def.pickVariant) == "function" then
        local ok, picked = PC_Util.safeBoundary("social_interaction_variant:" .. def.id, def.pickVariant, ctx or {}, def)
        if ok and picked ~= nil then
            return picked
        end
    end
    return def.defaultVariant or def.choreographyEvent or def.id
end

function SocialInteractions.Audit()
    return SocialInteractions._registry:Audit()
end

function SocialInteractions.ResetForTests()
    return SocialInteractions._registry:ResetForTests()
end

return SocialInteractions
