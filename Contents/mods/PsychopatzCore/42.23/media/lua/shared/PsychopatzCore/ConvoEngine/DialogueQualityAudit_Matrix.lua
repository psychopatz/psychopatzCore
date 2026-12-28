-- DialogueQualityAudit_Matrix: 8-persona probe matrix and distinctness checks.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local SocialBonds = PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Audit = PsychopatzCore.ConvoEngine.DialogueQualityAudit

function Audit.BuildPersonaMatrix()
    local specs = {
        {
            id = "stranger_firstmeet",
            spec = {
                actorID = "probe_1", isFirstMeet = true,
                relationship = { approval = 0, respect = 0, familiarity = 0, state = "unknown" },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "colonist_following_admire",
            spec = {
                actorID = "probe_2", isColonist = true, isCompanion = true, sameFaction = true,
                relationship = { approval = 85, respect = 80, familiarity = 70, state = "friend" },
                liveState = { orderKind = "follow", followState = { mode = "follow_hold" } },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "colonist_following_despise",
            spec = {
                actorID = "probe_3", isColonist = true, isCompanion = true, sameFaction = true,
                relationship = { approval = -65, respect = -45, familiarity = 50, state = "enemy" },
                liveState = { orderKind = "follow", followState = { mode = "follow_hold" } },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "family_mother_warm",
            spec = {
                actorID = "probe_4", isColonist = true, isCompanion = true,
                listener = { name = "Elena Patz", isFemale = true },
                relationship = { approval = 90, respect = 75, familiarity = 100, bond = { class = "family", kind = "mother" } },
                channel = "in_person", hour = 10,
            },
        },
        {
            id = "family_father_estranged",
            spec = {
                actorID = "probe_5",
                listener = { name = "Marcus Patz", isFemale = false },
                relationship = { approval = -55, respect = -20, familiarity = 100, bond = { class = "family", kind = "father" } },
                channel = "in_person", hour = 16,
            },
        },
        {
            id = "lover_spouse_warm",
            spec = {
                actorID = "probe_6", isColonist = true,
                listener = { name = "Claire", isFemale = true },
                relationship = { approval = 92, respect = 80, familiarity = 100, bond = { class = "lover", kind = "spouse" } },
                channel = "in_person", hour = 19,
            },
        },
        {
            id = "nemesis_hostile",
            spec = {
                actorID = "probe_7", hostile = true,
                relationship = { approval = -90, respect = -30, familiarity = 60, bond = { class = "enmity", kind = "nemesis" } },
                channel = "in_person", hour = 21,
            },
        },
        {
            id = "trader_radio_weak",
            spec = {
                actorID = "probe_8", role = "trader",
                relationship = { approval = 10, respect = 10, familiarity = 15, state = "neutral" },
                channel = "radio", signalQuality = "weak", hour = 15,
            },
        },
    }
    local out = {}
    for i = 1, #specs do
        local ctx, tokens = SocialBonds.BuildDialogueContext(specs[i].spec)
        tokens["target.name"] = "Leo"
        tokens["slot.killer.name"] = "Vance"
        tokens["slot.faction.name"] = "Patz Collective"
        tokens["slot.item"] = "Bandage"
        tokens["slot.toll.amount"] = "50"
        tokens["slot.location"] = "West Point"
        tokens["slot.gossip_time"] = "yesterday"
        ctx.tokens = tokens
        out[i] = { id = specs[i].id, ctx = ctx, tokens = tokens }
    end
    return out
end

function Audit.ProbePoolDistinctness(poolID, matrix)
    matrix = matrix or Audit.BuildPersonaMatrix()
    local seenVariants = {}
    local seenLines = {}
    local uniqueVariants, uniqueLines = 0, 0
    local hits = {}
    local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
    dlg.ResetAntiRepeat()
    for i = 1, #matrix do
        local p = matrix[i]
        local line, vid = dlg.Select(poolID, p.ctx, p.tokens, "probe:" .. p.id)
        hits[p.id] = { variantID = vid, line = line }
        if vid and not seenVariants[vid] then
            seenVariants[vid] = true
            uniqueVariants = uniqueVariants + 1
        end
        if type(line) == "string" and line ~= "" and not seenLines[line] then
            seenLines[line] = true
            uniqueLines = uniqueLines + 1
        end
    end
    return {
        poolID = poolID,
        personaCount = #matrix,
        uniqueVariants = uniqueVariants,
        uniqueLines = uniqueLines,
        hits = hits,
    }
end

local Util = require "PsychopatzCore/Collections/PC_Util"

local FAMILY_TO_STANCE = {
    positive = "positive",
    vulnerable = "negative",
    aversive = "negative",
    baseline = "neutral",
}

local function byUpgradePriority(a, b)
    if a.highFrequency ~= b.highFrequency then return a.highFrequency end
    if a.hasExplicitFeeling ~= b.hasExplicitFeeling then return not a.hasExplicitFeeling end
    if a.uniqueVariants ~= b.uniqueVariants then return a.uniqueVariants < b.uniqueVariants end
    return tostring(a.poolID) < tostring(b.poolID)
end

-- Builds a deterministic 12-feeling probe matrix covering all 4 families so any
-- pool across Core/DT/PH can be audited for emotional coverage and flatness.
function Audit.BuildFeelingMatrix(options)
    options = type(options) == "table" and options or {}
    local feelings = Audit.CANONICAL_FEELINGS or {}
    local famMap = Audit.FEELING_TO_FAMILY or {}
    local out = {}
    for i = 1, #feelings do
        local f = feelings[i]
        local fam = famMap[f] or "baseline"
        local stance = FAMILY_TO_STANCE[fam] or "neutral"
        local rel = {
            approval = (fam == "positive" and 45) or (fam == "aversive" and -40) or 0,
            respect = (f == "proud" and 50) or (f == "disgust" and -35) or 10,
            familiarity = (f == "suspicious" and 0) or 30,
            state = (fam == "positive" and "friend") or (f == "angry" and "enemy") or "neutral",
        }
        local ctx, tokens = SocialBonds.BuildDialogueContext({
            actorID = "feeling_probe_" .. f,
            role = options.role,
            relationship = rel,
            channel = options.channel or "in_person",
            hour = 14,
        })
        ctx.feeling = f
        ctx.feelingFamily = fam
        ctx.feelingIntensity = options.intensity or "moderate"
        ctx.stance = stance
        ctx.voiceRegister = options.voiceRegister or "warm"
        tokens["target.name"] = "Leo"
        tokens["slot.item"] = "Bandage"
        tokens["slot.location"] = "West Point"
        tokens["slot.price"] = "$25"
        ctx.tokens = tokens
        out[i] = {
            id = f,
            feeling = f,
            feelingFamily = fam,
            ctx = ctx,
            tokens = tokens,
        }
    end
    return out
end

-- Probes a single pool across all 12 canonical feelings and classifies each hit
-- as exact (variant matched `when.feeling`), family (matched `when.feelingFamily`),
-- or fallback (matched stance/generic fallback).
function Audit.ProbePoolFeelings(poolID, matrix)
    matrix = matrix or Audit.BuildFeelingMatrix()
    local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
    local pool = dlg._pools and dlg._pools[poolID] or nil
    local byId = {}
    if pool and type(pool.variants) == "table" then
        for i = 1, #pool.variants do
            local v = pool.variants[i]
            if v and v.id then byId[v.id] = v end
        end
    end

    local seenVariants, seenLines = {}, {}
    local uniqueVariants, uniqueLines = 0, 0
    local exactHits, familyHits, fallbackHits = 0, 0, 0
    local coveredFeelings, missingFeelings = {}, {}
    local hits = {}

    dlg.ResetAntiRepeat()
    for i = 1, #matrix do
        local p = matrix[i]
        local line, vid = dlg.Select(poolID, p.ctx, p.tokens, "fprobe:" .. p.feeling)
        local v = vid and byId[vid] or nil
        local w = v and type(v.when) == "table" and v.when or nil
        local matchKind = "fallback"
        if w and w.feeling ~= nil then
            matchKind = "exact"
            exactHits = exactHits + 1
            coveredFeelings[#coveredFeelings + 1] = p.feeling
        elseif w and w.feelingFamily ~= nil then
            matchKind = "family"
            familyHits = familyHits + 1
            missingFeelings[#missingFeelings + 1] = p.feeling
        else
            fallbackHits = fallbackHits + 1
            missingFeelings[#missingFeelings + 1] = p.feeling
        end
        hits[p.feeling] = { variantID = vid, matchKind = matchKind, line = line }
        if vid and not seenVariants[vid] then
            seenVariants[vid] = true
            uniqueVariants = uniqueVariants + 1
        end
        if type(line) == "string" and line ~= "" and not seenLines[line] then
            seenLines[line] = true
            uniqueLines = uniqueLines + 1
        end
    end

    return {
        poolID = poolID,
        exactHits = exactHits,
        familyHits = familyHits,
        fallbackHits = fallbackHits,
        uniqueVariants = uniqueVariants,
        uniqueLines = uniqueLines,
        coveredFeelings = coveredFeelings,
        missingFeelings = missingFeelings,
        hits = hits,
    }
end

local UTILITY_POOL_PREFIXES = {
    "ui.suggestion.",
    "command.player.",
    "emote.player.",
}

local function inferFeelingPolicy(pid, dlg)
    local meta = dlg and type(dlg.PoolMeta) == "function" and dlg.PoolMeta(pid) or nil
    if type(meta) == "table" and type(meta.feelingPolicy) == "string" and meta.feelingPolicy ~= "" then
        return meta.feelingPolicy
    end
    if pid == "feeling.opener" or pid == "feeling.reaction" then
        return "strict_12"
    end
    for i = 1, #UTILITY_POOL_PREFIXES do
        local pref = UTILITY_POOL_PREFIXES[i]
        if string.sub(pid, 1, #pref) == pref then
            return "utility"
        end
    end
    return "interactive"
end

local function inspectAuthoredFeelings(pool)
    local exactSet, famSet = {}, {}
    local exactCount, famCount = 0, 0
    if type(pool) ~= "table" or type(pool.variants) ~= "table" then
        return exactSet, famSet, 0, 0
    end
    local validFeelings = Audit.FEELING_TO_FAMILY or {}
    local validFamilies = Audit.CANONICAL_FEELING_FAMILIES or {}
    local function addVal(val, dst, validTbl)
        if type(val) == "table" then
            for i = 1, #val do
                local k = string.lower(tostring(val[i] or ""))
                if k ~= "" and validTbl[k] and not dst[k] then dst[k] = true end
            end
        elseif type(val) == "string" and val ~= "" then
            local k = string.lower(val)
            if validTbl[k] and not dst[k] then dst[k] = true end
        end
    end
    for i = 1, #pool.variants do
        local v = pool.variants[i]
        local w = type(v) == "table" and type(v.when) == "table" and v.when or nil
        if w then
            if w.feeling ~= nil then addVal(w.feeling, exactSet, validFeelings) end
            if w.feelingFamily ~= nil then addVal(w.feelingFamily, famSet, validFamilies) end
        end
    end
    for _ in pairs(exactSet) do exactCount = exactCount + 1 end
    for _ in pairs(famSet) do famCount = famCount + 1 end
    return exactSet, famSet, exactCount, famCount
end

-- Scans registered pools (optionally filtered by owner or prefix list) and returns
-- a compact 12-feeling coverage matrix + policy-aware prioritized upgrade backlog.
function Audit.AuditFeelingCoverage(options)
    options = type(options) == "table" and options or {}
    local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
    local ownerFilter = options.owner
    local prefixes = type(options.prefixes) == "table" and options.prefixes or nil
    local matrix = Audit.BuildFeelingMatrix(options)
    local isHighFreq = Audit.Internal and Audit.Internal.IsHighFrequencyPool
    local famMap = Audit.FEELING_TO_FAMILY or {}

    local perFeeling = {}
    local feelings = Audit.CANONICAL_FEELINGS or {}
    for i = 1, #feelings do
        perFeeling[feelings[i]] = { exact = 0, family = 0, fallback = 0 }
    end

    local poolCount = 0
    local eligiblePools = 0
    local exemptPools = 0
    local composedPools = 0
    local feelingAwarePools = 0
    local flatPools = 0
    local rows = {}

    for _, pid in ipairs(dlg.ListPools()) do
        if not string.find(pid, "%.opening$", 1)
            and not string.find(pid, "%.reply%.", 1)
            and not string.find(pid, "%.ending%.", 1)
        then
            local pool = dlg._pools and dlg._pools[pid] or nil
            local owner = pool and pool.variants and pool.variants[1] and pool.variants[1].owner or "unknown"
            local matchOwner = (not ownerFilter or owner == ownerFilter)
            local matchPrefix = true
            if prefixes and #prefixes > 0 then
                matchPrefix = false
                for pi = 1, #prefixes do
                    local pref = prefixes[pi]
                    if string.sub(pid, 1, #pref) == pref then matchPrefix = true; break end
                end
            end
            if matchOwner and matchPrefix then
                poolCount = poolCount + 1
                local policy = inferFeelingPolicy(pid, dlg)
                if policy == "utility" then
                    exemptPools = exemptPools + 1
                elseif policy == "composed" then
                    composedPools = composedPools + 1
                    exemptPools = exemptPools + 1
                else
                    eligiblePools = eligiblePools + 1
                    local probe = Audit.ProbePoolFeelings(pid, matrix)
                    local authoredExact, authoredFam, aExactN, aFamN = inspectAuthoredFeelings(pool)
                    local hasExplicit = (probe.exactHits > 0 or probe.familyHits > 0 or aExactN > 0 or aFamN > 0)
                    if hasExplicit then feelingAwarePools = feelingAwarePools + 1 end
                    if probe.uniqueVariants <= 1 and not hasExplicit then flatPools = flatPools + 1 end
                    local effExact, effFam = 0, 0
                    for fi = 1, #feelings do
                        local f = feelings[fi]
                        local h = probe.hits[f]
                        local bucket = perFeeling[f]
                        if (h and h.matchKind == "exact") or authoredExact[f] then
                            bucket.exact = bucket.exact + 1
                            effExact = effExact + 1
                        elseif (h and h.matchKind == "family") or authoredFam[famMap[f] or ""] then
                            bucket.family = bucket.family + 1
                            effFam = effFam + 1
                        else
                            bucket.fallback = bucket.fallback + 1
                        end
                    end
                    rows[#rows + 1] = {
                        poolID = pid,
                        owner = owner,
                        policy = policy,
                        highFrequency = (type(isHighFreq) == "function") and isHighFreq(pid) or false,
                        hasExplicitFeeling = hasExplicit,
                        exactHits = effExact,
                        familyHits = effFam,
                        uniqueVariants = probe.uniqueVariants,
                        missingCount = math.max(0, #feelings - effExact - effFam),
                    }
                end
            end
        end
    end

    Util.sort(rows, byUpgradePriority)
    local topN = tonumber(options.backlogLimit) or 20
    local upgradeBacklog = {}
    for i = 1, #rows do
        if #upgradeBacklog >= topN then break end
        local r = rows[i]
        if not r.hasExplicitFeeling or (r.policy == "strict_12" and r.exactHits < #feelings) then
            upgradeBacklog[#upgradeBacklog + 1] = r
        end
    end

    return {
        poolCount = poolCount,
        eligiblePools = eligiblePools,
        exemptPools = exemptPools,
        composedPools = composedPools,
        feelingAwarePools = feelingAwarePools,
        flatPools = flatPools,
        perFeeling = perFeeling,
        upgradeBacklog = upgradeBacklog,
    }
end

local PROFANITY_PROBES = {
    { id = "idiot", pool = "social.act.insult", term = "idiot", form = "noun", kind = "intelligence", severity = "mild", mirrorable = true },
    { id = "useless", pool = "social.act.insult", term = "useless", form = "adj", kind = "competence", severity = "moderate", mirrorable = true },
    { id = "piece_of_shit", pool = "social.act.insult", term = "piece of shit", form = "phrase", kind = "vulgar", severity = "severe", mirrorable = true },
    { id = "hate_speech_synthetic", pool = "social.act.hate_speech", term = "SYNTH_SLUR_TOKEN", form = "noun", kind = "hate_speech", severity = "severe", mirrorable = false },
}

local BAD_ENGLISH_PATTERNS = {
    "%f[%a]a idiot%f[%A]",
    "%f[%a]an coward%f[%A]",
    "%f[%a]the useless here%f[%A]",
    "%f[%a]a useless%f[%A]",
    "%f[%a]an idiot here%f[%A]",
}

-- Deterministic grammar & zero-slur-echo audit across the 8-persona matrix.
function Audit.ProbeProfanityMatrix(matrix)
    matrix = matrix or Audit.BuildPersonaMatrix()
    local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
    local findings = {}
    local checked = 0

    for pi = 1, #PROFANITY_PROBES do
        local probe = PROFANITY_PROBES[pi]
        for mi = 1, #matrix do
            local p = matrix[mi]
            local ctx = {}
            for k, v in pairs(p.ctx) do ctx[k] = v end
            ctx.insultForm = probe.form
            ctx.insultKind = probe.kind
            ctx.insultSeverity = probe.severity
            ctx.insultMirrorable = probe.mirrorable
            local tokens = {}
            for k, v in pairs(p.tokens) do tokens[k] = v end
            if probe.mirrorable then
                tokens["slot.insult_term"] = probe.term
            else
                tokens["slot.insult_term"] = nil
            end
            ctx.tokens = tokens
            checked = checked + 1
            local line = dlg.Select(probe.pool, ctx, tokens, "prof_probe:" .. probe.id .. ":" .. p.id)
            if type(line) == "string" then
                if string.find(line, "{slot%.", 1, false) then
                    findings[#findings + 1] = { kind = "unexpanded_slot", probe = probe.id, persona = p.id, line = line }
                end
                local low = string.lower(line)
                if probe.kind == "hate_speech" and string.find(low, string.lower(probe.term), 1, true) then
                    findings[#findings + 1] = { kind = "slur_echo", probe = probe.id, persona = p.id, line = line }
                end
                for bi = 1, #BAD_ENGLISH_PATTERNS do
                    if string.find(low, BAD_ENGLISH_PATTERNS[bi]) then
                        findings[#findings + 1] = { kind = "bad_grammar", probe = probe.id, persona = p.id, line = line }
                    end
                end
            end
        end
    end

    return {
        ok = #findings == 0,
        checked = checked,
        findings = findings,
    }
end
