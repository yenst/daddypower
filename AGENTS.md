# AGENTS.md

DaddyPower is a lightweight Paladin blessing queue and PallyPower-compatible assignment sync addon for World of Warcraft: Forever (`Interface: 16001`, Lua 5.1).

## Commands

Run from the repository root:

- Syntax check: `luac5.1 -p *.lua`
- Sync & Judgement protocol tests (pure Lua 5.1, no UI): `lua5.1 tests/sync.lua`
- Full raid, UI, combat & simulation tests (mocked WoW API): `lua5.1 tests/raid.lua`
- Install symlink into WoW Forever: `tools/install.sh`
- Build & verify release zip: `python3 tools/package.py`

## Architecture & Boundaries

- **Namespace & load order:** Every file receives `local ADDON, ns = ...` (or `local _, ns = ...`) and loads in the order listed in `DaddyPower.toc`. Keep everything `local` unless intentionally exposed on `ns` or required by WoW (`DaddyPowerDB`, `DaddyPowerToggle`, `SLASH_*`, `SlashCmdList`, `BINDING_*`).
- **UI separation:** Keep `Init.lua`, `Judgements.lua`, `Sync.lua`, and `Simulation.lua` free of WoW frame/UI dependencies so they stay testable under plain `lua5.1`.
- **Lua 5.1 target:** Do not use Lua 5.2+ features (`goto`, `//`, bitwise operators, `_ENV`).
- **Do not hand-edit:** `Libs/` (third-party embedded libraries).

## Performance Discipline

- **Zero steady-state `OnUpdate`:** All tracking is event-driven, coalesced over 80 ms, with a single expiry timer for the earliest renewal.
- **Combat event gating:** Pause `UNIT_AURA`, `UNIT_FLAGS`, `UNIT_CONNECTION`, and `UNIT_PHASE` on `PLAYER_REGEN_DISABLED` (plus `UNIT_HEALTH` outside PvP/secret-aura instances) and restore on `PLAYER_REGEN_ENABLED`.
- **Zero-churn hot paths:** Reuse scratch tables (`roster`, `memberPool`, `queue`, `memo` entries), cache hot stdlib/WoW API locals, and guard secure attribute/scale/alpha/text writes against unchanged values.
- **Respect `InCombatLockdown()`** on every `SecureActionButtonTemplate` attribute and protected frame visibility change.
- **Secret Values safety:** Always guard unit names, classes, auras, and spell IDs with `ns.IsSecret` / `ns.Flag`.

## Readable & Writeable Code

- **Shallow nesting (max 3 levels):** Flatten conditionals with guard clauses and early `return`.
- **Small, single-purpose functions:** Aim for under ~40 lines per function.
- **Explicit over clever:** Avoid nested `a and b or c` expressions (and never use `a and b or c` when `b` can be `false` or `nil`).
- **No magic numbers or strings:** Lift layout dimensions, timeouts, spell/item IDs, and protocol limits into `UPPER_SNAKE_CASE` constants near the top of the file.
- **Consistent conventions:**
  - 4-space indentation, double quotes.
  - `PascalCase` for public module functions (`Sync.Receive`, `Card.Render`, `ns.Refresh`).
  - `camelCase` for local helpers and variables (`rebuildRoster`, `blessingID`).
  - `UPPER_SNAKE_CASE` for file-level constants (`COALESCE_DELAY`, `SYMBOL_OF_KINGS_ID`).
- **Section dividers:** Group related functions under `-- Section Name ---`.

## Verification

- Always run `luac5.1 -p *.lua`, `lua5.1 tests/sync.lua`, and `lua5.1 tests/raid.lua` before finishing.
