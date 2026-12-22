local _Registry = require "PsychopatzCore/ConvoEngine/FoundationRegistry"
return _Registry.RegisterPatterns({
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "who",
            },
            {
                ["kind"] = "literal",
                ["value"] = "are",
            },
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
            {
                ["kind"] = "literal",
                ["value"] = "with",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_faction_are_you_on",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "on" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_faction_are_you_in",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "in" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_faction_are_you_with",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "with" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.which_faction_are_you_on",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "which" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "on" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.which_faction_are_you_in",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "which" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "in" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.which_faction_are_you_with",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "which" },
            { ["kind"] = "literal", ["value"] = "faction" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "with" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_is_your_faction",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "is" },
            { ["kind"] = "literal", ["value"] = "your" },
            { ["kind"] = "literal", ["value"] = "faction" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_group_are_you_with",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "group" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "with" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.what_group_are_you_in",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "what" },
            { ["kind"] = "literal", ["value"] = "group" },
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "in" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.who_do_you_work_for",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "who" },
            { ["kind"] = "literal", ["value"] = "do" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "work" },
            { ["kind"] = "literal", ["value"] = "for" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.are_you_in_a_faction",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "in" },
            { ["kind"] = "literal", ["value"] = "a" },
            { ["kind"] = "literal", ["value"] = "faction" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "faction",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_FACTION",
        },
        ["id"] = "pnc.question.identity.faction.are_you_with_a_faction",
        ["match"] = {
            { ["kind"] = "literal", ["value"] = "are" },
            { ["kind"] = "literal", ["value"] = "you" },
            { ["kind"] = "literal", ["value"] = "with" },
            { ["kind"] = "literal", ["value"] = "a" },
            { ["kind"] = "literal", ["value"] = "faction" },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "nickname",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_NICKNAME",
        },
        ["id"] = "pnc.question.identity.nickname",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
            },
            {
                ["kind"] = "literal",
                ["value"] = "do",
            },
            {
                ["kind"] = "literal",
                ["value"] = "people",
            },
            {
                ["kind"] = "literal",
                ["value"] = "call",
            },
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "identity",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["socialContext"] = {
                ["directed"] = true,
                ["identityFacet"] = "surname",
            },
            ["speechAct"] = "QUESTION",
            ["subject"] = "IDENTITY_SURNAME",
        },
        ["id"] = "pnc.question.identity.surname",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
            },
            {
                ["kind"] = "literal",
                ["value"] = "is",
            },
            {
                ["kind"] = "literal",
                ["value"] = "your",
            },
            {
                ["kind"] = "literal",
                ["value"] = "surname",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 122,
    },
})
