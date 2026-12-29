-- Generic, PC_Registry-backed Lexicon & Closed-Primitive lookup runtime.
-- Reusable across domains (profanity, future compliment_features, survival_slang)
-- and languages (EN now; TL/ES/etc. drop in via RegisterPack with zero code edits).
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local AuditMod = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry_Audit"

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
        "realityMismatch",
        "factuality",
        "repairGuarded",
    })
end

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
        state = { name = d, registry = reg, langs = {}, packErrors = {} }
        LexiconRegistry._domains[d] = state
    end
    return state
end

local function getOrCreateLangIndex(state, lang)
    local l = normalizeLang(lang)
    local idx = state.langs[l]
    if not idx then
        idx = { exact = {}, folded = {}, phrases = {}, phraseStarts = {}, entries = {}, maxPhraseLen = 1, aliasConflicts = {} }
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
                local expanded = string.gsub(ex, "%*", lowMatch)
                if string.find(lowFull, expanded, 1, true) then return true end
            elseif lowFull == ex or string.find(lowFull, ex, 1, true) then
                return true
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

function LexiconRegistry.RegisterPack(domain, lang, entries, opts)
    local d = normalizeDomain(domain)
    if d == "" or type(entries) ~= "table" then return false, "invalid_pack" end
    local l = normalizeLang(lang)
    local state = getOrCreateDomain(d)
    local idx = getOrCreateLangIndex(state, l)
    local schema = state.schema
    local owner = (type(opts) == "table" and opts.owner) or (schema and schema.owner) or "PsychopatzCore"
    local added = 0
    local validForms = schema and schema.forms or nil
    local validSeverities = schema and schema.severities or nil
    local validKinds = schema and schema.kinds or nil
    local forbidMirror = schema and schema.forbidMirrorKinds or nil

    for i = 1, #entries do
        local raw = entries[i]
        if type(raw) == "table" and type(raw.canonical) == "string" then
            local canonical = trimLower(raw.canonical)
            local form = trimLower(raw.form or "noun")
            local kind = trimLower(raw.kind or "vulgar")
            local severity = trimLower(raw.severity or "mild")
            local requestedMirror = raw.mirrorable == true
            local safeMirror = requestedMirror
            local isForbiddenMirror = (forbidMirror and forbidMirror[kind] == true)
                or (forbidMirror == nil and kind == "hate_speech")
            if isForbiddenMirror and requestedMirror then
                state.packErrors[#state.packErrors + 1] =
                    "hard invariant violation: " .. kind .. " entry '" .. canonical .. "' requested mirrorable=true"
                safeMirror = false
            end
            if not isAscii(canonical) then
                state.packErrors[#state.packErrors + 1] = "non-ASCII canonical '" .. canonical .. "'"
            end
            if validForms and not validForms[form] then
                state.packErrors[#state.packErrors + 1] = "invalid form '" .. form .. "' on '" .. canonical .. "'"
            end
            if validSeverities and not validSeverities[severity] then
                state.packErrors[#state.packErrors + 1] = "invalid severity '" .. severity .. "' on '" .. canonical .. "'"
            end
            if validKinds and not validKinds[kind] then
                state.packErrors[#state.packErrors + 1] = "invalid kind '" .. kind .. "' on '" .. canonical .. "'"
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

            local rawEx = raw.exceptions
            local entry = {
                id = l .. ":" .. canonical, canonical = canonical, aliases = aliases,
                form = form, kind = kind, severity = severity,
                mirrorable = safeMirror, requestedMirrorable = requestedMirror,
                exceptions = (type(rawEx) == "table" and #rawEx > 0) and rawEx or nil,
                lang = l, domain = d, owner = owner,
            }
            state.registry:Register(entry.id, entry, { owner = owner })
            idx.entries[#idx.entries + 1] = entry
            for j = 1, #aliases do
                local a = aliases[j]
                local wc = countWords(a)
                if wc > 1 then
                    if wc <= MAX_PHRASE_LEN then
                        registerAliasKey(idx, idx.phrases, a, entry, canonical)
                        local firstW = string.match(a, "^(%S+)")
                        if firstW then idx.phraseStarts[firstW] = true end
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
    if d == "verb_lexemes" and type(LexiconRegistry.SyncVerbFormsToSemanticRegistry) == "function" then
        LexiconRegistry.SyncVerbFormsToSemanticRegistry(nil, l)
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
        if not entry then
            local lemma = LexiconRegistry.Lemmatize(folded)
            if lemma ~= folded then
                entry = idx.exact[lemma] or idx.folded[lemma]
            end
        end
    end
    if not entry then return nil end
    if recordExceptionCheck(raw, fullText or raw, entry.exceptions) then return nil end
    return entry
end

local SCRATCH_CLEAN = {}

function LexiconRegistry.MatchTokens(domain, tokens, lang, fullText, opts)
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state or type(tokens) ~= "table" or #tokens == 0 then return nil end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return nil end
    local n = #tokens
    for i = 1, n do SCRATCH_CLEAN[i] = stripOuterPunct(trimLower(tokens[i])) end
    local maxLen = idx.maxPhraseLen
    if maxLen > n then maxLen = n end
    local textForEx = fullText or table.concat(tokens, " ")
    local starts = idx.phraseStarts
    if maxLen >= 2 and starts then
        for len = maxLen, 2, -1 do
            for i = 1, n - len + 1 do
                if starts[SCRATCH_CLEAN[i]] then
                    local phrase = SCRATCH_CLEAN[i]
                    for j = i + 1, i + len - 1 do phrase = phrase .. " " .. SCRATCH_CLEAN[j] end
                    local entry = idx.phrases[phrase]
                    if entry and not recordExceptionCheck(phrase, textForEx, entry.exceptions) then
                        return { entry = entry, matchedText = phrase, startIdx = i, endIdx = i + len - 1 }
                    end
                end
            end
        end
    end
    for i = 1, n do
        local entry = LexiconRegistry.LookupToken(domain, SCRATCH_CLEAN[i], lang, textForEx)
        if entry then
            return { entry = entry, matchedText = SCRATCH_CLEAN[i], startIdx = i, endIdx = i }
        end
    end
    if type(opts) == "table" and opts.skipFuzzy == true then return nil end
    for i = 1, n do
        local entry = LexiconRegistry.LookupFuzzy(domain, SCRATCH_CLEAN[i], lang, textForEx)
        if entry then
            return { entry = entry, matchedText = SCRATCH_CLEAN[i], startIdx = i, endIdx = i, fuzzy = true }
        end
    end
    return nil
end

function LexiconRegistry.GetAliasesByFilter(domain, filter, lang)
    local out, seen = {}, {}
    local state = LexiconRegistry._domains[normalizeDomain(domain)]
    if not state then return out end
    local idx = state.langs[normalizeLang(lang)]
    if not idx then return out end
    local isFn, isTbl = type(filter) == "function", type(filter) == "table"
    for i = 1, #idx.entries do
        local e = idx.entries[i]
        local ok = true
        if isFn then
            ok = filter(e) == true
        elseif isTbl then
            for k, v in pairs(filter) do
                if e[k] ~= v then ok = false; break end
            end
        end
        if ok then
            for j = 1, #e.aliases do
                local a = e.aliases[j]
                if not seen[a] then seen[a] = true; out[#out + 1] = a end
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

AuditMod.Attach(LexiconRegistry, {
    normalizeDomain = normalizeDomain,
    normalizeLang = normalizeLang,
    recordExceptionCheck = recordExceptionCheck,
    getOrCreateDomain = getOrCreateDomain,
    dialogue = Dialogue,
})

return LexiconRegistry
