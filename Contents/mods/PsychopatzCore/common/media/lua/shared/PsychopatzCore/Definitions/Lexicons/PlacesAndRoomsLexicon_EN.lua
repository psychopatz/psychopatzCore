local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("places_and_rooms", { owner = "PsychopatzCore", whenKeys = { "places_and_roomsConcept" }, forms = { "noun", "phrase" }, kinds = { "context" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "base_storage", form = "phrase", kind = "context", severity = "mild", aliases = { "base", "base storage", "base_storage", "colony storage", "stockpile", "the base", "the base storage", "the stockpile", "the storage" } },
    { canonical = "birthday", form = "phrase", kind = "context", severity = "mild", aliases = { "birth date", "birthday", "date of birth" } },
    { canonical = "bite", form = "noun", kind = "context", severity = "mild", aliases = { "bite", "bites", "biting" } },
    { canonical = "bitten", form = "phrase", kind = "context", severity = "mild", aliases = { "bitten", "got bitten", "was bitten" } },
    { canonical = "day", form = "phrase", kind = "context", severity = "mild", aliases = { "day", "today's date", "what date is it", "what day", "what day is it", "what is the date", "what's the date" } },
    { canonical = "education", form = "noun", kind = "context", severity = "mild", aliases = { "college", "education", "school", "studied", "studies" } },
    { canonical = "family", form = "noun", kind = "context", severity = "mild", aliases = { "family", "parents", "relatives", "siblings" } },
    { canonical = "former_job", form = "noun", kind = "context", severity = "mild", aliases = { "career", "former_job", "job", "occupation", "profession", "work" } },
    { canonical = "health_status", form = "noun", kind = "context", severity = "mild", aliases = { "health", "health_status", "hurt", "injured", "wounded", "wounds" } },
    { canonical = "hobby", form = "phrase", kind = "context", severity = "mild", aliases = { "free time", "hobbies", "hobby", "pastime", "pastimes" } },
    { canonical = "hometown", form = "phrase", kind = "context", severity = "mild", aliases = { "home town", "hometown", "where i grew up", "where i'm from" } },
    { canonical = "know", form = "noun", kind = "context", severity = "mild", aliases = { "aware", "know", "knows" } },
    { canonical = "news", form = "noun", kind = "context", severity = "mild", aliases = { "gossip", "gossips", "news", "rumor", "rumors", "rumour", "rumours" } },
    { canonical = "personal_fear", form = "noun", kind = "context", severity = "mild", aliases = { "afraid", "fear", "fears", "frightened", "personal_fear", "scared" } },
    { canonical = "personal_tragedy", form = "phrase", kind = "context", severity = "mild", aliases = { "loss", "personal_tragedy", "tragedy", "what did you go through", "what happened", "what i went through" } },
    { canonical = "personal_value", form = "noun", kind = "context", severity = "mild", aliases = { "belief", "beliefs", "personal_value", "principles", "value", "values" } },
    { canonical = "residence", form = "phrase", kind = "context", severity = "mild", aliases = { "house", "residence", "settlement", "where i live" } },
    { canonical = "survival_origin", form = "phrase", kind = "context", severity = "mild", aliases = { "how i survived", "survival", "survival_origin", "surviving" } },
    { canonical = "time", form = "phrase", kind = "context", severity = "mild", aliases = { "afternoon", "date", "evening", "morning", "night", "time", "today", "what time is it" } },
    { canonical = "weather", form = "phrase", kind = "context", severity = "mild", aliases = { "fog", "foggy", "is it raining", "mist", "rain", "raining", "temperature", "weather", "what is the weather", "what's the weather" } },
    { canonical = "whats_up", form = "phrase", kind = "context", severity = "mild", aliases = { "what up", "what's up", "whats up", "whats_up", "whatsup" } },
}

LexiconRegistry.RegisterPack("places_and_rooms", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
