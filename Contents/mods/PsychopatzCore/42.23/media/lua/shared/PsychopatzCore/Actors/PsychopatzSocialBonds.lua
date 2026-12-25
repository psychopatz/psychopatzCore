-- Unified self-registering directed social bond schema, reciprocal kinship
-- resolver, transition validator, bloodline/age-gap guardrails, client summary
-- contract, and extensible DialogueContext builder shared by PsychopatzCore,
-- ProjectHoomans, and DynamicTrading (both standalone and integrated).
--
-- Direction invariant: a bond on directed edge A -> B ALWAYS describes
-- "what B is to A" (e.g., on Son -> Dad, kind = "father"; on Dad -> Son,
-- kind = "son").
--
-- Kahlua2-safe Lua 5.1 (zero `next()`, zero `goto`, zero bitops).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PsychopatzCore = PsychopatzCore or {}

local existingActors = rawget(PsychopatzCore, "Actors")
local SocialBonds = (type(existingActors) == "table" and existingActors.SocialBonds)
    or rawget(PsychopatzCore, "SocialBonds")
    or {}
local Internal = {}
if type(existingActors) == "table" then
    existingActors.SocialBonds = SocialBonds
end
PsychopatzCore.SocialBonds = SocialBonds

SocialBonds.SCHEMA_VERSION = 2
SocialBonds.MAX_META_KEYS = 4

SocialBonds._kinds = SocialBonds._kinds or {}
SocialBonds._kindOrder = SocialBonds._kindOrder or {}
SocialBonds._aliases = SocialBonds._aliases or {}
SocialBonds._classDefaults = SocialBonds._classDefaults or {
    lover = "lover",
    friend = "friend",
    enmity = "rival",
}
SocialBonds._contextContributors = SocialBonds._contextContributors or {}
SocialBonds._contributorOrder = SocialBonds._contributorOrder or {}

-- Dynamically maintained compatibility sets (populated automatically by RegisterKind).
SocialBonds.VALID_CLASSES = SocialBonds.VALID_CLASSES or { none = true }
SocialBonds.VALID_FAMILY_KINDS = SocialBonds.VALID_FAMILY_KINDS or {}
SocialBonds.VALID_LOVER_KINDS = SocialBonds.VALID_LOVER_KINDS or {}
SocialBonds.VALID_FRIEND_KINDS = SocialBonds.VALID_FRIEND_KINDS or {}
SocialBonds.VALID_ENMITY_KINDS = SocialBonds.VALID_ENMITY_KINDS or {}
SocialBonds.CLASS_FOR_KIND = SocialBonds.CLASS_FOR_KIND or {}

local CLASS_ALIASES = {
    romantic = "lover",
    romance = "lover",
    kin = "family",
    relative = "family",
    enemy = "enmity",
    rival = "enmity",
}

local function normStr(value)
    if type(value) ~= "string" then return "" end
    local s = string.lower(value)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "[%s%-]+", "_")
    return s
end

local function boundedString(value, maxLen)
    if type(value) ~= "string" or value == "" then return nil end
    if string.find(value, "%c") then return nil end
    return string.sub(value, 1, maxLen or 96)
end

local function nonNegative(value, fallback)
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return tonumber(fallback) or 0
    end
    return math.max(0, n)
end

