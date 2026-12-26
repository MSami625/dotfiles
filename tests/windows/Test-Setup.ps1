# Lightweight PowerShell checks. Does not install applications.
$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$Setup = Join-Path $Root "setup.ps1"
$Inventory = Join-Path $Root "config\tools.json"
$failed = 0

function Assert-True {
  param([bool]$Condition, [string]$Name)
  if ($Condition) {
    Write-Host "PASS $Name"
  } else {
    Write-Host "FAIL $Name"
    $script:failed++
  }
}

$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile($Setup, [ref]$tokens, [ref]$errors) | Out-Null
Assert-True ($errors.Count -eq 0) "setup.ps1 parses"

$data = Get-Content -Raw $Inventory | ConvertFrom-Json
$ids = @{}
foreach ($tool in $data.tools) {
  if ($ids.ContainsKey($tool.id)) { throw "Duplicate tool id $($tool.id)" }
  $ids[$tool.id] = $true
}

$requiredWinget = @(
  "Microsoft.VisualStudioCode",
  "Anysphere.Cursor",
  "DBeaver.DBeaver.Community",
  "Google.Chrome",
  "Postman.Postman",
  "Docker.DockerDesktop"
)
foreach ($id in $requiredWinget) {
  $match = $data.tools | Where-Object { $_.packages.winget -eq $id }
  Assert-True ([bool]$match) "inventory has $id"
}

$onWindows = $false
if (Get-Variable -Name IsWindows -ErrorAction SilentlyContinue) {
  $onWindows = [bool]$IsWindows
} elseif ($env:OS -eq "Windows_NT") {
  $onWindows = $true
}

if (-not $onWindows) {
  Write-Host "Skipping mocked WinGet/WSL decision checks on this host."
  if ($failed -gt 0) { exit 1 }
  Write-Host "PowerShell parse and inventory checks passed"
  exit 0
}

$mockDir = Join-Path ([System.IO.Path]::GetTempPath()) ("dev-setup-mocks-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $mockDir | Out-Null
$mockLog = Join-Path $mockDir "calls.log"
$installedFile = Join-Path $mockDir "installed.txt"
Set-Content -Path $installedFile -Value ""

@"
@echo off
echo winget %*>>"$mockLog"
if /I "%~1"=="list" (
  findstr /I /C:"%~3" "$installedFile" >nul
  if errorlevel 1 (
    echo No installed package found matching input criteria.
    exit /b 1
  )
  echo Name Id Version
  echo Mock %~3 1.0
  exit /b 0
)
if /I "%~1"=="install" (
  echo %~3>>"$installedFile"
  exit /b 0
)
exit /b 0
"@ | Set-Content -Path (Join-Path $mockDir "winget.cmd") -Encoding ASCII

@"
@echo off
echo wsl %*>>"$mockLog"
if /I "%~1"=="--status" exit /b %WSL_STATUS%
if /I "%~1"=="-l" (
  echo Ubuntu
  exit /b 0
)
if /I "%~1"=="--install" exit /b 0
if /I "%~1"=="-d" exit /b 0
exit /b 0
"@ | Set-Content -Path (Join-Path $mockDir "wsl.cmd") -Encoding ASCII

# PowerShell prefers wsl.exe; provide a cmd shim with that name via PATHEXT.
Copy-Item (Join-Path $mockDir "wsl.cmd") (Join-Path $mockDir "wsl.exe.cmd")

$oldPath = $env:PATH
$env:PATH = "$mockDir;$oldPath"
$env:DEV_SETUP_TEST_BUILD = "22631"
$env:DEV_SETUP_TEST_ADMIN = "1"
$env:DEV_SETUP_TEST_PENDING_REBOOT = "0"
$env:WSL_STATUS = "0"

function Invoke-Setup {
  param([string[]]$SetupArgs)
  $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $Setup @SetupArgs 2>&1 | Out-String
  return @{ Code = $LASTEXITCODE; Output = $output }
}

function Reset-MockInstalled {
  Set-Content -Path $installedFile -Value ""
}

try {
  $dry = Invoke-Setup -SetupArgs @("-DryRun", "-Yes")
  Assert-True ($dry.Code -eq 0) "dry-run exits 0"
  Assert-True ($dry.Output -match "DRY-RUN") "dry-run reports planned work"
  $installCalls = Select-String -Path $mockLog -Pattern "winget install" -SimpleMatch -ErrorAction SilentlyContinue
  Assert-True (-not $installCalls) "dry-run does not install WinGet packages"

  Reset-MockInstalled
  $doctor = Invoke-Setup -SetupArgs @("-Doctor")
  if ($doctor.Code -eq 0) { Write-Host $doctor.Output }
  Assert-True ($doctor.Code -ne 0) "doctor fails when required apps are missing"
  Assert-True ($doctor.Output -match "MISSING") "doctor reports missing WinGet apps"

  $env:DEV_SETUP_TEST_ADMIN = "0"
  $env:WSL_STATUS = "1"
  $unelevated = Invoke-Setup -SetupArgs @("-Yes")
  Assert-True ($unelevated.Code -ne 0) "unelevated WSL setup returns nonzero"
  Assert-True ($unelevated.Output -match "PENDING") "unelevated WSL setup reports pending"

  $env:DEV_SETUP_TEST_ADMIN = "1"
  $env:WSL_STATUS = "0"
  $env:DEV_SETUP_TEST_PENDING_REBOOT = "1"
  $reboot = Invoke-Setup -SetupArgs @("-Yes")
  Assert-True ($reboot.Code -ne 0) "pending reboot returns nonzero"
  Assert-True ($reboot.Output -match "restart Windows") "pending reboot asks to rerun after restart"

  Set-Content -Path $installedFile -Value "Anysphere.Cursor"
  $env:DEV_SETUP_SKIP_MAIN = "1"
  . $Setup
  Assert-True (Test-GrokBuildPresent) "Cursor WinGet id counts as Grok Build"
  $env:DEV_SETUP_SKIP_MAIN = $null
}
finally {
  $env:PATH = $oldPath
  Remove-Item -Recurse -Force $mockDir -ErrorAction SilentlyContinue
}

if ($failed -gt 0) {
  Write-Host "$failed PowerShell check(s) failed"
  exit 1
}
Write-Host "PowerShell parse, inventory, and mocked decision checks passed"
exit 0
