-- Self-registering vanilla PZ trait loadout overrides.
-- Custom mod traits attach directly via `effects.loadout` on their trait
-- definition in PsychopatzCore.ActorTraits.Register(...).

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterOverride("core.trait.smoker", {
    priority = 40,
    scope = { trait = "smoker" },
    kit = {
        trait_smokes = { item = "Base.CigarettesSingle", stack = 2, preferredContainer = "bag", chance = 90 },
        trait_fire = { pool = "pocket.fire", preferredContainer = "bag", chance = 95 },
    },
})

LoadoutPools.RegisterOverride("core.trait.shortsighted", {
    priority = 40,
    scope = { trait = "shortsighted" },
    kit = {
        trait_glasses = { item = "Base.Glasses_Normal", wornSlot = "Eyes", onlyIfSlotEmpty = true, chance = 85 },
    },
})

LoadoutPools.RegisterOverride("core.trait.firstaider", {
    priority = 40,
    scope = { trait = "firstaider" },
    kit = {
        trait_meds = { pool = "medical.field", preferredContainer = "bag", chance = 75 },
    },
})

LoadoutPools.RegisterOverride("core.trait.outdoorsman", {
    priority = 40,
    scope = { trait = "outdoorsman" },
    kit = {
        trait_fire = { pool = "pocket.fire", preferredContainer = "bag", chance = 80 },
    },
})

return true
