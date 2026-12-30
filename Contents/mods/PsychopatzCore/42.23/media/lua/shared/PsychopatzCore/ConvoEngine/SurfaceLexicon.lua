-- SurfaceLexicon: Core-owned, tone-locked compositional {lex.*} expander.
-- Single surface-realization engine shared by Core, ProjectHoomans, and DynamicTrading.
-- Features:
--   * Tone-locked lookup across voiceRegister + profanityStyle + warmth + feelingFamily + role
--   * PC_RingCache bounded O(1) anti-repeat (MAX_HISTORY = 256)
--   * TextFilters.Apply sg/pl & article agreement ({lex.x|a_an}, {lex.x|cap}, {lex.x|plural})
--   * Anti-Mad-Libs guardrail (MAX_SLOTS_PER_LINE = 3), double-punct cleanup & clean-register lock
--   * Concept-ID adapter (PickConcept) for PH UtterancePlan / SpeechRealization delegation
--   * Pure Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator; <= 345 LOC)

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local _textFilters = nil
local function getTextFilters()
    if _textFilters ~= nil then return _textFilters or nil end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/TextFilters")
    _textFilters = (ok and type(mod) == "table") and mod or false
    return _textFilters or nil
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local SurfaceLexicon = PsychopatzCore.ConvoEngine.SurfaceLexicon or {}
PsychopatzCore.ConvoEngine.SurfaceLexicon = SurfaceLexicon

SurfaceLexicon.VERSION = 2
SurfaceLexicon.MAX_DEPTH = 2
SurfaceLexicon.MAX_HISTORY = 256
SurfaceLexicon.MAX_SLOTS_PER_LINE = 3
SurfaceLexicon.Packs = SurfaceLexicon.Packs or {}
SurfaceLexicon._historyRing = SurfaceLexicon._historyRing or RingCache.NewMap(SurfaceLexicon.MAX_HISTORY)

local CLEAN_FORBIDDEN_WORDS = {
    damn = true, goddamn = true, hell = true, ass = true, shit = true,
    screw = true, fuck = true, bastard = true, crap = true, bitch = true,
}

local CONCEPT_KEY_MAP = {
    AGREEMENT_YES = "ack.short", THREAT_WALKER = "threat.walker", THREAT_HORDE = "threat.horde",
    THREAT_BANDIT = "threat.bandit", THREAT_DANGER = "threat.danger", SUPPLY_FOOD = "supply.food",
    SUPPLY_WATER = "supply.water", SUPPLY_AMMO = "supply.ammo", SUPPLY_GEAR = "supply.gear",
    SUPPLY_FUEL = "supply.fuel", MEDICAL_BANDAGE = "medical.bandage", MEDICAL_WOUND = "medical.wound",
    MEDICAL_HEAL = "medical.heal", COMBAT_TREATMENT_BANDAGE = "medical.bandage",
    COMBAT_TREATMENT_STERILE_BANDAGE = "medical.bandage", COMBAT_TREATMENT_ADHESIVE_BANDAGE = "medical.bandage",
}

local function hashText(text)
    local h = 2166136261
    local s = tostring(text or "")
    for i = 1, #s do h = ((h * 31) + string.byte(s, i)) % 2147483647 end
    return h
end

local function countKeys(tbl)
    if type(tbl) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function matchesWhen(when, ctx)
    if type(when) ~= "table" then return true, 0 end
    if type(ctx) ~= "table" then return false, 0 end
    local spec = 0
    for k, expected in pairs(when) do
        local actual = ctx[k]
        if type(expected) == "boolean" then
            if (actual == true) ~= expected then return false, 0 end
        elseif tostring(actual or "") ~= tostring(expected) then
            return false, 0
        end
        spec = spec + 1
    end
    return true, spec
end

local function containsProfanity(text)
    if type(text) ~= "string" then return false end
    for w in string.gmatch(string.lower(text), "[a-z]+") do
        if CLEAN_FORBIDDEN_WORDS[w] then return true end
    end
    return false
end

local function entryScoreCmp(a, b)
    if a._maxScore ~= b._maxScore then return a._maxScore > b._maxScore end
    return a._idx < b._idx
end

local function alphaAsc(a, b) return a < b end

