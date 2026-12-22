-- Generated semantic lexicon verb morphology aggregator data shard.
-- Provenance and the WordNet license notice are carried by the hub module.

local verbForms = {}
local function merge(source)
    for surface, form in pairs(source) do
        verbForms[surface] = form
    end
end

merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Accept")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Acknowledge")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Agree")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Disagree")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Fetch")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Follow")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Go")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Have")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Help")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Refuse")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Stop")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Take")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Thank")
merge(require "PsychopatzCore/ConvoEngine/NLU/Generated/Lexicon/VerbForms/Want")

return verbForms
