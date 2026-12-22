-- Compositional procedural faction introduction & rumor-label generator for
-- PsychopatzCore, ProjectHoomans, and DynamicTrading.
--
-- Single prose system: all spoken introduction clauses live in unified Lua
-- Dialogue packs (`Dialogue/Social/faction_intro.lua` and DTCommon's
-- `trader_faction_intro.lua`). This module owns only orchestration:
--   - Beat Shape selection & stance resolution
--   - Honest knowledge gating (region withheld for guarded/hostile speakers)
--   - Teammate referral metadata & spoken-fact flags
--   - Unknown-faction rumor labels from emblem/archetype
--
-- Kahlua2-safe Lua 5.1.

local FactionNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"
local Geo = require "PsychopatzCore/Actors/PsychopatzFactionGeography"
require "PsychopatzCore/Dialogue/Social/faction_intro"
local Composer = require "PsychopatzCore/ConvoEngine/BeatComposer"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionIntro = PsychopatzCore.FactionIntro or {}

local Intro = PsychopatzCore.FactionIntro

Intro.SCHEMA_VERSION = 2
Intro.ROLE_CLAUSE_POOL = "faction.intro.role_clause"
Intro.COMPANION_POOL = "faction.intro.companion"
Intro.ROLE_SOLO_POOL = "faction.intro.role_lead_solo"

local POOL_BY_BUCKET = {
    settler = "faction.intro.settler",
    looter = "faction.intro.looter",
    refugee = "faction.intro.refugee",
    trader = "faction.intro.trader",
    independent = "faction.intro.independent",
}

local COLOR_WORDS = {
    red = "red",
    orange = "rust-orange",
    gold = "gold",
    green = "green",
    blue = "blue",
    black = "black",
    gray = "gray",
    white = "white",
    purple = "purple",
}

local SYMBOL_WORDS = {
    Pawprint = "pawprint",
    CrossedSwords = "crossed-swords",
    Skull = "skull",
    Fire = "flame",
    Tree = "pine",
    Leaf = "leaf",
    House = "house",
    Heart = "heart",
    Sun = "sun",
    Moon = "crescent",
    Diamond = "diamond",
    Lightning = "bolt",
    Star = "star",
    Eye = "eye",
    Asterisk = "star",
    Circle = "ring",
    Triangle = "chevron",
    Checkmark = "mark",
    Cross = "cross",
    Spade = "spade",
    Club = "club",
    Snowflake = "frost",
    Radiation = "hazard",
}

local RUMOR_NOUNS = {
    settler = { "group", "crew", "outfit", "holdouts" },
    looter = { "gang", "crew", "pack", "raiders" },
    refugee = { "band", "group", "column", "stragglers" },
    trader = { "outfit", "crew", "haulers", "party" },
    independent = { "loner", "drifter" },
}

local ROLE_LABELS = {
    leader = "leader",
    trader = "trader",
    merchant = "merchant",
    merchant_trader = "merchant",
    guard = "guard",
    caravan_guard = "guard",
    medic = "medic",
    scavenger = "scavenger",
    farmer = "farmer",
    builder = "builder",
    mechanic = "mechanic",
    cook = "cook",
    raider = "raider",
    enforcer = "enforcer",
    lieutenant = "lieutenant",
    caregiver = "caregiver",
    laborer = "hand",
}

local function trim(value)
    return Composer.Trim(value)
end

local function mixHash(hash)
    return Composer.MixHash(hash)
end

local function bucketFor(archetypeID)
    local raw = string.lower(trim(archetypeID))
    if raw == "" or raw == "independent" or raw == "none" then
        return "independent"
    end
    if string.find(raw, "trader", 1, true)
        or string.find(raw, "merchant", 1, true)
        or string.find(raw, "caravan", 1, true)
        or string.find(raw, "broker", 1, true)
        or string.find(raw, "freight", 1, true)
        or string.find(raw, "mercantile", 1, true)
        or string.find(raw, "barter", 1, true)
    then
        return "trader"
    end
    if string.find(raw, "looter", 1, true)
        or string.find(raw, "raider", 1, true)
        or string.find(raw, "bandit", 1, true)
        or string.find(raw, "hostile", 1, true)
        or string.find(raw, "marauder", 1, true)
        or string.find(raw, "outlaw", 1, true)
    then
        return "looter"
    end
    if string.find(raw, "refugee", 1, true)
        or string.find(raw, "drifter", 1, true)
        or string.find(raw, "scavenger", 1, true)
        or string.find(raw, "wanderer", 1, true)
        or string.find(raw, "nomad", 1, true)
    then
        return "refugee"
    end
    return "settler"
