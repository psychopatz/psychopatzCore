# PsychopatzCore — Canonical Actor Archetype Guide

`PsychopatzCore.Actors.Archetypes` is the **single primitive registry** across all Psychopatz mods (`ProjectHoomans`, `DynamicTrading`, and future mods).

- **1 file = 1 canonical archetype** under `PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Archetypes/*.lua`.
- **Domain mods extend, never duplicate:** attach your mod's data under a namespaced key using `Actors.Archetypes:Extend(id, { extensions = { ["yourmod.domain"] = { ... } } })`.
- **Query your domain view:** `Actors.Archetypes:ListByExtension("yourmod.domain")`.
- **Built-in extensions:**
  - `pnc.role` — `ProjectHoomans` AI/jobs/faction defaults
  - `dt.trade` — `DynamicTrading` guaranteedStock, stockPolicy, buyPolicy, budgets, fluidReserves
- **Compact entity IDs (`Generation.EntityID`):** `<prefix>_<factionSlug>_<rand5>` (base36):
  `fc_` (faction), `cm_` (community), `gr_` (group), `lc_` (location), `n_` (actor), `tr_` (trader).
