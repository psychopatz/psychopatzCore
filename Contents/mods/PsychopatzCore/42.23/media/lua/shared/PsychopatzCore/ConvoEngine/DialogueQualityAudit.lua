-- Deterministic, zero-LLM Dialogue & Story Quality, Depth, Variety, and
-- Distinctness Auditor for PsychopatzCore, DynamicTrading, and ProjectHoomans.
-- Kahlua2-safe Lua 5.1 (zero `next()`, zero `goto`, zero bitops).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Audit = PsychopatzCore.ConvoEngine.DialogueQualityAudit or {}
PsychopatzCore.ConvoEngine.DialogueQualityAudit = Audit
local Internal = Audit.Internal or {}
Audit.Internal = Internal

Audit.VERSION = 1

Audit.FORBIDDEN_SLANG = {
    "caps",
    "mercenary",
    "mercenaries",
    "gold coins",
    "mana",
    "hp",
    "quest log",
    "tier 1",
    "tier 2",
    "tier 3",
    "tier 4",
    "xp",
}

-- Canonical 12 primitive feelings & 4 families (Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md).
Audit.CANONICAL_FEELINGS = {
    "happy", "grateful", "flirty", "proud",
    "sad", "afraid", "guilty",
    "annoyed", "angry", "disgust", "suspicious",
    "calm",
}

Audit.FEELING_TO_FAMILY = {
    happy = "positive",
    grateful = "positive",
    flirty = "positive",
    proud = "positive",
    sad = "vulnerable",
    afraid = "vulnerable",
    guilty = "vulnerable",
    annoyed = "aversive",
    angry = "aversive",
    disgust = "aversive",
    suspicious = "aversive",
    calm = "baseline",
}

Audit.CANONICAL_FEELING_FAMILIES = {
    positive = true,
    vulnerable = true,
    aversive = true,
    baseline = true,
}

Audit.CANONICAL_FEELING_INTENSITIES = {
    mild = true,
    moderate = true,
    strong = true,
}

Audit.FEELING_POLICIES = {
    strict_12 = true,
    interactive = true,
    contextual = true,
    composed = true,
    utility = true,
}

Audit.META_UI_PATTERNS = {
    "^tell them to ",
    "^ask them ",
    "^ask about ",
    "^yes%. i understand ",
    "^click ",
    "^select ",
    "^choose ",
}

-- Approved 1st-person spoken-choice [Tag] whitelist (ARCHITECTURE.md s3).
Audit.ALLOWED_CHOICE_TAGS = {
    bluff = "Bluff",
    truth = "Truth",
    calm = "Calm",
    ["back off"] = "Back off",
    warn = "Warn",
    intimidate = "Intimidate",
    haggle = "Haggle",
    apologize = "Apologize",
    firm = "Firm",
    dismiss = "Dismiss",
    refuse = "Refuse",
    spare = "Spare",
    pay = "Pay",
    quiet = "Quiet",
    careful = "Careful",
    offer = "Offer",
    flirt = "Flirt",
    comfort = "Comfort",
    joke = "Joke",
    confess = "Confess",
}

-- 3rd-person narrator / meta summary prefixes disallowed on spoken player buttons.
Audit.THIRD_PERSON_CHOICE_PATTERNS = {
    "^ask about ",
    "^ask them ",
    "^ask their ",
    "^ask who ",
    "^ask what ",
    "^ask where ",
    "^ask when ",
    "^ask why ",
    "^ask how ",
    "^ask for ",
    "^ask if ",
    "^tell them ",
    "^tell him ",
    "^tell her ",
    "^say you're ",
    "^say your ",
    "^say that you ",
    "^thank them ",
    "^thank him ",
    "^thank her ",
    "^check in with ",
    "^check in on ",
    "^remind them ",
    "^remind him ",
    "^remind her ",
    "^order them ",
    "^cover them ",
    "^cover him ",
    "^cover her ",
    "^press them ",
    "^press for ",
    "^warn them ",
    "^warn him ",
    "^warn her ",
    "^lie about ",
    "^give a fake ",
    "^invite them ",
    "^part ways",
    "^open trading",
    "^trade with ",
    "^agree %- ",
    "^intimidate %- ",
    "^refuse %- ",
    "^push back %- ",
    "^reassure %- ",
    "^step in %- ",
}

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

Audit.HIGH_FREQUENCY_PREFIXES = {
    "actor.opening",
    "actor.farewell",
    "feeling.",
    "social.departure",
    "social.recruitment",
    "semantic.command.ack",
    "semantic.emote.reply",
    "corpse.",
    "death.",
    "dt.trader.",
}

local function byLowestScore(a, b)
    if a.score ~= b.score then return a.score < b.score end
    return tostring(a.id) < tostring(b.id)
end

