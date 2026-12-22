-- Domain-agnostic compositional dialogue blueprint runner for PsychopatzCore,
-- ProjectHoomans, and DynamicTrading.
--
-- Single reusable plumbing layer shared by FactionIntro, ActorIntro, Companion,
-- Role, and future Farewell / Greeting / Thanks composers:
--   - Beat Shape selection from declarative `when` rules
--   - Stance resolution (positive / neutral / negative)
--   - Single ConvoDSL clause selection (text / lines / templateID / fallback)
--   - Deterministic probability & anti-repeat clause selection
--   - Optional shared environmental/physical hook (fog, rain, cold, night, injured, tired)
--   - Composable sub-blueprint invocation (`ref = "<blueprintID>"`)
--   - Strict spoken-fact tracking (`disclosedFacts` contains ONLY emitted clauses)
--
-- Kahlua2-safe Lua 5.1.

local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.BeatComposer = PsychopatzCore.ConvoEngine.BeatComposer or {}

local Composer = PsychopatzCore.ConvoEngine.BeatComposer

Composer.SCHEMA_VERSION = 1
Composer.MAX_CLAUSES = 3
Composer.ENV_HOOK_POOL = "actor.context.hook"

local BLUEPRINTS = {}

local function sortAsc(a, b)
    return a < b
end

function Composer.Trim(value)
    if value == nil then return "" end
    local text = tostring(value)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    text = string.gsub(text, "%s+", " ")
    return text
end

function Composer.Hash(value)
    local hash = 5381
    local source = tostring(value or "")
    local len = #source
    for index = 1, len do
        hash = (hash * 33 + string.byte(source, index)) % 2147483647
    end
    return hash
end

function Composer.MixHash(hash)
    local lo = hash % 65536
    local hi = math.floor(hash / 65536)
    local mixed = (lo * 40503 + hi * 25937 + 1013904223) % 2147483647
    return (mixed * 16807) % 2147483647
end

function Composer.RollPercent(seed, salt)
    return Composer.MixHash(Composer.Hash(tostring(salt) .. ":" .. tostring(seed))) % 100
end

function Composer.ShouldEmit(seed, salt, percent)
    percent = tonumber(percent) or 0
    if percent <= 0 then return false end
    if percent >= 100 then return true end
    return Composer.RollPercent(seed, salt) < percent
end

function Composer.RenderTokens(template, tokens)
    if type(template) ~= "string" or template == "" then return "" end
    local out = string.gsub(template, "{([%w_%.]+)}", function(key)
        local val = tokens and tokens[key] or nil
        if val == nil then return "" end
        return tostring(val)
    end)
    out = Composer.Trim(out)
    out = string.gsub(out, "([^%.])%.%.([^%.])", "%1.%2")
    out = string.gsub(out, "%s+([%.,!%?])", "%1")
    return out
end

function Composer.EnsureSentence(clause)
    clause = Composer.Trim(clause)
    if clause == "" then return "" end
    local last = string.sub(clause, -1)
    if last ~= "." and last ~= "!" and last ~= "?" then
        return clause .. "."
    end
    return clause
end

