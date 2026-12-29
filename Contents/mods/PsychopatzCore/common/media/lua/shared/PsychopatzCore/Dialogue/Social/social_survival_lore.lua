-- Pure-data Dialogue pools for K2 survival lore, promises, combat praise & threat warnings.
-- 1993 Knox Country voice, pure ASCII, <= 3 {lex.*} tokens per line.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterPool("core.social.survival_duration", {
    {
        id = "survival_duration_normal",
        tier = "normal",
        lines = {
            "Feels like a year {lex.knox.time_hedge}, even if the calendar says weeks.",
            "Lost count after the phones went dead {lex.knox.time_hedge}.",
            "Long enough to learn not to trust quiet streets {lex.knox.time_hedge}.",
        },
    },
    {
        id = "survival_duration_fallback",
        tier = "fallback",
        lines = {
            "Long enough to stop counting the days.",
        },
    },
})

Dialogue.RegisterPool("core.social.other_survivors", {
    {
        id = "other_survivors_normal",
        tier = "normal",
        lines = {
            "Saw a few headlights past the highway, nobody stopped to wave.",
            "Most folks stay indoors and keep their curtains drawn now.",
            "{lex.survival.lore_hedge} - pockets of people hold out where the fences last.",
        },
    },
    {
        id = "other_survivors_fallback",
        tier = "fallback",
        lines = {
            "Hard to tell who's still breathing out here.",
        },
    },
})

Dialogue.RegisterPool("core.social.town_history", {
    {
        id = "town_history_normal",
        tier = "normal",
        lines = {
            "Went south fast once the radio stopped giving straight answers.",
            "{lex.survival.lore_hedge} - first it was the cough, then the sirens stopped.",
            "Half the town packed their station wagons and jammed the highway.",
        },
    },
    {
        id = "town_history_fallback",
        tier = "fallback",
        lines = {
            "Whole place fell apart in less than a week.",
        },
    },
})

Dialogue.RegisterPool("core.social.season_outlook", {
    {
        id = "season_outlook_normal",
        tier = "normal",
        lines = {
            "{lex.survival.winter_hedge}, we'll make it to spring.",
            "Gonna need firewood, heavy coats, and cans tucked away before frost.",
            "Cold kills slower than the dead, so we stock up while the roads are clear.",
        },
    },
    {
        id = "season_outlook_fallback",
        tier = "fallback",
        lines = {
            "Take it one cold front at a time.",
        },
    },
})

Dialogue.RegisterPool("core.social.promise_help", {
    {
        id = "promise_help_normal",
        tier = "normal",
        lines = {
            "{lex.survival.promise_ack}",
            "Appreciate hearing that. Hard to find steady hands anymore.",
            "Right back at you. Stay close when things get loud.",
        },
    },
    {
        id = "promise_help_fallback",
        tier = "fallback",
        lines = {
            "Means a lot. I'll watch yours too.",
        },
    },
})

Dialogue.RegisterPool("core.social.praise_combat", {
    {
        id = "praise_combat_normal",
        tier = "normal",
        lines = {
            "Just glad it connected. Let's keep moving.",
            "Hands are still shaking, not gonna lie. Thanks.",
            "Good thing we're watching out for each other.",
        },
    },
    {
        id = "praise_combat_fallback",
        tier = "fallback",
        lines = {
            "Thanks - just trying to keep us both upright.",
        },
    },
})

Dialogue.RegisterPool("core.social.warn_danger", {
    {
        id = "warn_danger_normal",
        tier = "normal",
        lines = {
            "{lex.combat.heads_up} - staying quiet and keeping my eyes peeled.",
            "Copy that. Lowering my voice and watching the angles.",
            "{lex.combat.heads_up} - point me where you heard it.",
        },
    },
    {
        id = "warn_danger_fallback",
        tier = "fallback",
        lines = {
            "Heads up - staying sharp.",
        },
    },
})

return true
