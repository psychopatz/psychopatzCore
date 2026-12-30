-- Streamlined Archetype Templates for Unified World Events (PsychopatzCore).
-- Lets Core, PH, DT, and 3rd-party mods declare complete multi-stage events in
-- ~10-15 lines with zero schema boilerplate. Kahlua2-safe Lua 5.1.

local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

PsychopatzCore = PsychopatzCore or {}
local Templates = rawget(PsychopatzCore, "EventTemplates") or {}
PsychopatzCore.EventTemplates = Templates

Templates.VERSION = 1
local _builders = {}

local function shallowMerge(base, override)
    local out = {}
    for k, v in pairs(base or {}) do out[k] = v end
    for k, v in pairs(override or {}) do out[k] = v end
    return out
end

function Templates.Define(name, builderFn)
    local key = tostring(name or "")
    if key == "" or type(builderFn) ~= "function" then return false, "invalid_template" end
    _builders[key] = builderFn
    return true, key
end

function Templates.Has(name)
    return _builders[tostring(name or "")] ~= nil
end

function Templates.RegisterFromTemplate(templateName, id, cfg)
    local builder = _builders[tostring(templateName or "")]
    if type(builder) ~= "function" then return false, "template_not_found:" .. tostring(templateName) end
    cfg = type(cfg) == "table" and cfg or {}
    local spec = builder(id, cfg)
    if type(spec) ~= "table" then return false, "template_build_failed" end
    return Archetypes.Register(id, spec)
end