function Internal.Trim(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local trim = Internal.Trim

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

function Internal.IsHighFrequencyPool(poolID)
    local id = tostring(poolID or "")
    for i = 1, #Audit.HIGH_FREQUENCY_PREFIXES do
        local pref = Audit.HIGH_FREQUENCY_PREFIXES[i]
        if string.sub(id, 1, #pref) == pref then return true end
    end
    return false
end

function Internal.CheckLineHygiene(text, location, outIssues)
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

function Internal.CheckChoiceLabelPerspective(label, kind, location, outIssues)
    if kind == "ui_utility" or kind == "story_cancel" or kind == "reopen" then
        return
    end
    local t = trim(label)
    if t == "" then return end
    if hasNonAscii(t) then
        outIssues[#outIssues + 1] = { severity = "error", kind = "non_ascii_glyph", location = location, detail = string.sub(t, 1, 72) }
    end
    if isRawKeyLeak(t) then
        outIssues[#outIssues + 1] = { severity = "error", kind = "raw_key_leak", location = location, detail = t }
    end
    local body = t
    local tag, rest = string.match(t, "^%[([^%]]+)%]%s*(.*)$")
    if tag ~= nil then
        local tagKey = string.lower(trim(tag))
        if not Audit.ALLOWED_CHOICE_TAGS[tagKey] then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "disallowed_choice_tag",
                location = location,
                detail = "[" .. tag .. "] not in approved whitelist",
            }
        end
        body = trim(rest)
        if body == "" then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "bare_tag_without_speech",
                location = location,
                detail = t,
            }
            return
        end
    end
    local lower = string.lower(body)
    for i = 1, #Audit.THIRD_PERSON_CHOICE_PATTERNS do
        if string.find(lower, Audit.THIRD_PERSON_CHOICE_PATTERNS[i]) then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "third_person_choice_label",
                location = location,
                detail = string.sub(t, 1, 72),
            }
            return
        end
    end
end

-- Ensure SocialBonds loaded before Matrix submodule.
local _sb = SocialBonds
require "PsychopatzCore/ConvoEngine/DialogueQualityAudit_Matrix"
require "PsychopatzCore/ConvoEngine/DialogueQualityAudit_Scoring"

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

    local feelingCoverage = Audit.AuditFeelingCoverage({ owner = ownerFilter })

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
        feelingCoverage = feelingCoverage,
    }
