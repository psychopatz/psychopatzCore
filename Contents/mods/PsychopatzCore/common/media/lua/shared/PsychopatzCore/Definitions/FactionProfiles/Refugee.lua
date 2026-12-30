-- Self-registering canonical Faction Profile: Refugee (displaced survivor group).

local FactionProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

FactionProfiles.Register("refugee", {
    label = "Refugee Group",
    description = "A displaced survivor organization seeking safety, shelter, or a permanent home.",
    sourceMod = "PsychopatzCore",
    allowedRoles = {
        leader = true,
        trader = true,
        guard = true,
        medic = true,
        scavenger = true,
        caregiver = true,
        civilian = true,
    },
    defaultRole = "civilian",
    defaultArchetypeID = "drifter",
    roster = {
        "leader", "trader", "guard", "medic", "caregiver", "scavenger",
    },
    roleArchetypes = {
        leader    = { "general", "drifter", "farmer" },
        guard     = { "outdoorsman", "scavenger", "police", "builder" },
        medic     = "medic",
        scavenger = { "scavenger", "drifter" },
        caregiver = { "general", "provisioner", "farmer", "homegoods" },
        trader    = { "drifter", "general", "pawnbroker" },
        civilian  = { "drifter", "general", "farmer", "outfitter", "archivist" },
    },
    kitModifiers = {
        slotBias = {
            meleeWeapon  = { mult = 0.85 },
            rangedWeapon = { mult = 0.50 },
            food         = { add = -20 },
        },
        kit = {
            meleeWeapon = { pool = "melee.improvised", chance = { base = "sandbox", mult = 0.85, max = 85 } },
            medical     = { pool = "medical.makeshift", preferredContainer = "bag", chance = 75 },
        },
    },
    policyDefaults = {
        aggression = 0.15,
        retaliation = 0.35,
        caution = 0.80,
        hospitality = 0.45,
        opportunism = 0.25,
        outsiderPolicy = "cautious",
        warThreshold = 80,
        peaceThreshold = 28,
    },
    capabilities = {
        mobile = true,
    },
})

return true
