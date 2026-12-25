-- Self-registering Core Director entries (secondary indexes auto-compiled by DirectorIndex).
local DirectorIndex = require "PsychopatzCore/ConvoEngine/DirectorIndex"

DirectorIndex.Define({
    owner = "PsychopatzCore",
    entries = {
        ["beat.argument_escalation"] = {
            kind = "beat", domain = "social", domainPath = "social/conflict",
            group = "beat_group.social_primary", baseRelevance = 0.7, cooldownTurns = 3, maxTurns = 6,
            module = "PsychopatzCore/ConvoEngine/Beat/Social/Conflict",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "conflict" },
            requiredFacts = { "beat.turnsInBeat", "history.hostilityCount", "scene.ended", "stimulus.semantic.intent", "stimulus.semantic.speechAct", "world.immediateDanger" },
        },
        ["beat.reconciliation"] = {
            kind = "beat", domain = "social", domainPath = "social/repair",
            group = "beat_group.social_primary", baseRelevance = 0.85, cooldownTurns = 4, maxTurns = 2,
            module = "PsychopatzCore/ConvoEngine/Beat/Social/Repair",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "repair" },
            requiredFacts = { "beat.turnsInBeat", "pragmatic.contextualAdmission.admitted", "pragmatic.contextualAdmission.selected.relation", "scene.ended", "stimulus.semantic.intent", "world.immediateDanger" },
        },
        ["beat.suspicious_first_contact"] = {
            kind = "beat", domain = "social", domainPath = "social/first_contact",
            group = "beat_group.social_primary", baseRelevance = 0.55, cooldownTurns = 2, maxTurns = 3,
            module = "PsychopatzCore/ConvoEngine/Beat/Social/FirstContact",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "first_contact" },
            requiredFacts = { "beat.turnsInBeat", "relationship.familiarity", "scene.ended", "scene.firstContact", "stimulus.semantic.intent", "world.immediateDanger" },
        },
        ["behavior.acknowledge_memory"] = {
            act = "ACKNOWLEDGE_MEMORY", mode = "one_shot", baseRelevance = 0.5,
            domain = "social", domains = { "memory", "social" }, domainPath = "social/acknowledgement",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Acknowledgement",
            memories = { "shared_memory" }, stimuli = { "NPC_SEMANTIC_ACT" },
            requiredFacts = { "actor.disposition.empathy", "actor.disposition.sociability", "stimulus.semantic.intent" },
        },
        ["behavior.acknowledge_news"] = {
            act = "ACKNOWLEDGE_NEWS", mode = "one_shot", baseRelevance = 0.55,
            domain = "social", domainPath = "social/acknowledgement",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Acknowledgement",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "news" },
            requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.acknowledge_repair"] = {
            act = "ACKNOWLEDGE_REPAIR", mode = "one_shot", baseRelevance = 0.55,
            domain = "social", domainPath = "social/repair",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Repair",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "repair" },
            requiredFacts = { "pragmatic.contextualAdmission.admitted", "pragmatic.contextualAdmission.selected.relation" },
        },
        ["behavior.acknowledge_reply"] = {
            act = "ACKNOWLEDGE_REPLY", mode = "one_shot", baseRelevance = 0.65,
            domain = "social", domainPath = "social/acknowledgement",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Acknowledgement",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" },
            requiredFacts = { "pragmatic.contextualAdmission.admitted", "pragmatic.contextualAdmission.selected.relation" },
        },
        ["behavior.acknowledge_thanks"] = {
            act = "ACKNOWLEDGE_THANKS", mode = "one_shot", baseRelevance = 0.55,
            domain = "social", domainPath = "social/acknowledgement",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Acknowledgement",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" },
            requiredFacts = { "actor.disposition.sociability", "pragmatic.contextualAdmission.admitted", "pragmatic.contextualAdmission.selected.relation", "stimulus.semantic.intent" },
        },
        ["behavior.ask_memory_followup"] = {
            act = "ASK_MEMORY_FOLLOWUP", mode = "one_shot", baseRelevance = 0.45,
            domain = "social", domains = { "memory", "social" }, domainPath = "social/context",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Context",
            memories = { "shared_memory" }, stimuli = { "NPC_SEMANTIC_ACT" },
            requiredFacts = { "actor.disposition.sociability", "relationship.familiarity", "stimulus.semantic.intent" },
        },
        ["behavior.challenge"] = {
            act = "CHALLENGE", mode = "beat", baseRelevance = 0.5,
            domain = "social", domainPath = "social/conflict",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Conflict",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "conflict" },
            requiredFacts = { "actor.disposition.confidence", "stimulus.semantic.intent" },
        },
        ["behavior.clarify_context"] = {
            act = "ASK_CLARIFICATION", mode = "one_shot", baseRelevance = 0.95,
            domain = "social", domainPath = "social/context",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Context",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" },
            requiredFacts = { "pragmatic.contextualAdmission.status" },
        },
        ["behavior.deescalate"] = {
            act = "DEESCALATE", mode = "beat", baseRelevance = 0.35,
            domain = "social", domainPath = "social/repair",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Repair",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "repair" },
            requiredFacts = { "actor.condition.panic", "stimulus.semantic.speechAct", "world.immediateDanger" },
        },
        ["behavior.end_conversation"] = {
            act = "END_INTERACTION", mode = "beat", baseRelevance = 0.2,
            domain = "social", domainPath = "social/repair",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Repair",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" },
            requiredFacts = { "actor.disposition.forgiveness", "stimulus.semantic.intent", "stimulus.semantic.speechAct", "world.immediateDanger" },
        },
        ["behavior.reconcile"] = {
            act = "RECONCILE", mode = "beat", baseRelevance = 0.6,
            domain = "social", domainPath = "social/repair",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Repair",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "repair" },
            requiredFacts = { "actor.disposition.forgiveness", "pragmatic.contextualAdmission.admitted", "relationship.approval", "stimulus.semantic.intent" },
        },
        ["behavior.retaliate_verbally"] = {
            act = "RETALIATE_VERBALLY", mode = "beat", baseRelevance = 0.55,
            domain = "social", domainPath = "social/conflict",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Conflict",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "conflict" },
            requiredFacts = { "actor.condition.panic", "actor.disposition.aggression", "stimulus.semantic.speechAct" },
        },
        ["behavior.warn"] = {
            act = "WARN", mode = "beat", baseRelevance = 0.65,
            domain = "social", domainPath = "social/conflict",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/Conflict",
            stimuli = { "HUMAN_UTTERANCE", "NPC_SEMANTIC_ACT" }, topics = { "conflict" },
            requiredFacts = { "actor.disposition.confidence", "relationship.approval", "stimulus.semantic.speechAct" },
        },
        ["behavior.world_event_warn"] = {
            act = "WARN_GROUP", mode = "one_shot", baseRelevance = 0.8,
            domain = "social", domains = { "social", "world_event" }, domainPath = "social/world_events",
            module = "PsychopatzCore/ConvoEngine/Behavior/Social/WorldEvents",
            events = { "world_event" }, stimuli = { "DANGER_CHANGED", "WORLD_EVENT" },
            requiredFacts = { "world.immediateDanger" },
        },
    },
})

return DirectorIndex.View
