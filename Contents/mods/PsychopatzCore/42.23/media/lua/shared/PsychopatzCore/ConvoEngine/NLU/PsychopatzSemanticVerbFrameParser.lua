-- Modular Verb-Frame Semantic Role Parser (compositional fallback).
-- Binds frames to canonical PRED_* concepts populated from VerbLexemesLexicon_EN.
-- Kahlua2-safe Lua 5.1; <= 210 LOC.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"

local VerbFrame = Semantics.VerbFrameParser or {}
Semantics.VerbFrameParser = VerbFrame
local Internal = VerbFrame.Internal or {}
VerbFrame.Internal = Internal

VerbFrame.VERSION = 3
VerbFrame.Frames = VerbFrame.Frames or {}
VerbFrame.VerbAliases = VerbFrame.VerbAliases or {}
VerbFrame._wordList = VerbFrame._wordList or {}
VerbFrame._wordListSet = VerbFrame._wordListSet or {}

VerbFrame.NegatedActionMap = VerbFrame.NegatedActionMap or {
    FOLLOW  = "STAY",
    ATTACK  = "HOLD_FIRE",
    SIT     = "STAND",
    POSTURE = "STAND",
    MOVE    = "STAY",
    MOVE_TO = "STAY",
    WAIT_AT = "STAY",
}

local function addVerbWord(lw, frameID)
    if type(lw) ~= "string" or lw == "" then return end
    VerbFrame.VerbAliases["word:" .. lw] = frameID
    if #lw > 4 and not string.find(lw, " ", 1, true) and not VerbFrame._wordListSet[lw] then
        VerbFrame._wordListSet[lw] = true
        VerbFrame._wordList[#VerbFrame._wordList + 1] = lw
    end
end

function VerbFrame.RegisterNegatedAction(action, invertedAction)
    local a = string.upper(tostring(action or ""))
    local inv = string.upper(tostring(invertedAction or ""))
    if a == "" or inv == "" then return false end
    VerbFrame.NegatedActionMap[a] = inv
    return true
end

function VerbFrame.ResolveNegatedAction(action)
    local a = string.upper(tostring(action or ""))
    return VerbFrame.NegatedActionMap[a] or action
end

function VerbFrame.RegisterVerbFrame(frameID, spec)
    local id = string.upper(tostring(frameID or ""))
    if id == "" or type(spec) ~= "table" then return false end
    VerbFrame.Frames[id] = spec
    if type(spec.concepts) == "table" then
        for i = 1, #spec.concepts do
            VerbFrame.VerbAliases["concept:" .. string.upper(tostring(spec.concepts[i]))] = id
        end
    end
    if type(spec.verbs) == "table" then
        for i = 1, #spec.verbs do
            addVerbWord(string.lower(tostring(spec.verbs[i])), id)
        end
    end
    return true
end

function VerbFrame.SyncFromVerbLexemes(lang)
    pcall(require, "PsychopatzCore/Definitions/Lexicons/VerbLexemesLexicon_EN")
    local entries = LexiconRegistry and LexiconRegistry.ListEntries("verb_lexemes", lang or "EN") or {}
    local synced = 0
    for i = 1, #entries do
        local e = entries[i]
        local conceptID = string.upper(tostring(e.canonical or ""))
        local fid = VerbFrame.VerbAliases["concept:" .. conceptID]
        if fid and VerbFrame.Frames[fid] then
            for j = 1, #(e.aliases or {}) do
                local alias = string.lower(tostring(e.aliases[j] or ""))
                if alias ~= "" and alias ~= e.canonical then
                    addVerbWord(alias, fid)
                    synced = synced + 1
                end
            end
        end
    end
    if LexiconRegistry and type(LexiconRegistry.SyncVerbFormsToSemanticRegistry) == "function" then
        LexiconRegistry.SyncVerbFormsToSemanticRegistry(Semantics.Registry, lang or "EN")
    end
    return synced
end

function VerbFrame.AuditCollisions()
    local seenVerbs, seenConcepts, collisions, frameIDs = {}, {}, {}, {}
    for id in pairs(VerbFrame.Frames) do frameIDs[#frameIDs + 1] = id end
    PC_Util.sort(frameIDs)
    for i = 1, #frameIDs do
        local id = frameIDs[i]
        local spec = VerbFrame.Frames[id]
        if type(spec) == "table" then
            for j = 1, #(spec.verbs or {}) do
                local w = string.lower(tostring(spec.verbs[j] or ""))
                if w ~= "" then
                    if seenVerbs[w] and seenVerbs[w] ~= id then
                        collisions[#collisions + 1] = { kind = "verb", key = w, firstFrame = seenVerbs[w], secondFrame = id }
                    else
                        seenVerbs[w] = id
                    end
                end
            end
            for j = 1, #(spec.concepts or {}) do
                local c = string.upper(tostring(spec.concepts[j] or ""))
                if c ~= "" then
                    if seenConcepts[c] and seenConcepts[c] ~= id then
                        collisions[#collisions + 1] = { kind = "concept", key = c, firstFrame = seenConcepts[c], secondFrame = id }
                    else
                        seenConcepts[c] = id
                    end
                end
            end
        end
    end
    return collisions
end

local _ir = IR
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser_Frames"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser_Lookup"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser_Parse"
VerbFrame.SyncFromVerbLexemes("EN")

local NON_IMPERATIVE_STARTERS = {
    what = true, who = true, where = true, when = true, why = true,
    how = true, which = true, is = true, are = true, was = true,
    were = true, does = true, did = true, has = true, should = true,
    shuold = true, so = true,
}

local OOD_VERB_NEEDLES = {
    "checking account", "bank account", "personal information", "stories on instagram",
    "instagram", "in a movie", "use a laugh", "close the account", "money out of",
    "articles on", "weather forecast", "wallet location", "gps location",
    "information on", "suggestion for", "better plans", "divorce lawyer",
    "rental skis", "driving range", "architecture college", "colosseum",
    "remedies to", "resources to", "hang out around this house often",
    "stop sign", "should we ", "fight or run", "search up", "search all",
    "ferris wheel", "search history", "appliance repairman",
    "internet", "browser", "website", "low power mode",
    "bring it on", "stand our ground", "stand my ground", "hold our ground",
}

local function isBlockedByOodOrQuestion(normalized)
    if type(normalized) ~= "table" then return true end
    local tokens = normalized.tokens
    if type(tokens) ~= "table" or #tokens == 0 then return true end
    if NON_IMPERATIVE_STARTERS[tokens[1]] then return true end
    local rawLow = string.lower(tostring(normalized.rawText or normalized.normalizedText or ""))
    for i = 1, #OOD_VERB_NEEDLES do
        if string.find(rawLow, OOD_VERB_NEEDLES[i], 1, true) ~= nil then return true end
    end
    return false
end

function VerbFrame.Parse(normalized, symbols, parseOpts)
    if isBlockedByOodOrQuestion(normalized) then return nil end
    local candidate, usedFuzzy = Internal.ParseInner(normalized, symbols, parseOpts)
    if candidate and usedFuzzy then
        candidate.fuzzy = true
        if type(candidate.match) == "table" then candidate.match.fuzzyCount = 1 end
        if type(candidate.ir) == "table" then
            candidate.ir.diagnostics = type(candidate.ir.diagnostics) == "table" and candidate.ir.diagnostics or {}
            candidate.ir.diagnostics.fuzzyMatch = true
            candidate.ir.diagnostics.fuzzyVerb = true
        end
    end
    return candidate
end

return VerbFrame
