# SpellCue

SpellCue is a customizable buff, debuff and cooldown tracker for WoW Forever.
Choose an effect, decide when its icon should appear, and move it on screen.

## Installation

Download a SpellCue release ZIP and extract its `SpellCue` folder into
`World of Warcraft\_forever_\Interface\AddOns`. The current GitHub release
is an older **SimpleAuras** package. Until a SpellCue release is published,
the source ZIP can be used after renaming its extracted folder to `SpellCue`.
Restart WoW after installing a new addon folder.

When upgrading from SimpleAuras or Priest Indicators, copy the corresponding
`SimpleAuras.lua` or `PriestIndicators.lua` file to `SpellCue.lua` in each
account and character `WTF\Account\...\SavedVariables` folder while the game
is closed. Disable or remove the previous addon. Internal `PriestIndicators`
saved-variable names remain in use to preserve existing settings.

## Track an effect

**Quick Setup (experimental)** lets you add several spells in one session.
Open SpellCue settings, select **Quick Setup**, then press the abilities on
your action bars using the mouse or your keybindings. A successful cast is
unnecessary for an observed action button press. The recording window displays
the spells as they are recorded. Select **Finish** or press
**Esc** to add the recorded spells using the usual tracking defaults, or
select **Cancel** to discard the recording. Already-tracked spells are marked
with a green check and are skipped when you finish, preserving their settings.
Macro and spellbook capture depend on what the client exposes.

When you first track an effect, SpellCue suggests settings from its spell
family or readable active aura data. Common upkeep buffs start as missing-buff
reminders. Known target damage-over-time effects start with a duration timer.
You can change any suggestion. Restoring a tracker keeps your previous settings.

Choose **Buff + cooldown** for a self-buff with a cooldown. Check the states
you want to see. **Buff active** shows the buff duration and takes priority.
Once the buff ends, **On cooldown** shows the remaining cooldown, and
**Ready** shows the icon without a timer when the ability is available.
For a ready indicator that also shows the active buff, check **Ready** and
**Buff active** and clear **On cooldown**.

1. Open **Options → AddOns → SpellCue**, or left-click the minimap button.
2. Click **+** in **Tracked spells** to open the searchable spell library. Click an
   icon or drag it into **Tracked spells**.
3. Select the tracked icon. Choose buff, debuff or cooldown, the unit to watch,
   when it should appear, and what number to display.
4. Adjust size, opacity, radius, text and style. Changes apply immediately.
5. To stop tracking an effect, hover over it in **Tracked spells** and click
   the red cross. Selecting it from the library again restores its settings.

For buffs and debuffs, **Show when** can display an applied effect, an absent
effect, or both. For cooldowns, choose **On cooldown**, **Ready**, or
**Both**. **Combat visibility** can restrict the icon to combat or
out of combat. Cooldowns can use their original colors, grayscale or a custom
tint. **All characters** gives each eligible character an independent copy.
SpellCue shares known class and racial effects with eligible characters and
general effects such as food buffs across classes. Learned spells default to
**This character**.

## Arrange icons

Right-click the SpellCue minimap icon and choose **Preview layout** to see
every tracked icon in its saved position, with sample timers and stacks.
Press **Esc** or click **End preview** to return to live tracking.

Click **Edit aura layout** at the top of SpellCue's settings. Drag icons to
move them. Dropping icons side by side groups them into a row. Click a grouped
icon and choose **Ungroup row** to separate them. Click an icon to edit its
size, opacity, corner radius and number size. You can drag the sliders or type
values beside them. Click **Full settings** to open that tracker in SpellCue's
settings. Hover an aura in layout mode and click the red cross to stop tracking it. Press **Esc** or click
**Finish layout** when done.
Select a grouped icon in Edit aura layout to adjust the row gap immediately.

SpellCue also enters its layout mode with Blizzard's Edit Mode. Icons can snap
to visible interface elements when **Snap to Elements** is enabled. Moving a
Blizzard frame later does not move a SpellCue icon.

## Combat limitations

WoW Forever restricts access to some aura and cooldown information during
combat. SpellCue uses the game's native displays where available. Some
trackers use observed events to estimate their state and may temporarily differ
from the game, particularly after reloading during combat.
When a self-debuff's state cannot be read, an absent-only or both-states
tracker is hidden until its state becomes available again.

## Troubleshooting and bug reports

Try `/reload` after updating addon files. If an aura is not appearing as
expected, `/pi list` shows tracked IDs and `/pi diagnose <ID>` prints its
settings and available detection information locally in chat. Restricted
values are reported as unavailable. A configured native display does not
guarantee that the effect is currently active.

Report bugs through [GitHub Issues](https://github.com/calvinhoffer/SpellCue/issues).
Include your WoW version, character class, affected spell, the settings used,
steps to reproduce, what you expected and what happened. Include an error
message or screenshot and relevant diagnostic output if available. Issues are
public, so remove character names and other information you don't want shared.

## Rights and attribution

SpellCue's original code is provided under the terms in [LICENSE](LICENSE).
Spell rank data attribution is in [SpellRankData-LICENSE.txt](SpellRankData-LICENSE.txt).
World of Warcraft and its game assets belong to Blizzard Entertainment.

## Developer tests

From the addon folder on Windows, run
`powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run.ps1`.
This runner uses the Lua 5.1 DLL installed with OBS Studio at
`C:\Program Files\obs-studio\bin\64bit\lua51.dll`. With a standalone Lua
5.1 installation, run `lua tests/suite.lua` instead. Tests use mocked WoW APIs
and cannot verify actual in-game restrictions, visuals or spell data.
The suite also supports temporary in-memory fault injection with
`SPELLCUE_TEST_MUTATION` set to `wand`, `stacks` or `weapon`. Each should
make its corresponding regression test fail. The source files are not changed.
