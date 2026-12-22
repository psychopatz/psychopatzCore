-- Owner: PsychopatzCore  Package: psychopatz.core.social_policy

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialPolicy = PsychopatzCore.SocialPolicy or {}

local Registry = {
    schema = "psychopatz.social-policy.runtime-plan.v1",
    version = 1,
    owner = "PsychopatzCore",
    package = "psychopatz.core.social_policy",
    fingerprint = "ea1ffab14759a29682e8d3d4c3be1715d4f5e25619705880fc4a5851e045ef0a",
    imports = {
    },
    extensions = {
    },
    aliases = {
    },
    sourceMap = {
        ["social.apology"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.assistance"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.betrayal_anchor"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.gratitude"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.greeting"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.grievance"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
        ["social.hearsay_report"] = {
            ["contentHash"] = "0c33994eaa7e1065d2f5a6e496f3b3ea7f7bc92f055b325ce0958c33312d8c00",
            ["domain"] = "CoreSocial",
            ["owner"] = "PsychopatzCore",
            ["package"] = "psychopatz.core.social_policy",
            ["sourceFile"] = "events/core_social.json",
        },
    },
    events = {},
}

for eventID, spec in pairs(require "PsychopatzCore/SocialPolicy/Events/CoreSocial") do
    Registry.events[eventID] = spec
end

function Registry.Resolve(eventType)
    if type(eventType) ~= "string" then return nil end
    local canonical = Registry.aliases[eventType] or eventType
    return Registry.events[canonical]
end

PsychopatzCore.SocialPolicy.Registry = Registry
if PsychopatzCore and PsychopatzCore.SocialPolicy
    and type(PsychopatzCore.SocialPolicy.RegisterRegistry) == "function"
then
    PsychopatzCore.SocialPolicy.RegisterRegistry(Registry)
end

return Registry
