-- Deterministic, zero-LLM Dialogue & Story Quality, Depth, Variety, and
-- Distinctness Auditor for PsychopatzCore, DynamicTrading, and ProjectHoomans.
--
-- Checks 6 dimensions in < 50ms:
--   1. Story Branching Depth & Parity (>= 3 choices, depth >= 2, aiBias, say, effects/actions)
--   2. Pool Variety & Repetition Budget (variant count, line variety, distinct line floor)
--   3. Stance, Trait & Bond Coverage (positive/neutral/negative + bond/quadrant predicates)
--   4. 8-Persona Context-Matrix Distinctness Probe (catches shadowed predicates!)
--   5. Copy-Paste & Prose Hygiene (duplicates, meta-UI leaks, non-1993 slang, legacy tokens, non-ASCII)
--   6. Per-item 0..100 Quality Scoreboard + Ranked Hit-List for incremental polish
--
-- Kahlua2-safe Lua 5.1 (zero `next()`, zero `goto`, zero bitops).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Audit = PsychopatzCore.ConvoEngine.DialogueQualityAudit or {}
PsychopatzCore.ConvoEngine.DialogueQualityAudit = Audit

Audit.VERSION = 1

-- Forbidden non-1993 Knox Country terms (word-bounded lowercase match).
Audit.FORBIDDEN_SLANG = {
    "caps",
    "mercenary",
    "mercenaries",
    "gold coins",
    "mana",
    "hp",
    "quest log",
}

-- Meta-UI phrasing patterns that should never appear inside spoken `say` / `lines`.
Audit.META_UI_PATTERNS = {
    "^tell them to ",
    "^ask them ",
    "^ask about ",
    "^yes%. i understand ",
    "^click ",
    "^select ",
    "^choose ",
}

-- Legacy deprecated token prefixes/suffixes forbidden by the canonical standard.
Audit.LEGACY_TOKEN_PATTERNS = {
    "^addressee%.",
    "^victim%.",
    "^thief%.",
    "^lost%.",
    "^delegate%.",
    "^slot%.item%.name$",
    "^slot%.loot%.name$",
    "^location%.phrase$",
    "^place%.name$",
    "^slot%.gossip_location$",
    "%.sub$",
    "%.obj$",
    "%.pos$",
    "%.poss$",
    "%.ref$",
    "%.subj$",
    "_pronoun$",
}

-- High-frequency pools that players hear repeatedly and need stronger variety.
Audit.HIGH_FREQUENCY_PREFIXES = {
    "actor.opening",
    "actor.farewell",
    "social.departure",
    "social.recruitment",
    "semantic.command.ack",
    "semantic.emote.reply",
    "corpse.",
    "death.",
    "dt.trader.",
}

