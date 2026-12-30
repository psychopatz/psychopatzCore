-- Pure-data Dialogue pools for distilled Affective Fallback & Survival Affordances (K6-2).
-- Personality-, bond-, and mood-gated 1993 Knox Country survivor voice (zero chatbot empathy).
-- Pure ASCII, Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({ "affectKind", "affordanceNeed" })
end

Dialogue.RegisterPool("core.social.affect.grief", {
    {
        id = "aff_grief_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "I know... losing good people never sits right. Take a breath, I'm right here.",
            "We carry their names with us. Come on, stay close - you don't have to shoulder that alone.",
        },
    },
    {
        id = "aff_grief_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Everyone out here lost somebody. Burying your head won't keep you alive.",
            "Save the eulogy for a quiet room - dead weight gets folks killed.",
        },
    },
    {
        id = "aff_grief_guarded",
        tier = "normal",
        when = { socialStyle = "guarded" },
        lines = {
            "Rough hand we all got dealt. Keep your boots moving or the quiet gets inside your head.",
            "Lost plenty myself since July. Best you can do is stay upright.",
        },
    },
    {
        id = "aff_grief_fallback",
        tier = "fallback",
        lines = {
            "Hard way to live, burying folks you knew. Take a second, then let's keep moving.",
            "Knox took a lot from all of us. Catch your breath when you need to.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.fear", {
    {
        id = "aff_fear_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Easy - breathe slow and stick on my shoulder. I've got your back.",
            "Nerves mean you're paying attention. Stay near me and we'll get through this.",
        },
    },
    {
        id = "aff_fear_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Keep your shaking hands off the trigger and pull it together.",
            "Panic gets loud, and loud brings walkers. Lock it down.",
        },
    },
    {
        id = "aff_fear_fallback",
        tier = "fallback",
        lines = {
            "Keep your breathing low and your eyes on the exits - fear's fine, freezing isn't.",
            "Steady now. Check your corners and take it one room at a time.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.anger", {
    {
        id = "aff_anger_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Yeah, it's enough to make anybody boil over. Save that fire for the deadheads.",
            "I hear you - whole county went to hell. Don't burn yourself out over it.",
        },
    },
    {
        id = "aff_anger_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Point that temper somewhere else - I didn't start this mess.",
            "Bark all you want, just don't aim it at me.",
        },
    },
    {
        id = "aff_anger_fallback",
        tier = "fallback",
        lines = {
            "Plenty of reason to be sore out here. Just keep a cool head when things get tight.",
            "Don't blame you for being fed up. Keep your voice down so we don't draw company.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.gratitude", {
    {
        id = "aff_gratitude_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Anytime. Good folks look out for each other out here.",
            "No need to count favors between us - just stay alive.",
        },
    },
    {
        id = "aff_gratitude_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Don't get sentimental. Just remember it next time we're in a bind.",
            "Spare me the thank-yous and pull your weight.",
        },
    },
    {
        id = "aff_gratitude_fallback",
        tier = "fallback",
        lines = {
            "No problem. Beats going it alone in this county.",
            "Don't mention it - we all need a steady hand now and then.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.warmth", {
    {
        id = "aff_warmth_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Good having someone steady on the road with me.",
            "Means something hearing that out here. Glad we crossed paths.",
        },
    },
    {
        id = "aff_warmth_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Save the warm fuzzies - trust takes more than nice words.",
            "Yeah, sure. Let's see how you hold up when the fence breaks.",
        },
    },
    {
        id = "aff_warmth_fallback",
        tier = "fallback",
        lines = {
            "Appreciate that. Rare enough hearing decent talk these days.",
            "Good to hear. Let's keep watching out for each other.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.relief", {
    {
        id = "aff_relief_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Yeah - felt my shoulders drop a notch too. Enjoy the quiet while it lasts.",
            "We earned a quiet minute. Catch your breath before we push on.",
        },
    },
    {
        id = "aff_relief_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Don't get comfortable. Quiet never lasts long around here.",
            "Good for you. Keep your guard up anyway.",
        },
    },
    {
        id = "aff_relief_fallback",
        tier = "fallback",
        lines = {
            "Take the small wins where you find them. Stay sharp though.",
            "Glad for a breather too - just keep an ear on the street.",
        },
    },
})

Dialogue.RegisterPool("core.social.affect.despair", {
    {
        id = "aff_despair_warm",
        tier = "normal",
        when = { stance = "positive" },
        lines = {
            "Hey - we're still breathing, which means it isn't over yet. One hour at a time.",
            "Don't count us out yet. We've clawed through worse weeks than this.",
        },
    },
    {
        id = "aff_despair_hostile",
        tier = "normal",
        when = { stance = "negative" },
        lines = {
            "Give up on your own time - I'm not dragging dead weight.",
            "If you're done fighting, step out of the way.",
        },
    },
    { id = "aff_despair_fallback", tier = "fallback", lines = {
        "Feels bleak some days, no lie. Still beats laying down for them.",
        "Keep putting one boot ahead of the other - that's all anyone can do.",
    } },
})

Dialogue.RegisterPool("core.social.affect.defiance", {
    { id = "aff_defiance_warm", tier = "normal", when = { stance = "positive" }, lines = {
        "That's the spirit - we hold our ground and make them earn every inch.",
        "Right beside you. We don't fold just because the county went south.",
    } },
    { id = "aff_defiance_hostile", tier = "normal", when = { stance = "negative" }, lines = {
        "Big talk - let's see if your aim holds when the fence breaks.",
        "Save the chest-thumping for the deadheads outside.",
    } },
    { id = "aff_defiance_fallback", tier = "fallback", lines = {
        "Damn right - keep your spine straight and your sights steady.",
        "Good. Folks who dig in are the ones still breathing tomorrow.",
    } },
})

Dialogue.RegisterPool("core.social.survival_affordance", {
    {
        id = "aff_need_bandage",
        tier = "normal",
        when = { affordanceNeed = "bandage" },
        lines = {
            "Hold pressure on it - get a clean bandage or ripped sheet on that cut now.",
            "Don't bleed a trail out here. Wrap it tight with a bandage before it gets infected.",
        },
    },
    {
        id = "aff_need_warmth",
        tier = "normal",
        when = { affordanceNeed = "warmth_fire" },
        lines = {
            "We need to get indoors, layer up, and light a fire before the cold slows us down.",
            "Get out of the wind - dry layers and a warm stove will sort that out fast.",
        },
    },
    {
        id = "aff_need_flashlight",
        tier = "normal",
        when = { affordanceNeed = "flashlight" },
        lines = {
            "Grab a flashlight or spare batteries before we step into another dark hallway.",
            "Too dark to move blind - keep a torch ready and check corners slow.",
        },
    },
    {
        id = "aff_need_crowbar",
        tier = "normal",
        when = { affordanceNeed = "crowbar" },
        lines = {
            "Try a crowbar on it or check around back for an unlocked window.",
            "Locked tight? A prybar or side window beats kicking it loud.",
        },
    },
    {
        id = "aff_need_food",
        tier = "normal",
        when = { affordanceNeed = "food" },
        lines = {
            "Check the kitchen cabinets for cans - empty stomach catches up fast out here.",
            "We'll sweep the next pantry for rations. Keep your strength up.",
        },
    },
    {
        id = "aff_need_water",
        tier = "normal",
        when = { affordanceNeed = "water" },
        lines = {
            "Check sinks and bathtubs for clean water, or boil rain before drinking.",
            "Fill a bottle first chance we get - thirst drops you faster than hunger.",
        },
    },
    {
        id = "aff_need_ammo",
        tier = "normal",
        when = { affordanceNeed = "ammo" },
        lines = {
            "Switch to melee and conserve what's left until we raid a station or gun rack.",
            "Running dry means quiet swings - save the last shells for an emergency.",
        },
    },
    {
        id = "aff_need_fuel",
        tier = "normal",
        when = { affordanceNeed = "fuel" },
        lines = {
            "Grab a gas can and siphon wrecks along the shoulder before the engine dies.",
            "Check parked trunks for a spare fuel can - walking back gets ugly.",
        },
    },
    {
        id = "aff_need_splint",
        tier = "normal",
        when = { affordanceNeed = "splint" },
        lines = {
            "Stay off that leg - we need a splint and ripped sheets before moving far.",
            "Brace it with a splint first chance we get, otherwise you won't outrun anything.",
        },
    },
    {
        id = "aff_need_medicine",
        tier = "normal",
        when = { affordanceNeed = "medicine" },
        lines = {
            "Check bathroom cabinets for antibiotics, painkillers, and disinfectant - don't wait on a fever.",
            "Rest up and clean that wound with alcohol wipes before an infection sets in.",
        },
    },
    {
        id = "aff_need_shelter",
        tier = "normal",
        when = { affordanceNeed = "shelter" },
        lines = {
            "Get under a dry roof and wring those clothes out before you catch a chill.",
            "Duck inside the nearest solid house until this rain lets up.",
        },
    },
    {
        id = "aff_need_rest",
        tier = "normal",
        when = { affordanceNeed = "rest" },
        lines = {
            "Find an upstairs room, pull the sheets, and grab a few hours while I keep watch.",
            "Exhaustion gets people sloppy - let's hole up and get some real sleep.",
        },
    },
    { id = "aff_need_generator", tier = "normal", when = { affordanceNeed = "generator" }, lines = {
        "Shut that generator off before it sparks a fire - patch it with electronic scrap and top off the gas.",
        "Sputtering genny means low condition or low gas. Grab electronic scrap and a full gas can from the garage.",
    } },
    { id = "aff_need_fallback", tier = "fallback", lines = {
        "Tell me what gear we need to scavenge first and we'll hit the nearest house.",
    } },
})

return true
