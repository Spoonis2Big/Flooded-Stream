# Builds the Windows package: dist\FloodedStream-win-x64.zip.
# Unzip it anywhere and run FloodedStream.exe; no .NET install is needed.
#
#   powershell -ExecutionPolicy Bypass -File tools\package-windows.ps1
#
# Needs the .NET 8 SDK on the machine that builds it (not on the one that runs it).
param(
    [string]$Runtime = 'win-x64'
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$out = Join-Path $dist "FloodedStream-$Runtime"
$zip = Join-Path $dist "FloodedStream-$Runtime.zip"

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
if (Test-Path $zip) { Remove-Item $zip -Force }

dotnet publish (Join-Path $root 'src/FadedStreamz.App') -c Release -r $Runtime --self-contained true `
    -p:DebugType=none -o $out
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed ($LASTEXITCODE)" }

# The zip holds one folder, so unzipping doesn't scatter files into Downloads.
Compress-Archive -Path $out -DestinationPath $zip
$mb = [math]::Round((Get-Item $zip).Length / 1MB)
Write-Host "Built $zip ($mb MB). Unzip it and run FloodedStream-$Runtime\FloodedStream.exe."
