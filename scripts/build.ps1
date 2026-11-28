$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $root
Set-Location $repoRoot

$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$fw = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
$wpf = "$fw\WPF"
$winmd = "C:\Windows\System32\WinMetadata"

$tempBuildDir = Join-Path $env:TEMP "BeFoolBuild"
if (-not (Test-Path $tempBuildDir)) { New-Item -ItemType Directory -Path $tempBuildDir -Force | Out-Null }

# 1. Generate AppIcon.ico
$iconPath = Join-Path $tempBuildDir "AppIcon.ico"
if (Test-Path "Resources\AppIcon.ico") {
    $iconPath = (Resolve-Path "Resources\AppIcon.ico").Path
} else {
    Write-Host "Generating AppIcon.ico..." -ForegroundColor Cyan
    & $csc /nologo /target:exe /out:"$tempBuildDir\GenerateIcon.exe" /r:"$fw\System.Drawing.dll" "scripts\GenerateIcon.cs"
    if ($LASTEXITCODE -ne 0) { throw "Icon generator compilation failed" }
    & "$tempBuildDir\GenerateIcon.exe" $iconPath
    try {
        if (-not (Test-Path "Resources")) { New-Item -ItemType Directory -Path "Resources" -Force | Out-Null }
        Copy-Item $iconPath "Resources\AppIcon.ico" -Force -ErrorAction SilentlyContinue
    } catch {}
}

# 2. Collect all C# source files
$sources = Get-ChildItem -Path "Sources\CBTAssistant" -Recurse -Filter "*.cs" | Select-Object -ExpandProperty FullName

Write-Host "Compiling BeFool.exe (Windows Native WPF)..." -ForegroundColor Cyan
$stageExe = Join-Path $tempBuildDir "BeFool_latest.exe"
$tempExe = Join-Path $tempBuildDir "BeFool.exe"
& $csc /nologo /target:winexe /optimize+ /platform:x64 `
    /out:$stageExe `
    /win32icon:$iconPath `
    /r:"$fw\System.dll" `
    /r:"$fw\System.Core.dll" `
    /r:"$fw\System.Drawing.dll" `
    /r:"$fw\System.Windows.Forms.dll" `
    /r:"$fw\System.Net.Http.dll" `
    /r:"$fw\System.Web.Extensions.dll" `
    /r:"$fw\System.Xaml.dll" `
    /r:"$fw\System.Runtime.dll" `
    /r:"$fw\System.Runtime.InteropServices.WindowsRuntime.dll" `
    /r:"$fw\System.Runtime.WindowsRuntime.dll" `
    /r:"$wpf\WindowsBase.dll" `
    /r:"$wpf\PresentationCore.dll" `
    /r:"$wpf\PresentationFramework.dll" `
    /r:"$wpf\UIAutomationClient.dll" `
    /r:"$wpf\UIAutomationTypes.dll" `
    /r:"$winmd\Windows.Foundation.winmd" `
    /r:"$winmd\Windows.Globalization.winmd" `
    /r:"$winmd\Windows.Graphics.winmd" `
    /r:"$winmd\Windows.Media.winmd" `
    /r:"$winmd\Windows.Storage.winmd" `
    $sources

if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE" }

try {
    Copy-Item $stageExe $tempExe -Force -ErrorAction Stop
    Write-Host "Build succeeded: $tempExe" -ForegroundColor Green
} catch {
    Write-Host "Build succeeded: $stageExe (Note: BeFool.exe is currently running)" -ForegroundColor Green
}

try {
    if (-not (Test-Path "build")) { New-Item -ItemType Directory -Path "build" -Force -ErrorAction SilentlyContinue | Out-Null }
    Copy-Item $stageExe "build\BeFool.exe" -Force -ErrorAction SilentlyContinue
} catch {}
