-- Self-registering Core Survival & Road Rumor Gossip Templates.

local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"

Gossip.RegisterTopic("world.horde_shift", {
    label = "Horde Movement",
    domain = "danger",
    defaultSentiment = "negative",
})

Gossip.RegisterTopic("world.road_clear", {
    label = "Quiet Corridor",
    domain = "world",
    defaultSentiment = "positive",
})

local TEMPLATES = {
    {
        id = "core_gossip_horde_1",
        event = "world.horde_shift",
        mod = "PsychopatzCore",
        sentiment = "negative",
        tone = "cautious",
        arguments = { "place" },
        fallbackText = "Word on the road is a thick pack of dead drifted past {place}. Keep sightlines clear.",
        weight = 40,
    },
    {
        id = "core_gossip_clear_1",
        event = "world.road_clear",
        mod = "PsychopatzCore",
        sentiment = "positive",
        tone = "practical",
        arguments = { "place" },
        fallbackText = "Heard the road past {place} has been quiet lately - might be worth a supply run.",
        weight = 35,
    },
}

for i = 1, #TEMPLATES do
    Gossip.RegisterTemplate(TEMPLATES[i], { override = true })
end

return true
