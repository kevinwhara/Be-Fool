$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $root
Set-Location $repoRoot

& "$root\build.ps1"

$tempBuildDir = Join-Path $env:TEMP "BeFoolBuild"
$sourceExe = Join-Path $tempBuildDir "BeFool_latest.exe"
if (-not (Test-Path $sourceExe)) { $sourceExe = Join-Path $tempBuildDir "BeFool.exe" }
$tempPackageDir = Join-Path $tempBuildDir "Be Fool"
if (-not (Test-Path $tempPackageDir)) {
    New-Item -ItemType Directory -Path $tempPackageDir -Force | Out-Null
}

try {
    Copy-Item $sourceExe "$tempPackageDir\BeFool.exe" -Force
    if (Test-Path "$tempBuildDir\AppIcon.ico") {
        Copy-Item "$tempBuildDir\AppIcon.ico" "$tempPackageDir\AppIcon.ico" -Force
    }
    Write-Host "Packaged Windows release bundle at: $tempPackageDir\BeFool.exe" -ForegroundColor Green
} catch {
    Write-Host "Note: Old BeFool.exe is currently running. Updated binary is ready at: $sourceExe" -ForegroundColor Yellow
}

$localPackageDir = Join-Path $repoRoot "build\Be Fool"
try {
    if (-not (Test-Path $localPackageDir)) {
        New-Item -ItemType Directory -Path $localPackageDir -Force -ErrorAction SilentlyContinue | Out-Null
    }
    Copy-Item $sourceExe "$localPackageDir\BeFool.exe" -Force -ErrorAction SilentlyContinue
} catch {}
