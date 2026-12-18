# Build into release/ so a local test cannot replace the signed discovery manifest.
[CmdletBinding()]
param(
    [string] $ClientSource = (Join-Path $PSScriptRoot '../../hailstone-client'),
    [string] $Revision = 'upstream/main',
    [string] $Python = 'python',
    [string] $Signer,
    [string] $SigningKey
)
$ErrorActionPreference = 'Stop'
if ([bool]$Signer -ne [bool]$SigningKey) { throw 'Provide both Signer and SigningKey, or neither.' }
$version = '0.8.0'
$out = if ($Signer) { Join-Path $PSScriptRoot "release/v$version" } else { Join-Path $PSScriptRoot "release/unsigned" }
$url = "https://github.com/fryguy503/hailstone-lifeline/releases"
$tool = git -C $ClientSource show "${Revision}:tools/make_addon.py"
if ($LASTEXITCODE -ne 0) { throw "Cannot read the Hailstone packaging tool at $Revision." }
$tool | & $Python -B - --name lifeline --kind script --version $version `
    --author Fryguy --description 'Heal chains with Hidden UCS coordination, visible player calls, communication checks and manual healer macros for Modern.' `
    --caps read,commands,target,actions,chat,events,ui --required-tlos Me,Spawn,Target --suggested-tlos Plugin,SentinelNotify `
    --min-client 0.7.3-beta --wants sentinel:1.0.4 --notes "$url/tag/v$version" `
    --dir (Join-Path $PSScriptRoot 'lifeline') --out $out
if ($LASTEXITCODE -ne 0) { throw "Add-on packaging failed." }
if (!$Signer) { return }

$release = Join-Path $out 'hailstone-addon.txt'
$discovery = Join-Path $out 'discovery.txt'
$zip = "lifeline-$version.zip"
$public = & $Signer public $SigningKey
if ($LASTEXITCODE -ne 0 -or !$public) { throw 'Cannot read the signing identity.' }
$rootManifest = Join-Path $PSScriptRoot 'hailstone-addon.txt'
if (Test-Path -LiteralPath $rootManifest) {
    $oldKey = Get-Content -LiteralPath $rootManifest | Where-Object { $_ -like 'key *' }
    if ($oldKey -and $oldKey -cne "key $public") { throw 'Lifeline signing identity changed.' }
}
$text = [IO.File]::ReadAllText($release)
if (!$text.Contains(" $zip")) { throw 'Unexpected package name.' }
[IO.File]::WriteAllText($discovery,$text.Replace(" $zip"," $url/download/v$version/$zip"),[Text.UTF8Encoding]::new($false))
foreach ($file in $release,$discovery) {
    & $Signer sign $SigningKey $file | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Signing failed.' }
    & $Signer verify $public $file | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Manifest verification failed.' }
}
Copy-Item -LiteralPath $discovery -Destination $rootManifest
Write-Output 'Verified the release and repository signatures.'