function Composer.JoinClauses(clauses)
    local parts = {}
    for i = 1, #clauses do
        local c = Composer.EnsureSentence(clauses[i])
        if c ~= "" then
            parts[#parts + 1] = c
        end
    end
    return table.concat(parts, " ")
end

function Composer.StanceToSocialStyle(stance)
    if stance == "positive" then return "warm" end
    if stance == "negative" then return "hostile" end
    return "neutral"
end

function Composer.ResolveStance(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local explicit = type(ctx.stance) == "string" and string.lower(ctx.stance) or nil
    if explicit == "positive" or explicit == "neutral" or explicit == "negative" then
        return explicit
    end
    local style = string.lower(tostring(ctx.socialStyle or ""))
    if style == "warm" or style == "friendly" or style == "protective" then
        return "positive"
    end
    if style == "hostile" or style == "guarded" or style == "withdrawn" or style == "cautious" then
        return "negative"
    end
    local trust = tonumber(ctx.trust) or 0
    local approval = tonumber(ctx.approval) or 0
    local fam = tonumber(ctx.effectiveFamiliarity or ctx.familiarity) or 0
    if trust <= -10 or approval <= -15 then return "negative" end
    if trust >= 20 or approval >= 20 or fam >= 35 then return "positive" end
    if ctx.personalityAggression == "high" and fam < 25 then return "negative" end
    if ctx.personalitySociability == "high" and fam >= 10 then return "positive" end
    return "neutral"
end

local function getConvoCatalog(poolID)
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dsl = ce and ce.ConvoDSL or nil
    if not dsl then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        if ok and type(loaded) == "table" then
            dsl = loaded
            ce = PsychopatzCore.ConvoEngine
        end
    end
    if dsl then
        if type(dsl.EnsureActiveLanguage) == "function" then
            pcall(dsl.EnsureActiveLanguage)
        end
        if type(dsl.EnsurePoolLoaded) == "function" then
            dsl.EnsurePoolLoaded(poolID)
        end
    end
    return ce and ce.ResponseCatalog or nil
end

local function canonicalActorRole(role)
    local r = string.lower(Composer.Trim(role))
    if r == "merchant" or r == "merchant_trader" then return "trader" end
    if r == "caravan_guard" then return "guard" end
    return r ~= "" and r or nil
end

function Composer.SelectClause(poolID, topic, stance, ctx, salt, fallbackText)
    ctx = type(ctx) == "table" and ctx or {}
    local catalog = getConvoCatalog(poolID)
    if catalog and type(catalog.Select) == "function" then
        local selectCtx = {
            topic = topic,
            socialStyle = Composer.StanceToSocialStyle(stance),
            npcID = ctx.actorID,
            actorRole = canonicalActorRole(ctx.roleID),
            channelMedium = ctx.channelMedium or "in_person",
            channelSignalQuality = ctx.signalQuality,
            isNightOrDusk = ctx.isNightOrDusk,
            raining = ctx.raining,
            foggy = ctx.foggy,
            snowing = ctx.snowing,
            speakerInjured = ctx.injured,
        }
        local variant = catalog.Select(poolID, selectCtx, salt)
        if type(variant) == "table" then
            local text = variant.text
            if (type(text) ~= "string" or text == "") and type(variant.lines) == "table" and #variant.lines > 0 then
                local idx = (Composer.MixHash(Composer.Hash("ln:" .. tostring(salt))) % #variant.lines) + 1
                text = variant.lines[idx]
            end
            if (type(text) ~= "string" or text == "") and type(variant.templateID) == "string" and variant.templateID ~= "" then
                if type(getTextOrNull) == "function" then
                    local ok, translated = pcall(getTextOrNull, variant.templateID)
                    if ok and type(translated) == "string" and translated ~= "" then
                        text = translated
                    end
                end
            end
            if (type(text) ~= "string" or text == "") and type(variant.fallback) == "string" and variant.fallback ~= "" then
                text = variant.fallback
            end
            if type(text) == "string" and text ~= "" then
                return text, variant.id or (poolID .. ":" .. tostring(topic))
            end
        end
    end
    return fallbackText, nil
end

function Composer.PickEnvHookTopic(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.injured == true then return "injured" end
    if ctx.foggy == true then return "fog" end
    if ctx.raining == true then return "rain" end
    if ctx.cold == true then return "cold" end
    if ctx.isNightOrDusk == true then return "night" end
    if ctx.tired == true then return "tired" end
    return nil
end

function Composer.Register(id, blueprint)
    id = Composer.Trim(id)
    if id == "" or type(blueprint) ~= "table" then return false end
    BLUEPRINTS[id] = blueprint
    return true
end

function Composer.Get(id)
    return BLUEPRINTS[Composer.Trim(id)]
end

function Composer.List()
    local ids = {}
    for id in pairs(BLUEPRINTS) do ids[#ids + 1] = id end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(ids, sortAsc)
    else
        table.sort(ids, sortAsc)
    end
    return ids
end

local function matchesWhen(when, ctx)
    if type(when) ~= "table" then return true end
    for key, expected in pairs(when) do
        local actual = ctx[key]
        if type(expected) == "table" then
            local matchedAny = false
            for i = 1, #expected do
                if actual == expected[i] then matchedAny = true; break end
            end
            if not matchedAny then return false end
        elseif actual ~= expected then
            return false
        end
    end
    return true
end

local function selectShape(blueprint, ctx)
    local shapes = blueprint.shapes
    if type(shapes) ~= "table" or #shapes == 0 then return "default" end
    for i = 1, #shapes do
        local s = shapes[i]
        if type(s) == "table" and matchesWhen(s.when, ctx) then
            return s.id or "default"
        end
    end
    return "default"
end

function Composer.NormalizeContext(rawCtx)
    local ctx = {}
    if type(rawCtx) == "table" then
        for k, v in pairs(rawCtx) do ctx[k] = v end
    end
    local eff, delta, hasForthcoming, hasGuarded =
        Disclosure.EffectiveFamiliarity(ctx.familiarity, ctx.traits)
    ctx.familiarity = tonumber(ctx.familiarity) or 0
    ctx.effectiveFamiliarity = eff
    ctx.disclosureDelta = delta
    ctx.isForthcoming = hasForthcoming
    ctx.isGuarded = hasGuarded
    ctx.stance = Composer.ResolveStance(ctx)
    ctx.channelMedium = ctx.channelMedium or "in_person"
    ctx.turnIndex = tonumber(ctx.turnIndex) or 0
    return ctx
end

function Composer.Compose(blueprintID, rawCtx, depth)
    depth = tonumber(depth) or 0
    if depth > 2 then
        return { reply = "", blueprintID = blueprintID, disclosedFacts = {}, usedClauseIDs = {} }
    end
    local blueprint = Composer.Get(blueprintID)
    if not blueprint then
        return nil, "blueprint_not_found"
    end
    local ctx = (depth == 0) and Composer.NormalizeContext(rawCtx) or rawCtx
    if type(blueprint.prepare) == "function" then
        ctx = blueprint.prepare(ctx) or ctx
    end

    local shape = selectShape(blueprint, ctx)
    local slots = (type(blueprint.slots) == "table" and (blueprint.slots[shape] or blueprint.slots.default)) or {}
    local tokens = (type(blueprint.buildTokens) == "function" and blueprint.buildTokens(ctx, shape)) or ctx.tokens or {}
    local defaultPool = (type(blueprint.resolvePool) == "function" and blueprint.resolvePool(ctx, shape)) or blueprint.pool
    local maxClauses = math.min(Composer.MAX_CLAUSES, tonumber(blueprint.maxClauses) or Composer.MAX_CLAUSES)
    local baseSeed = tostring(ctx.seed or ctx.actorID or "npc") .. ":" .. tostring(blueprintID) .. ":t" .. tostring(ctx.turnIndex)

    local clauses = {}
    local usedClauseIDs = {}
    local disclosedFacts = {}
    local envHookUsed = nil
    local teammateRef = nil
    local regionDisclosed = false

    local function appendClause(text, id, fact)
        local rendered = Composer.RenderTokens(text, tokens)
        if rendered == "" then return false end
        clauses[#clauses + 1] = rendered
        if id then usedClauseIDs[#usedClauseIDs + 1] = id end
        if fact then disclosedFacts[fact] = true end
        return true
    end

    local function evalSlot(slot, saltPrefix)
        if #clauses >= maxClauses or type(slot) ~= "table" then return false end
        if slot.requires and not ctx[slot.requires] then return false end
        if slot.when and not matchesWhen(slot.when, ctx) then return false end

        local chance = slot.chance
        if type(slot.chance) == "function" then chance = slot.chance(ctx) end
        if chance ~= nil and not Composer.ShouldEmit(baseSeed, saltPrefix, chance) then
            return false
        end

        -- Composable sub-blueprint reference
        if slot.ref == Composer.ENV_HOOK_POOL then
            local hookTopic = Composer.PickEnvHookTopic(ctx)
            if not hookTopic then return false end
            local text, id = Composer.SelectClause(Composer.ENV_HOOK_POOL, hookTopic, ctx.stance, ctx, baseSeed .. ":" .. saltPrefix, nil)
            if text and appendClause(text, id, nil) then
                envHookUsed = hookTopic
                return true
            end
            return false
        elseif slot.ref then
            local subRes = Composer.Compose(slot.ref, ctx, depth + 1)
            if subRes and type(subRes.reply) == "string" and subRes.reply ~= "" then
                clauses[#clauses + 1] = subRes.reply
                for _, cid in ipairs(subRes.usedClauseIDs or {}) do
                    usedClauseIDs[#usedClauseIDs + 1] = cid
                end
                for fk, fv in pairs(subRes.disclosedFacts or {}) do
                    if fv then disclosedFacts[fk] = true end
                end
                if subRes.teammateRef then teammateRef = subRes.teammateRef end
                if subRes.regionDisclosed then regionDisclosed = true end
                return true
            end
            return false
        end

        -- Choose at most `limit` eligible entries from `oneOf`
        if type(slot.oneOf) == "table" then
            local eligible = {}
            for i = 1, #slot.oneOf do
                local opt = slot.oneOf[i]
                if type(opt) == "table"
                    and (not opt.requires or ctx[opt.requires])
                    and (not opt.when or matchesWhen(opt.when, ctx))
                then
                    eligible[#eligible + 1] = opt
                end
            end
            if #eligible == 0 then return false end
            local startIdx = (Composer.MixHash(Composer.Hash(baseSeed .. ":" .. saltPrefix)) % #eligible) + 1
            local chosen = eligible[startIdx]
            return evalSlot(chosen, saltPrefix .. ":opt")
        end

        local topic = slot.topic
        if type(slot.byAskCount) == "table" then
            local count = math.max(1, math.min(#slot.byAskCount, tonumber(ctx.askCount) or 1))
            topic = slot.byAskCount[count]
        end
        local targetPool = slot.pool or defaultPool
        if not targetPool or not topic then return false end
        local text, id = Composer.SelectClause(targetPool, topic, ctx.stance, ctx, baseSeed .. ":" .. saltPrefix, slot.fallback)
        if text then
            local ok = appendClause(text, id, slot.fact)
            if ok and slot.marksRegion then regionDisclosed = true end
            if ok and slot.marksTeammate and type(ctx.teammate) == "table" then
                teammateRef = {
                    actorID = ctx.teammate.actorID,
                    name = ctx.teammate.firstName or ctx.teammate.name,
                    roleID = ctx.teammate.roleID,
                    roleLabel = ctx.teammate.roleLabel,
                }
            end
            return ok
        end
        return false
    end

    for i = 1, #slots do
        evalSlot(slots[i], "s" .. tostring(i))
        if #clauses >= maxClauses then break end
    end

    local reply = Composer.JoinClauses(clauses)
    if reply == "" and blueprint.fallback then
        reply = Composer.EnsureSentence(Composer.RenderTokens(blueprint.fallback, tokens))
    end

    local result = {
        reply = reply,
        blueprintID = blueprintID,
        shape = shape,
        stance = ctx.stance,
        poolID = defaultPool,
        disclosedFacts = disclosedFacts,
        teammateRef = teammateRef,
        regionDisclosed = regionDisclosed,
        envHookUsed = envHookUsed,
        usedClauseIDs = usedClauseIDs,
        effectiveFamiliarity = ctx.effectiveFamiliarity,
    }
    if type(blueprint.finalize) == "function" then
        result = blueprint.finalize(result, ctx) or result
    end
    return result
end

return Composer
