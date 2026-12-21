-- Declarative vanilla world, discovery, meta, utility, radio, and mundane
-- banter topics registered into PsychopatzCore.Gossip (single source of truth).
-- Kahlua2-safe Lua 5.1, zero duplicate topic tables.

local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"

local VANILLA_TOPICS = {
    -- Vehicle / discovery stories
    { id = "medical_wreck", domain = "discovery", defaultSentiment = "negative", factKinds = { "discovery.vehicle_story.ambulance_crash" } },
    { id = "police_blockade", domain = "discovery", defaultSentiment = "negative", factKinds = { "discovery.vehicle_story.police_blockade" } },
    { id = "bandit_activity", domain = "threat", defaultSentiment = "negative", factKinds = { "discovery.vehicle_story.bandit_road" } },
    { id = "horde_sighting", domain = "threat", defaultSentiment = "negative", factKinds = { "discovery.vehicle_story.crash_horde" } },
    -- Meta & utility events
    { id = "helicopter_event", domain = "meta", defaultSentiment = "negative", factKinds = { "world.helicopter_overflight" } },
    { id = "meta_gunshot", domain = "meta", defaultSentiment = "negative", factKinds = { "meta.gunshot" } },
    { id = "meta_scream", domain = "meta", defaultSentiment = "negative", factKinds = { "meta.scream" } },
    { id = "aebs_utilities", domain = "utility", defaultSentiment = "negative", factKinds = { "utility.electricity_cutoff", "utility.water_cutoff", "radio.aebs_utilities" } },
    -- Radio / AEBS / TV broadcasts
    { id = "aebs_air_activity", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.aebs_air_activity" } },
    { id = "aebs_power_warning", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.aebs_power_warning" } },
    { id = "aebs_weather_warning", domain = "radio", defaultSentiment = "mixed", factKinds = { "radio.aebs_weather_warning" } },
    { id = "military_comms", domain = "radio", defaultSentiment = "mixed", factKinds = { "radio.military_comms" } },
    { id = "survivor_radio", domain = "radio", defaultSentiment = "mixed", factKinds = { "radio.survivor_radio" } },
    { id = "news_outbreak", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.news_outbreak" } },
    { id = "news_general", domain = "radio", defaultSentiment = "neutral", factKinds = { "radio.news_general" } },
    { id = "skill_show", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.skill_show" } },
    { id = "home_vhs", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.home_vhs" } },
    { id = "music_radio", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.music_radio" } },
    { id = "entertainment_tv", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.entertainment_tv" } },
    { id = "open_band_looter_trap", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.open_band_looter_trap" } },
    { id = "open_band_trader", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.open_band_trader" } },
    { id = "open_band_refugee", domain = "radio", defaultSentiment = "mixed", factKinds = { "radio.open_band_refugee" } },
    { id = "open_band_settlement", domain = "radio", defaultSentiment = "positive", factKinds = { "radio.open_band_settlement" } },
    { id = "open_band_conflict", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.open_band_conflict" } },
    { id = "numbers_station", domain = "radio", defaultSentiment = "neutral", factKinds = { "radio.numbers_station" } },
    { id = "cannibal_radio", domain = "radio", defaultSentiment = "negative", factKinds = { "radio.cannibal_radio" } },
    { id = "pastor_radio", domain = "radio", defaultSentiment = "mixed", factKinds = { "radio.pastor_radio" } },
    { id = "radio_broadcast", domain = "radio", defaultSentiment = "neutral", factKinds = { "radio.broadcast" } },
    -- Mundane banter topics
    { id = "banter_sunset", domain = "banter", isBanter = true, subjectLabel = "the sunset", maxDepth = 1 },
    { id = "banter_coffee", domain = "banter", isBanter = true, subjectLabel = "real coffee", maxDepth = 1 },
    { id = "banter_belief", domain = "banter", isBanter = true, subjectLabel = "getting through this", maxDepth = 1 },
    { id = "banter_quiet", domain = "banter", isBanter = true, subjectLabel = "ordinary noise", maxDepth = 1 },
    { id = "banter_music", domain = "banter", isBanter = true, subjectLabel = "old music", maxDepth = 1 },
    { id = "banter_home", domain = "banter", isBanter = true, subjectLabel = "home", maxDepth = 1 },
}

for i = 1, #VANILLA_TOPICS do
    local entry = VANILLA_TOPICS[i]
    Gossip.RegisterTopic(entry.id, entry)
end

return Gossip