end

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

    local dlgErrs = (Dialogue._diagnostics and Dialogue._diagnostics.errors) or {}
    for i = 1, #dlgErrs do push("dialogue_diag_error: " .. tostring(dlgErrs[i])) end
    local stErrs = (Stories._diagnostics and Stories._diagnostics.errors) or {}
    for i = 1, #stErrs do push("story_diag_error: " .. tostring(stErrs[i])) end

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

    local openProbe = report.probes and report.probes["actor.opening.lead"] or nil
    if openProbe and openProbe.uniqueVariants < 7 then
        push(string.format("probe_shadowed actor.opening.lead: %d/8 unique variants (min 7)", openProbe.uniqueVariants))
    end
    local fwProbe = report.probes and report.probes["actor.farewell.npc"] or nil
    if fwProbe and fwProbe.uniqueVariants < 5 then
        push(string.format("probe_shadowed actor.farewell.npc: %d/8 unique variants (min 5)", fwProbe.uniqueVariants))
    end

    -- Enforce 12/12 feeling coverage on canonical feeling opener/reaction pools,
    -- any pool declaring `poolMeta.feelingPolicy == "strict_12"`, and explicit options.
    local strictFeelingPools = {}
    local seenStrict = {}
    local function pushStrict(pid)
        if type(pid) == "string" and not seenStrict[pid] and Dialogue.HasPool(pid) then
            strictFeelingPools[#strictFeelingPools + 1] = pid
            seenStrict[pid] = true
        end
    end
    pushStrict("feeling.opener")
    pushStrict("feeling.reaction")
    if type(Dialogue._poolMeta) == "table" then
        for pid, meta in pairs(Dialogue._poolMeta) do
            if type(meta) == "table" and meta.feelingPolicy == "strict_12" then
                pushStrict(pid)
            end
        end
    end
    if type(options.requireAllFeelings) == "table" then
        for i = 1, #options.requireAllFeelings do
            pushStrict(options.requireAllFeelings[i])
        end
    end
    if #strictFeelingPools > 0 then
        local fMatrix = Audit.BuildFeelingMatrix()
        for i = 1, #strictFeelingPools do
            local pid = strictFeelingPools[i]
            local probe = Audit.ProbePoolFeelings(pid, fMatrix)
            if probe.exactHits < #Audit.CANONICAL_FEELINGS then
                push(string.format("feeling_coverage_incomplete %s: %d/%d exact feelings (missing: %s)",
                    pid, probe.exactHits, #Audit.CANONICAL_FEELINGS, table.concat(probe.missingFeelings, ", ")))
            end
        end
    end

    local fc = report.feelingCoverage
    local feelingTag = fc and string.format(" feelingAware=%d/%d(excl=%d)",
        fc.feelingAwarePools, fc.eligiblePools or fc.poolCount, fc.exemptPools or 0) or ""
    local summary = string.format(
        "stories=%d(avg=%.1f) pools=%d(avg=%.1f)%s violations=%d",
        report.storyCount, report.avgStoryScore, report.poolCount, report.avgPoolScore, feelingTag, #violations
    )
    return {
        passed = (#violations == 0),
        summary = summary,
        violations = violations,
        report = report,
    }
end

-- Combinatorial {lex.*} surface template grammar & anti-Mad-Libs auditor (S4/S5).
-- Validates both SurfaceLexicon.Expand(raw, ctx) AND real Dialogue.Select(poolID, ctx)
-- rendering across representative { feelingFamily, role, socialStyle } contexts for:
--   * > MAX_SLOTS_PER_LINE (3) {lex.*} tokens per line
--   * unexpanded {lex.*} tokens
--   * stripped punctuation-only outputs (e.g. ".", ". Lead the way.")
--   * double spaces or broken "a <vowel>" articles
function Audit.AuditSurfaceTemplates(ownerFilter)
    local SL = PsychopatzCore.ConvoEngine.SurfaceLexicon
    if not SL then
        local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
        if okS and type(modS) == "table" then SL = modS end
    end
    if SL and type(SL.Stats) == "function" and (SL.Stats().keys or 0) == 0 then
        pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
    end
    local maxSlots = (SL and SL.MAX_SLOTS_PER_LINE) or 3
    local contexts = {
        { npcID = "aud_base", feelingFamily = "baseline", role = "survivor", socialStyle = "neutral" },
        { npcID = "aud_pos", feelingFamily = "positive", role = "survivor", socialStyle = "warm" },
        { npcID = "aud_vuln", feelingFamily = "vulnerable", role = "survivor", socialStyle = "warm" },
        { npcID = "aud_aver", feelingFamily = "aversive", role = "survivor", socialStyle = "hostile" },
        { npcID = "aud_trad", feelingFamily = "baseline", role = "trader", socialStyle = "neutral" },
    }
    local checked, issues, checkedPools = 0, {}, {}
    local function isBrokenRendered(text)
        if type(text) ~= "string" then return "non_string" end
        local trimmed = (text:gsub("^%s+", ""):gsub("%s+$", ""))
        if trimmed == "" or string.match(trimmed, "^[%p%s]+$") then
            return "stripped_punctuation_only"
        end
        if string.match(trimmed, "^%.%s") then
            return "leading_period_stripped_token"
        end
        if string.find(trimmed, "{lex.", 1, true) then
            return "unexpanded_token"
        end
        if string.find(trimmed, "  ", 1, true) then
            return "double_space"
        end
        return nil
    end
    for pid, pool in pairs(Dialogue._pools or {}) do
        local vars = pool.variants or {}
        local pOwner = vars[1] and vars[1].owner or nil
        if (not ownerFilter or ownerFilter == "" or pOwner == ownerFilter) then
            for _, v in ipairs(vars) do
                for _, lobj in ipairs(v.lines or {}) do
                    local raw = type(lobj) == "table" and lobj.text or lobj
                    if type(raw) == "string" and string.find(raw, "{lex.", 1, true) then
                        checked = checked + 1
                        checkedPools[pid] = v
                        local slotCount = (SL and type(SL.CountSlots) == "function") and SL.CountSlots(raw) or 0
                        if slotCount > maxSlots then
                            issues[#issues + 1] = string.format("surface_too_many_slots %s/%s: %d > %d", pid, tostring(v.id), slotCount, maxSlots)
                        end
                        if SL and type(SL.Expand) == "function" then
                            for ci = 1, #contexts do
                                local expanded = SL.Expand(raw, contexts[ci], {}, { salt = "audit:" .. tostring(ci) })
                                local bad = isBrokenRendered(expanded)
                                if bad then
                                    issues[#issues + 1] = string.format("surface_%s %s/%s: %q", bad, pid, tostring(v.id), tostring(expanded))
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    -- Also prove real Dialogue.Select() output never strips {lex.*} tokens!
    for pid, sampleVar in pairs(checkedPools) do
        local probeCtx = { npcID = "aud_sel", feelingFamily = "baseline", role = "survivor" }
        if type(sampleVar.when) == "table" then
            for wk, wv in pairs(sampleVar.when) do
                if type(wv) == "table" and wv[1] ~= nil then
                    probeCtx[wk] = wv[1]
                else
                    probeCtx[wk] = wv
                end
            end
        end
        local rendered = Dialogue.Select(pid, probeCtx, {}, "audit_select:" .. pid)
        if rendered ~= nil then
            local bad = isBrokenRendered(rendered)
            if bad then
                issues[#issues + 1] = string.format("surface_select_%s %s: %q", bad, pid, tostring(rendered))
            end
        end
    end
    return { checked = checked, issues = issues, ok = (#issues == 0) }
end

return Audit
