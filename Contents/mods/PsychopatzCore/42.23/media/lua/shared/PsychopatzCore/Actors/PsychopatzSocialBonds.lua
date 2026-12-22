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

PsychopatzCore = PsychopatzCore or {}

local existingActors = rawget(PsychopatzCore, "Actors")
local SocialBonds = (type(existingActors) == "table" and existingActors.SocialBonds)
    or rawget(PsychopatzCore, "SocialBonds")
    or {}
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
    table.sort(keys, function(a, b) return a < b end)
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
    table.sort(list, function(a, b) return a < b end)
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

---Registers (or updates) a directed social bond kind in the unified schema.
---Mods and addons call this once to gain normalization, reciprocals, age-gap
---validation, transitions, dialogue tokens, ripple weights, and UI badges.
function SocialBonds.RegisterKind(kindID, spec)
    local id = normStr(kindID)
    if id == "" or type(spec) ~= "table" then return false, "invalid_bond_kind_spec" end
    local cls = normStr(spec.class)
    cls = CLASS_ALIASES[cls] or cls
    if cls == "" or cls == "none" then return false, "bond_class_required" end

    local rec = spec.reciprocal
    local recTable = nil
    if type(rec) == "string" then
        local rk = normStr(rec)
        if rk ~= "" then recTable = { male = rk, female = rk } end
    elseif type(rec) == "table" then
        local rm = normStr(rec.male or rec.default or "")
        local rf = normStr(rec.female or rec.default or "")
        if rm ~= "" or rf ~= "" then
            recTable = { male = rm ~= "" and rm or rf, female = rf ~= "" and rf or rm }
        end
    end

    local ageGap = nil
    if type(spec.ageGap) == "table" then
        ageGap = {
            min = tonumber(spec.ageGap.min),
            max = tonumber(spec.ageGap.max),
            maxAbs = tonumber(spec.ageGap.maxAbs),
            reason = tostring(spec.ageGap.reason or (id .. "_age_gap_invalid")),
        }
    end

    local standing = type(spec.defaultStanding) == "table" and {
        approval = tonumber(spec.defaultStanding.approval) or 0,
        respect = tonumber(spec.defaultStanding.respect) or 0,
        familiarity = tonumber(spec.defaultStanding.familiarity) or 50,
        state = tostring(spec.defaultStanding.state or "neutral"),
    } or { approval = 0, respect = 0, familiarity = 50, state = "neutral" }

    local def = {
        id = id,
        class = cls,
        relBond = normStr(spec.relBond or id),
        vocative = type(spec.vocative) == "string" and spec.vocative ~= "" and spec.vocative or nil,
        noun = type(spec.noun) == "string" and spec.noun ~= "" and spec.noun or nil,
        femaleNoun = type(spec.femaleNoun) == "string" and spec.femaleNoun ~= "" and spec.femaleNoun or nil,
        maleNoun = type(spec.maleNoun) == "string" and spec.maleNoun ~= "" and spec.maleNoun or nil,
        kinTitle = type(spec.kinTitle) == "string" and spec.kinTitle ~= "" and spec.kinTitle or nil,
        badge = type(spec.badge) == "string" and spec.badge ~= "" and spec.badge or string.upper(string.gsub(id, "_", " ")),
        reciprocal = recTable,
        ageGap = ageGap,
        symmetry = spec.symmetry == "directed" and "directed" or "reciprocal",
        immutable = spec.immutable == true,
        allowRomance = spec.allowRomance ~= false,
        rippleScale = tonumber(spec.rippleScale) or 0,
        estrangedThreshold = tonumber(spec.estrangedThreshold),
        defaultStanding = standing,
        transitionsTo = normalizeTransitionSet(spec.transitionsTo),
    }

    SocialBonds._kinds[id] = def
    appendSortedUnique(SocialBonds._kindOrder, id)

    -- Keep compatibility maps synchronized automatically.
    SocialBonds.VALID_CLASSES[cls] = true
    SocialBonds.CLASS_FOR_KIND[id] = cls
    if cls == "family" then SocialBonds.VALID_FAMILY_KINDS[id] = true
    elseif cls == "lover" then SocialBonds.VALID_LOVER_KINDS[id] = true
    elseif cls == "friend" then SocialBonds.VALID_FRIEND_KINDS[id] = true
    elseif cls == "enmity" then SocialBonds.VALID_ENMITY_KINDS[id] = true end
    if spec.isClassDefault == true or not SocialBonds._classDefaults[cls] then
        if cls ~= "family" then
            SocialBonds._classDefaults[cls] = id
        end
    end

    if type(spec.aliases) == "table" then
        for i = 1, #spec.aliases do
            local al = normStr(spec.aliases[i])
            if al ~= "" then
                SocialBonds._aliases[al] = id
                SocialBonds.CLASS_FOR_KIND[al] = cls
            end
        end
    end
    return true, id
