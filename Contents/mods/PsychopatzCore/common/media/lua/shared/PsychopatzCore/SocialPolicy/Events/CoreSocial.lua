-- Owner: PsychopatzCore  Domain: CoreSocial

local Events = {
    ["social.apology"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 4,
        ["code"] = 84263125,
        ["consolidationFamily"] = "core:repair",
        ["cooldownHours"] = 4,
        ["decayPerDay"] = 0.08,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "repair",
            },
            ["relations"] = {
                ["addresses"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "social.apology",
        ["maxConsolidatedApproval"] = 15,
        ["maxConsolidatedRespect"] = 10,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 1,
        ["retentionClass"] = "LONG",
        ["salience"] = 125,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["social.assistance"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 5,
        ["code"] = 4978253,
        ["consolidationFamily"] = "core:assistance",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.05,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 3,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 1,
        },
        ["id"] = "social.assistance",
        ["maxConsolidatedApproval"] = 30,
        ["maxConsolidatedFamiliarity"] = 30,
        ["maxConsolidatedRespect"] = 25,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 3,
        ["retentionClass"] = "LONG",
        ["salience"] = 160,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["social.betrayal_anchor"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -45,
        ["code"] = 60476377,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
                "betrayal",
                "hostility",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 5,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.6,
            ["maxHops"] = 2,
        },
        ["id"] = "social.betrayal_anchor",
        ["maxAnchors"] = 16,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 6,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = true,
        ["personalityModulation"] = true,
        ["refStrength"] = "STRONG",
        ["references"] = {
            ["degradeOnPurge"] = "KEEP_HISTORICAL",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 1,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "STRONG",
            },
            ["source"] = "WEAK",
            ["target"] = "STRONG",
        },
        ["respectDelta"] = -35,
        ["retentionClass"] = "ANCHOR",
        ["salience"] = 230,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["social.gratitude"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 2,
        ["code"] = 71968099,
        ["consolidationFamily"] = "core:gratitude",
        ["cooldownHours"] = 2,
        ["decayPerDay"] = 0.5,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "gratitude",
            },
            ["relations"] = {
                ["addresses"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "social.gratitude",
        ["maxConsolidatedApproval"] = 12,
        ["maxConsolidatedRespect"] = 8,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "DROP",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 1,
        ["retentionClass"] = "SHORT",
        ["salience"] = 100,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["social.greeting"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 1,
        ["code"] = 50461539,
        ["cooldownHours"] = 1,
        ["decayPerDay"] = 0,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "greeting",
            },
            ["relations"] = {
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "social.greeting",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "DROP",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 0,
        ["retentionClass"] = "SCENE",
        ["salience"] = 40,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["social.grievance"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -4,
        ["code"] = 25934328,
        ["consolidationFamily"] = "core:grievance",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.5,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.65,
            ["maxHops"] = 1,
        },
        ["id"] = "social.grievance",
        ["maxConsolidatedApproval"] = 40,
        ["maxConsolidatedRespect"] = 30,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "DROP",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -3,
        ["retentionClass"] = "SHORT",
        ["salience"] = 130,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["social.hearsay_report"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 0,
        ["code"] = 3281265,
        ["consolidationFamily"] = "core:hearsay",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.1,
        ["domain"] = "CoreSocial",
        ["evidence"] = {
            ["classes"] = {
                "hearsay",
            },
            ["relations"] = {
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
        },
        ["familiarityDelta"] = 0,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.6,
            ["maxHops"] = 1,
        },
        ["id"] = "social.hearsay_report",
        ["maxConsolidatedApproval"] = 20,
        ["maxConsolidatedRespect"] = 15,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
        },
        ["owner"] = "PsychopatzCore",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 0,
        ["retentionClass"] = "LONG",
        ["salience"] = 115,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
}

return Events
