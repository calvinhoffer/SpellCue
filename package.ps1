$ErrorActionPreference = 'Stop'
$addonRoot = $PSScriptRoot
$outputRoot = Join-Path $addonRoot 'dist'
$stageRoot = Join-Path $outputRoot 'SpellCue'
New-Item -ItemType Directory -Force -Path $stageRoot | Out-Null
$items = @('SpellCue.toc', 'Indicators.lua', 'ClassSpells.lua', 'SharedMigration.lua', 'QuickSetup.lua',
    'Corners.tga', 'Remove.tga', 'Shade.tga', 'Masks', 'LICENSE', 'SpellRankData-LICENSE.txt')
foreach ($item in $items) {
    Copy-Item -LiteralPath (Join-Path $addonRoot $item) -Destination $stageRoot -Recurse -Force
}
Compress-Archive -LiteralPath $stageRoot -DestinationPath (Join-Path $outputRoot 'SpellCue.zip') -Force
Write-Output "Created $outputRoot\SpellCue.zip"