end

function Intro.PoolIDFor(archetypeID)
    local bucket = bucketFor(archetypeID)
    return POOL_BY_BUCKET[bucket] or POOL_BY_BUCKET.settler
end

-- Delegates directly to BeatComposer.SelectClause (single Dialogue selection path).
local function selectClause(poolID, topic, stance, ctx, salt, fallbackText)
    return Composer.SelectClause(poolID, topic, stance, ctx, salt, fallbackText)
end

local function resolveStance(ctx)
    return Composer.ResolveStance(ctx)
end

local function sizePhrase(count)
    count = tonumber(count) or 0
    if count <= 0 then return nil end
    if count == 1 then return "just me right now" end
    if count <= 3 then return "just a handful of us" end
    if count <= 6 then return "a small group of us" end
    if count <= 12 then return "about a dozen of us" end
    return "a good-sized outfit"
end

local function normalizeRoleID(roleID)
    local raw = string.lower(trim(roleID))
    if raw == "merchant_trader" then return "merchant" end
    if raw == "caravan_guard" then return "guard" end
    return raw
end

local function renderText(template, tokens)
    return Composer.RenderTokens(template, tokens)
end

local function ensureSentence(clause)
    return Composer.EnsureSentence(clause)
end

local function joinClauses(clauses)
    return Composer.JoinClauses(clauses)
end

local function resolveRegionHint(ctx)
    if type(ctx.regionName) == "string" and ctx.regionName ~= "" then
        return ctx.regionName
    end
    if type(ctx.location) == "table" then
        return Geo.ResolvePlaceName(ctx.location)
    end
    if type(ctx.homeCommunity) == "table" and type(ctx.homeCommunity.home) == "table" then
        return Geo.ResolvePlaceName(ctx.homeCommunity.home)
    end
    return nil
end

local function chooseBeatShape(ctx, stance, hasFaction, hasRole, hasRegion, hasTeammate, hasFounder)
    if ctx.refused == true or ctx.reason == "insufficient_familiarity" or ctx.reason == "not_disclosable" then
        return "evade"
    end
    if not hasFaction then
        return "independent"
    end
    if ctx.alreadyDisclosed == true then
        return "repeat"
    end
    if stance == "negative" then
        return "blunt"
    end
    local roll = mixHash(FactionNames.Seed("shape:" .. tostring(ctx.seed or ctx.actorID or ""))) % 100
    if hasFounder and ctx.personalityLoyalty ~= "low" and roll < 25 then
        return "founder"
    end
    if hasRole and (ctx.isLeader or ctx.roleID == "trader" or ctx.roleID == "merchant" or ctx.roleID == "guard")
        and roll >= 25 and roll < 58
    then
        return "role_first"
    end
    if stance == "positive" and (hasRegion or hasTeammate or ctx.personalitySociability == "high") then
        return "grounded"
    end
    return "name_purpose"
end

