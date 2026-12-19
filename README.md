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

1. Open **Options → AddOns → SpellCue**, or left-click the minimap button.
2. Search the spell library and click an icon, or drag it to **Tracked spells**.
3. Select the tracked icon. Choose buff, debuff or cooldown, the unit to watch,
   when it should appear, and what number to display.
4. Adjust size, opacity, radius, text and style. Changes apply immediately.
5. To stop tracking an effect, hover over it in **Tracked spells** and click
   the red cross. Selecting it from the library again restores its settings.

For buffs and debuffs, **Show when** can display an applied effect, an absent
effect, or both. **Combat visibility** can restrict the icon to combat or
out of combat. Cooldowns can use their original colors, grayscale or a custom
tint. A tracker can be added as a template for all characters. Each character
then has an independent copy of its settings.

## Arrange icons

Click **Edit aura layout** at the top of SpellCue's settings. Drag icons to
move them. Dropping icons side by side groups them into a row. Click a grouped
icon and choose **Ungroup row** to separate them. Click an icon to edit its
size, opacity, corner radius and number size. You can drag the sliders or type
values beside them. Press **Esc** or click **Finish layout** when done.

SpellCue also enters its layout mode with Blizzard's Edit Mode. Icons can snap
to visible interface elements when **Snap to Elements** is enabled. Moving a
Blizzard frame later does not move a SpellCue icon.

## Combat limitations

WoW Forever restricts access to some aura and cooldown information during
combat. SpellCue uses native aura displays where available. Arcane Blast stacks
and Arcane Wrath's cooldown use a timer based on successful casts, so they can
temporarily differ from the actual game state if the addon misses an event,
such as after reloading in combat. Weapon poison trackers are available for
main and off hand separately.

## Troubleshooting and bug reports

Try `/reload` after updating addon files. `/pi status` reports tracked aura
states, `/pi arcane` reports Arcane Blast and Arcane Wrath, and `/pi poison`
reports weapon enchant detection. These diagnostics print locally in chat.

Report bugs through [GitHub Issues](https://github.com/calvinhoffer/SpellCue/issues).
Include your WoW version, character class, affected spell, the settings used,
steps to reproduce, what you expected and what happened. Include an error
message or screenshot and relevant diagnostic output if available. Issues are
public, so remove character names and other information you don't want shared.

## Rights and attribution

SpellCue's original code is provided under the terms in [LICENSE](LICENSE).
Spell rank data attribution is in [SpellRankData-LICENSE.txt](SpellRankData-LICENSE.txt).
World of Warcraft and its game assets belong to Blizzard Entertainment.
