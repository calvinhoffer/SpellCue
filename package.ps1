$ErrorActionPreference = 'Stop'
$addonRoot = $PSScriptRoot
$outputRoot = Join-Path $addonRoot 'dist'
$stageRoot = Join-Path $outputRoot 'SimpleAuras'
New-Item -ItemType Directory -Force -Path $stageRoot | Out-Null
$items = @('SimpleAuras.toc', 'Indicators.lua', 'ClassSpells.lua', 'SharedMigration.lua',
    'Corners.tga', 'Remove.tga', 'Shade.tga', 'Masks', 'SpellRankData-LICENSE.txt')
foreach ($item in $items) {
    Copy-Item -LiteralPath (Join-Path $addonRoot $item) -Destination $stageRoot -Recurse -Force
}
Compress-Archive -LiteralPath $stageRoot -DestinationPath (Join-Path $outputRoot 'SimpleAuras.zip') -Force
Write-Output "Created $outputRoot\SimpleAuras.zip"
