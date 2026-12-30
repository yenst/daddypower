## 0.9.11

- DaylightUI party and raid frames now show the blessing you owe each player. The icons respect individual assignments, hide during combat and leave Daylight’s own indicators in place.
- Use `/dui unlock` to move the blessing card and gorilla button independently. You can turn off **Blessings on Daylight frames** in `/dp settings`.

## 0.9.10

- **Bless players outside your group** is a new option in **/dp settings**. Turn it on, target a friendly player out of combat and click the gorilla just below their nameplate. If the plate is hidden, look beside the blessing card.
- The spell badge shows a missing blessing for the target’s class. If another Paladin already gave them Kings, a Rogue gets Might and a Shaman gets Wisdom. DaddyPower automatically picks the highest rank you know that the target can receive.
- The gorilla disappears once your blessing is active. Your party and raid assignments stay unchanged.
- Fixed solo renewal reminders appearing early for blessings cast by other Paladins.

## 0.9.9

- See your missing blessings on Blizzard party and raid frames and EllesmereUI party, raid and Extra Frames. Individual player assignments take priority over class assignments.
- DaddyPower temporarily replaces EllesmereUI’s role reminders with your assignments, using its Missing Buffs position and glow. Salvation stays separate. Clear your plan or turn off the integration to restore EllesmereUI’s reminders.
- Both integrations are enabled by default and can be toggled separately in **/dp settings**. Icons hide during combat and when buffs are unreadable. Early renewal reminders stay on the blessing card.
- While solo, the card waits for another Paladin’s blessing to expire before asking you to renew it.

## 0.9.8

- Right-clicking the blessing card now targets only the queued player for Greater Blessings to prevent accidental self-casts when that player is out of line of sight.

## 0.9.7

- Click a class icon to assign Might, Wisdom or Kings to individual players. Right-click a player's blessing to restore the class default. Overrides sync with PallyPower and work on editable Paladin tabs.
- Settings requests during combat now wait until combat ends. Added combat checks for the assignment window, blessing card and Move Mode, including drags interrupted by combat.

## 0.9.6

- **New blessing controls** on the card. Left-click for a normal blessing, right-click for Greater and Shift-right-click to skip.
- Click the **Auto Assign** sparkle beside Sync in the assignments header to distribute Kings, Wisdom and Might across editable Paladins. Individual overrides, auras and boss Judgements stay unchanged.
- Scroll over a class or blessing in the assignments window to cycle through learned blessings.
- Hover a class on the card to see who needs a blessing. Click to focus that class and click again to return to the full queue.
- Enable **Show gorilla button** in **/dp settings** for a floating shortcut to assignments. Move it independently in EllesmereUI Unlock Mode or with **/dp move**. It starts hidden.

## 0.9.2

- Fixed a duplicate DaddyPower keybinding header warning on load. Both keybindings keep their existing assignments.

## 0.9.1

- Added **EllesmereUI Unlock Mode** integration for the blessing card (`DaddyPower_Card`) with automatic preview when nobody needs a blessing.
- Added standalone **Move Mode** (`/dp move`, `/dp unlock`, Shift-click minimap icon, and **Move card** button in Settings) plus `/dp reset`, with combat-lockdown auto-close and seamless coexistence with EllesmereUI Unlock Mode.
- Matched `BestedXP` icon behavior: uses EllesmereUI's native icons when loaded and DaddyPower's bundled standalone `Media/icons/*.tga` glyphs when running standalone.

## 0.9.0

- **Performance:** Added combat event gating (`PLAYER_REGEN_DISABLED`/`ENABLED`) to pause unit aura/flag/connection/phase events during raid combat, player-filtered `UNIT_SPELLCAST_*` via `RegisterUnitEvent`, O(1) `GetAuraDataBySpellName` fast path, pooled roster/memo tables, cached panel scale/alpha/tab/pixel state, and deferred spell rescans when spells change during combat.
- **Reliability:** Protected synced peers and Boss Judgements from partial zone-in rosters, cleared session judgements/memo/reply caches on group leave, normalized `/dp` slash commands, fixed `ActionButtonUseKeyDown` cast aiming and live accent recoloring, and improved `PLPWR` peer validation (`FREEASSIGN` ordering, non-Paladin filtering, empty override cleanup).
- **Structure:** Split into `Init.lua`, `Card.lua`, `PlanWindow.lua`, and `Minimap.lua`, cleaned up `Bindings.xml` and unused icon assets, and aligned code style with sibling addons.

## 0.8.1

- Aligned the assignment window title with the controls.
- Added a circular background to the silverback icon.
