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

local function buildDeclarativePlan(spec)
    return function(actors, seed, ctx)
        local links = {}
        local identities = {}
        local count = #actors
        local h = hashInt(tostring(seed) .. ":decl_tpl")
        local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
        local familySurname = surnameOf(actors[1]) or "Hayes"
        for idx, roleDef in ipairs(spec.roles or {}) do
            if idx <= count and type(roleDef) == "table" then
                local minA = tonumber(roleDef.minAge) or 22
                local maxA = tonumber(roleDef.maxAge) or math.max(minA, 45)
                local span = math.max(1, maxA - minA + 1)
                identities[idx] = {
                    familyId = roleDef.sharedFamily == true and famId or nil,
                    surname = roleDef.sharedSurname == true and familySurname or nil,
                    age = minA + ((h + idx * 13) % span),
                }
            end
        end
        for _, l in ipairs(spec.links or {}) do
            local a, b = tonumber(l.a), tonumber(l.b)
            if a and b and a <= count and b <= count and a ~= b then
                local kindAB = l.kindAB
                if kindAB == "parent" then
                    kindAB = isFemaleActor(actors[b]) and "mother" or "father"
                elseif kindAB == "sibling" then
                    kindAB = isFemaleActor(actors[b]) and "sister" or "brother"
                end
                links[#links + 1] = {
                    a = a, b = b, kindAB = kindAB, kindBA = l.kindBA,
                    standingAB = l.standingAB, standingBA = l.standingBA,
                }
            end
        end
        return { links = links, identities = identities }
    end
end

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
        plan = hasPlan and spec.plan or buildDeclarativePlan(spec),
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

local function parentKindFor(actor)
    return isFemaleActor(actor) and "mother" or "father"
end

local function siblingKindFor(actor)
    return isFemaleActor(actor) and "sister" or "brother"
end

