PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU

Semantics.IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
Semantics.Predicate = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPredicate"
Semantics.Provider = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticProvider"
Semantics.Normalizer = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
Semantics.Registry = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
Semantics.SurfaceRecovery = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticSurfaceRecovery"
Semantics.Confidence = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConfidence"
Semantics.Context = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticContext"
Semantics.FuzzyMatcher = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFuzzyMatcher"
Semantics.ConceptMatcher = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConceptMatcher"
Semantics.PatternMatcher = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher"
Semantics.Parser = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
Semantics.Autocomplete = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"
Semantics.PackRegistry = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPackRegistry"

Semantics.VERSION = Semantics.VERSION or 1

-- Small convenience facade for domain modules. The underlying registries
-- remain available when a caller needs explicit ownership or diagnostics.
function Semantics.RegisterConcept(definition)
    return Semantics.Registry.RegisterConcept(definition)
end

function Semantics.RegisterSpeechAct(definition, metadata)
    return Semantics.Registry.RegisterSpeechAct(definition, metadata)
end

function Semantics.RegisterPattern(definition)
    return Semantics.Registry.RegisterPattern(definition)
end

function Semantics.UnregisterConcept(id)
    return Semantics.Registry.UnregisterConcept(id)
end

function Semantics.UnregisterSpeechAct(id)
    return Semantics.Registry.UnregisterSpeechAct(id)
end

function Semantics.UnregisterPattern(id)
    return Semantics.Registry.UnregisterPattern(id)
end

function Semantics.Parse(text, options)
    return Semantics.Parser.Parse(text, options)
end

function Semantics.RegisterPack(spec)
    return Semantics.PackRegistry.RegisterPack(spec)
end

function Semantics.UnregisterPack(packID)
    return Semantics.PackRegistry.UnregisterPack(packID)
end

function Semantics.GetPack(packID)
    return Semantics.PackRegistry.GetPack(packID)
end

function Semantics.ListPacks()
    return Semantics.PackRegistry.ListPacks()
end

function Semantics.RegisterActionProvider(providerSpec)
    return Semantics.PackRegistry.RegisterActionProvider(providerSpec)
end

function Semantics.CollectActions(context, options)
    return Semantics.PackRegistry.CollectActions(context, options)
end

function Semantics.RegisterDialogueBlock(blockSpec)
    return Semantics.PackRegistry.RegisterDialogueBlock(blockSpec)
end

function Semantics.GetDialogueBlock(blockID)
    return Semantics.PackRegistry.GetDialogueBlock(blockID)
end

function Semantics.ListDialogueBlocks(category)
    return Semantics.PackRegistry.ListDialogueBlocks(category)
end

function Semantics.SelectDialogueBlock(category, context, seed)
    return Semantics.PackRegistry.SelectDialogueBlock(category, context, seed)
end

return Semantics
