#Requires -Version 5.1
<#
.SYNOPSIS
  Windows 11 entry point for the portable developer environment.
#>
[CmdletBinding()]
param(
  [switch]$DryRun,
  [switch]$Update,
  [switch]$CliOnly,
  [switch]$Yes,
  [switch]$Doctor,
  [switch]$Extensions,
  [switch]$Uninstall,
  [string]$Distro = ""
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$InventoryPath = Join-Path $Root "config\tools.json"
$StateDir = Join-Path $env:LOCALAPPDATA "dev-setup"
$LogPath = Join-Path $StateDir "setup.log"
$RequiredFailures = 0

function Write-SetupLog {
  param([string]$Message)
  Write-Host $Message
  if (-not $DryRun) {
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    Add-Content -Path $LogPath -Value ("{0} {1}" -f (Get-Date).ToUniversalTime().ToString("s"), $Message)
  }
}

function Test-Admin {
  if ($env:DEV_SETUP_TEST_ADMIN -eq "0") { return $false }
  if ($env:DEV_SETUP_TEST_ADMIN -eq "1") { return $true }
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = New-Object Security.Principal.WindowsPrincipal($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-Inventory {
  if (-not (Test-Path $InventoryPath)) {
    throw "Missing inventory: $InventoryPath"
  }
  return Get-Content -Raw -Path $InventoryPath | ConvertFrom-Json
}

function Install-ReleaseBundle {
  $versionFile = Join-Path $Root "VERSION"
  $version = "1.0.0"
  if (Test-Path $versionFile) {
    $version = (Get-Content -Raw $versionFile).Trim()
  }
  $repo = if ($env:DEV_SETUP_REPO) { $env:DEV_SETUP_REPO } else { "MSami625/dotfiles" }
  $baseUrl = if ($env:DEV_SETUP_RELEASE_URL) { $env:DEV_SETUP_RELEASE_URL } else { "https://github.com/$repo/releases/download/v$version" }
  $asset = "dev-setup-$version.tar.gz"
  $work = Join-Path $env:TEMP ("dev-setup-bundle-" + [guid]::NewGuid())
  New-Item -ItemType Directory -Force -Path $work | Out-Null
  $archive = Join-Path $work $asset
  $checksum = Join-Path $work "$asset.sha256"
  Write-Host "Downloading developer setup $version..."
  Invoke-WebRequest -Uri "$baseUrl/$asset" -OutFile $archive
  Invoke-WebRequest -Uri "$baseUrl/$asset.sha256" -OutFile $checksum
  $expected = ((Get-Content -Raw $checksum) -split "\s+")[0].Trim().ToLowerInvariant()
  $actual = (Get-FileHash -Algorithm SHA256 -Path $archive).Hash.ToLowerInvariant()
  if ($actual -ne $expected) {
    throw "Release checksum mismatch for $asset"
  }
  tar -xzf $archive -C $work
  $bundle = Get-ChildItem -Path $work -Directory | Where-Object { $_.Name -like "dev-setup-*" } | Select-Object -First 1
  if (-not $bundle) {
    throw "Release bundle did not contain a dev-setup directory."
  }
  $forward = @()
  if ($DryRun) { $forward += "-DryRun" }
  if ($Update) { $forward += "-Update" }
  if ($CliOnly) { $forward += "-CliOnly" }
  if ($Yes) { $forward += "-Yes" }
  if ($Doctor) { $forward += "-Doctor" }
  if ($Extensions) { $forward += "-Extensions" }
  if ($Uninstall) { $forward += "-Uninstall" }
  if ($Distro) { $forward += @("-Distro", $Distro) }
  $setup = Join-Path $bundle.FullName "setup.ps1"
  & powershell -ExecutionPolicy Bypass -File $setup @forward
  exit $LASTEXITCODE
}

function Test-WingetPackage {
  param([string]$Id)
  $output = & winget list --id $Id -e --disable-interactivity --accept-source-agreements 2>$null | Out-String
  if ($LASTEXITCODE -ne 0) { return $false }
  if ($output -match "No installed package found" -or $output -match "No package found") { return $false }
  return $output -match [regex]::Escape($Id)
}

function Install-WingetPackage {
  param(
    [string]$Id,
    [string]$Name
  )
  if (Test-WingetPackage -Id $Id) {
    if ($Update) {
      Write-SetupLog "Updating $Name ($Id)..."
      if ($DryRun) { return "ready" }
      & winget upgrade --id $Id -e --accept-package-agreements --accept-source-agreements --disable-interactivity
      if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) {
        # -1978335189 = no applicable update
        $script:RequiredFailures++
        Write-SetupLog "FAILED: upgrade $Id exit $LASTEXITCODE"
        return "failed"
      }
      return "ready"
    }
    Write-SetupLog "PRESENT: $Name ($Id)"
    return "present"
  }

  Write-SetupLog "Installing $Name ($Id)..."
  if ($DryRun) { return "ready" }
  $args = @(
    "install", "--id", $Id, "-e", "--source", "winget",
    "--accept-package-agreements", "--accept-source-agreements",
    "--disable-interactivity", "--no-upgrade"
  )
  & winget @args
  if ($LASTEXITCODE -ne 0) {
    $script:RequiredFailures++
    Write-SetupLog "FAILED: install $Id exit $LASTEXITCODE"
    return "failed"
  }
  return "ready"
}

function Test-GrokBuildPresent {
  if (Test-WingetPackage -Id "Anysphere.Cursor") { return $true }
  $candidates = @(
    "$env:LOCALAPPDATA\Programs\cursor\Cursor.exe",
    "$env:LOCALAPPDATA\Programs\Grok Build\Grok Build.exe",
    "$env:LOCALAPPDATA\Programs\grok-build\Grok Build.exe"
  )
  foreach ($path in $candidates) {
    if ($path -and (Test-Path $path)) { return $true }
  }
  return $false
}

function Install-OptionalExtensions {
  if (-not $Extensions) {
    Write-SetupLog "Skipping editor extensions. Re-run with -Extensions to install the optional list."
    return
  }
  $list = Join-Path $Root "config\vscode-extensions.txt"
  if (-not (Test-Path $list)) {
    Write-SetupLog "WARN: optional extension list is missing: $list"
    return
  }
  if ($DryRun) {
    Write-SetupLog "DRY-RUN: install optional editor extensions"
    return
  }
  $editors = @()
  if (Get-Command code -ErrorAction SilentlyContinue) { $editors += "code" }
  if (Get-Command cursor -ErrorAction SilentlyContinue) { $editors += "cursor" }
  foreach ($ext in Get-Content $list) {
    if (-not $ext -or $ext.StartsWith("#")) { continue }
    foreach ($editor in $editors) {
      & $editor --install-extension $ext --force | Out-Null
    }
  }
}

function Enable-VsCodeWsl {
  param([string]$Name)
  if (-not (Get-Command code -ErrorAction SilentlyContinue)) {
    Write-SetupLog "PENDING: install VS Code, then open a WSL folder with Remote - WSL."
    return
  }
  if ($DryRun) {
    Write-SetupLog "DRY-RUN: code --install-extension ms-vscode-remote.remote-wsl"
    return
  }
  & code --install-extension ms-vscode-remote.remote-wsl --force | Out-Null
  Write-SetupLog "VS Code Remote - WSL requested. Open a Linux project with: code --remote wsl+$Name ."
}

function Get-WslDistros {
  $raw = & wsl.exe -l -q 2>$null
  if (-not $raw) { return @() }
  return @($raw | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch "docker-desktop" })
}

function Test-PendingReboot {
  if ($env:DEV_SETUP_TEST_PENDING_REBOOT -eq "1") { return $true }
  if ($env:DEV_SETUP_TEST_PENDING_REBOOT -eq "0") { return $false }
  return (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") -or
    (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\RebootRequired")
}

function Invoke-WslBootstrap {
  param([string]$Name)
  $linuxArgs = @()
  if ($DryRun) { $linuxArgs += "--dry-run" }
  if ($Update) { $linuxArgs += "--update" }
  if ($CliOnly) { $linuxArgs += "--cli-only" }
  if ($Yes) { $linuxArgs += "--yes" }
  if ($Doctor) { $linuxArgs = @("doctor") + $linuxArgs }

  $windowsRoot = $Root -replace '\\', '/'
  if ($windowsRoot -match '^([A-Za-z]):(.*)$') {
    $drive = $Matches[1].ToLowerInvariant()
    $wslRoot = "/mnt/$drive$($Matches[2])"
  } else {
    throw "Unable to map installer path into WSL: $Root"
  }

  Write-SetupLog "Running the Linux installer inside WSL distro '$Name'..."
  if ($DryRun) {
    Write-SetupLog "DRY-RUN: wsl -d $Name -- bash $wslRoot/bootstrap.sh $($linuxArgs -join ' ')"
    return
  }
  & wsl.exe -d $Name -- bash -lc "cd '$wslRoot' && ./bootstrap.sh $($linuxArgs -join ' ')"
  if ($LASTEXITCODE -ne 0) {
    $script:RequiredFailures++
    Write-SetupLog "FAILED: WSL bootstrap exit $LASTEXITCODE"
  }
}

function Invoke-Doctor {
  $inventory = Get-Inventory
  foreach ($tool in $inventory.tools) {
    $wingetId = $tool.packages.winget
    if ($wingetId) {
      $present = Test-WingetPackage -Id $wingetId
      if ($tool.id -eq "grok-build") { $present = Test-GrokBuildPresent }
      if ($present) {
        Write-SetupLog ("READY: {0}" -f $tool.name)
      } else {
        Write-SetupLog ("MISSING: {0} ({1})" -f $tool.name, $wingetId)
        $script:RequiredFailures++
      }
    }
  }
  $distros = Get-WslDistros
  if ($distros.Count -eq 0) {
    Write-SetupLog "MISSING: no WSL user distro"
    $script:RequiredFailures++
  } else {
    Write-SetupLog ("READY: WSL distros {0}" -f ($distros -join ", "))
  }
}

# --- main ---
if ($env:DEV_SETUP_SKIP_MAIN -eq "1") { return }

if (-not (Test-Path $InventoryPath)) {
  Install-ReleaseBundle
}

if ($Uninstall) {
  Write-SetupLog "Removing Windows installer state. Desktop apps and WSL distros are left in place."
  if (Test-Path $StateDir) { Remove-Item -Recurse -Force $StateDir }
  $wslDistros = @()
  try { $wslDistros = Get-WslDistros } catch { $wslDistros = @() }
  if ($wslDistros.Count -gt 0) {
    Write-SetupLog "Run './bootstrap.sh uninstall' inside WSL to remove the Linux toolchain files."
  }
  exit 0
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
  throw "WinGet is required. Install App Installer from the Microsoft Store, then re-run."
}

if ($env:DEV_SETUP_TEST_BUILD) {
  $buildNumber = [int]$env:DEV_SETUP_TEST_BUILD
  $caption = "Windows test host"
} else {
  $os = Get-CimInstance Win32_OperatingSystem
  $buildNumber = [int]$os.BuildNumber
  $caption = $os.Caption
}
if ($buildNumber -lt 22000) {
  throw "Windows 11 is required. Detected $caption build $buildNumber."
}

Write-SetupLog "Starting Windows developer setup"
$inventory = Get-Inventory

if ($Doctor) {
  Invoke-Doctor
  if ($RequiredFailures -gt 0) { exit 1 }
  exit 0
}

$desktopTools = @($inventory.tools | Where-Object { $_.packages.winget })
foreach ($tool in $desktopTools) {
  if ($CliOnly -and ($tool.scope -eq "desktop" -or $tool.scope -eq "docker")) { continue }
  if ($tool.id -eq "grok-build" -and (Test-GrokBuildPresent)) {
    Write-SetupLog "PRESENT: Grok Build / Cursor"
    continue
  }
  [void](Install-WingetPackage -Id $tool.packages.winget -Name $tool.name)
}

if (Test-GrokBuildPresent) {
  Write-SetupLog "PRESENT: Grok Build / Cursor"
}

Install-OptionalExtensions

$wslReady = $false
try {
  $null = & wsl.exe --status 2>$null
  $wslReady = $LASTEXITCODE -eq 0
} catch {
  $wslReady = $false
}

if (-not $wslReady) {
  Write-SetupLog "WSL2 is not ready."
  if (-not (Test-Admin)) {
    Write-SetupLog "PENDING: re-run this script from an elevated PowerShell to enable WSL2."
    exit 1
  }
  if ($DryRun) {
    Write-SetupLog "DRY-RUN: wsl --install -d Ubuntu"
  } else {
    & wsl.exe --install -d Ubuntu --no-launch
    Write-SetupLog "PENDING: restart Windows, create your Linux user, then re-run this same command."
    exit 1
  }
}

if (Test-PendingReboot) {
  Write-SetupLog "PENDING: restart Windows, then re-run this same command."
  exit 1
}

$distros = Get-WslDistros
if ($Distro) {
  if ($distros -notcontains $Distro) {
    throw "Requested distro '$Distro' is not installed. Available: $($distros -join ', ')"
  }
  $selected = $Distro
} elseif ($distros.Count -gt 0) {
  $selected = $distros[0]
} else {
  Write-SetupLog "PENDING: create the Ubuntu user account, then re-run this same command."
  exit 1
}

Invoke-WslBootstrap -Name $selected
Enable-VsCodeWsl -Name $selected

Write-SetupLog "Windows setup finished. Sign in to VS Code, Grok Build, Docker Desktop, and GitHub as needed."
Write-SetupLog "If Docker was just installed, start Docker Desktop and enable WSL integration for '$selected'."
if ($RequiredFailures -gt 0) { exit 1 }
exit 0
