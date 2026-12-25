-- Deterministic, registry-driven auto-relative & group social bond seeder.
-- Runs at canonical group/community commit in PsychopatzCore.SurvivorWorld so
-- BOTH ProjectHoomans (settlements, mobile groups, encounters) AND standalone
-- or integrated DynamicTrading (caravans, settlement traders) automatically
-- populate realistic families, couples, friends, ex-lovers, and internal rivals.
--
-- Strict invariants:
--   - Edge A -> B always means "what B is to A".
--   - Blood-related members share `identity.familyId` and harmonized surnames
--     (unless preserveNames = true) and obey realistic age gaps.
--   - Romantic edges are never seeded between blood relatives.
--   - Idempotent: existing active bonds are never overwritten.
--   - Kahlua2-safe Lua 5.1 (zero `next()`, zero `goto`, zero bitops).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

PsychopatzCore = PsychopatzCore or {}

local existingActors = rawget(PsychopatzCore, "Actors")
local Generator = (type(existingActors) == "table" and existingActors.GroupBondGenerator)
    or rawget(PsychopatzCore, "GroupBondGenerator")
    or {}
if type(existingActors) == "table" then
    existingActors.GroupBondGenerator = Generator
end
PsychopatzCore.GroupBondGenerator = Generator

Generator.VERSION = 1
Generator._templates = Generator._templates or {}
Generator._templateOrder = Generator._templateOrder or {}

