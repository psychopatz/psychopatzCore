-- Modular Verb-Frame Semantic Role Parser (compositional fallback).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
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

VerbFrame.VERSION = 2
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
    WAIT_AT = "STAY",
}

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
            local lw = string.lower(tostring(spec.verbs[i]))
            VerbFrame.VerbAliases["word:" .. lw] = id
            if #lw >= 4 and not VerbFrame._wordListSet[lw] then
                VerbFrame._wordListSet[lw] = true
                VerbFrame._wordList[#VerbFrame._wordList + 1] = lw
            end
        end
    end
    return true
end

function VerbFrame.AuditCollisions()
    local seenVerbs = {}
    local seenConcepts = {}
    local collisions = {}
    local frameIDs = {}
    for id in pairs(VerbFrame.Frames) do
        frameIDs[#frameIDs + 1] = id
    end
    PC_Util.sort(frameIDs, _sortAsc)
    for i = 1, #frameIDs do
        local id = frameIDs[i]
        local spec = VerbFrame.Frames[id]
        if type(spec) == "table" then
            if type(spec.verbs) == "table" then
                for j = 1, #spec.verbs do
                    local w = string.lower(tostring(spec.verbs[j] or ""))
                    if w ~= "" then
                        if seenVerbs[w] and seenVerbs[w] ~= id then
                            collisions[#collisions + 1] = {
                                kind = "verb",
                                key = w,
                                firstFrame = seenVerbs[w],
                                secondFrame = id,
                            }
                        else
                            seenVerbs[w] = id
                        end
                    end
                end
            end
            if type(spec.concepts) == "table" then
                for j = 1, #spec.concepts do
                    local c = string.upper(tostring(spec.concepts[j] or ""))
                    if c ~= "" then
                        if seenConcepts[c] and seenConcepts[c] ~= id then
                            collisions[#collisions + 1] = {
                                kind = "concept",
                                key = c,
                                firstFrame = seenConcepts[c],
                                secondFrame = id,
                            }
                        else
                            seenConcepts[c] = id
                        end
                    end
                end
            end
        end
    end
    return collisions
end

local _ir = IR
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser_Frames"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser_Parse"

function VerbFrame.Parse(normalized, symbols, parseOpts)
    local candidate, usedFuzzy = Internal.ParseInner(normalized, symbols, parseOpts)
    if candidate and usedFuzzy then
        candidate.fuzzy = true
        if type(candidate.match) == "table" then
            candidate.match.fuzzyCount = 1
        end
        if type(candidate.ir) == "table" then
            candidate.ir.diagnostics = type(candidate.ir.diagnostics) == "table"
                and candidate.ir.diagnostics or {}
            candidate.ir.diagnostics.fuzzyMatch = true
            candidate.ir.diagnostics.fuzzyVerb = true
        end
    end
    return candidate
end

return VerbFrame
