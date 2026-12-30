<p align="center"><img src="assets/daddypower-gorilla-curseforge.png" width="128" alt="DaddyPower silverback"></p>

# DaddyPower

Standalone Paladin blessing queue for WoW Forever (16001). Extract the release ZIP into `_forever_/Interface/AddOns`. Disable PallyPower on your own character. DaddyPower pauses if the local PallyPower addon is loaded. Other players can keep using PallyPower Forever.

## First use

Click the minimap icon or type **/dp** to open assignments. To add a floating shortcut, enable **Show gorilla button** in **/dp settings**. Left-click the gorilla for assignments and right-click for settings. Use **/dp move**, DaylightUI’s **/dui unlock**, or EllesmereUI Unlock Mode to position the gorilla and card independently. No class is assigned by default. Each class has three direct choices, Might, Wisdom and Kings, from left to right. The selected blessing is in full color with an accent frame and underline. Idle choices sit back in grey and unlearned spells are nearly hidden. The number on a class icon counts group members of that class, and a gold corner pip means someone there is missing a blessing. A blue pip on a blessing or aura means another Paladin covers it. A red pip means you both picked the same one. Right-click a class to clear it and its individual overrides. Hover a class icon for individual coverage and other paladins' class assignments. **Sync** or **/dp sync** requests and advertises assignments.

Scroll over a class icon or its blessing choices to cycle through learned spells for the selected Paladin. Scroll down to move right or up to move left.

**Missing blessings on group frames** — DaddyPower shows your assigned blessing when a member is missing it. Individual overrides take priority. Icons hide during combat and when buffs are unreadable. Early renewal reminders stay on the card. The frame options are on by default and can be changed independently in **/dp settings**.

- **Blessings on Blizzard frames** places a 16-pixel icon at the top center of standard party, raid-style party and raid frames.
- **Blessings on Daylight frames** adds a small icon to the top right of each Daylight party or raid tile that needs your blessing. It follows roster changes, stays off test frames, and leaves Daylight’s own indicators alone. This switch appears in **/dp settings** when Daylight is active.
- **Blessings on Ellesmere frames** temporarily disables Ellesmere’s role and class blessing reminders on party, raid and Extra Frames. DaddyPower draws your own assignments using Ellesmere’s **Missing Buffs** position and glow. Leave **Missing Buffs** enabled. Salvation keeps its own slot. Clearing your plan or disabling this option restores Ellesmere’s choices. No edits to Ellesmere files or saved profiles are needed.

**Auto Assign** replaces class blessings once for you and every synced Paladin you can edit. It aims to give each class Kings, Wisdom and Might once each. If coverage is limited, Kings comes first, followed by Might for Warriors, Rogues and Hunters or Wisdom for everyone else. Extra Paladins can be left unassigned. Locked plans and plans without spell data stay in place. Use **Sync** first if someone is missing.

**Individual overrides** — Click a class icon to see its members. For example, set Druids to Wisdom, click the Druid icon, then click Might beside Jeffrey Druidson. The dim selection shows the class default. A bright selection and a stripe beside the name mark an override. An asterisk on the class icon means the plan has overrides. Click the selected override again or right-click any blessing on that player's row to restore the class default. Changing the class blessing preserves overrides. Right-clicking the class clears them all.

Auto Assign keeps individual overrides, auras and boss Judgements intact. The chat summary counts planned blessings across all nine classes. Cast them using the blessing card.

Click an aura icon to assign and cast it. Right-click to remove the assignment. Hover to see other paladins assigned to that aura. The accent frame indicates the assignment even if the cast failed.

Under **Boss Judgements**, choose a Paladin for Light, Wisdom or Crusader. Each player can have one duty. Right-click to clear. Leaders and assistants share changes with DaddyPower users over the separate DPJ1 channel. Other players can plan locally. Boss duties are session-only, require manual application in combat and are invisible to PallyPower-only clients.

The 190 × 36 card appears only when someone needs a blessing: blessing icon, player in class color, and how many are left. Round class icons along the top edge show which classes are still missing one. Drag the counter to move it, click it for assignments or right-click it for settings. Hover a class to see who still needs a blessing. Click to focus that class until it is covered, or click it again to return to the whole queue. Left-click the player for a normal blessing, right-click for a known Greater Blessing on a class assignment, or Shift-right-click to skip. Greater blessings may affect players with individual overrides. Hover for the full queue. The card hides during combat and refreshes afterward. Dead, invisible, disconnected and unreadable targets are excluded. Check the overview if someone is absent from the queue.

