-- Tier-1 SemanticRegistry patterns for PsychopatzCore.ConvoEngine.CoreDepartureTopics.
-- Precedes Tier-2 VerbFrameParser (DROP/STORE/FETCH) and bare FAREWELL ("heading out")
-- so explicit departure schedule Q&A, hold extension, polite release, and force-leave
-- phrases emit canonical intent + speechAct + action + topic cleanly.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 95 LOC).

local SemReg = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"

local M = {}

function M.Register(owner)
    if not SemReg or type(SemReg.RegisterConcept) ~= "function"
        or type(SemReg.RegisterPattern) ~= "function"
    then
        return false
    end
    local specs = {
        {
            id = "core.departure.ask",
            intent = "QUESTION", speechAct = "QUESTION", action = "WHEN_LEAVING",
            topic = "departure_schedule", subject = "DEPARTURE_SCHEDULE", priority = 114,
            aliases = {
                "when are you leaving", "how long are you staying here", "when are you packing up",
                "when do you roll out", "how much longer are you sticking around", "leaving soon",
                "heading out soon", "are you leaving soon", "are you heading out soon",
                "when are you heading out", "when do you head out",
            },
        },
        {
            id = "core.departure.extend",
            intent = "REQUEST", speechAct = "REQUEST", action = "EXTEND_STAY",
            topic = "extend_stay", subject = "DEPARTURE_SCHEDULE", priority = 114,
            aliases = {
                "can you wait a little longer", "stick around a bit longer", "give me an extra hour",
                "push the meet back", "hold off leaving a little longer", "hold off leaving for a bit",
                "don't pack up yet", "dont pack up yet", "don't leave just yet", "dont leave just yet",
            },
        },
        {
            id = "core.departure.dismiss",
            intent = "REQUEST", speechAct = "REQUEST", action = "DISMISS_POLITE",
            topic = "dismiss_polite", subject = "DEPARTURE_SCHEDULE", priority = 114,
            aliases = {
                "we're all set, you can head out", "we are all set you can head out",
                "you can head out now, safe travels", "you can head out now safe travels",
                "call off the meet", "cancel the rendezvous", "no need to wait anymore",
                "you don't need to wait anymore", "you dont need to wait anymore",
            },
        },
        {
            id = "core.departure.force",
            intent = "REQUEST", speechAct = "REQUEST", action = "FORCE_LEAVE",
            topic = "force_leave", subject = "DEPARTURE_SCHEDULE", priority = 114,
            aliases = {
                "get out of here", "leave now", "leave right now", "you need to leave",
                "you need to leave right now", "get off my property", "pack your things and leave",
                "pack up and leave", "clear out of my camp", "clear out of here",
                "get out of my base", "get out of my house",
            },
        },
    }
    for i = 1, #specs do
        local s = specs[i]
        local cid = "concept." .. s.id
        SemReg.RegisterConcept({ id = cid, owner = owner, kind = "phrase", aliases = s.aliases })
        SemReg.RegisterPattern({
            id = "pattern." .. s.id,
            owner = owner,
            priority = s.priority,
            match = { { concept = cid } },
            emit = {
                intent = s.intent,
                speechAct = s.speechAct,
                action = s.action,
                topic = s.topic,
                subject = s.subject,
                factClass = s.topic,
            },
        })
    end
    return true
end

return M
