-- ConvoEngine: hand-written
-- Bounded clause composition & 3-slot micro-clause assembler for ConvoEngine realization.
-- Pure Kahlua2-safe Lua 5.1; <= 240 LOC.

local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"

local ClausePlan = {
    MAX_CLAUSES = 3,
    MAX_MODIFIERS = 4,
    MAX_REFERENTS = 4,
    TERSE_MAX_WORDS = 14,
}

local RELATIONS = {
    ADD = true, CONTRAST = true, CAUSE = true, CONSEQUENCE = true,
    SEQUENCE = true, CONDITION = true, EXPLANATION = true,
}

local function trim(s)
    return type(s) == "string" and (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", "")) or ""
end

local function countWords(s)
    local n = 0
    for _ in string.gmatch(tostring(s or ""), "%S+") do n = n + 1 end
    return n
end

local function ensureSentenceEnd(s)
    local t = trim(s)
    if t == "" then return "" end
    -- Strip trailing ellipsis down to single period so joined clauses never emit double punctuation.
    t = string.gsub(t, "%.%.+$", ".")
    local last = string.sub(t, -1)
    if last ~= "." and last ~= "!" and last ~= "?" then
        t = t .. "."
    end
    return t
end

local function capitalizeFirst(s)
    local t = trim(s)
    if t == "" then return "" end
    return string.upper(string.sub(t, 1, 1)) .. string.sub(t, 2)
end

local function semanticID(value)
    return type(value) == "string" and #value <= 96 and string.match(value, "^[%w_.:%-]+$") ~= nil
end

local function copyReferent(value)
    if type(value) ~= "table" or not semanticID(value.id) or not semanticID(value.kind) then return nil end
    return { id = value.id, kind = value.kind }
end

local function remember(focus, referent)
    for i = 1, #focus do
        local prior = focus[i]
        if prior.id == referent.id and prior.kind == referent.kind then table.remove(focus, i); break end
    end
    if #focus >= ClausePlan.MAX_REFERENTS then table.remove(focus, 1) end
    focus[#focus + 1] = referent
end

local function referenceMode(focus, referent)
    local count, found = 0, false
    for i = 1, #focus do
        if focus[i].kind == referent.kind then
            count = count + 1
            if focus[i].id == referent.id then found = true end
        end
    end
    if count == 1 and found then return "reference" end
    return "explicit", count > 1 and "REFERENCE_AMBIGUOUS" or nil
end

function ClausePlan.Normalize(spec)
    if type(spec) ~= "table" or type(spec.clauses) ~= "table"
        or #spec.clauses == 0 or #spec.clauses > ClausePlan.MAX_CLAUSES then
        return nil, "clause_count_invalid"
    end
    local plan = { clauses = {}, focus = {} }
    local focus = spec.focus or {}
    if type(focus) ~= "table" or #focus > ClausePlan.MAX_REFERENTS then return nil, "focus_invalid" end
    for i = 1, #focus do
        local referent = copyReferent(focus[i])
        if not referent then return nil, "referent_invalid" end
        remember(plan.focus, referent)
    end

    local modifierCount = 0
    for i = 1, #spec.clauses do
        local clause = spec.clauses[i]
        if type(clause) ~= "table" or not semanticID(clause.strategy) then return nil, "clause_invalid" end
        if (i == 1 and clause.relation ~= nil) or (i > 1 and not RELATIONS[clause.relation]) then
            return nil, "relation_invalid"
        end
        local entry = {
            strategy = clause.strategy, relation = clause.relation, modifiers = {}, claims = {},
            referenceAmbiguous = clause.referenceAmbiguous == true,
        }
        for _, field in ipairs({ "introduces", "reference" }) do
            if clause[field] ~= nil then
                entry[field] = copyReferent(clause[field])
                if not entry[field] then return nil, "referent_invalid" end
            end
        end
        local modifiers, claims = clause.modifiers or {}, clause.claims or {}
        if type(modifiers) ~= "table" or modifierCount + #modifiers > ClausePlan.MAX_MODIFIERS then
            return nil, "modifier_count_invalid"
        end
        for j = 1, #modifiers do
            if not semanticID(modifiers[j]) then return nil, "modifier_invalid" end
            entry.modifiers[j] = modifiers[j]
        end
        modifierCount = modifierCount + #modifiers
        if type(claims) ~= "table" or #claims > 4 then return nil, "claim_count_invalid" end
        for j = 1, #claims do
            if not semanticID(claims[j]) then return nil, "claim_invalid" end
            entry.claims[j] = claims[j]
        end
        plan.clauses[i] = entry
    end
    return plan
end

function ClausePlan.Realize(plan, renderClause, renderRelation)
    local focus, clauses, relations, text = {}, {}, {}, nil
    for i = 1, #plan.focus do focus[i] = plan.focus[i] end
    for i = 1, #plan.clauses do
        local clause, mode, diagnostic = plan.clauses[i], nil, nil
        if clause.referenceAmbiguous then
            mode, diagnostic = "explicit", "REFERENCE_AMBIGUOUS"
        elseif clause.reference then
            mode, diagnostic = referenceMode(focus, clause.reference)
        end
        local result, failure = renderClause(clause, mode, i)
        if not result then return nil, failure end
        clauses[i] = {
            constructionID = result.constructionID, lexemeIDs = result.lexemeIDs,
            claims = clause.claims, modifiers = clause.modifiers,
            introduces = clause.introduces, refersTo = clause.reference,
            referenceMode = mode, diagnostic = diagnostic,
        }
        if i == 1 then
            text = result.text
        else
            local joined, why = renderRelation(clause.relation, text, result.text)
            if not joined then return nil, why end
            text = joined.text
            relations[#relations + 1] = {
                relation = clause.relation, realizedRelation = joined.realizedRelation,
                constructionID = joined.constructionID,
            }
        end
        if clause.introduces then remember(focus, clause.introduces) end
    end
    return { text = text, clauses = clauses, relations = relations, focus = focus }
end

-- Resolves speaker verbosity & combat clause budget:
--   * terse or inCombat: 1-2 clauses, <= 14 words (no closer)
--   * normal: up to 2 clauses
--   * chatty + calm: up to 3 clauses
function ClausePlan.ResolveBudget(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local verb = string.lower(tostring(ctx.verbosity or "normal"))
    local inCombat = (ctx.inCombat == true or ctx.combat == true or tostring(ctx.activity or "") == "combat")
    local strongPanicOrRage = (tostring(ctx.feelingIntensity or "") == "strong"
        and (tostring(ctx.feeling or "") == "afraid" or tostring(ctx.feeling or "") == "angry"))
    if inCombat or verb == "terse" then
        return {
            verbosity = inCombat and "combat" or "terse",
            maxClauses = 2,
            maxWords = ClausePlan.TERSE_MAX_WORDS,
            allowOpener = true,
            allowCloser = false,
        }
    end
    if verb == "chatty" and not strongPanicOrRage then
        return {
            verbosity = "chatty",
            maxClauses = 3,
            maxWords = nil,
            allowOpener = true,
            allowCloser = true,
        }
    end
    return {
        verbosity = "normal",
        maxClauses = 2,
        maxWords = nil,
        allowOpener = true,
        allowCloser = true,
    }
end

-- Bounded 3-slot micro-clause assembler:
-- [PAD/Voice Opener] + [Core Fact / Remedy / Readback] + [Personality/Role Closer].
function ClausePlan.Assemble3Slot(spec, ctx)
    spec = type(spec) == "table" and spec or {}
    local budget = ClausePlan.ResolveBudget(ctx)
    local core = ensureSentenceEnd(capitalizeFirst(spec.body or spec.core or ""))
    if core == "" then return nil, "empty_core" end

    local opener = trim(spec.opener or "")
    local closer = trim(spec.closer or "")
    if opener ~= "" then opener = ensureSentenceEnd(capitalizeFirst(opener)) end
    if closer ~= "" then closer = ensureSentenceEnd(capitalizeFirst(closer)) end

    -- Deduplicate opener/closer that already appear at head/tail of core.
    local coreLow = string.lower(core)
    if opener ~= "" then
        local opStem = string.lower(string.gsub(opener, "[%.%!%?]+$", ""))
        if opStem == "" or string.find(coreLow, opStem, 1, true) == 1 then opener = "" end
    end
    if closer ~= "" then
        local clStem = string.lower(string.gsub(closer, "[%.%!%?]+$", ""))
        if clStem == "" or string.find(coreLow, clStem, 1, true) ~= nil then closer = "" end
    end

    local clauses = {}
    local useOpener = (budget.allowOpener and opener ~= "")
    local useCloser = (budget.allowCloser and closer ~= "")

    if budget.maxWords ~= nil then
        useCloser = false
        local coreWords = countWords(core)
        if useOpener and (coreWords + countWords(opener) > budget.maxWords) then
            useOpener = false
        end
    elseif budget.maxClauses == 2 and useOpener and useCloser then
        if spec.preferCloser == true then useOpener = false else useCloser = false end
    end

    if useOpener then clauses[#clauses + 1] = opener end
    clauses[#clauses + 1] = core
    if useCloser and #clauses < budget.maxClauses then clauses[#clauses + 1] = closer end

    local joined = SurfaceLexicon.PolishSurface(table.concat(clauses, " "))
    -- Strictly scrub any lingering double periods (".." / "...") in assembled 3-slot replies.
    joined = string.gsub(joined, "%.%.+", ".")
    return {
        text = joined,
        clauses = clauses,
        clauseCount = #clauses,
        wordCount = countWords(joined),
        openerUsed = useOpener,
        closerUsed = useCloser and (#clauses == (useOpener and 3 or 2)),
        verbosity = budget.verbosity,
    }, "assembled"
end

return ClausePlan
