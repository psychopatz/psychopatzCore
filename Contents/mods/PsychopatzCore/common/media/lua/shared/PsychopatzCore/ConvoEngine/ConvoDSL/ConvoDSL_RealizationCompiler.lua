-- ConvoEngine: hand-written
-- Compiles .convo `realization` and `lexeme` blocks into the shared
-- PsychopatzCore.ConvoEngine.Realizations store consumed by UtterancePlan.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Compiler = PsychopatzCore.ConvoEngine.ConvoDSLRealizationCompiler or {}
PsychopatzCore.ConvoEngine.ConvoDSLRealizationCompiler = Compiler

local Store = PsychopatzCore.ConvoEngine.Realizations or {}
PsychopatzCore.ConvoEngine.Realizations = Store
Store.recordsByID = Store.recordsByID or {}
Store.list = Store.list or {}
Store.revision = tonumber(Store.revision) or 0

local function parsePatternTokens(pattern)
    pattern = tostring(pattern or "")
    local tokens = {}
    local pos = 1
    local len = #pattern
    while pos <= len do
        local s, e, kind, slot = string.find(pattern, "{(lexeme):([^}]+)}", pos)
        local s2, e2, kind2, slot2 = string.find(pattern, "{(slot):([^}]+)}", pos)
        if s2 and (not s or s2 < s) then
            s, e, kind, slot = s2, e2, kind2, slot2
        end
        if not s then
            tokens[#tokens + 1] = { kind = "literal", value = string.sub(pattern, pos) }
            break
        end
        if s > pos then
            tokens[#tokens + 1] = { kind = "literal", value = string.sub(pattern, pos, s - 1) }
        end
        tokens[#tokens + 1] = { kind = kind, slot = slot }
        pos = e + 1
    end
    return tokens
end

Compiler.ParsePatternTokens = parsePatternTokens

function Compiler.Reset()
    Store.recordsByID = {}
    Store.list = {}
    Store.revision = (tonumber(Store.revision) or 0) + 1
end

function Compiler.GetStore()
    return Store
end

local function upsertRecord(record)
    local id = tostring(record.id or "")
    if id == "" then return false end
    local existing = Store.recordsByID[id]
    Store.recordsByID[id] = record
    if existing then
        for i = 1, #Store.list do
            if Store.list[i] and Store.list[i].id == id then
                Store.list[i] = record
                return true
            end
        end
    end
    Store.list[#Store.list + 1] = record
    return true
end

function Compiler.Apply(scripts, langOverride, modID)
    if type(scripts) ~= "table" then return 0 end
    local count = 0
    for sIdx = 1, #scripts do
        local script = scripts[sIdx]
        local lang = string.upper(tostring(langOverride or script.language or "EN"))
        local owner = tostring(modID or (script.namespace == "core" and "PsychopatzCore" or "ProjectHoomans"))

        for i = 1, #(script.realizations or {}) do
            local item = script.realizations[i]
            local record = {
                id = item.id,
                type = "construction",
                strategy = item.strategy,
                dialogueAct = item.dialogueAct,
                domain = item.domain or "general",
                owner = item.owner or owner,
                locale = string.upper(tostring(item.locale or lang)),
                translationKey = item.translationKey,
                tokens = parsePatternTokens(item.pattern),
                pattern = item.pattern,
            }
            if upsertRecord(record) then count = count + 1 end
        end

        for i = 1, #(script.lexemes or {}) do
            local item = script.lexemes[i]
            local record = {
                id = item.id,
                type = "lexeme",
                concept = item.concept,
                domain = item.domain or "general",
                owner = item.owner or owner,
                translationKey = item.translationKey,
                fallback = item.fallback,
                aliases = item.aliases,
            }
            if upsertRecord(record) then count = count + 1 end
        end
    end
    if count > 0 then
        Store.revision = (tonumber(Store.revision) or 0) + 1
    end
    return count
end

return Compiler
