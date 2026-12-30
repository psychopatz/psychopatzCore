-- Self-registering canonical Faction Profile: Settler (permanent community).
-- Defines faction role roster, decoupled role->actor archetype mapping, and
-- faction kit modifiers. Domain mods extend via FactionProfiles.Extend("settler", ...).

local FactionProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

FactionProfiles.Register("settler", {
    label = "Settlement",
    description = "A permanent survivor organization attempting to maintain a defended home and stable population.",
    sourceMod = "PsychopatzCore",
    allowedRoles = {
        leader = true,
        trader = true,
        guard = true,
        medic = true,
        farmer = true,
        builder = true,
        scavenger = true,
        cook = true,
        mechanic = true,
        civilian = true,
    },
    defaultRole = "civilian",
    defaultArchetypeID = "general",
    roster = {
        "leader", "trader", "guard", "medic", "farmer",
        "builder", "scavenger", "cook", "mechanic",
    },
    roleArchetypes = {
        leader    = { "general", "quartermaster", "builder", "police" },
        guard     = { "police", "outdoorsman", "butcher", "arms", "builder", "general" },
        medic     = "medic",
        farmer    = { "farmer", "provisioner" },
        builder   = { "builder", "blacksmith" },
        mechanic  = { "mechanic", "tech" },
        scavenger = { "scavenger", "outdoorsman" },
        trader    = { "quartermaster", "general", "provisioner", "pawnbroker", "bartender" },
        cook      = { "provisioner", "butcher", "bartender", "general" },
        civilian  = {
            "general", "farmer", "builder", "provisioner", "scavenger",
            "outfitter", "archivist", "homegoods", "butcher", "outdoorsman",
        },
    },
    kitModifiers = {
        slotBias = {
            meleeWeapon = { add = 5 },
        },
        kit = {
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 95 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
        },
    },
    policyDefaults = {
        aggression = 0.30,
        retaliation = 0.55,
        caution = 0.55,
        hospitality = 0.50,
        opportunism = 0.30,
        outsiderPolicy = "neutral",
        warThreshold = 70,
        peaceThreshold = 25,
    },
    capabilities = {
        mobile = false,
    },
})

return true