local Internal = {}
local function hashInt(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return h
end

local function isFemaleActor(actor)
    if type(actor) ~= "table" then return false end
    local id = type(actor.identity) == "table" and actor.identity or {}
    local surv = type(id.survivor) == "table" and id.survivor or {}
    local g = string.lower(tostring(id.gender or surv.gender or ""))
    if g == "female" then return true end
    if g == "male" then return false end
    return actor.isFemale == true
end

local function surnameOf(actor)
    if type(actor) ~= "table" then return nil end
    local id = type(actor.identity) == "table" and actor.identity or {}
    local surv = type(id.survivor) == "table" and id.survivor or {}
    if type(surv.surname) == "string" and surv.surname ~= "" then
        return surv.surname
    end
    if type(id.displayName) == "string" then
        local last = string.match(id.displayName, "^%S+%s+(.+)$")
        if last and last ~= "" then return last end
    end
    return nil
end

local function applyIdentityUpdates(actor, updates, preserveNames)
    if type(actor) ~= "table" or type(updates) ~= "table" then return false end
    actor.identity = type(actor.identity) == "table" and actor.identity or {}
    actor.identity.survivor = type(actor.identity.survivor) == "table"
        and actor.identity.survivor or {}
    local changed = false
    if updates.familyId ~= nil and actor.identity.familyId ~= updates.familyId then
        actor.identity.familyId = tostring(updates.familyId)
        changed = true
    end
    if updates.age ~= nil then
        local ageNum = math.max(18, math.min(80, math.floor(tonumber(updates.age) or 28)))
        if actor.identity.age ~= ageNum then
            actor.identity.age = ageNum
            changed = true
        end
    end
    if preserveNames ~= true and type(updates.surname) == "string" and updates.surname ~= "" then
        local surv = actor.identity.survivor
        if surv.surname ~= updates.surname then
            surv.surname = updates.surname
            local forename = surv.forename
            if type(forename) ~= "string" or forename == "" then
                forename = string.match(tostring(actor.identity.displayName or ""), "^(%S+)") or "Survivor"
            end
            actor.identity.displayName = forename .. " " .. updates.surname
            changed = true
        end
    end
    return changed
end

local function defaultStanding(bondSpec)
    if SocialBonds and type(SocialBonds.GetDefaultStanding) == "function" then
        return SocialBonds.GetDefaultStanding(bondSpec)
    end
    return { approval = 12, respect = 10, familiarity = 25, state = "neutral" }
end

local function seedEdgeOnSocial(social, targetKey, bondSpec, standing, at)
    if type(social) ~= "table" or not targetKey or not bondSpec then return false end
    local existing = Social.GetBond(social, targetKey)
    if existing and SocialBonds.IsActive(existing) then
        return false
    end
    local rel = Social.GetOrCreate(social, targetKey)
    if not rel then return false end
    local st = standing or defaultStanding(bondSpec)
    rel.baselineApproval = st.approval
    rel.baselineRespect = st.respect
    rel.approval = st.approval
    rel.respect = st.respect
    rel.familiarity = st.familiarity
    rel.state = st.state
    rel.knowsName = true
    rel.firstMetAt = 0
    local setOk = Social.SetBond(social, targetKey, bondSpec, "server", {
        worldAgeHours = at or 0,
        force = false,
    })
    return setOk ~= nil
end

local function appendUniqueOrder(id)
    for i = 1, #Generator._templateOrder do
        if Generator._templateOrder[i] == id then return end
    end
    Generator._templateOrder[#Generator._templateOrder + 1] = id
    PC_Util.sort(Generator._templateOrder)
end

Internal.hashInt = hashInt
Internal.isFemaleActor = isFemaleActor
Internal.surnameOf = surnameOf

do local _m = require "PsychopatzCore/Actors/PsychopatzGroupBondGenerator_Plans"; _m(Generator, Internal) end

---Registers a declarative or procedural group social template.
---Supports either `spec.plan = fn(actors, seed, ctx)` OR pure data
---`spec.roles = { { minAge, maxAge, sharedFamily, sharedSurname }, ... },
--- spec.links = { { a, b, kindAB }, ... }`.
function Generator.RegisterTemplate(id, spec)
    id = tostring(id or "")
    local hasPlan = type(spec) == "table" and type(spec.plan) == "function"
    local hasDeclarative = type(spec) == "table" and type(spec.links) == "table" and #spec.links > 0
    if id == "" or (not hasPlan and not hasDeclarative) then
        return false, "invalid_template_spec"
    end
    Generator._templates[id] = {
        id = id,
        minMembers = math.max(2, math.floor(tonumber(spec.minMembers) or 2)),
        weights = type(spec.weights) == "table" and spec.weights or { default = 10 },
        plan = hasPlan and spec.plan or Internal.buildDeclarativePlan(spec),
    }
    appendUniqueOrder(id)
    return true, id
end

function Generator.ListTemplates()
    local out = {}
    for i = 1, #Generator._templateOrder do
        out[i] = Generator._templateOrder[i]
    end
    return out
end

local function selectTemplate(memberCount, archetypeID, seed, forcedTemplateID)
    if type(forcedTemplateID) == "string" and forcedTemplateID ~= "" then
        local forced = Generator._templates[forcedTemplateID]
        if forced and memberCount >= forced.minMembers then
            return forced
        end
    end
    local arch = string.lower(tostring(archetypeID or "default"))
    local eligible = {}
    local total = 0
    for i = 1, #Generator._templateOrder do
        local tpl = Generator._templates[Generator._templateOrder[i]]
        if tpl and memberCount >= tpl.minMembers then
            local w = tonumber(tpl.weights[arch])
            if w == nil then w = tonumber(tpl.weights.default) or 0 end
            if w > 0 then
                eligible[#eligible + 1] = { tpl = tpl, weight = w }
                total = total + w
            end
        end
    end
    if #eligible == 0 or total <= 0 then return nil end
    local roll = (hashInt(tostring(seed) .. ":group_bond_tpl") % total) + 1
    local acc = 0
    for i = 1, #eligible do
        acc = acc + eligible[i].weight
        if roll <= acc then return eligible[i].tpl end
    end
    return eligible[#eligible].tpl
end

Internal.registerDefaults()

---Seeds deterministic reciprocal bonds, familyIds, ages, and harmonized family
---surnames across a committed group/community in `actorRegistry`.
---For large settlements (> 5 members), partitions members into household/squad
---clusters of 2-4 so bonds stay sparse (O(N), never O(N^2)).
function Generator.SeedGroup(actorRegistry, memberActorIDs, options)
    if type(actorRegistry) ~= "table" or type(memberActorIDs) ~= "table" or #memberActorIDs < 2 then
        return { ok = false, reason = "insufficient_members", seededEdges = 0 }
    end
    options = type(options) == "table" and options or {}
    local baseSeed = tostring(options.seed or options.groupID or memberActorIDs[1])
    local archetypeID = tostring(options.archetypeID or "default")
    local at = math.max(0, tonumber(options.worldAgeHours or options.createdAt) or 0)
    local preserveNames = options.preserveNames == true

    local allActors = {}
    for i = 1, #memberActorIDs do
        local actor = actorRegistry:Get(memberActorIDs[i])
        if type(actor) == "table" then
            allActors[#allActors + 1] = actor
        end
    end
    if #allActors < 2 then
        return { ok = false, reason = "actors_not_found", seededEdges = 0 }
    end

    -- Partition large communities into households/cliques of 2-4 to prevent O(N^2) edges.
    local clusters = {}
    if #allActors <= 5 then
        clusters[1] = allActors
    else
        local idx = 1
        local clusterNum = 0
        while idx <= #allActors do
            clusterNum = clusterNum + 1
            local remaining = #allActors - idx + 1
            local size = (remaining <= 4) and remaining
                or (2 + (hashInt(baseSeed .. ":csize:" .. tostring(clusterNum)) % 3))
            if remaining - size == 1 then size = remaining end
            local slice = {}
            for j = idx, math.min(#allActors, idx + size - 1) do
                slice[#slice + 1] = allActors[j]
            end
            clusters[#clusters + 1] = slice
            idx = idx + #slice
        end
    end

    local totalEdges = 0
    local appliedTemplates = {}
    local modifiedByID = {}

    local function ensureWorking(actor)
        local id = tostring(actor.actorId)
        if not modifiedByID[id] then
            local cloneActor = Util.clone(actor)
            cloneActor.social = Social.NewState(cloneActor.social)
            modifiedByID[id] = {
                actor = cloneActor,
                expectedRevision = actor.revision,
                identityChanged = false,
                socialChanged = false,
            }
        end
        return modifiedByID[id]
    end

    for cIdx = 1, #clusters do
        local cluster = clusters[cIdx]
        if #cluster >= 2 then
            local cSeed = baseSeed .. ":c" .. tostring(cIdx)
            local tpl = selectTemplate(
                #cluster,
                archetypeID,
                cSeed,
                cIdx == 1 and options.templateID or nil
            )
            if tpl then
                appliedTemplates[#appliedTemplates + 1] = tpl.id
                local plan = tpl.plan(cluster, cSeed, {
                    groupID = tostring(options.groupID or baseSeed) .. ":c" .. tostring(cIdx),
                    seed = cSeed,
                    archetypeID = archetypeID,
                })
                if type(plan) == "table" then
                    for localIdx, idUpdates in pairs(plan.identities or {}) do
                        local targetActor = cluster[localIdx]
                        if targetActor then
                            local entry = ensureWorking(targetActor)
                            if applyIdentityUpdates(entry.actor, idUpdates, preserveNames) then
                                entry.identityChanged = true
                            end
                        end
                    end
                    for _, link in ipairs(plan.links or {}) do
                        local actorA = cluster[link.a]
                        local actorB = cluster[link.b]
                        if actorA and actorB and actorA.actorId ~= actorB.actorId then
                            local workA = ensureWorking(actorA)
                            local workB = ensureWorking(actorB)
                            local specAB = SocialBonds.MakeBondSpec(link.kindAB, at, "world_group_seed")
                            local kindBA = link.kindBA or (specAB and SocialBonds.ResolveReciprocal(
                                SocialBonds.EffectiveKind(specAB),
                                isFemaleActor(workA.actor)
                            ))
                            local specBA = kindBA and SocialBonds.MakeBondSpec(kindBA, at, "world_group_seed") or nil
                            if specAB and specBA then
                                local bloodBlocked = (specAB.class == "lover" or specBA.class == "lover")
                                    and SocialBonds.AreBloodRelated(workA.actor, workB.actor, specAB, specBA)
                                if not bloodBlocked then
                                    local keyA = "npc:" .. tostring(workA.actor.actorId)
                                    local keyB = "npc:" .. tostring(workB.actor.actorId)
                                    local okAB = seedEdgeOnSocial(workA.actor.social, keyB, specAB, link.standingAB, at)
                                    local okBA = seedEdgeOnSocial(workB.actor.social, keyA, specBA, link.standingBA, at)
                                    if okAB then
                                        workA.socialChanged = true
                                        totalEdges = totalEdges + 1
                                    end
                                    if okBA then
                                        workB.socialChanged = true
                                        totalEdges = totalEdges + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Commit modified actors cleanly back to Core's ActorRegistry.
    local committedActors = 0
    for actorID, entry in pairs(modifiedByID) do
        if entry.identityChanged or entry.socialChanged then
            local patch = {}
            if entry.identityChanged then patch.identity = entry.actor.identity end
            if entry.socialChanged then patch.social = entry.actor.social end
            local okCommit = actorRegistry:Commit(actorID, patch, entry.expectedRevision)
            if okCommit then
                committedActors = committedActors + 1
            end
        end
    end

    return {
        ok = true,
        templates = appliedTemplates,
        seededEdges = totalEdges,
        committedActors = committedActors,
    }
end

return Generator