-- 1. resource_shortage: 2-stage shortage -> crisis with pressure/market/storyteller
--    triggers, deliver:<bucket> goal, relief_recovery follow-up, and rewards.
Templates.Define("resource_shortage", function(id, cfg)
    local bucket = string.lower(tostring(cfg.bucket or "food"))
    local label = tostring(cfg.label or id)
    local dur = math.max(12, tonumber(cfg.durationHours) or 64)
    local half = math.max(6, math.floor(dur / 2))
    local s1Effects = type(cfg.effects) == "table" and cfg.effects or { tradeScarcity = 0.35, moralePressure = 0.25 }
    local s2Effects = type(cfg.stage2Effects) == "table" and cfg.stage2Effects or shallowMerge(s1Effects, {
        upkeepDrainMultiplier = math.min(2.0, (tonumber(s1Effects.upkeepDrainMultiplier) or 1.15) + 0.15),
        moralePressure = math.min(1.5, (tonumber(s1Effects.moralePressure) or 0.25) + 0.25),
    })
    local triggers = {}
    if cfg.pressureTag then triggers[#triggers + 1] = { kind = "pressure", key = tostring(cfg.pressureTag) } end
    triggers[#triggers + 1] = { kind = "market_stress", key = bucket }
    triggers[#triggers + 1] = {
        kind = "storyteller",
        conditions = { kind = "resource_ratio", bucket = bucket, op = "<=", value = tonumber(cfg.storytellerRatioMax) or 0.40 },
    }
    return {
        schemaVersion = 1,
        sourceMod = tostring(cfg.sourceMod or "PsychopatzCore"),
        label = label,
        category = tostring(cfg.category or "resource"),
        allowedScopes = type(cfg.allowedScopes) == "table" and cfg.allowedScopes or { "settlement", "region" },
        allowPlayerBase = cfg.allowPlayerBase == true,
        weight = tonumber(cfg.weight) or 10,
        durationHours = dur,
        cooldownHours = tonumber(cfg.cooldownHours) or 96,
        severity = tonumber(cfg.severity) or 0.72,
        mutuallyExclusiveWith = type(cfg.mutuallyExclusiveWith) == "table" and cfg.mutuallyExclusiveWith or { "trade_boom" },
        semanticTags = type(cfg.semanticTags) == "table" and cfg.semanticTags or { bucket, "shortage", "crisis", "relief_target" },
        triggers = triggers,
        stages = {
            { label = tostring(cfg.stage1Label or "Shortage"), durationHours = half, effects = s1Effects },
            {
                label = tostring(cfg.stage2Label or "Critical"),
                durationHours = dur - half,
                effects = s2Effects,
                resourceShocks = { [bucket] = -(tonumber(cfg.stage2Shock) or 4) },
            },
        },
        resolution = {
            clearWhenPressureAbsent = cfg.pressureTag and { tostring(cfg.pressureTag) } or nil,
            progressGoals = {
                {
                    metric = "deliver:" .. bucket,
                    target = tonumber(cfg.deliverTarget) or 20,
                    label = tostring(cfg.deliverLabel or ("Deliver " .. bucket .. " supplies")),
                },
            },
            rewards = type(cfg.rewards) == "table" and cfg.rewards or {
                minContributionRatio = 0.25,
                standingDelta = 15,
                traderTrustDelta = 12,
                bountyMultiplier = 1.38,
            },
            onResolve = {
                resourceShocks = { [bucket] = tonumber(cfg.resolveBonus) or 8 },
                followUpEventID = cfg.followUpEventID ~= false and (cfg.followUpEventID or "relief_recovery") or nil,
            },
        },
        presentation = {
            headlineFallback = tostring(cfg.headlineFallback or (label .. " at {scopeLabel}")),
            factSummary = tostring(cfg.factSummary or ("{scopeLabel} is running dangerously low on " .. bucket .. " and seeking urgent deliveries.")),
            radioChannel = tostring(cfg.radioChannel or "trade"),
            gossipTopic = "event." .. tostring(id),
            importance = tonumber(cfg.importance) or 4,
        },
    }
end)

-- 2. hostile_threat: grounded in a real nearby SurvivorWorld hostile group.
Templates.Define("hostile_threat", function(id, cfg)
    local label = tostring(cfg.label or id)
    local goals = {
        { metric = "clear_scene", target = 1, label = tostring(cfg.clearLabel or "Eliminate or drive off hostiles") },
    }
    if cfg.altDeliverBucket then
        goals[#goals + 1] = {
            metric = "deliver:" .. string.lower(tostring(cfg.altDeliverBucket)),
            target = tonumber(cfg.altDeliverTarget) or 20,
            label = tostring(cfg.altDeliverLabel or ("Deliver " .. tostring(cfg.altDeliverBucket))),
        }
    end
    return {
        schemaVersion = 1,
        sourceMod = tostring(cfg.sourceMod or "PsychopatzCore"),
        label = label,
        category = "security",
        allowedScopes = type(cfg.allowedScopes) == "table" and cfg.allowedScopes or { "settlement" },
        allowPlayerBase = false,
        weight = tonumber(cfg.weight) or 10,
        durationHours = tonumber(cfg.durationHours) or 54,
        cooldownHours = tonumber(cfg.cooldownHours) or 96,
        severity = tonumber(cfg.severity) or 0.76,
        mutuallyExclusiveWith = type(cfg.mutuallyExclusiveWith) == "table" and cfg.mutuallyExclusiveWith or { "relief_recovery" },
        semanticTags = type(cfg.semanticTags) == "table" and cfg.semanticTags or { "security", "bandit", "spatial", "caravan_threat" },
        worldBinding = {
            kind = "hostile_group",
            maxDistance = tonumber(cfg.maxDistance) or 550,
            minLivingMembers = tonumber(cfg.minLivingMembers) or 2,
            required = cfg.requireRealHostiles ~= false,
            anchorMode = tostring(cfg.anchorMode or "approach_corridor"),
            resolveWhen = { casualtyRatio = 0.75, distanceGt = 700 },
        },
        spatial = {
            mapEventType = tostring(cfg.mapEventType or "roadblock"),
            materializerKind = tostring(cfg.materializerKind or "BANDIT_ROADBLOCK"),
            radius = tonumber(cfg.radius) or 65,
        },
        triggers = type(cfg.triggers) == "table" and cfg.triggers or {
            { kind = "storyteller", conditions = { kind = "nearby_hostile_group", maxDistance = tonumber(cfg.maxDistance) or 550 } },
        },
        effects = type(cfg.effects) == "table" and cfg.effects or {
            caravanRisk = 0.70, raidFrequencyMultiplier = 1.45, hostileActivityMultiplier = 1.35, travelRisk = 0.50,
        },
        resolution = {
            progressGoals = goals,
            rewards = type(cfg.rewards) == "table" and cfg.rewards or {
                minContributionRatio = 0.25, standingDelta = 18, traderTrustDelta = 14, bountyMultiplier = 1.40,
            },
            onResolve = { followUpEventID = "relief_recovery" },
            onExpireUnresolved = { dispatchAction = "launch_bound_raid" },
        },
        presentation = {
            headlineFallback = tostring(cfg.headlineFallback or (label .. " near {scopeLabel}")),
            factSummary = tostring(cfg.factSummary or ("Armed hostiles are staging along approach roads near {scopeLabel}.")),
            radioChannel = "emergency",
            gossipTopic = "event." .. tostring(id),
            importance = tonumber(cfg.importance) or 4,
        },
    }
end)

-- 3. regional_weather & 4. prosperity_boon
Templates.Define("regional_weather", function(id, cfg)
    local label = tostring(cfg.label or id)
    return {
        schemaVersion = 1, sourceMod = tostring(cfg.sourceMod or "PsychopatzCore"),
        label = label, category = "weather", allowedScopes = { "region", "global" },
        allowGlobal = true, allowPlayerBase = true,
        weight = tonumber(cfg.weight) or 9, durationHours = tonumber(cfg.durationHours) or 60,
        cooldownHours = tonumber(cfg.cooldownHours) or 120, severity = tonumber(cfg.severity) or 0.65,
        semanticTags = type(cfg.semanticTags) == "table" and cfg.semanticTags or { "weather", "hazard" },
        triggers = type(cfg.triggers) == "table" and cfg.triggers or {},
        effects = type(cfg.effects) == "table" and cfg.effects or { travelRisk = 0.45, upkeepDrainMultiplier = 1.25 },
        presentation = {
            headlineFallback = tostring(cfg.headlineFallback or (label .. " across {scopeLabel}")),
            factSummary = tostring(cfg.factSummary or (label .. " is disrupting travel and upkeep across {scopeLabel}.")),
            radioChannel = "weather", gossipTopic = "event." .. tostring(id), importance = tonumber(cfg.importance) or 3,
        },
    }
end)

Templates.Define("prosperity_boon", function(id, cfg)
    local label = tostring(cfg.label or id)
    return {
        schemaVersion = 1, sourceMod = tostring(cfg.sourceMod or "PsychopatzCore"),
        label = label, category = "economic", allowedScopes = { "settlement", "region" },
        allowPlayerBase = true, weight = tonumber(cfg.weight) or 12,
        durationHours = tonumber(cfg.durationHours) or 60, cooldownHours = tonumber(cfg.cooldownHours) or 120,
        severity = tonumber(cfg.severity) or 0.30,
        semanticTags = type(cfg.semanticTags) == "table" and cfg.semanticTags or { "prosperity", "positive" },
        triggers = type(cfg.triggers) == "table" and cfg.triggers or {},
        effects = type(cfg.effects) == "table" and cfg.effects or { tradeScarcity = -0.35, moralePressure = -0.30 },
        resourceShocks = type(cfg.resourceShocks) == "table" and cfg.resourceShocks or nil,
        presentation = {
            headlineFallback = tostring(cfg.headlineFallback or (label .. " at {scopeLabel}")),
            factSummary = tostring(cfg.factSummary or ("Favorable conditions have lifted morale and commerce at {scopeLabel}.")),
            radioChannel = "trade", gossipTopic = "event." .. tostring(id), importance = tonumber(cfg.importance) or 2,
        },
    }
end)

local VALID_DELIVER_BUCKETS = {
    food = true, water = true, medical = true, ammo = true,
    materials = true, weapons = true, fuel = true,
}

local function isMapEmpty(tbl)
    for _ in pairs(tbl) do return false end
    return true
end

local function auditCondTree(cond, errs, evaluator)
    if type(cond) ~= "table" then return end
    local kind = tostring(cond.kind or cond.type or "")
    local list = type(cond.all) == "table" and cond.all or type(cond.any) == "table" and cond.any or type(cond.rules) == "table" and cond.rules or nil
    if list then
        for i = 1, #list do auditCondTree(list[i], errs, evaluator) end
        return
    end
    local neg = cond["not"] or cond.negate or cond.rule
    if type(neg) == "table" then auditCondTree(neg, errs, evaluator); return end
    if kind ~= "" and kind ~= "all" and kind ~= "any" and kind ~= "not"
        and evaluator and type(evaluator.HasPredicate) == "function" and not evaluator.HasPredicate(kind)
    then
        errs[#errs + 1] = "unknown_predicate:" .. kind
    end
end

function Templates.AuditAll()
    local okBase, issues = Archetypes.ValidateAll()
    local evaluator = PsychopatzCore and PsychopatzCore.EventConditionEvaluator or nil
    local binding = PsychopatzCore and PsychopatzCore.EventWorldBinding or nil
    local all = Archetypes.List()
    for i = 1, #all do
        local def = all[i]
        local errs = issues[def.id] or {}
        for m = 1, #(def.mutuallyExclusiveWith or {}) do
            local ref = tostring(def.mutuallyExclusiveWith[m])
            if not Archetypes.Get(ref) then errs[#errs + 1] = "missing_mutual_exclusive:" .. ref end
        end
        local res = type(def.resolution) == "table" and def.resolution or {}
        if type(res.onResolve) == "table" and res.onResolve.followUpEventID and not Archetypes.Get(res.onResolve.followUpEventID) then
            errs[#errs + 1] = "missing_followup:" .. tostring(res.onResolve.followUpEventID)
        end
        if type(res.onExpireUnresolved) == "table" and res.onExpireUnresolved.escalateToEventID and not Archetypes.Get(res.onExpireUnresolved.escalateToEventID) then
            errs[#errs + 1] = "missing_escalation:" .. tostring(res.onExpireUnresolved.escalateToEventID)
        end
        for g = 1, #(res.progressGoals or {}) do
            local mk = tostring(res.progressGoals[g].metric or "")
            if string.sub(mk, 1, 8) == "deliver:" and not VALID_DELIVER_BUCKETS[string.sub(mk, 9)] then
                errs[#errs + 1] = "unknown_deliver_bucket:" .. mk
            end
        end
        if type(def.worldBinding) == "table" and binding and not binding.VALID_KINDS[tostring(def.worldBinding.kind or "")] then
            errs[#errs + 1] = "invalid_world_binding:" .. tostring(def.worldBinding.kind)
        end
        for t = 1, #(def.triggers or {}) do
            if type(def.triggers[t].conditions) == "table" then
                auditCondTree(def.triggers[t].conditions, errs, evaluator)
            end
        end
        if #errs > 0 then issues[def.id] = errs end
    end
    return okBase and isMapEmpty(issues), issues
end

Archetypes.DefineTemplate = Templates.Define
Archetypes.RegisterFromTemplate = Templates.RegisterFromTemplate
Archetypes.AuditAll = Templates.AuditAll

return Templates