local function normalizeMeta(raw)
    if type(raw) ~= "table" then return nil end
    local keys = {}
    for k in pairs(raw) do
        if type(k) == "string" and k ~= "" and not string.find(k, "%c") then
            keys[#keys + 1] = k
        end
    end
    if #keys == 0 then return nil end
    PC_Util.sort(keys)
    local out = {}
    local count = 0
    for i = 1, #keys do
        if count >= SocialBonds.MAX_META_KEYS then break end
        local k = string.sub(keys[i], 1, 32)
        local v = raw[keys[i]]
        local vt = type(v)
        if vt == "string" then
            local clean = boundedString(v, 64)
            if clean ~= nil then
                out[k] = clean
                count = count + 1
            end
        elseif vt == "number" or vt == "boolean" then
            out[k] = v
            count = count + 1
        end
    end
    return count > 0 and out or nil
end

local function appendSortedUnique(list, item)
    for i = 1, #list do
        if list[i] == item then return end
    end
    list[#list + 1] = item
    PC_Util.sort(list)
end

local function normalizeTransitionSet(list)
    local set = {}
    if type(list) ~= "table" then return set end
    for i = 1, #list do
        local k = normStr(list[i])
        if k ~= "" then set[k] = true end
    end
    for k, v in pairs(list) do
        if type(k) == "string" and v == true then
            local nk = normStr(k)
            if nk ~= "" then set[nk] = true end
        end
    end
    return set
end

Internal.CLASS_ALIASES = CLASS_ALIASES
Internal.normStr = normStr
Internal.boundedString = boundedString
Internal.appendSortedUnique = appendSortedUnique
Internal.normalizeTransitionSet = normalizeTransitionSet

do local _m = require "PsychopatzCore/Actors/PsychopatzSocialBonds_Registry"; _m(SocialBonds, Internal) end
local resolveKindKey = Internal.resolveKindKey

---Normalizes a bond spec into canonical schema v2.
---Active bonds ALWAYS populate a canonical non-nil `kind` (e.g. "friend", "lover",
---"father"). When opts.omitEmpty == true, inactive ("none") bonds return nil.
function SocialBonds.Normalize(value, opts)
    local omitEmpty = type(opts) == "table" and opts.omitEmpty == true
    local source = type(value) == "table" and value or {}
    local rawClass = normStr(source.class)
    rawClass = CLASS_ALIASES[rawClass] or rawClass
    local rawKind = resolveKindKey(source.kind)
    local kindDef = rawKind ~= "" and SocialBonds._kinds[rawKind] or nil

    if (rawClass == "" or rawClass == "none") and kindDef then
        rawClass = kindDef.class
    end
    if not SocialBonds.VALID_CLASSES[rawClass] then
        rawClass = "none"
    end

    local kind = nil
    if rawClass ~= "none" then
        if kindDef and kindDef.class == rawClass then
            kind = kindDef.id
        else
            local fallbackKind = SocialBonds._classDefaults[rawClass]
            if fallbackKind and SocialBonds._kinds[fallbackKind] then
                kind = fallbackKind
            else
                -- Class requires an explicit valid kind (e.g. family without kind)
                rawClass = "none"
                kind = nil
            end
        end
    end

    if rawClass == "none" and omitEmpty then
        return nil
    end

    local out = {
        schemaVersion = SocialBonds.SCHEMA_VERSION,
        class = rawClass,
        kind = kind,
        establishedAt = nonNegative(source.establishedAt, 0),
        source = boundedString(source.source, 96),
    }
    local meta = normalizeMeta(source.meta)
    if meta then out.meta = meta end
    return out
end

function SocialBonds.IsActive(bond)
    if type(bond) ~= "table" then return false end
    local cls = normStr(bond.class)
    cls = CLASS_ALIASES[cls] or cls
    return cls ~= "" and cls ~= "none" and SocialBonds.VALID_CLASSES[cls] == true
end

function SocialBonds.EffectiveKind(bond)
    if not SocialBonds.IsActive(bond) then return nil end
    local norm = SocialBonds.Normalize(bond, { omitEmpty = true })
    return norm and norm.kind or nil
end

---Resolves the reciprocal bond kind on edge B -> A given kindAtoB (what B is
---to A) and actorA's gender (true = female, false = male).
function SocialBonds.ResolveReciprocal(kindAtoB, actorAIsFemale)
    local def = SocialBonds.GetKind(kindAtoB)
    if not def or type(def.reciprocal) ~= "table" then return nil end
    return actorAIsFemale == true and def.reciprocal.female or def.reciprocal.male
end

function SocialBonds.MakeBondSpec(kindOrSpec, establishedAt, source, meta)
    if type(kindOrSpec) == "table" then
        local out = SocialBonds.Normalize(kindOrSpec)
        if establishedAt ~= nil then out.establishedAt = nonNegative(establishedAt, out.establishedAt) end
        if source ~= nil then out.source = boundedString(source, 96) or out.source end
        if meta ~= nil then out.meta = normalizeMeta(meta) or out.meta end
        return out
    end
    local def = SocialBonds.GetKind(kindOrSpec)
    if not def then return nil end
    return SocialBonds.Normalize({
        class = def.class,
        kind = def.id,
        establishedAt = establishedAt,
        source = source,
        meta = meta,
    })
end

---Validates whether an existing bond may transition to a target bond using the
---registered kind transition table. Immutable kinds (e.g. family) never change.
function SocialBonds.CanTransition(fromBond, toBond)
    local fromNorm = SocialBonds.Normalize(fromBond)
    local toNorm = SocialBonds.Normalize(toBond)
    if toNorm.class == "none" or not toNorm.kind then
        return false, "invalid_target_bond"
    end
    if fromNorm.class == "none" or not fromNorm.kind then
        return true, "initial_bond"
    end
    local fromDef = SocialBonds._kinds[fromNorm.kind]
    if fromDef and fromDef.immutable == true then
        return false, fromNorm.class == "family" and "family_bond_immutable" or "bond_immutable"
    end
    if fromNorm.class == toNorm.class and fromNorm.kind == toNorm.kind then
        return false, "bond_already_established"
    end
    if fromDef and fromDef.transitionsTo and fromDef.transitionsTo[toNorm.kind] == true then
        return true, fromNorm.class .. "_transition"
    end
    return false, "transition_not_allowed"
end

---Validates realistic age gaps for generated relationships via kind.ageGap.
---kindAtoB describes what B is to A (diff = ageB - ageA).
function SocialBonds.ValidateAgeGap(kindAtoB, ageA, ageB)
    local a = tonumber(ageA)
    local b = tonumber(ageB)
    if not a or not b then return true, "age_unconstrained" end
    local def = SocialBonds.GetKind(kindAtoB)
    local gap = def and def.ageGap or nil
    if not gap then return true, "ok" end
    local diff = b - a
    if gap.maxAbs ~= nil and math.abs(diff) > gap.maxAbs then
        return false, gap.reason
    end
    if gap.min ~= nil and diff < gap.min then
        return false, gap.reason
    end
    if gap.max ~= nil and diff > gap.max then
        return false, gap.reason
    end
    return true, "ok"
end

local function extractFamilyId(actor)
    if type(actor) ~= "table" then return nil end
    local fid = actor.familyId
        or (type(actor.identity) == "table" and actor.identity.familyId)
        or (type(actor.snapshot) == "table" and actor.snapshot.familyId)
        or (type(actor.record) == "table" and (actor.record.familyId
            or (type(actor.record.identity) == "table" and actor.record.identity.familyId)))
    if type(fid) == "string" and fid ~= "" then return fid end
    return nil
end

---O(1) bloodline / romance-exclusion guard.
function SocialBonds.AreBloodRelated(actorA, actorB, bondAtoB, bondBtoA)
    local kAB = SocialBonds.EffectiveKind(bondAtoB)
    local dAB = kAB and SocialBonds._kinds[kAB] or nil
    if dAB and dAB.allowRomance == false then
        return true, "family_bond"
    end
    local kBA = SocialBonds.EffectiveKind(bondBtoA)
    local dBA = kBA and SocialBonds._kinds[kBA] or nil
    if dBA and dBA.allowRomance == false then
        return true, "family_bond"
    end
    local fidA = extractFamilyId(actorA)
    local fidB = extractFamilyId(actorB)
    if fidA ~= nil and fidB ~= nil and fidA == fidB then
        return true, "shared_family_id"
    end
    return false, nil
end

function SocialBonds.GetRippleScale(bond, approval)
    local k = SocialBonds.EffectiveKind(bond)
    local def = k and SocialBonds._kinds[k] or nil
    if not def or (tonumber(def.rippleScale) or 0) <= 0 then return 0 end
    if def.estrangedThreshold ~= nil and (tonumber(approval) or 0) <= def.estrangedThreshold then
        return 0
    end
    return def.rippleScale
end

function SocialBonds.GetDefaultStanding(bondSpec)
    local k = SocialBonds.EffectiveKind(bondSpec)
    local def = k and SocialBonds._kinds[k] or nil
    if def and type(def.defaultStanding) == "table" then
        return {
            approval = def.defaultStanding.approval,
            respect = def.defaultStanding.respect,
            familiarity = def.defaultStanding.familiarity,
            state = def.defaultStanding.state,
        }
    end
    return { approval = 12, respect = 10, familiarity = 25, state = "neutral" }
end

local function firstNameOf(targetInfo)
    if type(targetInfo) ~= "table" then return nil end
    local raw = targetInfo.firstName or targetInfo.addressName
        or targetInfo.name or targetInfo.displayName
    if type(raw) ~= "string" then return nil end
    local first = string.match(raw, "^%s*(%S+)")
    if not first or first == "" then return nil end
    local lower = string.lower(first)
    if lower == "stranger" or lower == "unknown" or lower == "survivor" then
        return nil
    end
    return first
end

---Projects a bond + standing + targetInfo into canonical dialogue facets & UI badge.
function SocialBonds.Describe(bond, targetInfo, standing)
    local norm = SocialBonds.Normalize(bond)
    local cls = norm.class
    local kind = norm.kind
    local def = kind and SocialBonds._kinds[kind] or nil
    local approval = type(standing) == "table" and (tonumber(standing.approval) or 0) or 0
    local isFemale = type(targetInfo) == "table"
        and (targetInfo.isFemale == true or targetInfo.female == true
            or string.lower(tostring(targetInfo.gender or "")) == "female")
    local firstName = firstNameOf(targetInfo)
    local isEstranged = def ~= nil and def.estrangedThreshold ~= nil and approval <= def.estrangedThreshold

    local relBond = def and def.relBond or nil
    local kinTitle = def and def.kinTitle or nil
    local vocative = firstName
    local kinNoun = firstName
    if def then
        if def.vocative and not isEstranged then
            vocative = def.vocative
        end
        if isFemale and def.femaleNoun then
            kinNoun = def.femaleNoun
        elseif (not isFemale) and def.maleNoun then
            kinNoun = def.maleNoun
        elseif def.noun then
            kinNoun = def.noun
        end
    end

    local badge = nil
    if def then
        badge = isEstranged and ("ESTRANGED " .. def.badge) or def.badge
    end

    return {
        bondClass = cls,
        bondKind = kind,
        relBond = relBond,
        isEstranged = isEstranged,
        vocative = vocative,
        kinNoun = kinNoun,
        kinTitle = (not isEstranged) and kinTitle or nil,
        badge = badge,
    }
end

function SocialBonds.FormatBadge(bond, standing)
    local desc = SocialBonds.Describe(bond, nil, standing)
    return desc.badge, desc
end

---Canonical client relationship summary projection shared by ActorSocialClient,
---PNC_RelationshipPresentation, and PsychopatzConversationRelationshipPanel.
function SocialBonds.NormalizeClientSummary(base, live)
    base = type(base) == "table" and base or {}
    live = type(live) == "table" and live or nil
    local rawBond = (live and live.bond) or base.bond
    local bond = SocialBonds.Normalize(rawBond, { omitEmpty = true })
    return {
        exists = base.exists == true or live ~= nil,
        approval = tonumber(live and live.approval) or tonumber(base.approval) or 0,
        respect = tonumber(live and live.respect) or tonumber(base.respect) or 0,
        familiarity = tonumber(live and live.familiarity) or tonumber(base.familiarity) or 0,
        state = tostring((live and live.state) or base.state or "unknown"),
        bond = bond,
        topAnchorType = (live and live.topAnchorType) or base.topAnchorType,
        topAnchorTarget = (live and live.topAnchorTarget) or base.topAnchorTarget,
        revision = tonumber(live and live.revision) or tonumber(base.revision) or 0,
        departurePreview = base.departurePreview,
    }
end

Internal.firstNameOf = firstNameOf
do local _m = require "PsychopatzCore/Actors/PsychopatzSocialBonds_DialogueContext"; _m(SocialBonds, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzSocialBonds_Builtins"; _m(SocialBonds, Internal) end
Internal.registerBuiltins()

return SocialBonds
