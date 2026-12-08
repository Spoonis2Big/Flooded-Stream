# Builds Flooded Stream for sharing: a folder with FloodedStream.exe that runs on any 64-bit Windows 10/11 PC
# without installing .NET, and a zip of it.
#   .\publish.ps1              -> dist\FloodedStream\ and dist\FloodedStream-<version>-win-x64.zip
#   .\publish.ps1 -Arch arm64  -> the same for Windows on ARM (Surface Pro X, Snapdragon laptops)
param([ValidateSet('x64', 'arm64')] [string] $Arch = 'x64')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$project = 'src/FadedStreamz.App/FadedStreamz.App.csproj'
$version = ([xml](Get-Content $project)).Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
$out = "dist/FloodedStream"
$zip = "dist/FloodedStream-$version-win-$Arch.zip"

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
dotnet publish $project -c Release -r "win-$Arch" --self-contained -p:DebugType=none -o $out
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed" }

if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path $out -DestinationPath $zip
Write-Host "`nReady: $zip  (unzip anywhere and run FloodedStream\FloodedStream.exe)"