function Intro.BuildRumorLabel(archetypeID, emblem, seed)
    local bucket = bucketFor(archetypeID)
    local nouns = RUMOR_NOUNS[bucket] or RUMOR_NOUNS.settler
    local idx = (mixHash(FactionNames.Seed("rnoun:" .. tostring(seed or archetypeID))) % #nouns) + 1
    local noun = nouns[idx] or "group"
    local colorWord = nil
    local symbolWord = nil
    if type(emblem) == "table" then
        colorWord = COLOR_WORDS[tostring(emblem.backgroundColorID or "")]
        local layer = type(emblem.layers) == "table" and emblem.layers[1] or nil
        if type(layer) == "table" and layer.symbolID then
            symbolWord = SYMBOL_WORDS[tostring(layer.symbolID)]
        end
    end
    if colorWord and symbolWord then
        return colorWord .. " " .. symbolWord .. " " .. noun
    end
    if colorWord then
        return colorWord .. "-banner " .. noun
    end
    if symbolWord then
        return symbolWord .. "-marked " .. noun
    end
    if bucket == "trader" then return "traveling traders" end
    if bucket == "looter" then return "armed scav crew" end
    if bucket == "refugee" then return "wandering survivors" end
    if bucket == "independent" then return "lone survivor" end
    return "local survivor group"
end

local function buildFollowUps(stance, regionDisclosed, hasRegion)
    local neutralText = (regionDisclosed and hasRegion)
        and "How long have you been out there?"
        or "Where are you set up?"
    return {
        { stance = "positive", topic = "faction_mission", text = "What do you folks usually do?" },
        { stance = "neutral",  topic = "faction_region",  text = neutralText },
        { stance = "negative", topic = "faction_dismiss", text = stance == "negative" and "Relax, not looking for trouble." or "Fair enough. Good to know." },
    }
end

function Intro.Compose(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local factionName = trim(ctx.factionName)
    local shortName = trim(ctx.shortName)
    if shortName == "" and factionName ~= "" then
        shortName = FactionNames.BuildShortName(factionName)
    end
    local hasFaction = factionName ~= ""
    local archetypeID = ctx.archetypeID or (hasFaction and "settler" or "independent")
    local poolID = Intro.PoolIDFor(hasFaction and archetypeID or "independent")
    local stance = resolveStance(ctx)
    local roleID = normalizeRoleID(ctx.roleID)
    local roleLabel = trim(ctx.roleLabel)
    if roleLabel == "" and roleID ~= "" then
        roleLabel = ROLE_LABELS[roleID] or roleID
    end
    local hasRole = roleID ~= "" and roleID ~= "civilian" and roleID ~= "survivor"
    local regionName = resolveRegionHint(ctx)
    local hasRegion = regionName ~= nil and regionName ~= ""
    local familiarity = Disclosure.EffectiveFamiliarity(ctx.familiarity, ctx.traits)
    local trust = tonumber(ctx.trust) or 0

    -- Knowledge honesty: guarded/hostile or unfamiliar speakers withhold their base region.
    local canRevealRegion = hasRegion
        and (stance == "positive" or familiarity >= 25 or trust >= 15)
        and ctx.allowRegionDisclosure ~= false

    local teammate = type(ctx.teammate) == "table" and ctx.teammate or nil
    local teammateName = teammate and trim(teammate.firstName or teammate.name) or ""
    local hasTeammate = teammate ~= nil and teammateName ~= ""
        and (stance ~= "negative" or trust >= 10)
        and ctx.allowTeammateReferral ~= false

    local founderSurname = trim(ctx.leaderSurname)
    local hasFounder = founderSurname ~= ""

    local baseSeed = tostring(ctx.actorID or "npc") .. ":" .. tostring(ctx.factionID or archetypeID)
    local turnSeed = baseSeed .. ":t" .. tostring(ctx.turnIndex or 0)
    local usedClauseIDs = {}

    local function clause(targetPool, topic, salt, fallback)
        local tpl, id = selectClause(targetPool, topic, stance, ctx, turnSeed .. ":" .. salt, fallback)
        if id then usedClauseIDs[#usedClauseIDs + 1] = id end
        return tpl
    end

    -- Use shortName casually for warm/neutral/repeat; formal full name when proud/first-time/formal.
    local useFormal = (ctx.alreadyDisclosed ~= true)
        and (stance == "negative" or (mixHash(FactionNames.Seed("formal:" .. turnSeed)) % 3 == 0))
    local spokenName = useFormal and factionName or (shortName ~= "" and shortName or factionName)

    local tokens = {
        name = factionName,
        short = shortName ~= "" and shortName or factionName,
        spoken = spokenName,
        role = roleLabel,
        region = regionName or "",
        size = sizePhrase(ctx.memberCount) or "a few of us",
        founder = founderSurname,
        teammate = teammateName,
        teammate_role = teammate and trim(teammate.roleLabel or ROLE_LABELS[normalizeRoleID(teammate.roleID)] or "crew") or "crew",
    }

    local shape = chooseBeatShape(ctx, stance, hasFaction, hasRole, canRevealRegion, hasTeammate, hasFounder)
    local clauses = {}
    local disclosedFacts = {
        factionIdentity = false,
        roleIdentity = false,
        regionHint = false,
    }
    local regionDisclosed = false
    local teammateRef = nil

    if shape == "evade" then
        clauses[#clauses + 1] = renderText(
            clause(poolID, "evade", "evade", "We haven't known each other long enough for me to get into who I'm with."),
            tokens
        )
    elseif shape == "independent" then
        clauses[#clauses + 1] = renderText(
            clause(POOL_BY_BUCKET.independent, "lead", "ind", "I don't belong to any group I can name."),
            tokens
        )
        if hasRole and stance == "positive" then
            local rc = clause(Intro.ROLE_CLAUSE_POOL, roleID, "role", nil)
            if rc then
                clauses[#clauses + 1] = rc
                disclosedFacts.roleIdentity = true
            end
        end
    elseif shape == "repeat" then
        disclosedFacts.factionIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "repeat", "repeat", "Still with {short}."),
            tokens
        )
    elseif shape == "blunt" then
        disclosedFacts.factionIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "lead", "lead_neg", "{spoken}."),
            tokens
        )
    elseif shape == "founder" then
        disclosedFacts.factionIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "founder", "founder", "{spoken}. {founder}'s people."),
            tokens
        )
        if hasRole and (mixHash(FactionNames.Seed("frole:" .. turnSeed)) % 2 == 0) then
            local rc = clause(Intro.ROLE_CLAUSE_POOL, roleID, "role", nil)
            if rc then
                clauses[#clauses + 1] = rc
                disclosedFacts.roleIdentity = true
            end
        end
        if canRevealRegion and (mixHash(FactionNames.Seed("forig:" .. turnSeed)) % 2 == 0) then
            local orig = clause(poolID, "origin", "origin", nil)
            if orig then
                clauses[#clauses + 1] = renderText(orig, tokens)
                disclosedFacts.regionHint = true
                regionDisclosed = true
            end
        end
    elseif shape == "role_first" then
        disclosedFacts.factionIdentity = true
        disclosedFacts.roleIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "role_lead", "role_lead", "I'm a {role} with {spoken}."),
            tokens
        )
        if mixHash(FactionNames.Seed("rfpurp:" .. turnSeed)) % 10 < 6 then
            local purp = clause(poolID, "purpose", "purpose", nil)
            if purp then clauses[#clauses + 1] = renderText(purp, tokens) end
        end
        if canRevealRegion and (mixHash(FactionNames.Seed("rforig:" .. turnSeed)) % 10 < 4) then
            local orig = clause(poolID, "origin", "origin", nil)
            if orig then
                clauses[#clauses + 1] = renderText(orig, tokens)
                disclosedFacts.regionHint = true
                regionDisclosed = true
            end
        end
    elseif shape == "grounded" then
        disclosedFacts.factionIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "lead", "lead_pos", "I'm with {spoken}."),
            tokens
        )
        if canRevealRegion and (mixHash(FactionNames.Seed("gorig:" .. turnSeed)) % 10 < 7) then
            local orig = clause(poolID, "origin", "origin", nil)
            if orig then
                clauses[#clauses + 1] = renderText(orig, tokens)
                disclosedFacts.regionHint = true
                regionDisclosed = true
            end
        else
            local purp = clause(poolID, "purpose", "purpose", nil)
            if purp then clauses[#clauses + 1] = renderText(purp, tokens) end
        end
        if hasTeammate and (mixHash(FactionNames.Seed("gteammate:" .. turnSeed)) % 10 < 5) then
            local tm = clause(poolID, "teammate", "teammate", "{teammate} is with me - my {teammate_role}.")
            clauses[#clauses + 1] = renderText(tm, tokens)
            teammateRef = {
                actorID = teammate.actorID,
                name = teammateName,
                roleID = normalizeRoleID(teammate.roleID),
                roleLabel = tokens.teammate_role,
            }
        elseif hasRole and (mixHash(FactionNames.Seed("grole:" .. turnSeed)) % 10 < 5) then
            local rc = clause(Intro.ROLE_CLAUSE_POOL, roleID, "role", nil)
            if rc then
                clauses[#clauses + 1] = rc
                disclosedFacts.roleIdentity = true
            end
        end
    else
        disclosedFacts.factionIdentity = true
        clauses[#clauses + 1] = renderText(
            clause(poolID, "lead", "lead_neu", "I'm with {spoken}."),
            tokens
        )
        local extraRoll = mixHash(FactionNames.Seed("npextra:" .. turnSeed)) % 10
        if extraRoll < 6 then
            local purp = clause(poolID, "purpose", "purpose", nil)
            if purp then clauses[#clauses + 1] = renderText(purp, tokens) end
        elseif hasRole and extraRoll < 8 then
            local rc = clause(Intro.ROLE_CLAUSE_POOL, roleID, "role", nil)
            if rc then
                clauses[#clauses + 1] = rc
                disclosedFacts.roleIdentity = true
            end
        end
    end

    local reply = joinClauses(clauses)
    if reply == "" then
        reply = hasFaction and ("I'm with " .. spokenName .. ".") or "I'm on my own."
    end

    return {
        reply = reply,
        beatShape = shape,
        stance = stance,
        poolID = poolID,
        disclosedFacts = disclosedFacts,
        regionName = regionDisclosed and regionName or nil,
        regionDisclosed = regionDisclosed,
        teammateRef = teammateRef,
        rumorLabel = Intro.BuildRumorLabel(archetypeID, ctx.emblem, ctx.factionID or ctx.seed),
        usedClauseIDs = usedClauseIDs,
        followUps = buildFollowUps(stance, regionDisclosed, hasRegion),
    }
end

function Intro.ComposeCompanion(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local stance = resolveStance(ctx)
    local hasMate = ctx.hasMate == true
    local mateName = trim(ctx.teammateName or ctx.mateName)
    local mateRoleID = normalizeRoleID(ctx.teammateRoleID or "guard")
    local mateRoleLabel = trim(ctx.teammateRoleLabel)
    if mateRoleLabel == "" then
        mateRoleLabel = ROLE_LABELS[mateRoleID] or "security"
    end
    local topic
    local fallback
    if not hasMate then
        topic = "solo"
        fallback = "It's just me out here."
    elseif stance == "negative" then
        topic = "hostile"
        fallback = "Whoever's watching my back doesn't need to know you."
    elseif mateName ~= "" then
        topic = "named"
        fallback = "That's {teammate} - handles {teammate_role} duty with me."
    else
        topic = "unnamed"
        fallback = "One of my crew handles {teammate_role} duty."
    end
    local salt = tostring(ctx.actorID or "npc") .. ":comp:" .. topic .. ":" .. tostring(ctx.turnIndex or 0)
    local tpl, id = selectClause(Intro.COMPANION_POOL, topic, stance, ctx, salt, fallback)
    local reply = ensureSentence(renderText(tpl, {
        teammate = mateName,
        teammate_role = string.lower(mateRoleLabel),
    }))
    return {
        reply = reply,
        topic = topic,
        stance = stance,
        clauseID = id,
    }
end

function Intro.ComposeRole(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local stance = resolveStance(ctx)
    local roleID = normalizeRoleID(ctx.roleID)
    local roleLabel = trim(ctx.roleLabel)
    if roleLabel == "" and roleID ~= "" then
        roleLabel = ROLE_LABELS[roleID] or roleID
    end
    local topic
    local fallback
    if ctx.refused == true then
        topic = "refuse"
        fallback = "That's my business, not yours."
    elseif roleID == "" then
        topic = "unassigned"
        fallback = "Just getting by out here, same as everyone else."
    elseif roleID == "guard" or roleID == "merchant" or roleID == "trader" then
        topic = roleID
        fallback = "I'm a " .. string.lower(roleLabel) .. "."
    else
        local rc = selectClause(Intro.ROLE_CLAUSE_POOL, roleID, stance, ctx, tostring(ctx.actorID or "npc") .. ":rcls", nil)
        if rc then
            return { reply = ensureSentence(rc), topic = roleID, stance = stance }
        end
        return { reply = "I'm a " .. string.lower(roleLabel) .. ".", topic = roleID, stance = stance }
    end
    local salt = tostring(ctx.actorID or "npc") .. ":rsolo:" .. topic .. ":" .. tostring(ctx.turnIndex or 0)
    local tpl, id = selectClause(Intro.ROLE_SOLO_POOL, topic, stance, ctx, salt, fallback)
    return {
        reply = ensureSentence(renderText(tpl, { role = string.lower(roleLabel) })),
        topic = topic,
        stance = stance,
        clauseID = id,
    }
end

return Intro
