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
