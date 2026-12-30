-- Starter Core World Event Archetype: Ammunition Shortage (template-built in ~12 LOC).
-- Demonstrates zero-boilerplate authoring: auto-works in Core, PH, and DT!
local Templates = require "PsychopatzCore/WorldEvents/PsychopatzEventTemplates"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Templates.RegisterFromTemplate("resource_shortage", "ammo_crisis", {
    label = "Ammunition Shortage",
    bucket = "ammo",
    pressureTag = "dry_ammo",
    deliverTarget = 25,
    severity = 0.72,
    weight = 9,
    stage1Label = "Low Magazines",
    stage2Label = "Dry Armories",
    effects = { ammoDemand = 0.85, caravanRisk = 0.30, moralePressure = 0.25 },
    radioChannel = "emergency",
})

return Archetypes.Get("ammo_crisis")
