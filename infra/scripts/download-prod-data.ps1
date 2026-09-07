<#
.SYNOPSIS
  Download the live Food Manager production data (households.db + per-household JSON) from
  the Azure App Service, for the spec 013 DynamoDB migration (tools/migrate-to-dynamodb).

.DESCRIPTION
  Reads DataStore__BasePath from the app config, then pulls that directory as a ZIP via the
  Kudu VFS/zip API using the app's publishing credentials. Extracts to .\prod-data\ at the
  repo root (gitignored). Read-only against Azure - it does not modify the running app.

.PARAMETER OutDir
  Where to extract. Default: <repo>\prod-data
#>
param(
  [string]$OutDir
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = (Resolve-Path "$PSScriptRoot/../..").Path
if (-not $OutDir) { $OutDir = Join-Path $repoRoot 'prod-data' }
$AzResourceGroup = 'rg-foodmanager-prod-uksouth'
$AzApp = 'app-foodmanager-prod-42pt3vaj7pm3u'

function Invoke-Az {
  param([string[]]$AzArgs)
  $raw = & az @AzArgs 2>&1
  $code = $LASTEXITCODE
  $out = ($raw | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
  # az may prepend a first-run banner; return only from the first JSON/scalar line.
  [pscustomobject]@{ Ok = ($code -eq 0); Lines = $out }
}
function Az-Json {
  param([string[]]$AzArgs)
  $r = Invoke-Az $AzArgs
  if (-not $r.Ok) { throw "az $($AzArgs -join ' ') failed:`n$($r.Lines -join "`n")" }
  $start = 0
  for ($i = 0; $i -lt $r.Lines.Count; $i++) { if ($r.Lines[$i].Trim() -in @('[', '{')) { $start = $i; break } }
  ($r.Lines[$start..($r.Lines.Count - 1)] -join "`n") | ConvertFrom-Json
}

Write-Host "==> Reading DataStore__BasePath from $AzApp"
$settings = Az-Json @('webapp', 'config', 'appsettings', 'list', '-g', $AzResourceGroup, '-n', $AzApp, '-o', 'json', '--only-show-errors')
$basePath = ($settings | Where-Object { $_.name -eq 'DataStore__BasePath' }).value
if (-not $basePath) { $basePath = '/home/data'; Write-Warning "DataStore__BasePath not set; assuming $basePath" }
Write-Host "    base path: $basePath"

# Kudu VFS/zip paths are relative to /home (Linux App Service) or D:\home (Windows).
$rel = $basePath -replace '^[A-Za-z]:', '' -replace '\\', '/' -replace '^/?home/?', '' -replace '^/+', '' -replace '/+$', ''
if (-not $rel) { throw "Could not derive a Kudu-relative path from '$basePath'." }
Write-Host "    kudu path: $rel"

Write-Host "==> Fetching publishing credentials"
$creds = Az-Json @('webapp', 'deployment', 'list-publishing-credentials', '-g', $AzResourceGroup, '-n', $AzApp, '-o', 'json')
$pair = "$($creds.publishingUserName):$($creds.publishingPassword)"
$auth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair))

$zipUrl = "https://$AzApp.scm.azurewebsites.net/api/zip/$rel/"
$zipFile = Join-Path ([System.IO.Path]::GetTempPath()) "fm-prod-data-$(Get-Random).zip"
Write-Host "==> Downloading $zipUrl"
Invoke-WebRequest -Uri $zipUrl -Headers @{ Authorization = $auth } -OutFile $zipFile -UseBasicParsing -TimeoutSec 120

if (Test-Path $OutDir) { Remove-Item $OutDir -Recurse -Force }
Expand-Archive -Path $zipFile -DestinationPath $OutDir -Force
Remove-Item $zipFile -Force

Write-Host ""
Write-Host "==> Extracted to $OutDir"
Get-ChildItem $OutDir -Recurse | Select-Object -First 40 | ForEach-Object { "    " + $_.FullName.Substring($OutDir.Length + 1) }
$hasDb = Test-Path (Join-Path $OutDir 'households.db')
$hasDir = Test-Path (Join-Path $OutDir 'households')
Write-Host ""
Write-Host "    households.db present : $hasDb"
Write-Host "    households/ present   : $hasDir"
if (-not $hasDb) { Write-Warning "households.db not found at the top level - check the layout above and pass --source accordingly." }
Write-Host ""
Write-Host "Next (DRY RUN - writes nothing):"
Write-Host "  dotnet run --project tools/migrate-to-dynamodb -- --source `"$OutDir`" --table ddb-foodmgr-core-prod-euw1 --dry-run"
