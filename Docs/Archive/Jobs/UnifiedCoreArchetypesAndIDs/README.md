# Unified Core Archetypes & Compact Faction-Tagged IDs (`U-1`–`U-3`)

## Objective
Unify `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` around **one self-registering canonical actor archetype primitive** in `PsychopatzCore/common/` (`PsychopatzCore.Actors.Archetypes`), extended by domain mods via namespaced `extensions` (`pnc.role`, `dt.trade`), and replace verbose decimal entity IDs with compact, collision-proof, faction-tagged base36 IDs (`<kind>_<slug>_<rand5>`). Clean-slate, zero compatibility shims, full new-save starting point.

## Participating Repositories (Strict Dependency Order)
1. **psychopatzCore** (`f753d8b2`) — Owns canonical base archetypes (`Definitions/Archetypes/*.lua`), `Extend(id, patch)` + `ListByExtension(extKey)`, and `Generation.EntityID` (`fc_`/`cm_`/`gr_`/`lc_`/`n_`).
2. **ProjectHoomans** (`f92d56edf`) — Replaces `PNC/ArchetypeDefinitions/*` with thin self-registering `extensions["pnc.role"]` files.
3. **DynamicTrading** (`cc8d2324`) — Replaces duplicate archetype visuals & `occupationHints` with thin self-registering `extensions["dt.trade"]` files, reads Core archetypes directly, uses `tr_<slug>_<rand5>` IDs, and keeps `DTAbstract` 100% standalone (`PNC == nil`).

## Locked Compact ID Standard
- Entities: `fc_<slug>_<rand5>`, `cm_<slug>_<rand5>`, `gr_<slug>_<rand5>`, `lc_<slug>_<rand5>`, `n_<slug>_<rand5>`, `tr_<slug>_<rand5>`.
- Canonical archetypes (13): `general`, `medic`, `mechanic`, `provisioner`, `builder`, `scavenger`, `arms`, `quartermaster`, `outfitter`, `tech`, `drifter`, `guard.shotgun`, `guard.sidearm`.
- Extension keys: `pnc.role` (`ProjectHoomans`), `dt.trade` (`DynamicTrading`).
