-- Core Runtime, Collections, Events, ConvoEngine, Translation, Spatial & World Region capabilities
-- Self-registering capability slice loaded by PC_CapabilityCatalog.
return function(addDescriptor)
-- 1. Runtime
addDescriptor({
    id = "core.runtime",
    domain = "Runtime",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Runtime/PC_RuntimeRole"
    end,
    facade = function()
        return PsychopatzCore.RuntimeRole
    end,
})

addDescriptor({
    id = "core.world_readiness",
    domain = "Runtime",
    roles = { shared = true, client = true, server = true },
    depends = { "core.runtime" },
    load = function()
        return require "PsychopatzCore/Runtime/PC_WorldReadiness"
    end,
    facade = function()
        return rawget(PsychopatzCore, "WorldReadiness")
    end,
})

addDescriptor({
    id = "core.transport",
    domain = "Runtime",
    roles = { shared = true, client = true, server = true },
    depends = { "core.runtime" },
    load = function()
        return require "PsychopatzCore/Runtime/PC_Transport"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Transport")
    end,
})

addDescriptor({
    id = "core.engine_signals",
    domain = "Events",
    roles = { shared = true, client = true, server = true },
    depends = { "core.runtime" },
    load = function()
        return require "PsychopatzCore/Events/PC_EngineSignals"
    end,
    facade = function()
        return rawget(PsychopatzCore, "EngineSignals")
    end,
})

-- 2. Collections
addDescriptor({
    id = "core.collections",
    domain = "Collections",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Collections/PC_RingBuffer"
    end,
})

-- 3. Events
addDescriptor({
    id = "core.events",
    domain = "Events",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Events/PC_EventBus"
    end,
})

-- 4. Semantics
addDescriptor({
    id = "core.semantics",
    domain = "Semantics",
    roles = { shared = true, client = true, server = true },
    depends = { "core.collections", "core.events", "core.runtime" },
    load = function()
        return require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
    end,
    facade = function()
        return PsychopatzCore.ConvoEngine.NLU
    end,
})

-- 5. Translation
addDescriptor({
    id = "core.translation",
    domain = "Translation",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/Translation/PsychopatzCustomTranslationManager"
        return require "PsychopatzCore/Translation/PsychopatzCoreTranslation"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Translation")
    end,
})

-- 6. Conversation
addDescriptor({
    id = "core.conversation",
    domain = "Conversation",
    roles = { shared = true, client = true, server = true },
    depends = { "core.semantics", "core.translation" },
    load = function()
        require "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
        require "PsychopatzCore/Conversation/PsychopatzSocialFlavor"
        require "PsychopatzCore/Conversation/PsychopatzNameParts"
        return require "PsychopatzCore/Conversation/PsychopatzActorConversationService"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Conversation")
    end,
})

-- 7. Voice & Performance
addDescriptor({
    id = "core.voice",
    domain = "Voice",
    roles = { shared = true, client = true, server = true },
    load = function()
        if not (rawget(PsychopatzCore, "Voice") and rawget(PsychopatzCore, "Voice").Profile) then
            require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
        end
        if not (rawget(PsychopatzCore, "Voice") and rawget(PsychopatzCore, "Voice").Catalog) then
            require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"
        end
        return rawget(PsychopatzCore, "VoiceGateway") or require "PsychopatzCore/Voice/PsychopatzVoiceGateway"
    end,
    facade = function()
        return rawget(PsychopatzCore, "VoiceGateway")
    end,
})

addDescriptor({
    id = "core.performance",
    domain = "Performance",
    roles = { shared = true, client = true, server = true },
    depends = { "core.voice" },
    load = function()
        return require "PsychopatzCore/Performance/PsychopatzPerformanceCues"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Performance")
    end,
})

-- 8. Journal
addDescriptor({
    id = "core.journal",
    domain = "Journal",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Journal/PC_JournalService"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Journal")
    end,
})

-- 9. Spatial
addDescriptor({
    id = "core.spatial",
    domain = "Spatial",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
    end,
    facade = function()
        return rawget(PsychopatzCore, "SpatialRelation")
    end,
})

-- 10. World Region
addDescriptor({
    id = "core.world_region",
    domain = "World",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/World/PsychopatzSquareRules"
        require "PsychopatzCore/World/PC_ZoneRegistry"
        return require "PsychopatzCore/World/PC_GridRegion"
    end,
    facade = function()
        return rawget(PsychopatzCore, "World")
    end,
})

-- 11. Deterministic Content
addDescriptor({
    id = "core.deterministic_content",
    domain = "Content",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Content/PsychopatzDeterministicContent"
    end,
    facade = function()
        return rawget(PsychopatzCore, "DeterministicContent")
    end,
})

end
