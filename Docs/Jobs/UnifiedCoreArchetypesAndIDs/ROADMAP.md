# Roadmap — Unified Core Archetypes & Compact IDs (`U-1`–`U-3`)

## Phases
- **`U-1` (`psychopatzCore`):** Add `Extend(id, patch)` & `ListByExtension(extKey)` on `PsychopatzActorArchetypeRegistry`, create 13 self-registering canonical archetype files under `common/.../Definitions/Archetypes/*.lua` + `LoadBuiltins.lua` + `README_MODDING.md`, upgrade `Generation.EntityID` to `<kind>_<slug>_<rand5>`, update tests, commit locally.
- **`U-2` (`ProjectHoomans`):** Replace `PNC/ArchetypeDefinitions/*` & `PNC_ArchetypeImporter.lua` with thin `extensions["pnc.role"]` files calling `Core.Actors.Archetypes:Extend`, make `PNC_Archetypes.lua` a thin view over `ListByExtension("pnc.role")`, verify tests, commit locally.
- **`U-3` (`DynamicTrading`):** Convert `TraderArchetypes/*.lua` into thin `extensions["dt.trade"]` files, make `TraderArchetypeRegistry.lua` a domain view over `ListByExtension("dt.trade")`, simplify `DTCommon_TraderPresets.lua`, switch `traderID` to `tr_<slug>_<rand5>`, retire `specialty` vs `archetype` mismatch, verify `--suite all` + `dt_standalone` + `dt_expanded` + `--tier 0`, commit locally.
