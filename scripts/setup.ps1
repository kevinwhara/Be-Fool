$ErrorActionPreference = "Stop"

Write-Host "=== Be Fool (Windows Native) Environment Check ===" -ForegroundColor Cyan
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$msbuild = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\MSBuild.exe"
$sqlite = "C:\Windows\System32\winsqlite3.dll"
$winmd = "C:\Windows\System32\WinMetadata\Windows.Media.winmd"

if (-not (Test-Path $csc)) { throw "C# compiler not found at $csc" }
if (-not (Test-Path $sqlite)) { throw "Windows native SQLite3 not found at $sqlite" }
if (-not (Test-Path $winmd)) { throw "Windows Media OCR WinMD not found at $winmd" }

Write-Host "OS Version       : $([Environment]::OSVersion.VersionString)"
Write-Host "C# Compiler      : $csc"
Write-Host "MSBuild          : $msbuild"
Write-Host "WinSQLite3       : $sqlite (Available)"
Write-Host "Windows.Media.Ocr: $winmd (Available)"
Write-Host "Environment verified successfully!" -ForegroundColor Green
