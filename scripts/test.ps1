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

$appSources = Get-ChildItem -Path "Sources\CBTAssistant" -Recurse -Filter "*.cs" |
    Where-Object { $_.Name -ne "CBTAssistantApp.cs" } |
    Select-Object -ExpandProperty FullName
$testSources = Get-ChildItem -Path "Tests\CBTAssistantTests" -Recurse -Filter "*.cs" |
    Select-Object -ExpandProperty FullName

$allSources = $appSources + $testSources
$tempTestExe = Join-Path $tempBuildDir "BeFoolTests.exe"

Write-Host "Compiling BeFoolTests.exe..." -ForegroundColor Cyan
& $csc /nologo /target:exe /platform:x64 `
    /out:$tempTestExe `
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
    $allSources

if ($LASTEXITCODE -ne 0) { throw "Test compilation failed with exit code $LASTEXITCODE" }

& $tempTestExe
if ($LASTEXITCODE -ne 0) { throw "Unit/Integration tests failed" }
