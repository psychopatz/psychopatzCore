local _Registry = require "PsychopatzCore/ConvoEngine/FoundationRegistry"
return _Registry.RegisterPatterns({
    {
        ["confidence"] = 0.97,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "ACTIVITY",
        },
        ["id"] = "pnc.dataset.question.activity.what_are_you_focused_on",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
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
                ["value"] = "focused",
            },
            {
                ["kind"] = "literal",
                ["value"] = "on",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "ACTIVITY",
        },
        ["id"] = "pnc.dataset.question.activity.what_are_you_working_on",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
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
                ["value"] = "working",
            },
            {
                ["kind"] = "literal",
                ["value"] = "on",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "ACTIVITY",
        },
        ["id"] = "pnc.dataset.question.activity.what_have_you_been_doing_today",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
            },
            {
                ["kind"] = "literal",
                ["value"] = "have",
            },
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
            {
                ["kind"] = "literal",
                ["value"] = "been",
            },
            {
                ["kind"] = "literal",
                ["value"] = "doing",
            },
            {
                ["kind"] = "literal",
                ["value"] = "today",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "ACTIVITY",
        },
        ["id"] = "pnc.dataset.question.activity.what_have_you_been_up_to_lately",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "what",
            },
            {
                ["kind"] = "literal",
                ["value"] = "have",
            },
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
            {
                ["kind"] = "literal",
                ["value"] = "been",
            },
            {
                ["kind"] = "literal",
                ["value"] = "up",
            },
            {
                ["kind"] = "literal",
                ["value"] = "to",
            },
            {
                ["kind"] = "literal",
                ["value"] = "lately",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.99,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.are_you_holding_up_okay",
        ["match"] = {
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
                ["value"] = "holding",
            },
            {
                ["kind"] = "literal",
                ["value"] = "up",
            },
            {
                ["kind"] = "literal",
                ["value"] = "okay",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_are_things_going",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
            },
            {
                ["kind"] = "literal",
                ["value"] = "are",
            },
            {
                ["kind"] = "literal",
                ["value"] = "things",
            },
            {
                ["kind"] = "literal",
                ["value"] = "going",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.99,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_are_you_doing",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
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
                ["value"] = "doing",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.99,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_are_you_holding_up",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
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
                ["value"] = "holding",
            },
            {
                ["kind"] = "literal",
                ["value"] = "up",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.97,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_are_you_managing",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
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
                ["value"] = "managing",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.97,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_has_your_day_been",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
            },
            {
                ["kind"] = "literal",
                ["value"] = "has",
            },
            {
                ["kind"] = "literal",
                ["value"] = "your",
            },
            {
                ["kind"] = "literal",
                ["value"] = "day",
            },
            {
                ["kind"] = "literal",
                ["value"] = "been",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.how_is_everything_going",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how",
            },
            {
                ["kind"] = "literal",
                ["value"] = "is",
            },
            {
                ["kind"] = "literal",
                ["value"] = "everything",
            },
            {
                ["kind"] = "literal",
                ["value"] = "going",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.98,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.hows_everything_going",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "how's",
            },
            {
                ["kind"] = "literal",
                ["value"] = "everything",
            },
            {
                ["kind"] = "literal",
                ["value"] = "going",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
    {
        ["confidence"] = 0.99,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.what_is_going_on_with_you",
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
                ["value"] = "going",
            },
            {
                ["kind"] = "literal",
                ["value"] = "on",
            },
            {
                ["kind"] = "literal",
                ["value"] = "with",
            },
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
        },
        ["metadata"] = {
            ["mapping"] = {
                ["canonicalConcept"] = "WELLBEING",
                ["dialogueState"] = "WELLBEING_FOLLOW_UP",
                ["sourceRefs"] = {
                    "MASSIVE",
                    "SGD",
                },
            },
            ["reviewed"] = true,
            ["sourceRefs"] = {
                "MASSIVE",
                "SGD",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 164,
    },
    {
        ["confidence"] = 0.97,
        ["domain"] = "question",
        ["emit"] = {
            ["intent"] = "QUESTION",
            ["speechAct"] = "QUESTION",
            ["subject"] = "WELLBEING",
        },
        ["id"] = "pnc.dataset.question.wellbeing.you_doing_all_right",
        ["match"] = {
            {
                ["kind"] = "literal",
                ["value"] = "you",
            },
            {
                ["kind"] = "literal",
                ["value"] = "doing",
            },
            {
                ["kind"] = "literal",
                ["value"] = "all",
            },
            {
                ["kind"] = "literal",
                ["value"] = "right",
            },
        },
        ["owner"] = "PsychopatzCore",
        ["priority"] = 120,
    },
})
