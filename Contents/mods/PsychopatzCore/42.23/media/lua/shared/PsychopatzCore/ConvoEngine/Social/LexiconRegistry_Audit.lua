-- Lemmatization, guarded Damerau-Levenshtein <= 1 fuzzy lookup, and Audit()
-- helpers for LexiconRegistry. Attached via LexiconRegistry_Audit.Attach(...).
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local AuditMod = {}

local FUZZY_SKIP_WORDS = {
    grass = true, glass = true, pass = true, shell = true, shells = true,
    casing = true, basement = true, dam = true, dams = true, shotgun = true,
    class = true, classic = true, assume = true, assist = true, scrape = true,
    scrap = true, scraps = true, helmet = true, shelter = true, damage = true,
    damaged = true, ration = true, rations = true, rate = true, rating = true,
    rather = true, ratchet = true, jerky = true, crooked = true, prickly = true,
    that = true, this = true, with = true, from = true, have = true, will = true,
    your = true, here = true, there = true, what = true, when = true, good = true,
    back = true, just = true, want = true, need = true, look = true, come = true,
    move = true, stay = true, stop = true, wait = true, help = true, food = true,
    water = true, gear = true, tool = true, ammo = true, guns = true, dead = true,
    kill = true, hurt = true, rain = true, cold = true, warm = true, dark = true,
    work = true, base = true, home = true, safe = true, calm = true, fine = true,
    well = true, tell = true, talk = true, walk = true, call = true, fall = true,
    make = true, take = true, give = true, keep = true, left = true, life = true,
    live = true, love = true, hate = true, like = true, time = true, mind = true,
    hard = true, fast = true, slow = true, sure = true, real = true,
    part = true, past = true, last = true, next = true, very = true, much = true,
    more = true, most = true, some = true, none = true, only = true, even = true,
    over = true, into = true, down = true, away = true, know = true, think = true,
    feel = true, seem = true, show = true, hear = true, mean = true, play = true,
    read = true, hand = true, head = true, face = true, eyes = true, side = true,
    door = true, wall = true, room = true, road = true, town = true, fire = true,
    wood = true, iron = true, rope = true, tape = true, drug = true, pill = true,
    care = true, cool = true, nice = true, kind = true, glad = true,
    lower = true, pick = true, pack = true, price = true, cover = true,
    power = true, tower = true, later = true, water = true, carry = true,
    trade = true, deal = true, meet = true, watch = true, leave = true,
}

local function isEditDistOne(a, b)
    local la, lb = #a, #b
    local diff = la - lb
    if diff < -1 or diff > 1 or a == b then return false end
    local i, j, edits = 1, 1, 0
    while i <= la and j <= lb do
        if string.byte(a, i) == string.byte(b, j) then
            i = i + 1
            j = j + 1
        else
            edits = edits + 1
            if edits > 1 then return false end
            if i < la and j < lb
                and string.byte(a, i) == string.byte(b, j + 1)
                and string.byte(a, i + 1) == string.byte(b, j)
            then
                i = i + 2
                j = j + 2
            elseif la > lb then
                i = i + 1
            elseif lb > la then
                j = j + 1
            else
                i = i + 1
                j = j + 1
            end
        end
    end
    if i <= la or j <= lb then edits = edits + 1 end
    return edits == 1
end

local function toSet(listOrMap)
    if type(listOrMap) ~= "table" then return nil end
    local set = {}
    local any = false
    for i = 1, #listOrMap do
        local v = listOrMap[i]
        if type(v) == "string" and v ~= "" then
            set[string.lower(v)] = true
            any = true
        end
    end
    for k, v in pairs(listOrMap) do
        if type(k) == "string" and v == true then
            set[string.lower(k)] = true
            any = true
        end
    end
    return any and set or nil
end

function AuditMod.Attach(LexiconRegistry, helpers)
    local normalizeDomain = helpers.normalizeDomain
    local normalizeLang = helpers.normalizeLang
    local recordExceptionCheck = helpers.recordExceptionCheck
    local getOrCreateDomain = helpers.getOrCreateDomain
    local Dialogue = helpers.dialogue

    function LexiconRegistry.RegisterDomain(domainID, schema)
        local d = normalizeDomain(domainID)
        if d == "" or type(schema) ~= "table" then return false, "invalid_schema" end
        local state = getOrCreateDomain(d)
        state.schema = {
            owner = type(schema.owner) == "string" and schema.owner or "PsychopatzCore",
            whenKeys = type(schema.whenKeys) == "table" and schema.whenKeys or nil,
            forms = toSet(schema.forms),
            kinds = toSet(schema.kinds),
            severities = toSet(schema.severities),
            forbidMirrorKinds = toSet(schema.forbidMirrorKinds),
        }
        if state.schema.whenKeys and Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
            Dialogue.RegisterKnownWhenKeys(state.schema.whenKeys)
        end
        return true, state.schema
    end

    function LexiconRegistry.GetDomainSchema(domainID)
        local state = LexiconRegistry._domains[normalizeDomain(domainID)]
        return state and state.schema or nil
    end

    function LexiconRegistry.Lemmatize(token)
        if type(token) ~= "string" or #token < 4 then return token end
        if string.sub(token, -3) == "ing" and #token >= 6 then
            return string.sub(token, 1, -4)
        end
        if string.sub(token, -2) == "ed" and #token >= 5 then
            return string.sub(token, 1, -3)
        end
        if string.sub(token, -2) == "es" and #token >= 5 then
            return string.sub(token, 1, -3)
        end
        if string.sub(token, -1) == "s" and string.sub(token, -2) ~= "ss" and #token >= 4 then
            return string.sub(token, 1, -2)
        end
        return token
    end

    function LexiconRegistry.LookupFuzzy(domain, token, lang, fullText)
        local state = LexiconRegistry._domains[normalizeDomain(domain)]
        if not state or type(token) ~= "string" then return nil end
        local idx = state.langs[normalizeLang(lang)]
        if not idx then return nil end
        local folded = LexiconRegistry.NormalizeToken(token)
        if #folded < 5 or FUZZY_SKIP_WORDS[folded] then return nil end
        for i = 1, #idx.entries do
            local e = idx.entries[i]
            if e.mirrorable == true and not string.find(e.canonical, " ", 1, true) and #e.canonical >= 4 then
                if isEditDistOne(folded, e.canonical) then
                    if not recordExceptionCheck(folded, fullText or folded, e.exceptions) then
                        return e
                    end
                end
            end
        end
        return nil
    end

    function LexiconRegistry.Audit(domain)
        local errors = {}
        local counts = {
            domains = 0, entries = 0, aliases = 0, hate_speech = 0,
            mirrorable = 0, non_mirrorable = 0,
            byKind = {}, bySeverity = {}, byForm = {},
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
                        end
                        local forbidMirror = state.schema and state.schema.forbidMirrorKinds or nil
                        local isForbidden = (forbidMirror and forbidMirror[e.kind] == true)
                            or (forbidMirror == nil and e.kind == "hate_speech")
                        if isForbidden and e.mirrorable == true then
                            errors[#errors + 1] = e.kind .. " entry '" .. e.canonical .. "' is mirrorable"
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
        return { ok = #errors == 0, counts = counts, errors = errors }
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
end

return AuditMod