local function trim(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function hasNonAscii(s)
    if type(s) ~= "string" then return false end
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 9 or (b > 13 and b < 32) or b > 126 then
            return true
        end
    end
    return false
end

local function isRawKeyLeak(s)
    local t = trim(s)
    if t == "" or string.find(t, " ", 1, true) then return false end
    if string.match(t, "^[%w_]+%.[%w_]+%.[%w_%.]+$") then return true end
    if string.match(t, "^UI_[%w_]+$") then return true end
    return false
end

local function isHighFrequencyPool(poolID)
    local id = tostring(poolID or "")
    for i = 1, #Audit.HIGH_FREQUENCY_PREFIXES do
        local pref = Audit.HIGH_FREQUENCY_PREFIXES[i]
        if string.sub(id, 1, #pref) == pref then return true end
    end
    return false
end

local function checkLineHygiene(text, location, outIssues)
    if type(text) ~= "string" or trim(text) == "" then
        outIssues[#outIssues + 1] = { severity = "error", kind = "empty_line", location = location, detail = "empty string" }
        return
    end
    if hasNonAscii(text) then
        outIssues[#outIssues + 1] = { severity = "error", kind = "non_ascii_glyph", location = location, detail = string.sub(text, 1, 72) }
    end
    if isRawKeyLeak(text) then
        outIssues[#outIssues + 1] = { severity = "error", kind = "raw_key_leak", location = location, detail = text }
    end
    local lower = string.lower(trim(text))
    for i = 1, #Audit.META_UI_PATTERNS do
        if string.find(lower, Audit.META_UI_PATTERNS[i]) then
            outIssues[#outIssues + 1] = { severity = "warning", kind = "meta_ui_phrasing", location = location, detail = string.sub(text, 1, 72) }
            break
        end
    end
    for i = 1, #Audit.FORBIDDEN_SLANG do
        local word = Audit.FORBIDDEN_SLANG[i]
        if string.find(" " .. lower .. " ", "[^%w]" .. word .. "[^%w]") then
            outIssues[#outIssues + 1] = { severity = "warning", kind = "forbidden_slang", location = location, detail = word .. " in: " .. string.sub(text, 1, 64) }
        end
    end
    for tok in string.gmatch(text, "{([%w_%.|]+)}") do
        local baseTok = string.match(tok, "^([^|]+)") or tok
        for pi = 1, #Audit.LEGACY_TOKEN_PATTERNS do
            if string.find(baseTok, Audit.LEGACY_TOKEN_PATTERNS[pi]) then
                outIssues[#outIssues + 1] = { severity = "error", kind = "legacy_token", location = location, detail = "{" .. tok .. "}" }
                break
            end
        end
    end
end

---Fixed 8-persona probe matrix for deterministic distinctness checks.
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

---Probes a Dialogue pool across the 8-persona matrix to detect shadowed
---predicates and low effective distinctness.
function Audit.ProbePoolDistinctness(poolID, matrix)
    matrix = matrix or Audit.BuildPersonaMatrix()
    local seenVariants = {}
    local seenLines = {}
    local uniqueVariants, uniqueLines = 0, 0
    local hits = {}
    Dialogue.ResetAntiRepeat()
    for i = 1, #matrix do
        local p = matrix[i]
        local line, vid = Dialogue.Select(poolID, p.ctx, p.tokens, "probe:" .. p.id)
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

---Audits a single Dialogue pool and returns a 0..100 quality score + deficits.
function Audit.ScorePool(poolID, options)
    options = type(options) == "table" and options or {}
    local pool = Dialogue._pools and Dialogue._pools[poolID] or nil
    if not pool then return nil, "pool_not_found" end

    local variants = pool.variants or {}
    local highFreq = isHighFrequencyPool(poolID)
    local issues = {}
    local deficits = {}
    local distinctLines = {}
    local totalLineCount = 0
    local uniqueLineCount = 0
    local duplicateLines = 0
    local hasPos, hasNeg, hasBond, hasTrait = false, false, false, false

    local isMinimal = false
    for vi = 1, #variants do
        local v = variants[vi]
        if v.allowMinimal == true or (type(v.tags) == "table" and (v.tags.minimal == true or v.tags[1] == "minimal")) then
            isMinimal = true
        end
        local w = type(v.when) == "table" and v.when or {}
        if w.stance == "positive" or w.relationQuadrant == "admire" or w.socialStyle ~= nil then
            hasPos = true
        end
        if w.stance == "negative" or w.relationQuadrant == "despise" or w.relationQuadrant == "fear"
            or w.isEstranged == true or w.annoyed == true or w.fed_up == true
        then
            hasNeg = true
        end
        if w.bondClass or w.relBond or w.bondKind or w.relationQuadrant or w.isEstranged ~= nil then
            hasBond = true
        end
        if w.traits or w.notTraits or w.playerTraits then
            hasTrait = true
        end
        local vLines = v.lines or {}
        for li = 1, #vLines do
            local rawText = type(vLines[li]) == "table" and vLines[li].text or vLines[li]
            totalLineCount = totalLineCount + 1
            local loc = tostring(poolID) .. ":" .. tostring(v.id) .. "#" .. tostring(li)
            checkLineHygiene(rawText, loc, issues)
            local norm = string.lower(trim(rawText))
            if norm ~= "" then
                if distinctLines[norm] then
                    duplicateLines = duplicateLines + 1
                    issues[#issues + 1] = { severity = "warning", kind = "duplicate_line", location = loc, detail = string.sub(rawText, 1, 64) }
                else
                    distinctLines[norm] = true
                    uniqueLineCount = uniqueLineCount + 1
                end
            end
        end
    end

    local score = 100
    if not isMinimal then
        if #variants <= 1 then
            score = score - (highFreq and 40 or 25)
            deficits[#deficits + 1] = "single_variant_pool"
        elseif highFreq and #variants < 3 then
            score = score - 20
            deficits[#deficits + 1] = "low_variant_count(" .. tostring(#variants) .. "<3)"
        end
        if uniqueLineCount < (highFreq and 6 or 2) then
            score = score - (highFreq and 20 or 15)
            deficits[#deficits + 1] = "low_line_variety(" .. tostring(uniqueLineCount) .. ")"
        end
        if highFreq and not (hasPos and hasNeg) then
            score = score - 15
            deficits[#deficits + 1] = "missing_stance_contrast"
        end
        if highFreq and not hasBond then
            score = score - 10
            deficits[#deficits + 1] = "no_bond_or_quadrant_awareness"
        end
    end
    if duplicateLines > 0 then
        score = score - math.min(20, duplicateLines * 5)
        deficits[#deficits + 1] = "duplicate_lines(" .. tostring(duplicateLines) .. ")"
    end
    for i = 1, #issues do
        if issues[i].severity == "error" then
            score = score - 25
        end
    end
    if score < 0 then score = 0 end

    return {
        id = poolID,
        kind = "pool",
        owner = variants[1] and variants[1].owner or "unknown",
        highFrequency = highFreq,
        score = score,
        variantCount = #variants,
        totalLines = totalLineCount,
        uniqueLines = uniqueLineCount,
        duplicateLines = duplicateLines,
        hasPos = hasPos,
        hasNeg = hasNeg,
        hasBond = hasBond,
        hasTrait = hasTrait,
        deficits = deficits,
        issues = issues,
    }
end

---Audits a single DialogueStory and returns a 0..100 quality score + deficits.
function Audit.ScoreStory(storyID)
    local s = Stories.Get(storyID)
    if not s or type(s.choices) ~= "table" then return nil, "story_not_found" end

    local issues = {}
    local deficits = {}
    local maxDepthReached = 1
    local totalChoices = 0
    local singleSayRootChoices = 0
    local hasBond = false
    local hasEffectsOrAction = false
    local lowChoiceBranches = 0
    local missingBias = 0
    local missingSay = 0

    -- Check opening variants via registered opening pool
    local openPool = s.openingPoolID and Dialogue._pools and Dialogue._pools[s.openingPoolID] or nil
    local openVariants = openPool and openPool.variants or {}
    for oi = 1, #openVariants do
        local ov = openVariants[oi]
        local ow = type(ov.when) == "table" and ov.when or {}
        if ow.bondClass or ow.relBond or ow.bondKind or ow.relationQuadrant or ow.isEstranged ~= nil then
            hasBond = true
        end
        for li = 1, #(ov.lines or {}) do
            local txt = type(ov.lines[li]) == "table" and ov.lines[li].text or ov.lines[li]
            checkLineHygiene(txt, storyID .. ".opening:" .. tostring(ov.id), issues)
        end
    end

    local function walk(list, depth, path)
        if depth > maxDepthReached then maxDepthReached = depth end
        if s.allowFewChoices ~= true and #list < 3 then
            lowChoiceBranches = lowChoiceBranches + 1
            issues[#issues + 1] = { severity = "error", kind = "fewer_than_3_choices", location = storyID .. ":" .. path, detail = tostring(#list) .. " choices" }
        end
        for i = 1, #list do
            local c = list[i]
            totalChoices = totalChoices + 1
            local cPath = path .. "." .. tostring(c.id or i)
            if type(c.aiBias) ~= "table" then
                missingBias = missingBias + 1
                issues[#issues + 1] = { severity = "error", kind = "missing_ai_bias", location = storyID .. ":" .. cPath, detail = "missing aiBias" }
            end
            if type(c.say) == "string" and trim(c.say) ~= "" then
                checkLineHygiene(c.say, storyID .. ":" .. cPath .. ".say", issues)
                if depth == 1 then singleSayRootChoices = singleSayRootChoices + 1 end
            elseif type(c.say) == "table" and #c.say > 0 then
                for si = 1, #c.say do
                    checkLineHygiene(c.say[si], storyID .. ":" .. cPath .. ".say#" .. tostring(si), issues)
                end
                if depth == 1 and #c.say < 2 then singleSayRootChoices = singleSayRootChoices + 1 end
            else
                missingSay = missingSay + 1
                issues[#issues + 1] = { severity = "error", kind = "missing_say", location = storyID .. ":" .. cPath, detail = "missing spoken say" }
            end
            for _, r in ipairs(c.replies or {}) do
                local rw = type(r.when) == "table" and r.when or {}
                if rw.bondClass or rw.relBond or rw.bondKind or rw.relationQuadrant or rw.isEstranged ~= nil then
                    hasBond = true
                end
                if r.effects ~= nil or r.action ~= nil or r["goto"] ~= nil then
                    hasEffectsOrAction = true
                end
                for li = 1, #(r.lines or {}) do
                    checkLineHygiene(r.lines[li], storyID .. ":" .. cPath .. "->" .. tostring(r.id), issues)
                end
                if type(r.choices) == "table" and #r.choices > 0 then
                    walk(r.choices, depth + 1, cPath .. "->" .. tostring(r.id))
                end
            end
        end
    end

    walk(s.choices, 1, "root")

    local score = 100
    if lowChoiceBranches > 0 then
        score = score - (lowChoiceBranches * 30)
        deficits[#deficits + 1] = "low_choice_branches(" .. tostring(lowChoiceBranches) .. ")"
    end
    if missingBias > 0 then
        score = score - (missingBias * 15)
        deficits[#deficits + 1] = "missing_ai_bias(" .. tostring(missingBias) .. ")"
    end
    if missingSay > 0 then
        score = score - (missingSay * 20)
        deficits[#deficits + 1] = "missing_say(" .. tostring(missingSay) .. ")"
    end
    if maxDepthReached < 2 then
        score = score - 15
        deficits[#deficits + 1] = "single_turn_only"
    end
    if not hasBond then
        score = score - 10
        deficits[#deficits + 1] = "no_bond_or_quadrant_awareness"
    end
    if not hasEffectsOrAction then
        score = score - 15
        deficits[#deficits + 1] = "no_systemic_effects_or_actions"
    end
    if #openVariants < 2 then
        score = score - 10
        deficits[#deficits + 1] = "single_opening_variant"
    end
    if singleSayRootChoices > 0 then
        score = score - math.min(10, singleSayRootChoices * 2)
        deficits[#deficits + 1] = "single_say_root_choices(" .. tostring(singleSayRootChoices) .. ")"
    end
    if score < 0 then score = 0 end

    return {
        id = storyID,
        kind = "story",
        owner = s.owner or "unknown",
        score = score,
        maxDepthReached = maxDepthReached,
        totalChoices = totalChoices,
        openingVariants = #openVariants,
        hasBond = hasBond,
        hasEffectsOrAction = hasEffectsOrAction,
        deficits = deficits,
        issues = issues,
    }
end

---Runs the full deterministic audit across all registered stories and pools.
---options = { owner = "PsychopatzCore"|nil, topWorst = 12, includeProbePools = { ... } }
function Audit.Run(options)
    options = type(options) == "table" and options or {}
    local ownerFilter = options.owner
    local topWorst = tonumber(options.topWorst) or 12

    local storyRows = {}
    local storySum = 0
    local storyErrors = 0
    for _, sid in ipairs(Stories.List()) do
        local row = Audit.ScoreStory(sid)
        if row and (not ownerFilter or row.owner == ownerFilter) then
            storyRows[#storyRows + 1] = row
            storySum = storySum + row.score
            for i = 1, #row.issues do
                if row.issues[i].severity == "error" then storyErrors = storyErrors + 1 end
            end
        end
    end

    local poolRows = {}
    local poolSum = 0
    local poolErrors = 0
    for _, pid in ipairs(Dialogue.ListPools()) do
        -- Skip internal story-owned reply/opening pools (already audited inside ScoreStory).
        if not string.find(pid, "%.opening$", 1)
            and not string.find(pid, "%.reply%.", 1)
            and not string.find(pid, "%.ending%.", 1)
        then
            local row = Audit.ScorePool(pid)
            if row and (not ownerFilter or row.owner == ownerFilter) then
                poolRows[#poolRows + 1] = row
                poolSum = poolSum + row.score
                for i = 1, #row.issues do
                    if row.issues[i].severity == "error" then poolErrors = poolErrors + 1 end
                end
            end
        end
    end

    local function byLowestScore(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return tostring(a.id) < tostring(b.id)
    end
    Util.sort(storyRows, byLowestScore)
    Util.sort(poolRows, byLowestScore)

    local worstStories, worstPools = {}, {}
    for i = 1, math.min(topWorst, #storyRows) do worstStories[i] = storyRows[i] end
    for i = 1, math.min(topWorst, #poolRows) do worstPools[i] = poolRows[i] end

    local probes = {}
    local probeList = type(options.probePools) == "table" and options.probePools
        or { "actor.opening.lead", "actor.farewell.npc", "actor.farewell.player" }
    local matrix = Audit.BuildPersonaMatrix()
    for i = 1, #probeList do
        local pid = probeList[i]
        if Dialogue.HasPool(pid) then
            probes[pid] = Audit.ProbePoolDistinctness(pid, matrix)
        end
    end

    return {
        ok = (storyErrors == 0 and poolErrors == 0),
        storyCount = #storyRows,
        poolCount = #poolRows,
        storyErrors = storyErrors,
        poolErrors = poolErrors,
        avgStoryScore = #storyRows > 0 and math.floor((storySum / #storyRows) * 10 + 0.5) / 10 or 100,
        avgPoolScore = #poolRows > 0 and math.floor((poolSum / #poolRows) * 10 + 0.5) / 10 or 100,
        stories = storyRows,
        pools = poolRows,
        worstStories = worstStories,
        worstPools = worstPools,
        probes = probes,
    }
end

---Evaluates all Tier 0 quality floors and returns { passed, summary, violations, report }.
function Audit.VerifyGate(options)
    options = type(options) == "table" and options or {}
    local minStoryScore = tonumber(options.minStoryScore) or 85
    local minHighFreqScore = tonumber(options.minHighFreqScore) or 80
    local allowDuplicates = options.allowDuplicates == true
    local report = Audit.Run(options)
    local violations = {}

    local function push(msg)
        violations[#violations + 1] = tostring(msg)
    end

    -- 1. Load-time engine diagnostics
    local dlgErrs = (Dialogue._diagnostics and Dialogue._diagnostics.errors) or {}
    for i = 1, #dlgErrs do push("dialogue_diag_error: " .. tostring(dlgErrs[i])) end
    local stErrs = (Stories._diagnostics and Stories._diagnostics.errors) or {}
    for i = 1, #stErrs do push("story_diag_error: " .. tostring(stErrs[i])) end

    -- 2. Story hard errors & minimum quality floor
    for _, s in ipairs(report.stories) do
        for _, iss in ipairs(s.issues) do
            if iss.severity == "error" then
                push(string.format("story_error [%s] %s: %s", iss.kind, iss.location, iss.detail))
            end
        end
        if s.score < minStoryScore then
            push(string.format("story_below_floor [%d<%d] %s (%s): %s",
                s.score, minStoryScore, s.id, s.owner, table.concat(s.deficits, ", ")))
        end
    end

    -- 3. Pool hard errors, duplicate lines, and high-frequency quality floor
    for _, p in ipairs(report.pools) do
        for _, iss in ipairs(p.issues) do
            if iss.severity == "error" then
                push(string.format("pool_error [%s] %s: %s", iss.kind, iss.location, iss.detail))
            elseif iss.kind == "duplicate_line" and not allowDuplicates then
                push(string.format("duplicate_line %s: %s", iss.location, iss.detail))
            end
        end
        if p.highFrequency and p.score < minHighFreqScore then
            push(string.format("high_freq_pool_below_floor [%d<%d] %s (%s): %s",
                p.score, minHighFreqScore, p.id, p.owner, table.concat(p.deficits, ", ")))
        end
    end

    -- 4. 8-persona distinctness probes (when Core pools are loaded)
    local openProbe = report.probes and report.probes["actor.opening.lead"] or nil
    if openProbe and openProbe.uniqueVariants < 7 then
        push(string.format("probe_shadowed actor.opening.lead: %d/8 unique variants (min 7)", openProbe.uniqueVariants))
    end
    local fwProbe = report.probes and report.probes["actor.farewell.npc"] or nil
    if fwProbe and fwProbe.uniqueVariants < 5 then
        push(string.format("probe_shadowed actor.farewell.npc: %d/8 unique variants (min 5)", fwProbe.uniqueVariants))
    end

    local summary = string.format(
        "stories=%d(avg=%.1f) pools=%d(avg=%.1f) violations=%d",
        report.storyCount, report.avgStoryScore, report.poolCount, report.avgPoolScore, #violations
    )
    return {
        passed = (#violations == 0),
        summary = summary,
        violations = violations,
        report = report,
    }
end

return Audit