local function buildFamilyUnitPlan(actors, seed, ctx)
    local links = {}
    local identities = {}
    local count = #actors
    local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
    local familySurname = surnameOf(actors[1]) or "Hayes"

    -- Member 1 is primary parent (age 44-56), Member 2 is either second parent (spouse)
    -- when count >= 3 and roll hits, or adult child (age 20-28).
    local h = hashInt(tostring(seed) .. ":fam_shape")
    local baseParentAge = 44 + (h % 13)
    local childAge = math.max(19, baseParentAge - (22 + ((h / 7) % 8)))
    local hasTwoParents = count >= 3 and ((h % 3) ~= 0)

    identities[1] = { familyId = famId, age = baseParentAge, surname = familySurname }
    if hasTwoParents then
        local p2Age = math.max(40, baseParentAge + ((h % 5) - 2))
        identities[2] = { familyId = famId, age = p2Age, surname = familySurname }
        links[#links + 1] = { a = 1, b = 2, kindAB = "spouse" }

        -- Remaining members up to 4 are children (siblings to each other); 5+ are family friends.
        local childIndices = {}
        for i = 3, math.min(count, 4) do
            local cAge = math.max(18, math.floor(childAge) - ((i - 3) * 3))
            identities[i] = { familyId = famId, age = cAge, surname = familySurname }
            links[#links + 1] = { a = i, b = 1, kindAB = parentKindFor(actors[1]) }
            links[#links + 1] = { a = i, b = 2, kindAB = parentKindFor(actors[2]) }
            childIndices[#childIndices + 1] = i
        end
        if #childIndices >= 2 then
            links[#links + 1] = {
                a = childIndices[1],
                b = childIndices[2],
                kindAB = siblingKindFor(actors[childIndices[2]]),
            }
        end
        for i = 5, count do
            links[#links + 1] = { a = i, b = 1, kindAB = "friend" }
        end
    else
        -- Single parent + 1..2 children, plus optional friend(s)
        local maxChild = math.min(count, 3)
        for i = 2, maxChild do
            local cAge = math.max(18, math.floor(childAge) - ((i - 2) * 3))
            identities[i] = { familyId = famId, age = cAge, surname = familySurname }
            links[#links + 1] = { a = i, b = 1, kindAB = parentKindFor(actors[1]) }
        end
        if maxChild >= 3 then
            links[#links + 1] = {
                a = 2,
                b = 3,
                kindAB = siblingKindFor(actors[3]),
            }
        end
        for i = maxChild + 1, count do
            local friendTarget = ((i % 2) == 0) and 1 or 2
            links[#links + 1] = { a = i, b = friendTarget, kindAB = "friend" }
        end
    end
    return { links = links, identities = identities }
end

local function buildSiblingsAndFriendsPlan(actors, seed, ctx)
    local links = {}
    local identities = {}
    local count = #actors
    local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
    local familySurname = surnameOf(actors[1]) or "Carter"
    local h = hashInt(tostring(seed) .. ":sib_shape")
    local age1 = 24 + (h % 12)
    local age2 = math.max(18, age1 - (2 + (h % 5)))

    identities[1] = { familyId = famId, age = age1, surname = familySurname }
    identities[2] = { familyId = famId, age = age2, surname = familySurname }
    links[#links + 1] = { a = 1, b = 2, kindAB = siblingKindFor(actors[2]) }

    for i = 3, count do
        identities[i] = { age = 22 + ((h + i * 7) % 16) }
        if i == 3 and ((h % 3) == 0) then
            -- Partner of sibling 1, friend of sibling 2 (zero bloodline conflict)
            links[#links + 1] = { a = 1, b = 3, kindAB = "lover" }
            links[#links + 1] = { a = 2, b = 3, kindAB = "friend" }
        else
            links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
            if i <= 4 then
                links[#links + 1] = { a = 2, b = i, kindAB = "friend" }
            end
        end
    end
    return { links = links, identities = identities }
end

local function buildCoupleAndCrewPlan(actors, seed, ctx)
    local links = {}
    local identities = {}
    local count = #actors
    local h = hashInt(tostring(seed) .. ":couple_shape")
    local isSpouse = (h % 2) == 0
    local age1 = 25 + (h % 18)
    local age2 = math.max(20, age1 + ((h % 7) - 3))
    local sharedSurname = isSpouse and (surnameOf(actors[1]) or "Bennett") or nil

    identities[1] = { age = age1, surname = sharedSurname }
    identities[2] = { age = age2, surname = sharedSurname }
    links[#links + 1] = { a = 1, b = 2, kindAB = isSpouse and "spouse" or "lover" }

    for i = 3, count do
        identities[i] = { age = 21 + ((h + i * 11) % 24) }
        if i == count and count >= 4 and (h % 4) == 0 then
            links[#links + 1] = { a = 1, b = i, kindAB = "rival" }
            links[#links + 1] = { a = 2, b = i, kindAB = "friend" }
        else
            links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
        end
    end
    return { links = links, identities = identities }
end

local function buildFracturedCrewPlan(actors, seed, ctx)
    local links = {}
    local identities = {}
    local count = #actors
    local h = hashInt(tostring(seed) .. ":fractured_shape")
    for i = 1, count do
        identities[i] = { age = 22 + ((h + i * 9) % 25) }
    end
    local tensionKind = ((h % 3) == 0) and "ex_lover" or "rival"
    links[#links + 1] = { a = 1, b = 2, kindAB = tensionKind }
    if count >= 3 then
        links[#links + 1] = { a = 1, b = 3, kindAB = "close_friend" }
        links[#links + 1] = { a = 2, b = 3, kindAB = "friend" }
    end
    for i = 4, count do
        local ally = ((i % 2) == 0) and 1 or 2
        links[#links + 1] = { a = ally, b = i, kindAB = "friend" }
    end
    return { links = links, identities = identities }
end

local function buildFoundFamilySquadPlan(actors, seed, ctx)
    local links = {}
    local identities = {}
    local count = #actors
    local h = hashInt(tostring(seed) .. ":squad_shape")
    for i = 1, count do
        identities[i] = { age = 23 + ((h + i * 7) % 26) }
    end
    links[#links + 1] = { a = 1, b = 2, kindAB = "close_friend" }
    for i = 3, count do
        links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
        if i <= 4 then
            links[#links + 1] = { a = i - 1, b = i, kindAB = "friend" }
        end
    end
    return { links = links, identities = identities }
end

-- Register canonical cross-mod group social templates.
local function registerDefaults()
    if Generator._defaultsLoaded == true then return end
    Generator._defaultsLoaded = true

    Generator.RegisterTemplate("family_unit", {
        minMembers = 2,
        weights = {
            default = 24,
            refugee = 38,
            settler = 34,
            survivor = 28,
            scavenger = 20,
            trader = 22,
            merchant = 22,
            caravan = 20,
            looter = 8,
            bandit = 8,
            raider = 8,
        },
        plan = buildFamilyUnitPlan,
    })
    Generator.RegisterTemplate("siblings_and_friends", {
        minMembers = 2,
        weights = {
            default = 22,
            refugee = 24,
            settler = 22,
            trader = 20,
            scavenger = 24,
            looter = 18,
            bandit = 18,
        },
        plan = buildSiblingsAndFriendsPlan,
    })
    Generator.RegisterTemplate("couple_and_crew", {
        minMembers = 2,
        weights = {
            default = 22,
            refugee = 20,
            settler = 24,
            trader = 20,
            scavenger = 20,
            looter = 14,
            bandit = 14,
        },
        plan = buildCoupleAndCrewPlan,
    })
    Generator.RegisterTemplate("fractured_crew", {
        minMembers = 2,
        weights = {
            default = 14,
            refugee = 6,
            settler = 8,
            trader = 10,
            scavenger = 18,
            looter = 42,
            bandit = 42,
            raider = 42,
        },
        plan = buildFracturedCrewPlan,
    })
    Generator.RegisterTemplate("found_family_squad", {
        minMembers = 2,
        weights = {
            default = 18,
            trader = 28,
            merchant = 28,
            caravan = 28,
            militia = 35,
            guard = 35,
            looter = 18,
        },
        plan = buildFoundFamilySquadPlan,
    })
end

registerDefaults()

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
