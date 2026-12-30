-- Pure-data Dialogue pool for in-character out-of-scope physical/companion orders (E8B).
-- Covers radio vs. in_person x voiceRegister x feelingFamily so traders and non-companion
-- actors answer authentically in-character instead of emitting robotic fallbacks.
-- Pure ASCII ('-'), 1993 Knox Country voice, <= 3 {lex.*} tokens/line.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterPool("social.action.out_of_scope", {
    -- Radio channel x feelingFamily x voiceRegister
    {
        id = "oos_radio_aversive_rough",
        tier = "normal",
        when = { channel = "radio", feelingFamily = "aversive", voiceRegister = "rough" },
        lines = {
            "Are you hearing yourself, {listener.vocative}? I'm on a radio miles out, not your hired muscle.",
            "Save the orders for somebody standing next to you - I'm over the airwaves, not running errands.",
        },
    },
    {
        id = "oos_radio_aversive",
        tier = "normal",
        when = { channel = "radio", feelingFamily = "aversive" },
        lines = {
            "Wrong frequency for barking orders, {listener.vocative}. I'm on a walkie, not standing in your doorway.",
            "Cut the bossing over the radio - I can't walk your halls from ten miles down the highway.",
        },
    },
    {
        id = "oos_radio_vulnerable",
        tier = "normal",
        when = { channel = "radio", feelingFamily = "vulnerable" },
        lines = {
            "I'm miles away on this radio, {listener.vocative} - I can't reach you from here, just stay quiet and hold tight.",
            "Wish I could lend a hand over the air, {listener.vocative}, but it's just static between us right now.",
        },
    },
    {
        id = "oos_radio_positive_mercantile",
        tier = "normal",
        when = { channel = "radio", feelingFamily = "positive", voiceRegister = "mercantile" },
        lines = {
            "Haha, you've got me on the walkie, {listener.vocative} - I run trade stock, not house sweeps. Need gear instead?",
            "Can't climb your stairs through a transceiver, {listener.vocative}, though I can haul supplies your way on the next run.",
        },
    },
    {
        id = "oos_radio_tactical",
        tier = "normal",
        when = { channel = "radio", voiceRegister = "tactical" },
        lines = {
            "Negative, {listener.vocative} - I'm remote on comms, not on your perimeter. Keep this channel for intel or trade.",
            "Can't execute ground orders over radio, {listener.vocative}. I'm off-site holding my own route.",
        },
    },
    {
        id = "oos_radio_mercantile",
        tier = "normal",
        when = { channel = "radio", voiceRegister = "mercantile" },
        lines = {
            "You're talking to a trader over the airwaves, {listener.vocative} - I move goods, not furniture. Need supplies?",
            "Can't step into your house through a walkie, {listener.vocative}. Let me know if you want to barter or set a meet.",
        },
    },
    {
        id = "oos_radio_warm",
        tier = "normal",
        when = { channel = "radio", voiceRegister = "warm" },
        lines = {
            "I'm way down the road on this radio, {listener.vocative} - can't help hands-on from here, sorry.",
            "Can't do that over a radio line, {listener.vocative}, though I hope you're holding up alright over there.",
        },
    },
    {
        id = "oos_radio_guarded",
        tier = "normal",
        when = { channel = "radio", voiceRegister = "guarded" },
        lines = {
            "I'm on a radio miles away, {listener.vocative}. Handle your own rooms - I'm not your crew.",
            "Can't do field work over a signal, {listener.vocative}. Keep it to what's on the air.",
        },
    },
    {
        id = "oos_radio_rough",
        tier = "normal",
        when = { channel = "radio", voiceRegister = "rough" },
        lines = {
            "I'm miles away on a handset, {listener.vocative}, not standing in your living room. Handle it yourself.",
            "Not a chance over a walkie, {listener.vocative} - I'm hauling my own skin down the highway.",
        },
    },
    -- In-person channel x feelingFamily x voiceRegister
    {
        id = "oos_inperson_aversive",
        tier = "normal",
        when = { channel = "in_person", feelingFamily = "aversive" },
        lines = {
            "Easy with the orders, {listener.vocative} - I don't work for you and I'm not playing pack mule.",
            "Do I look like your errand runner, {listener.vocative}? Handle your own chores.",
        },
    },
    {
        id = "oos_inperson_vulnerable",
        tier = "normal",
        when = { channel = "in_person", feelingFamily = "vulnerable" },
        lines = {
            "I've got my own hands full keeping my gear together, {listener.vocative} - I can't run point for you.",
            "Sorry, {listener.vocative}, I'm stretched thin watching my own pack right now.",
        },
    },
    {
        id = "oos_inperson_positive_mercantile",
        tier = "normal",
        when = { channel = "in_person", feelingFamily = "positive", voiceRegister = "mercantile" },
        lines = {
            "Good try, {listener.vocative}, but I run a ledger, not a work crew - happy to sell you nails or planks though.",
            "I stick to hauling stock, {listener.vocative}. If you need gear to handle that yourself, check my pack.",
        },
    },
    {
        id = "oos_inperson_tactical",
        tier = "normal",
        when = { channel = "in_person", voiceRegister = "tactical" },
        lines = {
            "Negative, {listener.vocative} - I'm assigned to my own post, not taking squad orders from you.",
            "Outside my brief, {listener.vocative}. I hold my ground here; you clear your own rooms.",
        },
    },
    {
        id = "oos_inperson_mercantile",
        tier = "normal",
        when = { channel = "in_person", voiceRegister = "mercantile" },
        lines = {
            "I'm a trader, not hired muscle, {listener.vocative} - I keep my eyes on the stock and the road.",
            "Not in my line of work, {listener.vocative}. I barter supplies; the heavy lifting is on you.",
        },
    },
    {
        id = "oos_inperson_warm",
        tier = "normal",
        when = { channel = "in_person", voiceRegister = "warm" },
        lines = {
            "Wish I could help with that, {listener.vocative}, but I've got my own run to stick to.",
            "Can't drop my post for that, {listener.vocative}, though good luck getting it sorted.",
        },
    },
    {
        id = "oos_inperson_rough",
        tier = "normal",
        when = { channel = "in_person", voiceRegister = "rough" },
        lines = {
            "I don't take marching orders from strangers, {listener.vocative}. Do your own dirty work.",
            "Not your grunt, {listener.vocative}. Keep your orders for your own crew.",
        },
    },
    {
        id = "oos_inperson_guarded",
        tier = "normal",
        when = { channel = "in_person", voiceRegister = "guarded" },
        lines = {
            "I'm not part of your outfit, {listener.vocative} - I stay where I am and mind my own gear.",
            "Can't do that for you, {listener.vocative}. I don't take field orders from folks outside my crew.",
        },
    },
    -- Fallbacks
    {
        id = "oos_radio_fallback",
        tier = "fallback",
        when = { channel = "radio" },
        lines = {
            "Can't do hands-on work through a radio - I'm miles down the road.",
            "You've got me on the airwaves, {listener.vocative}, not standing beside you.",
        },
    },
    {
        id = "oos_default_fallback",
        tier = "fallback",
        lines = {
            "Not taking orders like that - I've got my own road to mind.",
            "That's outside what I do, {listener.vocative}. Handle that end yourself.",
        },
    },
})

return true