end

local function resolveKindKey(raw)
    local k = normStr(raw)
    if k == "" then return "" end
    return SocialBonds._aliases[k] or k
end

function SocialBonds.GetKind(kindID)
    local k = resolveKindKey(kindID)
    return k ~= "" and SocialBonds._kinds[k] or nil
end

function SocialBonds.ListKinds(classFilter)
    local cf = classFilter and normStr(classFilter) or nil
    cf = cf and (CLASS_ALIASES[cf] or cf) or nil
    local out = {}
    for i = 1, #SocialBonds._kindOrder do
        local id = SocialBonds._kindOrder[i]
        local def = SocialBonds._kinds[id]
        if def and (not cf or def.class == cf) then
            out[#out + 1] = id
        end
    end
    return out
end

---Registers an additive domain context contributor called at the end of
---BuildDialogueContext(spec) so Core stays 100% domain-neutral.
function SocialBonds.RegisterContextContributor(id, fn)
    local key = boundedString(id, 96)
    if not key or type(fn) ~= "function" then return false, "invalid_contributor" end
    SocialBonds._contextContributors[key] = fn
    appendSortedUnique(SocialBonds._contributorOrder, key)
    return true, key
end

function SocialBonds.UnregisterContextContributor(id)
    local key = tostring(id or "")
    if not SocialBonds._contextContributors[key] then return false end
    SocialBonds._contextContributors[key] = nil
    for i = #SocialBonds._contributorOrder, 1, -1 do
        if SocialBonds._contributorOrder[i] == key then
            table.remove(SocialBonds._contributorOrder, i)
        end
    end
    return true
end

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

local function resolveQuadrant(approval, respect)
    local Graph = PsychopatzCore and PsychopatzCore.RelationshipGraph or nil
    if Graph and type(Graph.ResolveAttitude) == "function" then
        return Graph.ResolveAttitude(approval, respect)
    end
    local app = tonumber(approval) or 0
    local resp = tonumber(respect) or 0
    if app >= 10 and resp >= 10 then return "admire" end
    if app >= 10 and resp <= -10 then return "pity" end
    if app <= -10 and resp >= 10 then return "fear" end
    if app <= -10 and resp <= -10 then return "despise" end
    if app >= 10 then return "sympathetic" end
    if app <= -10 then return "dislikes" end
    if resp >= 10 then return "impressed" end
    if resp <= -10 then return "dismissive" end
    return "indifferent"
end

local function normalizeTimeOfDay(rawTime, hour)
    local t = normStr(rawTime)
    if t == "dawn" then return "dawn" end
    if t == "morning" or t == "sunrise" then return "morning" end
    if t == "afternoon" or t == "day" or t == "noon" then return "afternoon" end
    if t == "dusk" or t == "sunset" or t == "evening" then return "dusk" end
    if t == "night" or t == "twilight" or t == "midnight" then return "night" end
    local hr = tonumber(hour)
    if hr ~= nil then
        hr = hr % 24
        if hr >= 5 and hr < 6.5 then return "dawn"
        elseif hr >= 6.5 and hr < 12 then return "morning"
        elseif hr >= 12 and hr < 18 then return "afternoon"
        elseif hr >= 18 and hr < 21 then return "dusk"
        else return "night" end
    end
    return nil
end

local function normalizeActivity(liveState)
    if type(liveState) ~= "table" then return "idle", "none", nil end
    local orderKind = normStr(
        liveState.orderKind
        or (type(liveState.orderSpec) == "table" and liveState.orderSpec.kind)
        or (type(liveState.order) == "table" and (liveState.order.kind or liveState.order.type))
        or ""
    )
    local rawBeh = normStr(liveState.activeBehavior or liveState.behavior or liveState.activity or "")
    local followMode = type(liveState.followState) == "table" and normStr(liveState.followState.mode) or ""
    local job = liveState.job or liveState.stateJob
    local posture = normStr(liveState.posture or "")

    local activity = "idle"
    if liveState.inCombat == true or string.find(rawBeh, "combat", 1, true)
        or string.find(rawBeh, "attack", 1, true)
    then
        activity = "combat"
    elseif liveState.isSleeping == true or posture == "sleeping"
        or string.find(rawBeh, "sleep", 1, true)
    then
        activity = "sleeping"
    elseif orderKind == "follow"
        or followMode == "follow" or followMode == "following"
        or followMode == "follow_hold" or followMode == "abstract_follow"
        or string.find(rawBeh, "follow", 1, true)
    then
        activity = "following"
        if orderKind == "" then orderKind = "follow" end
    elseif orderKind == "stay" or orderKind == "hold"
        or string.find(rawBeh, "hold", 1, true)
    then
        activity = "holding"
        if orderKind == "" then orderKind = "stay" end
    elseif orderKind == "guard" or orderKind == "patrol"
        or string.find(rawBeh, "guard", 1, true)
        or string.find(rawBeh, "patrol", 1, true)
    then
        activity = "guarding"
    elseif liveState.isWorking == true or (type(job) == "string" and job ~= "")
        or string.find(rawBeh, "work", 1, true)
        or string.find(rawBeh, "job", 1, true)
        or string.find(rawBeh, "facility", 1, true)
    then
        activity = "working"
    elseif liveState.isSitting == true or posture == "sitting" or posture == "resting"
        or string.find(rawBeh, "rest", 1, true)
        or string.find(rawBeh, "sit", 1, true)
    then
        activity = "resting"
    elseif string.find(rawBeh, "scaveng", 1, true) or string.find(rawBeh, "loot", 1, true) then
        activity = "scavenging"
    end

    if orderKind == "" then orderKind = "none" end
    return activity, orderKind, job
end

---Single canonical DialogueContext builder shared across PsychopatzCore,
---DynamicTrading, and ProjectHoomans. Runs registered ContextContributors at
---the end so mods can inject domain predicates without editing Core.
function SocialBonds.BuildDialogueContext(spec)
    spec = type(spec) == "table" and spec or {}
    local actor = type(spec.actor) == "table" and spec.actor or {}
    local listener = type(spec.listener) == "table" and spec.listener or {}
    local rel = type(spec.relationship) == "table" and spec.relationship or {}
    local liveState = type(spec.liveState) == "table" and spec.liveState or {}
    local env = type(spec.env) == "table" and spec.env or {}

    local approval = tonumber(spec.approval or rel.approval) or 0
    local respect = tonumber(spec.respect or rel.respect) or 0
    local familiarity = tonumber(spec.familiarity or rel.familiarity) or 0
    local trust = tonumber(spec.trust or rel.trust) or 0

    local rawBond = spec.bond or rel.bond
    if rawBond == nil and type(rel.extensions) == "table"
        and type(rel.extensions.ProjectHoomans) == "table"
    then
        rawBond = rel.extensions.ProjectHoomans.bond
    end
    local bondDesc = SocialBonds.Describe(rawBond, listener, {
        approval = approval,
        respect = respect,
    })

    local isColonist = spec.isColonist == true or actor.colonist == true
        or actor.recruited == true or actor.colonyOwned == true
        or (type(actor.snapshot) == "table" and (actor.snapshot.colonist == true
            or actor.snapshot.recruited == true or actor.snapshot.colonyOwned == true))
    local isCompanion = spec.isCompanion == true or actor.isCompanion == true
        or actor.isPlayerCompanion == true or isColonist
    local sameFaction = spec.sameFaction == true or isColonist

    local VPR = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil
    local rawRole = spec.role or spec.roleID or spec.actorRole
        or actor.role or actor.npcType or actor.archetypeID or ""
    if rawRole == "" then
        if isColonist then rawRole = "colonist"
        elseif isCompanion then rawRole = "companion"
        else rawRole = "neutral" end
    end
    local role = (VPR and type(VPR.ResolveRole) == "function")
        and VPR.ResolveRole(rawRole) or normStr(rawRole)
    if role == "" then role = "neutral" end

    local socialStyle = normStr(spec.socialStyle or actor.socialStyle
        or (type(actor.social) == "table" and type(actor.social.personality) == "table"
            and actor.social.personality.socialStyle)
        or "neutral")
    if socialStyle == "" then socialStyle = "neutral" end

    local voiceRegister = spec.voiceRegister
    if not voiceRegister and VPR and type(VPR.ResolveVoiceRegister) == "function" then
        local effectiveBondForVoice = bondDesc.isEstranged and "enmity" or bondDesc.bondClass
        voiceRegister = VPR.ResolveVoiceRegister(role, socialStyle, effectiveBondForVoice)
    end

    local relStateStr = normStr(spec.relationshipState or rel.state or "")
    local relBond = bondDesc.relBond
    local isFirstMeet = spec.isFirstMeet == true
    if not relBond then
        if relStateStr == "enemy" then relBond = "nemesis"
        elseif relStateStr == "rival" then relBond = "rival"
        elseif relStateStr == "lover" or relStateStr == "spouse" then relBond = relStateStr
        elseif relStateStr == "member" or isColonist or isCompanion or sameFaction then
            relBond = "member"
        elseif relStateStr == "friend" then
            relBond = "friend"
        elseif relStateStr == "acquaintance" or familiarity >= 10 then
            relBond = "acquaintance"
        else
            relBond = "stranger"
            if spec.isFirstMeet == nil and relStateStr ~= "acquaintance"
                and familiarity < 5 and not isColonist and not isCompanion
            then
                isFirstMeet = true
            end
        end
    end
    if bondDesc.bondClass ~= "none" or isColonist or isCompanion then
        isFirstMeet = false
    end

    local quadrant = resolveQuadrant(approval, respect)
    local stance = spec.stance
    if not stance then
        if rel.hostile == true or spec.hostile == true or bondDesc.isEstranged
            or bondDesc.bondClass == "enmity"
            or relStateStr == "enemy" or relStateStr == "rival"
            or approval <= -15 or trust <= -10
        then
            stance = "negative"
        elseif bondDesc.bondClass == "family" or bondDesc.bondClass == "lover"
            or bondDesc.bondClass == "friend"
            or approval >= 20 or trust >= 20 or familiarity >= 35
            or quadrant == "admire"
        then
            stance = "positive"
        else
            stance = "neutral"
        end
    end

    local activity, orderKind, job = normalizeActivity(liveState)
    local channel = normStr(spec.channel or spec.channelMedium or "in_person")
    if channel ~= "radio" then channel = "in_person" end
    local timeOfDay = normalizeTimeOfDay(
        spec.timeOfDay or spec.timeBand or env.timeBand,
        spec.hour or env.hour
    )

    local healthState = normStr(liveState.healthState or actor.healthState or "")
    local injured = spec.injured == true or liveState.injured == true
        or healthState == "injured" or healthState == "critical"
        or healthState == "bleeding" or healthState == "wounded"
    local tired = spec.tired == true or liveState.tired == true
        or (type(liveState.needs) == "table" and (tonumber(liveState.needs.fatigue) or 0) >= 0.75)
        or normStr(liveState.staminaState) == "exhausted"
    local hungry = spec.hungry == true
        or (type(liveState.needs) == "table" and (tonumber(liveState.needs.hunger) or 0) >= 0.75)
    local mood = spec.mood
    if not mood then
        if spec.moodPanicked == true then mood = "panicked"
        elseif injured or spec.moodInPain == true then mood = "in_pain"
        elseif spec.moodStressed == true then mood = "stressed"
        elseif tired or spec.moodTired == true then mood = "tired"
        elseif hungry or spec.moodHungry == true then mood = "hungry"
        elseif spec.moodCheerful == true then mood = "cheerful"
        end
    end

    local ctx = {
        actorID = tostring(spec.actorID or actor.id or actor.actorId or "npc"),
        role = role,
        roleID = role,
        actorRole = role,
        voiceRegister = voiceRegister,
        socialStyle = socialStyle,
        bondClass = bondDesc.bondClass,
        bondKind = bondDesc.bondKind,
        relBond = relBond,
        bondBadge = bondDesc.badge,
        isEstranged = bondDesc.isEstranged,
        isFirstMeet = isFirstMeet,
        isColonist = isColonist,
        isCompanion = isCompanion,
        sameFaction = sameFaction,
        approval = approval,
        respect = respect,
        familiarity = familiarity,
        trust = trust,
        relationQuadrant = quadrant,
        stance = stance,
        activity = activity,
        orderKind = orderKind,
        stateJob = job,
        mood = mood,
        injured = injured,
        tired = tired,
        hungry = hungry,
        inSettlement = spec.inSettlement == true or liveState.inSettlement == true,
        channel = channel,
        channelMedium = channel,
        signalQuality = spec.signalQuality,
        timeOfDay = timeOfDay,
        hour = spec.hour or env.hour,
        traits = spec.traits or actor.traits,
        playerTraits = spec.playerTraits,
        knows = spec.knows,
        foggy = env.foggy == true or env.isFoggy == true or spec.foggy == true,
        raining = env.raining == true or env.isRaining == true or env.isStorm == true or spec.raining == true,
        snowing = env.snowing == true or env.isSnowing == true or spec.snowing == true,
        cold = env.cold == true or spec.cold == true,
        hot = env.hot == true or spec.hot == true,
        wind = env.wind == true or spec.wind == true,
        isNightOrDusk = env.isNightOrDusk == true or spec.isNightOrDusk == true
            or timeOfDay == "dusk" or timeOfDay == "night",
        topAnchorType = spec.topAnchorType or rel.topAnchorType,
        topAnchorTarget = spec.topAnchorTarget or rel.topAnchorTarget,
        turnIndex = tonumber(spec.turnIndex) or 0,
        seed = spec.seed,
    }

    local tokens = {}
    if type(spec.tokens) == "table" then
        for k, v in pairs(spec.tokens) do tokens[k] = v end
    end
    local speakerFirst = firstNameOf(actor)
    if speakerFirst and not tokens["speaker.name"] then
        tokens["speaker.name"] = speakerFirst
    end
    local listenerFirst = firstNameOf(listener)
    if listenerFirst and not tokens["listener.name"] then
        tokens["listener.name"] = listenerFirst
    end
    if bondDesc.vocative and not tokens["listener.vocative"] then
        tokens["listener.vocative"] = bondDesc.vocative
    end
    if bondDesc.kinNoun and not tokens["listener.kin_noun"] then
        tokens["listener.kin_noun"] = bondDesc.kinNoun
    end
    if bondDesc.kinTitle and not tokens["rel.kin_title"] then
        tokens["rel.kin_title"] = bondDesc.kinTitle
    end
    if liveState.jobLabel and not tokens["state.job"] then
        tokens["state.job"] = tostring(liveState.jobLabel)
    end
    if spec.sceneLocation and not tokens["scene.location"] then
        tokens["scene.location"] = tostring(spec.sceneLocation)
    end
    if spec.factionName and not tokens["faction.name"] then
        tokens["faction.name"] = tostring(spec.factionName)
    end
    ctx.tokens = tokens

    -- Invoke additive domain context contributors (deterministic order).
    for i = 1, #SocialBonds._contributorOrder do
        local fn = SocialBonds._contextContributors[SocialBonds._contributorOrder[i]]
        if type(fn) == "function" then
            pcall(fn, ctx, tokens, spec)
        end
    end

    return ctx, tokens
end

-- ============================================================================
-- BUILT-IN BOND KINDS (registered through the exact same public API)
-- ============================================================================
local function registerBuiltins()
    if SocialBonds._builtinsLoaded == true then return end
    SocialBonds._builtinsLoaded = true

    local FAM_STANDING = { approval = 80, respect = 68, familiarity = 100, state = "friend" }
    local LOVER_STANDING = { approval = 88, respect = 74, familiarity = 100, state = "friend" }

    -- Family (immutable, estranged at approval <= -25, allowRomance = false)
    SocialBonds.RegisterKind("mother", {
        class = "family", relBond = "parent", aliases = { "mom" },
        vocative = "Mom", noun = "my mom", kinTitle = "Mom",
        reciprocal = { male = "son", female = "daughter" },
        ageGap = { min = 18, max = 45, reason = "parent_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.60,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("father", {
        class = "family", relBond = "parent", aliases = { "dad" },
        vocative = "Dad", noun = "my dad", kinTitle = "Dad",
        reciprocal = { male = "son", female = "daughter" },
        ageGap = { min = 18, max = 45, reason = "parent_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.60,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("son", {
        class = "family", relBond = "child",
        vocative = "son", noun = "my son",
        reciprocal = { male = "father", female = "mother" },
        ageGap = { min = -45, max = -18, reason = "child_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.60,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("daughter", {
        class = "family", relBond = "child",
        noun = "my daughter",
        reciprocal = { male = "father", female = "mother" },
        ageGap = { min = -45, max = -18, reason = "child_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.60,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("brother", {
        class = "family", relBond = "sibling", aliases = { "bro" },
        vocative = "bro", noun = "my brother",
        reciprocal = { male = "brother", female = "sister" },
        ageGap = { maxAbs = 14, reason = "sibling_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.45,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("sister", {
        class = "family", relBond = "sibling", aliases = { "sis" },
        vocative = "sis", noun = "my sister",
        reciprocal = { male = "brother", female = "sister" },
        ageGap = { maxAbs = 14, reason = "sibling_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.45,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("grandmother", {
        class = "family", relBond = "family", aliases = { "grandma" },
        vocative = "Grandma", noun = "my grandma", kinTitle = "Grandma",
        reciprocal = { male = "grandson", female = "granddaughter" },
        ageGap = { min = 38, max = 85, reason = "grandparent_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.50,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("grandfather", {
        class = "family", relBond = "family", aliases = { "grandpa" },
        vocative = "Grandpa", noun = "my grandpa", kinTitle = "Grandpa",
        reciprocal = { male = "grandson", female = "granddaughter" },
        ageGap = { min = 38, max = 85, reason = "grandparent_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.50,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("grandson", {
        class = "family", relBond = "family",
        noun = "my grandson",
        reciprocal = { male = "grandfather", female = "grandmother" },
        ageGap = { min = -85, max = -38, reason = "grandchild_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.50,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("granddaughter", {
        class = "family", relBond = "family",
        noun = "my granddaughter",
        reciprocal = { male = "grandfather", female = "grandmother" },
        ageGap = { min = -85, max = -38, reason = "grandchild_age_gap_invalid" },
        immutable = true, allowRomance = false, rippleScale = 0.50,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("aunt", {
        class = "family", relBond = "family", noun = "my aunt",
        reciprocal = { male = "nephew", female = "niece" },
        immutable = true, allowRomance = false, rippleScale = 0.35,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("uncle", {
        class = "family", relBond = "family", noun = "my uncle",
        reciprocal = { male = "nephew", female = "niece" },
        immutable = true, allowRomance = false, rippleScale = 0.35,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("niece", {
        class = "family", relBond = "family", noun = "my niece",
        reciprocal = { male = "uncle", female = "aunt" },
        immutable = true, allowRomance = false, rippleScale = 0.35,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("nephew", {
        class = "family", relBond = "family", noun = "my nephew",
        reciprocal = { male = "uncle", female = "aunt" },
        immutable = true, allowRomance = false, rippleScale = 0.35,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })
    SocialBonds.RegisterKind("cousin", {
        class = "family", relBond = "family", vocative = "cuz", noun = "my cousin",
        reciprocal = "cousin",
        immutable = true, allowRomance = false, rippleScale = 0.35,
        estrangedThreshold = -25, defaultStanding = FAM_STANDING,
    })

    -- Romantic
    SocialBonds.RegisterKind("lover", {
        class = "lover", relBond = "lover", isClassDefault = true, aliases = { "partner" },
        noun = "my partner", badge = "PARTNER",
        reciprocal = "lover", rippleScale = 0.60,
        defaultStanding = LOVER_STANDING,
        transitionsTo = { "spouse", "ex_lover", "nemesis" },
    })
    SocialBonds.RegisterKind("spouse", {
        class = "lover", relBond = "spouse", aliases = { "wife", "husband" },
        noun = "my spouse", femaleNoun = "my wife", maleNoun = "my husband",
        reciprocal = "spouse", rippleScale = 0.65,
        defaultStanding = LOVER_STANDING,
        transitionsTo = { "ex_lover", "nemesis" },
    })
    SocialBonds.RegisterKind("ex_lover", {
        class = "lover", relBond = "ex_lover", aliases = { "ex" },
        noun = "my ex", badge = "EX",
        reciprocal = "ex_lover", rippleScale = 0,
        defaultStanding = { approval = -22, respect = 8, familiarity = 82, state = "rival" },
        transitionsTo = { "lover", "friend", "rival", "nemesis" },
    })

    -- Friendship
    SocialBonds.RegisterKind("friend", {
        class = "friend", relBond = "friend", isClassDefault = true,
        noun = "my friend",
        reciprocal = "friend", rippleScale = 0.25,
        defaultStanding = { approval = 62, respect = 52, familiarity = 75, state = "friend" },
        transitionsTo = { "close_friend", "lover", "spouse", "rival", "nemesis" },
    })
    SocialBonds.RegisterKind("close_friend", {
        class = "friend", relBond = "friend", aliases = { "best_friend" },
        noun = "my closest friend", badge = "CLOSE FRIEND",
        reciprocal = "close_friend", rippleScale = 0.35,
        defaultStanding = { approval = 78, respect = 66, familiarity = 90, state = "friend" },
        transitionsTo = { "lover", "spouse", "rival", "nemesis" },
    })

    -- Enmity
    SocialBonds.RegisterKind("rival", {
        class = "enmity", relBond = "rival", isClassDefault = true,
        noun = "my rival",
        reciprocal = "rival", rippleScale = 0,
        defaultStanding = { approval = -38, respect = 32, familiarity = 55, state = "rival" },
        transitionsTo = { "nemesis", "friend", "lover" },
    })
    SocialBonds.RegisterKind("nemesis", {
        class = "enmity", relBond = "nemesis", aliases = { "enemy" },
        noun = "my enemy",
        reciprocal = "nemesis", rippleScale = 0,
        defaultStanding = { approval = -85, respect = -25, familiarity = 65, state = "enemy" },
        transitionsTo = { "rival" },
    })
end

registerBuiltins()

return SocialBonds
