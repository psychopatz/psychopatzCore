-- Self-registering canonical Faction Profile: Looter (predatory gang / hideout).

local FactionProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

FactionProfiles.Register("looter", {
    label = "Looter Settlement",
    description = "A territorial survivor organization that commonly relies on coercion, theft, tribute, or raids for resources.",
    sourceMod = "PsychopatzCore",
    allowedRoles = {
        leader = true,
        lieutenant = true,
        enforcer = true,
        raider = true,
        guard = true,
        scavenger = true,
        medic = true,
        civilian = true,
    },
    defaultRole = "civilian",
    defaultArchetypeID = "scavenger",
    roster = {
        "leader", "raider", "enforcer", "scavenger", "guard", "medic",
    },
    roleArchetypes = {
        leader     = { "arms", "police", "scavenger" },
        lieutenant = { "police", "arms", "outdoorsman" },
        enforcer   = { "butcher", "blacksmith", "police", "arms", "scavenger" },
        raider     = { "scavenger", "drifter", "outdoorsman", "mechanic" },
        guard      = { "scavenger", "police", "arms", "butcher" },
        scavenger  = "scavenger",
        medic      = "medic",
        civilian   = { "scavenger", "drifter" },
    },
    kitModifiers = {
        slotBias = {
            meleeWeapon  = { mult = 1.25, add = 15, min = 85 },
            rangedWeapon = { mult = 1.60, add = 20, min = 35 },
            medical      = { add = -20 },
            food         = { add = -15 },
        },
        kit = {
            meleeWeapon = { pool = "melee.combat", chance = { base = "sandbox", mult = 1.25, add = 15, min = 85, max = 100 } },
        },
    },
    policyDefaults = {
        aggression = 0.75,
        retaliation = 0.70,
        caution = 0.35,
        hospitality = 0.10,
        opportunism = 0.85,
        outsiderPolicy = "predatory",
        warThreshold = 58,
        peaceThreshold = 20,
    },
    capabilities = {
        mobile = true,
    },
})

return true
