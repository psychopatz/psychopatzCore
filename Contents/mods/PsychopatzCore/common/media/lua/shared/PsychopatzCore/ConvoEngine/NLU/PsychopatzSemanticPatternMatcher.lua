PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
Semantics.Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"

local PatternMatcher = Semantics.PatternMatcher or {}
Semantics.PatternMatcher = PatternMatcher

local Support = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Support"
local Rules = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Rules"
local Captures = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Captures"
local Match = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Match"

Match.Install(PatternMatcher, Rules, Captures, Support)

function PatternMatcher.ResolveEmit(value, captures)
    return Captures.resolveEmit(value, captures)
end

return PatternMatcher
