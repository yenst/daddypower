## 0.9.0

- **Performance:** Added combat event gating (`PLAYER_REGEN_DISABLED`/`ENABLED`) to pause unit aura/flag/connection/phase events during raid combat, player-filtered `UNIT_SPELLCAST_*` via `RegisterUnitEvent`, O(1) `GetAuraDataBySpellName` fast path, pooled roster/memo tables, cached panel scale/alpha/tab/pixel state, and deferred spell rescans when spells change during combat.
- **Reliability:** Protected synced peers and Boss Judgements from partial zone-in rosters, cleared session judgements/memo/reply caches on group leave, normalized `/dp` slash commands, fixed `ActionButtonUseKeyDown` cast aiming and live accent recoloring, and improved `PLPWR` peer validation (`FREEASSIGN` ordering, non-Paladin filtering, empty override cleanup).
- **Structure:** Split into `Init.lua`, `Card.lua`, `PlanWindow.lua`, and `Minimap.lua`, cleaned up `Bindings.xml` and unused icon assets, and aligned code style with sibling addons.

## 0.8.1

- Aligned the assignment window title with the controls.
- Added a circular background to the silverback icon.