Right-click the minimap icon or enter **/dp settings** for the Blizzard AddOns settings panel. The icon uses the bundled LibDBIcon, so drag it to reposition it and minimap button collectors pick it up. Search Keybindings for **DaddyPower** to bind the overview and next cast. Preferences and your assignments persist per character. By default only group leaders and assistants can change your assignments remotely, with leader privileges disabled in instance groups.

## Blessing players in the wild

Enable **Bless players outside your group** in **/dp settings**. It starts off for each character. Out of combat, target a friendly player outside your party or raid. A gorilla appears centered just below their nameplate with the suggested blessing in the corner. If the plate is hidden or unavailable, look beside the blessing card’s saved position, even when the queue is empty. Hover to check the player and spell. **Left-click the gorilla** to cast one normal blessing.

DaddyPower checks for both normal and Greater blessings. It tries Kings first, then Might for Warriors, Rogues and Hunters or Wisdom for everyone else. For example, a Rogue with another Paladin’s Kings gets Might. Hunters can also receive Wisdom, and Druids, Paladins and Shamans can receive Might if their first two choices are covered or unavailable. The button picks a learned rank for the target’s level.

The gorilla disappears when your blessing is active, all useful choices are covered, or DaddyPower cannot read the target’s buffs. It stays hidden in combat, battlegrounds, arenas, simulation and Move Mode. The option works independently of **Show while solo** and **Show gorilla button**. It leaves the normal queue, keybinding and synced assignments alone.

## Battlegrounds

WoW hides other players' buffs from addons in battlegrounds and arenas. There DaddyPower remembers what you cast and what it last saw, and treats everyone else as missing. It cannot see a blessing from another Paladin or one that was dispelled. The card still hides while you are in combat.

## Simulation

Turn on **Simulate a 40-player raid** in settings, or type **/dp sim**, while solo. You lead a pretend raid with five other Paladins and every spell learned. Clicking the card marks the player as blessed and right-click covers the class. Nothing is cast or sent. Your real assignments return when you switch it off, join a group, reload or log out.

## Interoperability

The installed PallyPower Forever build uses `PLPWR` over party, raid, instance chat and whispers. DaddyPower responds to REQ and exchanges SELF, FREEASSIGN and NASSIGN data, advertises symbol counts, and accepts ASSIGN, MASSIGN, PASSIGN and CLEAR. It preserves full names and encodes spaces in NASSIGN. It tracks Wisdom, Might, Kings, Light and Sanctuary. Salvation stacks separately on Forever and Sacrifice is temporary. Neither enters the queue. Synced Paladins appear as portrait tabs on the left edge of the window. Hover for the name. Pick one to edit their blessings and aura with ASSIGN, NASSIGN and AASSIGN. That needs lead or assist, or Free Assignment on their side; other tabs are view only. Only Paladins running DaddyPower or PallyPower can be assigned. Sanctity Aura is not in Forever, so its wire slot stays empty. Aura assignments use ASELF and AASSIGN. Raid-wide blessing administration, seals and cooldown sync are outside its scope.

## Verification

Run from the project directory with Lua 5.1.

    luac5.1 -p *.lua
    lua5.1 tests/sync.lua
    lua5.1 tests/raid.lua
    lua5.1 tests/daylight.lua

The tracker coalesces events over 80 ms, checks affected units, and schedules one wake-up for the earliest known renewal. Roster and assignment changes rebuild coverage. There is no permanent update loop. With DaylightUI active, DaddyPower follows its font, accent, class colors, window style and controls. Daylight saves the card and button positions in its active profile. **/dp move** also works, and **/dp reset** restores both defaults. The card’s scale slider is applied on top of Daylight’s scale. Without Daylight, DaddyPower can follow the EllesmereUI skin or run on its own. `python3 tools/build-icons.py` regenerates the bundled art.

Before a raid, test a leader assignment and an individual override with a second player using PallyPower. Check that the cast lands on the displayed name, coverage clears the row, and combat hides the action. To compare CPU usage, profile each addon separately with the same roster, assignments and other addons, using equal idle and rebuff intervals. Record CPU milliseconds per second and memory after warm-up. Mock tests do not measure client CPU.

## Releases

Main branch pushes and pull requests run the Lua tests and build a ZIP without publishing. To release, update the version in `DaddyPower.toc` and the notes in `CHANGELOG.md`, commit and push those changes, then push a matching tag such as `v0.8.2`. The Release workflow runs the tests again and uses BigWigs Packager to publish to GitHub and CurseForge project 1879084. The CurseForge token belongs in the GitHub Actions secret `CF_API_KEY`.
