param([string]$OutputDirectory = 'dist/windows')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$godot = Join-Path $root 'tools/godot/Godot_v4.5.1-stable_win64_console.exe'
$out = Join-Path $root $OutputDirectory
New-Item -ItemType Directory -Force $out | Out-Null
$env:APPDATA = Join-Path $root 'tools/userdata'
& $godot --headless --path $root --editor --import --quit
if ($LASTEXITCODE -ne 0) { throw 'Project import failed.' }
& $godot --headless --path $root --export-release 'Windows Desktop' (Join-Path $out 'CRT-XR.exe')
if ($LASTEXITCODE -ne 0) { throw 'Windows export failed.' }
# Keep the PCK separate so manifest edits cannot relocate embedded game data.
& python (Join-Path $root 'scripts/set-windows-dpi.py') (Join-Path $out 'CRT-XR.exe')
if ($LASTEXITCODE -ne 0) { throw 'Windows DPI manifest update failed.' }
New-Item -ItemType Directory -Force (Join-Path $out 'cores'), (Join-Path $out 'assets'), (Join-Path $out 'licenses/shaders') | Out-Null
# Every console's core ships inside its emulator plugin (scripts/stage-plugin-cores.py,
# below); cores/ keeps the licences, sources and build record for all of them.
Copy-Item -Path (Join-Path $root 'cores/*LICENSE*') -Destination (Join-Path $out 'cores')
# Each core's source sits in its plugin; cores/sources keeps the engine and bindings only.
New-Item -ItemType Directory -Force (Join-Path $out 'cores/sources') | Out-Null
Copy-Item -Path (Join-Path $root 'cores/sources/godot-*.tar.gz') -Destination (Join-Path $out 'cores/sources')
Copy-Item -LiteralPath (Join-Path $root 'cores/core-builds.json') -Destination (Join-Path $out 'cores')
# Build records of cores shipped in plugins (Dolphin, LRPS2, PPSSPP): the source check reads them.
Copy-Item -Path (Join-Path $root 'cores/*-test-build.json') -Destination (Join-Path $out 'cores')
Copy-Item -LiteralPath (Join-Path $root 'docs/emulation.md') -Destination (Join-Path $out 'PLAYING.md')
Copy-Item -LiteralPath (Join-Path $root 'docs/glasses/WINDOWS-VITURE.md') -Destination (Join-Path $out 'GLASSES-VITURE.md')
Copy-Item -LiteralPath (Join-Path $root 'docs/glasses/WINDOWS-OPENTRACK.md') -Destination (Join-Path $out 'GLASSES-OTHER.md')
Copy-Item -LiteralPath (Join-Path $root 'THIRD_PARTY.md') -Destination $out
foreach ($notice in @('LICENSE','LICENSING.md')) { Copy-Item -LiteralPath (Join-Path $root $notice) -Destination $out }
Copy-Item -LiteralPath (Join-Path $root 'docs/CORE-DISTRIBUTION.md') -Destination (Join-Path $out 'CORE-DISTRIBUTION.md')
New-Item -ItemType Directory -Force (Join-Path $out 'licenses/model-evidence') | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'docs/license-evidence/crt-tv.json') -Destination (Join-Path $out 'licenses/model-evidence/crt-tv.json')
Copy-Item -LiteralPath (Join-Path $root 'extensions/bin/godot-cpp-LICENSE.md') -Destination $out
Copy-Item -Path (Join-Path $root 'third_party/shaders/*') -Destination (Join-Path $out 'licenses/shaders')
$model = Join-Path $root 'build/crt-model/crt_tv.glb'
$prepared = Join-Path $root 'build/crt-model/optimised'
if ((Test-Path -LiteralPath $model) -or (Test-Path -LiteralPath (Join-Path $prepared 'cabinet.scn'))) {
    if (Test-Path -LiteralPath (Join-Path $prepared 'cabinet.scn')) {
        Copy-Item -LiteralPath $prepared -Destination (Join-Path $out 'assets') -Recurse -Force
        Remove-Item -LiteralPath (Join-Path $out 'assets/crt_tv.glb') -ErrorAction SilentlyContinue
    } else { Copy-Item -LiteralPath $model -Destination (Join-Path $out 'assets/crt_tv.glb') }
    Copy-Item -LiteralPath (Join-Path $root 'docs/crt-model-local.md') -Destination (Join-Path $out 'assets/CRT-MODEL.md')
    $ao = Join-Path $root 'build/crt-model/ao'
    if (Test-Path -LiteralPath $ao) {
        New-Item -ItemType Directory -Force (Join-Path $out 'assets/ao') | Out-Null
        Copy-Item -Path (Join-Path $ao '*_ao.res') -Destination (Join-Path $out 'assets/ao')
        Copy-Item -LiteralPath (Join-Path $ao 'bake.json') -Destination (Join-Path $out 'assets/ao')
    }
}
Copy-Item -LiteralPath (Join-Path $root 'docs/room-and-view.md') -Destination (Join-Path $out 'ROOM-AND-VIEW.md')
Copy-Item -LiteralPath (Join-Path $root 'docs/settings-and-startup.md') -Destination (Join-Path $out 'MENU-AND-SETTINGS.md')
Copy-Item -LiteralPath (Join-Path $root 'docs/audio.md') -Destination (Join-Path $out 'AUDIO.md')
New-Item -ItemType Directory -Force (Join-Path $out 'licenses/audio') | Out-Null
New-Item -ItemType Directory -Force (Join-Path $out 'licenses/fonts') | Out-Null
Copy-Item -Path (Join-Path $root 'third_party/fonts/*') -Destination (Join-Path $out 'licenses/fonts')
Copy-Item -Path (Join-Path $root 'third_party/audio/*') -Destination (Join-Path $out 'licenses/audio')
New-Item -ItemType Directory -Force (Join-Path $out 'licenses/icons') | Out-Null
Copy-Item -Path (Join-Path $root 'third_party/icons/*') -Destination (Join-Path $out 'licenses/icons')
$table = Join-Path $root 'build/wood-table'
if (Test-Path -LiteralPath (Join-Path $table 'table.scn')) {
    New-Item -ItemType Directory -Force (Join-Path $out 'assets') | Out-Null
    Copy-Item -LiteralPath $table -Destination (Join-Path $out 'assets') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $root 'docs/wood-table.md') -Destination (Join-Path $out 'assets/WOOD-TABLE.md')
}
$candy = Join-Path $root 'build/candy-cab'
if (Test-Path -LiteralPath (Join-Path $candy 'cabinet.scn')) {
    $candyOut = Join-Path $out 'assets/candy-cab'
    New-Item -ItemType Directory -Force $candyOut | Out-Null
    foreach ($name in @('cabinet.scn','manifest.json','neighbour.res')) { Copy-Item -LiteralPath (Join-Path $candy $name) -Destination $candyOut -Force }
}
$godotNotices = Join-Path $out 'licenses/godot'
New-Item -ItemType Directory -Force $godotNotices | Out-Null
Copy-Item -Path (Join-Path $root 'third_party/godot/*') -Destination $godotNotices
foreach ($document in @('BETA-REVIEW.md','BETA-QUICKSTART.md')) {
    Copy-Item -LiteralPath (Join-Path $root "docs/$document") -Destination $out
}
Copy-Item -LiteralPath (Join-Path $root 'assets/model-sources.json') -Destination (Join-Path $out 'assets')
# Remove only known stale console payload files when reusing an export folder.
$oldConsole = Join-Path $out 'assets/console'
if (Test-Path -LiteralPath $oldConsole) {
    $resolvedConsole = [IO.Path]::GetFullPath($oldConsole)
    $resolvedOutput = [IO.Path]::GetFullPath($out).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (-not $resolvedConsole.StartsWith($resolvedOutput, [StringComparison]::OrdinalIgnoreCase)) { throw 'Console cleanup escaped export folder.' }
    foreach ($name in @('console.scn','manifest.json','CREDITS-AND-PREPARATION.md')) {
        Remove-Item -LiteralPath (Join-Path $oldConsole $name) -ErrorAction SilentlyContinue
    }
    if (@(Get-ChildItem -LiteralPath $oldConsole -Force).Count -ne 0) { throw 'Unexpected files remain in exported console folder; inspect before cleanup.' }
    Remove-Item -LiteralPath $oldConsole
}
$roomBake = Join-Path $root 'build/room-bake'
if (Test-Path -LiteralPath (Join-Path $roomBake 'bake.json')) {
    $bakeOut = Join-Path $out 'assets/room-bake'
    New-Item -ItemType Directory -Force $bakeOut | Out-Null
    foreach ($name in @('floor_ao.png','table_contact_albedo.res','bake.json')) {
        Copy-Item -LiteralPath (Join-Path $roomBake $name) -Destination $bakeOut
    }
    Copy-Item -LiteralPath (Join-Path $root 'docs/room-contact-bake.md') -Destination (Join-Path $out 'assets/ROOM-CONTACT-BAKE.md')
}
foreach ($name in @('GETTING-STARTED.md','PRE-LAUNCH-CHECKLIST.md','LICENCE-PROPOSAL.md')) {
    Copy-Item -LiteralPath (Join-Path $root "docs/$name") -Destination $out
}
$artworkOut = Join-Path $out 'artwork'
New-Item -ItemType Directory -Force $artworkOut | Out-Null
foreach ($name in @('Portrait.png','Landscape.png','Hero.png','Logo.png','Icon.png')) {
    Copy-Item -LiteralPath (Join-Path $root "artwork/$name") -Destination $artworkOut
}
# Vendor SDK is deliberately external until its redistribution terms are verified.
$trackingHelper = Join-Path $root 'build/windows-tracking/crt-xr-windows-tracking.exe'
if (Test-Path -LiteralPath $trackingHelper) {
    Copy-Item -LiteralPath $trackingHelper -Destination $out
}
# Plugins stay outside the PCK so a folder can be added or removed without a new build.
$pluginsOut = Join-Path $out 'plugins'
if (Test-Path -LiteralPath $pluginsOut) { Remove-Item -LiteralPath $pluginsOut -Recurse -Force }
Copy-Item -LiteralPath (Join-Path $root 'plugins') -Destination $pluginsOut -Recurse
# Emulator plugins (Vectrex) carry their own core, licence and source.
& python (Join-Path $root 'scripts/stage-plugin-cores.py') $pluginsOut windows
if ($LASTEXITCODE -ne 0) { throw 'Staging emulator plugin cores failed.' }
Write-Host "Windows build: $out/CRT-XR.exe"

Copy-Item -LiteralPath (Join-Path $root "docs/WINDOWS-SETUP.md") -Destination $out

# projectM remains a replaceable shared library outside the PCK.
$visualizerLibrary = Join-Path $root 'extensions/bin/projectM-4.dll'
if (-not (Test-Path -LiteralPath $visualizerLibrary)) { throw 'Build projectM before exporting (scripts/build-projectm.sh).' }
Copy-Item -LiteralPath $visualizerLibrary -Destination $out
New-Item -ItemType Directory -Force (Join-Path $out 'licenses/projectm') | Out-Null
Copy-Item -Path (Join-Path $root 'third_party/projectm/*') -Destination (Join-Path $out 'licenses/projectm')
Copy-Item -LiteralPath (Join-Path $root 'build/projectm-sources') -Destination (Join-Path $out 'licenses/projectm/sources') -Recurse -Force