local function pushNormalizedEntries(dst, entries, idxBase)
    local added = 0
    for i = 1, #entries do
        local e = entries[i]
        if type(e) == "table" and type(e.words) == "table" and #e.words > 0 then
            local pri = tonumber(e.priority) or 6
            added = added + 1
            e.priority = pri
            e._maxScore = pri * 100 + countKeys(e.when)
            e._idx = idxBase + added
            dst[#dst + 1] = e
        end
    end
    return added
end

function SurfaceLexicon.Register(lang, key, entries)
    lang = string.upper(tostring(lang or "EN"))
    key = tostring(key or "")
    if key == "" or type(entries) ~= "table" or #entries == 0 then return false end
    SurfaceLexicon.Packs[lang] = SurfaceLexicon.Packs[lang] or {}
    local normalized = {}
    if pushNormalizedEntries(normalized, entries, 0) == 0 then return false end
    PC_Util.sort(normalized, entryScoreCmp)
    SurfaceLexicon.Packs[lang][key] = normalized
    return true
end

function SurfaceLexicon.Extend(lang, key, entries)
    lang = string.upper(tostring(lang or "EN"))
    key = tostring(key or "")
    if key == "" or type(entries) ~= "table" or #entries == 0 then return false end
    local pack = SurfaceLexicon.Packs[lang]
    local existing = type(pack) == "table" and pack[key] or nil
    if type(existing) ~= "table" or #existing == 0 then return SurfaceLexicon.Register(lang, key, entries) end
    local merged = {}
    for i = 1, #existing do merged[i] = existing[i] end
    if pushNormalizedEntries(merged, entries, #merged) == 0 then return false end
    PC_Util.sort(merged, entryScoreCmp)
    SurfaceLexicon.Packs[lang][key] = merged
    return true
end

local function resolveActiveLanguage(explicit)
    if explicit ~= nil and tostring(explicit) ~= "" then return string.upper(tostring(explicit)) end
    local dlg = PsychopatzCore.ConvoEngine.Dialogue
    if type(dlg) == "table" and type(dlg.ActiveLanguage) == "function" then return dlg.ActiveLanguage() end
    return "EN"
end

function SurfaceLexicon.Has(key, lang)
    local k = tostring(key or "")
    if string.sub(k, 1, 4) == "lex." then k = string.sub(k, 5) end
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang]
    if type(pack) == "table" and pack[k] ~= nil then return true end
    return type(SurfaceLexicon.Packs.EN) == "table" and SurfaceLexicon.Packs.EN[k] ~= nil
end

function SurfaceLexicon.ListKeys(lang)
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang] or SurfaceLexicon.Packs.EN
    local out = {}
    if type(pack) == "table" then
        for k in pairs(pack) do out[#out + 1] = k end
    end
    PC_Util.sort(out, alphaAsc)
    return out
end

function SurfaceLexicon.Stats()
    local langs, keys, entries, words = 0, 0, 0, 0
    for _, pack in pairs(SurfaceLexicon.Packs) do
        if type(pack) == "table" then
            langs = langs + 1
            for _, list in pairs(pack) do
                if type(list) == "table" then
                    keys = keys + 1
                    entries = entries + #list
                    for i = 1, #list do words = words + #(list[i].words or {}) end
                end
            end
        end
    end
    return { languages = langs, keys = keys, entries = entries, words = words }
end

local function toneLockedContext(ctx)
    if type(ctx) ~= "table" then return {} end
    return {
        npcID = ctx.npcID or ctx.actorID, voiceRegister = ctx.voiceRegister,
        profanityStyle = ctx.profanityStyle, warmth = ctx.warmth, verbosity = ctx.verbosity,
        feelingFamily = ctx.feelingFamily, feeling = ctx.feeling,
        bondClass = ctx.bondClass,
        role = ctx.role or ctx.roleID or ctx.actorRole or ctx.traderRole,
        stance = ctx.stance, mood = ctx.mood, channel = ctx.channel or ctx.channelMedium,
    }
end

function SurfaceLexicon.Pick(key, context, salt, lang)
    local k = tostring(key or "")
    if string.sub(k, 1, 4) == "lex." then k = string.sub(k, 5) end
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang]
    local entries = (type(pack) == "table" and pack[k])
        or (type(SurfaceLexicon.Packs.EN) == "table" and SurfaceLexicon.Packs.EN[k])
        or nil
    if type(entries) ~= "table" then return nil end

    local mustClean = type(context) == "table" and tostring(context.profanityStyle or "") == "clean"
    local bestScore, pool, poolCopied = nil, nil, false
    for i = 1, #entries do
        local e = entries[i]
        if bestScore ~= nil and e._maxScore < bestScore then break end
        local ok, spec = matchesWhen(e.when, context)
        if ok then
            local score, words = e.priority * 100 + spec, e.words
            if mustClean then
                local cleanWords = {}
                for w = 1, #words do
                    if not containsProfanity(words[w]) then cleanWords[#cleanWords + 1] = words[w] end
                end
                words = cleanWords
            end
            if #words > 0 then
                if bestScore == nil or score > bestScore then
                    bestScore, pool, poolCopied = score, words, mustClean
                elseif score == bestScore then
                    if not poolCopied then
                        local copy = {}
                        for w = 1, #pool do copy[w] = pool[w] end
                        pool, poolCopied = copy, true
                    end
                    for w = 1, #words do pool[#pool + 1] = words[w] end
                end
            end
        end
    end
    if not pool or #pool == 0 then return nil end

    local npcID = type(context) == "table" and tostring(context.npcID or context.actorID or "") or ""
    local hKey = npcID .. "|" .. k
    local idx = (hashText(tostring(salt or "") .. "|" .. hKey) % #pool) + 1
    if #pool > 1 and SurfaceLexicon._historyRing:Get(hKey) == idx then
        idx = (idx % #pool) + 1
    end
    SurfaceLexicon._historyRing:Put(hKey, idx)
    return pool[idx]
end

-- Concept-ID adapter for PH UtterancePlan / SpeechRealization delegation (zero parallel tables).
function SurfaceLexicon.PickConcept(conceptID, context, salt, opts)
    opts = type(opts) == "table" and opts or {}
    local raw = tostring(conceptID or "")
    local key = CONCEPT_KEY_MAP[string.upper(raw)] or (SurfaceLexicon.Has(raw, opts.language) and raw or nil)
    if not key then return nil end
    local val = SurfaceLexicon.Pick(key, toneLockedContext(context), salt, opts.language)
    if val == nil then return nil end
    if type(opts.filter) == "string" and opts.filter ~= "" then
        local tf = getTextFilters()
        if tf and type(tf.Apply) == "function" then
            val = tf.Apply(val, opts.filter, opts.tokens, opts.language or "EN")
        end
    end
    return val
end

function SurfaceLexicon.PolishArticles(text)
    local tf = getTextFilters()
    return (tf and type(tf.PolishArticles) == "function") and tf.PolishArticles(text) or text
end

function SurfaceLexicon.PolishSurface(text)
    local tf = getTextFilters()
    return (tf and type(tf.PolishSurface) == "function") and tf.PolishSurface(text) or tostring(text or "")
end

function SurfaceLexicon.CountSlots(text)
    if type(text) ~= "string" or not string.find(text, "{lex.", 1, true) then return 0 end
    local n = 0
    for _ in string.gmatch(text, "{lex%.[^}]+}") do n = n + 1 end
    return n
end

local _expState = { lockedCtx = nil, tokens = nil, lang = "EN", salt = "", depth = 1, count = 0, changed = false }
local expandPass

local function replaceLexToken(expr)
    _expState.count = _expState.count + 1
    local key, filter = string.match(expr, "^([^|]+)|?(.*)$")
    if not key or key == "" then return "{" .. expr .. "}" end
    local val = SurfaceLexicon.Pick(key, _expState.lockedCtx,
        tostring(_expState.salt) .. ":" .. tostring(_expState.depth) .. ":" .. tostring(_expState.count), _expState.lang)
    if val == nil then return "{" .. expr .. "}" end
    _expState.changed = true
    if string.find(val, "{lex.", 1, true) and _expState.depth < SurfaceLexicon.MAX_DEPTH then
        val = expandPass(val, _expState.lockedCtx, _expState.tokens, _expState.lang, _expState.salt, _expState.depth + 1)
    end
    if type(filter) == "string" and filter ~= "" then
        local tf = getTextFilters()
        if tf and type(tf.Apply) == "function" then
            val = tf.Apply(val, filter, _expState.tokens, _expState.lang)
        end
    end
    return val
end

expandPass = function(text, lockedCtx, tokens, lang, salt, depth)
    if depth > SurfaceLexicon.MAX_DEPTH or not string.find(text, "{lex.", 1, true) then return text end
    local prevCtx, prevTok, prevLang, prevSalt, prevDepth, prevCount, prevChanged =
        _expState.lockedCtx, _expState.tokens, _expState.lang, _expState.salt, _expState.depth, _expState.count, _expState.changed
    _expState.lockedCtx, _expState.tokens, _expState.lang, _expState.salt, _expState.depth, _expState.count, _expState.changed =
        lockedCtx, tokens, lang, salt or "", depth, 0, false
    local out = string.gsub(text, "{(lex%.[^}]+)}", replaceLexToken)
    local didChange = _expState.changed
    _expState.lockedCtx, _expState.tokens, _expState.lang, _expState.salt, _expState.depth, _expState.count, _expState.changed =
        prevCtx, prevTok, prevLang, prevSalt, prevDepth, prevCount, prevChanged
    if didChange and depth < SurfaceLexicon.MAX_DEPTH and string.find(out, "{lex.", 1, true) then
        return expandPass(out, lockedCtx, tokens, lang, salt, depth + 1)
    end
    return out
end

function SurfaceLexicon.Expand(text, context, tokens, opts)
    local out = tostring(text or "")
    if out == "" or not string.find(out, "{lex.", 1, true) then return out end
    opts = type(opts) == "table" and opts or {}
    local lang = resolveActiveLanguage(opts.language)
    local salt = opts.salt or (type(context) == "table" and context.eventRef) or ""
    local lockedCtx = toneLockedContext(context)
    out = expandPass(out, lockedCtx, tokens, lang, salt, 1)
    return SurfaceLexicon.PolishSurface(out)
end

function SurfaceLexicon.ResetHistory()
    SurfaceLexicon._historyRing:Clear()
    return true
end

return SurfaceLexicon
