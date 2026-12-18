#Requires -Version 7.4
# The offline viewer hosts UI-pack Lua. Feed Lifeline's actual view a synthetic
# character instead of loading an account, a saved layout or a running add-on.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ClientDir,
    [ValidateSet('full', 'compact', 'compact-swap', 'compact-delay', 'hotkeys', 'setup', 'team', 'plan', 'presets', 'macros', 'spot', 'sync', 'review', 'continuous', 'alerts', 'tank', 'delay', 'permissions')][string] $Mode = 'full',
    [Parameter(Mandatory)][string] $GameDir,
    [ValidatePattern('^[a-zA-Z0-9_]+$')][string] $Zone = 'qeytoqrg'
)
$ErrorActionPreference = 'Stop'
$Mode = $Mode.ToLowerInvariant()
$root = Split-Path -Parent $PSScriptRoot
$checks = Join-Path $root 'checks'
$stage = Join-Path $checks ('viewer-' + [guid]::NewGuid().ToString('N'))
$pack = Join-Path $stage 'ui/modern'
$lib = Join-Path $pack 'lib'
$client = (Get-Item -LiteralPath $ClientDir).FullName

$shot = "lifeline-$Mode.png"
$arguments = @('--ui-demo', 'client-chat', '--window-size', '1440x900',
               '--ui-scale', '1', '--no-audio', '--frames', '12', '--screenshot', $shot)
# The viewer requires an asset directory even in demo mode. Only the child reads it.
$environment = @{ HAILSTONE_DATA_DIR = $stage; EQ_GAME_DIR = (Get-Item -LiteralPath $GameDir).FullName }
$arguments += @('--zone', $Zone)
if ($Zone -eq 'qeytoqrg') {
    $arguments += @('--time', '8', '--pos', '0', '0', '300', '--stand', '--look', '35', '-8', '--lighting', 'modern')
}

# Copy only runtime files. A fresh directory also prevents stale screenshots
# or settings from making a broken demo look successful.
[void][IO.Directory]::CreateDirectory($lib)
foreach ($folder in 'shaders', 'fonts', 'icons') {
    [void][IO.Directory]::CreateDirectory((Join-Path $stage $folder))
}
foreach ($file in 'hailstone.exe', 'SDL3.dll', 'zlib1.dll',
                  'fonts/Roboto-Regular.ttf', 'fonts/Roboto-Bold.ttf',
                  'fonts/fontawesome-webfont.ttf', 'fonts/MaterialIcons-Regular.ttf',
                  'icons/hailstone.png', 'icons/hailstone-crest.png') {
    Copy-Item -LiteralPath (Join-Path $client $file) -Destination (Join-Path $stage $file)
}
Get-ChildItem -LiteralPath (Join-Path $client 'shaders') -File -Filter '*.spv' |
    Copy-Item -Destination (Join-Path $stage 'shaders')
foreach ($file in 'lifeline/ui/modern/lib/view.lua', 'lifeline/ui/modern/lib/social.lua', 'lifeline/ui/modern/lib/sharing.lua',
                  'lifeline/ui/modern/lib/setup.lua', 'lifeline/ui/modern/lib/live.lua', 'lifeline/library.lua', 'lifeline/control.lua',
                  'lifeline/engine.lua', 'lifeline/presets.lua', 'lifeline/comms.lua', 'lifeline/sync.lua', 'tests/fixture.lua') {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $lib
}

# client-chat loads just chat.lua and checks that its Chat1 replacement opened.
@"
local fake = dofile('lib/fixture.lua')('$Mode')
local view = dofile('lib/view.lua')
ui.window('Lifeline demo', function()
    hs.UI.windows.Replace('Chat1')
    view.draw(fake, hs.UI)
end)
"@ | Set-Content -LiteralPath (Join-Path $pack 'chat.lua') -Encoding utf8NoBOM

$process = Start-Process -FilePath (Join-Path $stage 'hailstone.exe') -WorkingDirectory $stage `
    -ArgumentList $arguments -Environment $environment -WindowStyle Hidden -PassThru -Wait
$log = Join-Path $stage 'logs/viewer.log'
$image = Join-Path $stage "screenshots/$shot"
if ($process.ExitCode -ne 0 -or !(Test-Path -LiteralPath $image -PathType Leaf) -or
    (Select-String -LiteralPath $log -SimpleMatch 'ui script error' -Quiet)) {
    throw "Preview failed (exit $($process.ExitCode)). See $log"
}
Copy-Item -LiteralPath $image -Destination $checks
Write-Output (Join-Path $checks $shot)
