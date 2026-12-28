-- Generic, PC_Registry-backed Lexicon & Closed-Primitive lookup runtime.
-- Reusable across domains (profanity, future compliment_features, survival_slang)
-- and languages (EN now; TL/ES/etc. drop in via RegisterPack with zero code edits).
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local LexiconRegistry = PsychopatzCore.ConvoEngine.LexiconRegistry or {}
PsychopatzCore.ConvoEngine.LexiconRegistry = LexiconRegistry

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "insultForm",
        "insultKind",
        "insultSeverity",
        "insultMirrorable",
    })
end

local VALID_FORMS = {
    noun = true,
    adj = true,
    phrase = true,
    expletive = true,
}

local VALID_SEVERITIES = {
    mild = true,
    moderate = true,
    severe = true,
}

local DOMAIN_KINDS = {
    profanity = {
        intelligence = true,
        competence = true,
        character = true,
        trade = true,
        sanity = true,
        vulgar = true,
        hate_speech = true,
    },
}

local DEFAULT_LANG = "EN"
local MAX_PHRASE_LEN = 5

LexiconRegistry._domains = LexiconRegistry._domains or {}

local function isAscii(s)
    if type(s) ~= "string" then return false end
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 32 or b > 126 then return false end
    end
    return true
end

local function trimLower(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return string.lower(s)
end

local function stripOuterPunct(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^[^%w@%$]+", "")
    s = string.gsub(s, "[^%w@%$]+$", "")
    return s
end

-- Normalize token for O(1) lookup (lowercase, light obfuscation folding).
function LexiconRegistry.NormalizeToken(token)
    if type(token) ~= "string" then return "" end
    local s = stripOuterPunct(trimLower(token))
    if s == "" then return "" end
    s = string.gsub(s, "@", "a")
    s = string.gsub(s, "%$", "s")
    s = string.gsub(s, "0", "o")
    s = string.gsub(s, "1", "i")
    s = string.gsub(s, "3", "e")
    s = string.gsub(s, "4", "a")
    s = string.gsub(s, "5", "s")
    s = string.gsub(s, "7", "t")
    return s
end

local function normalizeDomain(domain)
    return trimLower(tostring(domain or ""))
end

local function normalizeLang(lang)
    local l = string.upper(trimLower(tostring(lang or DEFAULT_LANG)))
    if l == "" then return DEFAULT_LANG end
    return l
end

local function getOrCreateDomain(domain)
    local d = normalizeDomain(domain)
    local state = LexiconRegistry._domains[d]
    if not state then
        local reg = PC_Registry.GetOrCreate("lexicon:" .. d, {
            orderBy = "id_asc",
            onDuplicate = "replace",
        })
        state = {
            name = d,
            registry = reg,
            langs = {},
            packErrors = {},
        }
        LexiconRegistry._domains[d] = state
    end
    return state
end

local function getOrCreateLangIndex(state, lang)
    local l = normalizeLang(lang)
    local idx = state.langs[l]
    if not idx then
        idx = {
            exact = {},
            folded = {},
            phrases = {},
            entries = {},
            maxPhraseLen = 1,
            aliasConflicts = {},
        }
        state.langs[l] = idx
    end
    return idx
end

local function countWords(s)
    local n = 0
    for _ in string.gmatch(s, "%S+") do n = n + 1 end
    return n
end

local function recordExceptionCheck(matchedText, fullText, exceptions)
    if type(exceptions) ~= "table" or #exceptions == 0 then return false end
    local lowFull = trimLower(fullText or matchedText or "")
    local lowMatch = trimLower(matchedText or "")
    for i = 1, #exceptions do
        local ex = trimLower(exceptions[i])
        if ex ~= "" then
            if string.find(ex, "*", 1, true) then
                -- Wildcard exception from upstream format (e.g. "m*cript" -> replace * with matched)
                local expanded = string.gsub(ex, "%*", lowMatch)
                if string.find(lowFull, expanded, 1, true) then
                    return true
                end
            else
                if lowFull == ex or string.find(lowFull, ex, 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function registerAliasKey(idx, map, key, entry, canonical)
    if key == "" then return end
    local existing = map[key]
    if existing ~= nil and existing.canonical ~= canonical then
        idx.aliasConflicts[#idx.aliasConflicts + 1] =
            "alias collision '" .. key .. "' between '" .. existing.canonical .. "' and '" .. canonical .. "'"
        return
    end
    map[key] = entry
end

-- Register a lexicon pack for (domain, lang).
-- Hard invariant: kind == "hate_speech" always forces runtime mirrorable = false
-- and records an audit error if the caller attempted mirrorable = true.
function LexiconRegistry.RegisterPack(domain, lang, entries, opts)
    local d = normalizeDomain(domain)
    if d == "" or type(entries) ~= "table" then return false, "invalid_pack" end
    local l = normalizeLang(lang)
    local state = getOrCreateDomain(d)
    local idx = getOrCreateLangIndex(state, l)
    local owner = (type(opts) == "table" and opts.owner) or "PsychopatzCore"
    local added = 0
    local validKinds = DOMAIN_KINDS[d]

    for i = 1, #entries do
        local raw = entries[i]
        if type(raw) == "table" and type(raw.canonical) == "string" then
            local canonical = trimLower(raw.canonical)
            local form = trimLower(raw.form or "noun")
            local kind = trimLower(raw.kind or "vulgar")
            local severity = trimLower(raw.severity or "mild")
            local requestedMirror = raw.mirrorable == true
            local safeMirror = requestedMirror
            if kind == "hate_speech" and requestedMirror then
                state.packErrors[#state.packErrors + 1] =
                    "hard invariant violation: hate_speech entry '" .. canonical .. "' requested mirrorable=true"
                safeMirror = false
            end
            if not isAscii(canonical) then
                state.packErrors[#state.packErrors + 1] =
                    "non-ASCII canonical '" .. canonical .. "'"
            end
            if not VALID_FORMS[form] then
                state.packErrors[#state.packErrors + 1] =
                    "invalid form '" .. form .. "' on '" .. canonical .. "'"
            end
            if not VALID_SEVERITIES[severity] then
                state.packErrors[#state.packErrors + 1] =
                    "invalid severity '" .. severity .. "' on '" .. canonical .. "'"
            end
            if validKinds and not validKinds[kind] then
                state.packErrors[#state.packErrors + 1] =
                    "invalid kind '" .. kind .. "' on '" .. canonical .. "'"
            end

            local aliases = {}
            local seenAlias = {}
            local rawAliases = type(raw.aliases) == "table" and raw.aliases or {}
            local function pushAlias(a)
                if type(a) ~= "string" then return end
                local norm = trimLower(a)
                if norm ~= "" and not seenAlias[norm] then
                    seenAlias[norm] = true
                    aliases[#aliases + 1] = norm
                end
            end
            pushAlias(canonical)
            for j = 1, #rawAliases do pushAlias(rawAliases[j]) end

            local entry = {
                id = l .. ":" .. canonical,
                canonical = canonical,
                aliases = aliases,
                form = form,
                kind = kind,
                severity = severity,
                mirrorable = safeMirror,
                requestedMirrorable = requestedMirror,
                exceptions = type(raw.exceptions) == "table" and raw.exceptions or {},
                lang = l,
                domain = d,
                owner = owner,
            }
            state.registry:Register(entry.id, entry, { owner = owner })
            idx.entries[#idx.entries + 1] = entry
            for j = 1, #aliases do
                local a = aliases[j]
                local wc = countWords(a)
                if wc > 1 then
                    if wc <= MAX_PHRASE_LEN then
                        registerAliasKey(idx, idx.phrases, a, entry, canonical)
                        if wc > idx.maxPhraseLen then idx.maxPhraseLen = wc end
                    end
                else
                    registerAliasKey(idx, idx.exact, a, entry, canonical)
                    local folded = LexiconRegistry.NormalizeToken(a)
                    if folded ~= "" and folded ~= a then
                        registerAliasKey(idx, idx.folded, folded, entry, canonical)
                    end
                end
            end
            added = added + 1
        end
    end
    return true, added
end

function LexiconRegistry.LookupToken(domain, token, lang, fullText)
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state or type(token) ~= "string" then return nil end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return nil end
    local raw = stripOuterPunct(trimLower(token))
    if raw == "" then return nil end
    local entry = idx.exact[raw]
    if not entry then
        local folded = LexiconRegistry.NormalizeToken(raw)
        entry = idx.exact[folded] or idx.folded[folded]
    end
    if not entry then return nil end
    if recordExceptionCheck(raw, fullText or raw, entry.exceptions) then
        return nil
    end
    return entry
end

-- Longest-match phrase/bigram scan over a token array, falling back to single tokens.
function LexiconRegistry.MatchTokens(domain, tokens, lang, fullText)
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state or type(tokens) ~= "table" or #tokens == 0 then return nil end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return nil end
    local n = #tokens
    local maxLen = idx.maxPhraseLen
    if maxLen > n then maxLen = n end

    local best = nil
    local textForEx = fullText or table.concat(tokens, " ")
    for len = maxLen, 2, -1 do
        for i = 1, n - len + 1 do
            local phrase = stripOuterPunct(trimLower(tokens[i]))
            for j = i + 1, i + len - 1 do
                phrase = phrase .. " " .. stripOuterPunct(trimLower(tokens[j]))
            end
            local entry = idx.phrases[phrase]
            if entry and not recordExceptionCheck(phrase, textForEx, entry.exceptions) then
                best = {
                    entry = entry,
                    matchedText = phrase,
                    startIdx = i,
                    endIdx = i + len - 1,
                }
                return best
            end
        end
    end

    for i = 1, n do
        local entry = LexiconRegistry.LookupToken(domain, tokens[i], lang, textForEx)
        if entry then
            return {
                entry = entry,
                matchedText = stripOuterPunct(trimLower(tokens[i])),
                startIdx = i,
                endIdx = i,
            }
        end
    end
    return nil
end

function LexiconRegistry.GetAliasesByFilter(domain, filter, lang)
    local out = {}
    local seen = {}
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state then return out end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return out end
    local isFn = type(filter) == "function"
    local isTbl = type(filter) == "table"
    for i = 1, #idx.entries do
        local e = idx.entries[i]
        local ok = true
        if isFn then
            ok = filter(e) == true
        elseif isTbl then
            for k, v in pairs(filter) do
                if e[k] ~= v then
                    ok = false
                    break
                end
            end
        end
        if ok then
            for j = 1, #e.aliases do
                local a = e.aliases[j]
                if not seen[a] then
                    seen[a] = true
                    out[#out + 1] = a
                end
            end
        end
    end
    PC_Util.sort(out)
    return out
end

function LexiconRegistry.ListEntries(domain, lang)
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state then return {} end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return {} end
    return idx.entries
end

function LexiconRegistry.ListDomains()
    return PC_Util.sortedKeys(LexiconRegistry._domains)
end

function LexiconRegistry.Audit(domain)
    local errors = {}
    local counts = {
        domains = 0,
        entries = 0,
        aliases = 0,
        hate_speech = 0,
        mirrorable = 0,
        non_mirrorable = 0,
        byKind = {},
        bySeverity = {},
        byForm = {},
    }
    local domainList = domain and domain ~= "" and domain ~= "all"
        and { normalizeDomain(domain) }
        or LexiconRegistry.ListDomains()
    for di = 1, #domainList do
        local d = domainList[di]
        local state = LexiconRegistry._domains[d]
        if not state then
            errors[#errors + 1] = "unknown domain '" .. d .. "'"
        else
            counts.domains = counts.domains + 1
            for ei = 1, #state.packErrors do
                errors[#errors + 1] = state.packErrors[ei]
            end
            local langs = PC_Util.sortedKeys(state.langs)
            for li = 1, #langs do
                local idx = state.langs[langs[li]]
                for ci = 1, #idx.aliasConflicts do
                    errors[#errors + 1] = idx.aliasConflicts[ci]
                end
                for i = 1, #idx.entries do
                    local e = idx.entries[i]
                    counts.entries = counts.entries + 1
                    counts.aliases = counts.aliases + #e.aliases
                    counts.byKind[e.kind] = (counts.byKind[e.kind] or 0) + 1
                    counts.bySeverity[e.severity] = (counts.bySeverity[e.severity] or 0) + 1
                    counts.byForm[e.form] = (counts.byForm[e.form] or 0) + 1
                    if e.kind == "hate_speech" then
                        counts.hate_speech = counts.hate_speech + 1
                        if e.mirrorable == true then
                            errors[#errors + 1] = "hate_speech entry '" .. e.canonical .. "' is mirrorable"
                        end
                    end
                    if e.mirrorable then
                        counts.mirrorable = counts.mirrorable + 1
                    else
                        counts.non_mirrorable = counts.non_mirrorable + 1
                    end
                end
            end
        end
    end
    return {
        ok = #errors == 0,
        counts = counts,
        errors = errors,
    }
end

function LexiconRegistry.ResetDomainForTests(domain)
    local d = normalizeDomain(domain)
    if d == "" then
        LexiconRegistry._domains = {}
        return true
    end
    local state = LexiconRegistry._domains[d]
    if state then
        state.registry:ResetForTests()
        LexiconRegistry._domains[d] = nil
    end
    return true
end

return LexiconRegistry
