-- Self-registering Core World-Event Gossip Templates.
-- Drop additional files in <YourMod>/common/media/lua/shared/.../Gossip/ calling
-- PsychopatzCore.Gossip.RegisterTopic / RegisterTemplate — zero Core edits required.

local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"

Gossip.RegisterTopic("world.house_alarm", {
    label = "House Alarm",
    domain = "danger",
    defaultSentiment = "negative",
    factKinds = { "world.house_alarm" },
})

Gossip.RegisterTopic("world.helicopter", {
    label = "Helicopter Pass",
    domain = "danger",
    defaultSentiment = "negative",
    factKinds = { "world.helicopter" },
})

Gossip.RegisterTopic("world.gunfire", {
    label = "Nearby Gunfire",
    domain = "danger",
    defaultSentiment = "negative",
    factKinds = { "world.gunfire" },
})

Gossip.RegisterTopic("world.power_shutoff", {
    label = "Grid Power Shutoff",
    domain = "world",
    defaultSentiment = "negative",
    factKinds = { "world.power_shutoff" },
})

Gossip.RegisterTopic("world.water_shutoff", {
    label = "Water Main Shutoff",
    domain = "world",
    defaultSentiment = "negative",
    factKinds = { "world.water_shutoff" },
})

local TEMPLATES = {
    {
        id = "core_gossip_alarm_1",
        event = "world.house_alarm",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "tense",
        arguments = { "place" },
        fallbackText = "That burglar alarm over by {place} pulled half the block - streets are going to stay ugly for hours.",
        weight = 35,
    },
    {
        id = "core_gossip_alarm_2",
        event = "world.house_alarm",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "blunt",
        arguments = { "place" },
        fallbackText = "My ears are still ringing from that alarm near {place}. Somebody tripped a wired house.",
        weight = 35,
    },
    {
        id = "core_gossip_alarm_3",
        event = "world.house_alarm",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "cautious",
        arguments = { "place" },
        fallbackText = "After that siren near {place}, we should expect stragglers drifting through the yards all afternoon.",
        weight = 30,
    },
    {
        id = "core_gossip_heli_1",
        event = "world.helicopter",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "tense",
        arguments = { "place" },
        fallbackText = "That chopper pass over {place} churned up every deadhead within a mile.",
        weight = 40,
    },
    {
        id = "core_gossip_heli_2",
        event = "world.helicopter",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "bitter",
        arguments = { "place" },
        fallbackText = "Still can't believe that helicopter hovered over {place} and left us holding the mess.",
        weight = 35,
    },
    {
        id = "core_gossip_gunfire_1",
        event = "world.gunfire",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "cautious",
        arguments = { "place" },
        fallbackText = "Heard shots cracking out near {place}. Either survivors holding ground or raiders jumping someone.",
        weight = 40,
    },
    {
        id = "core_gossip_power_1",
        event = "world.power_shutoff",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "concerned",
        arguments = {},
        fallbackText = "Grid's finally dead. Freezers won't hold long unless folks scrounge generators and gas.",
        weight = 40,
    },
    {
        id = "core_gossip_water_1",
        event = "world.water_shutoff",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "concerned",
        arguments = {},
        fallbackText = "Taps ran dry across the county. Clean water's about to matter more than bullets.",
        weight = 40,
    },
}

for i = 1, #TEMPLATES do
    Gossip.RegisterTemplate(TEMPLATES[i], { override = true })
end

return true
