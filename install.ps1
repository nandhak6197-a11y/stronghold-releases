<#
.SYNOPSIS
  Stronghold CLI - Closed-Source 1-Command Installer for Windows (PowerShell 5.1 & 7+).

.DESCRIPTION
  Downloads the compiled native Stronghold binary archive (no Python required, no source
  code exposed), installs it into %LOCALAPPDATA%\Stronghold\bin, adds it to User PATH,
  and automatically launches `stronghold setup` to configure your LLM provider & API key.

.EXAMPLE
  # Remote 1-liner:
  irm https://github.com/nandhak6197-a11y/stronghold-releases/releases/latest/download/install.ps1 | iex

.EXAMPLE
  # Local zip test (zero network):
  .\scripts\install.ps1 -LocalZip .\dist\stronghold-win-x64.zip
#>
param(
    [string]$DownloadUrl = $env:STRONGHOLD_DOWNLOAD_URL,
    [string]$LocalZip = "",
    [string]$InstallDir = "",
    [switch]$SkipSetup,
    [switch]$SkipPath
)

$ErrorActionPreference = "Stop"
$prevProgress = $ProgressPreference
$ProgressPreference = "SilentlyContinue"

if (-not $InstallDir) {
    $baseLocal = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HOME "AppData\Local" }
    $InstallDir = Join-Path $baseLocal "Stronghold\bin"
}

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  STRONGHOLD CLI - Native Installer (Windows)" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

$tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("stronghold_install_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $tmpRoot -Force | Out-Null

try {
    $zipPath = Join-Path $tmpRoot "stronghold-win-x64.zip"
    if ($LocalZip) {
        if (-not (Test-Path $LocalZip)) {
            throw "Local archive not found: $LocalZip"
        }
        Write-Host "[1/4] Using local binary archive: $LocalZip" -ForegroundColor Gray
        Copy-Item -Path $LocalZip -Destination $zipPath -Force
    } else {
        if (-not $DownloadUrl) {
            $DownloadUrl = "https://github.com/nandhak6197-a11y/stronghold-releases/releases/latest/download/stronghold-win-x64.zip"
        }
        Write-Host "[1/4] Downloading Stronghold native binary..." -ForegroundColor Gray
        Write-Host "      $DownloadUrl" -ForegroundColor DarkGray
        $curlBin = Get-Command curl.exe -ErrorAction SilentlyContinue
        $downloaded = $false
        if ($curlBin) {
            & $curlBin.Source -4 -fL --retry 3 --retry-delay 2 --connect-timeout 20 -o $zipPath $DownloadUrl
            if ($LASTEXITCODE -eq 0 -and (Test-Path $zipPath) -and ((Get-Item $zipPath).Length -gt 1024)) {
                $downloaded = $true
            } else {
                Write-Host "      curl.exe IPv4 retry failed (rc=$LASTEXITCODE); falling back to Invoke-WebRequest..." -ForegroundColor Yellow
            }
        }
        if (-not $downloaded) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $DownloadUrl -OutFile $zipPath -UseBasicParsing
        }
    }

    Write-Host "[2/4] Extracting compiled runtime to $InstallDir ..." -ForegroundColor Gray
    if (Test-Path $InstallDir) {
        Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Expand-Archive -Path $zipPath -DestinationPath $InstallDir -Force

    $exePath = Join-Path $InstallDir "stronghold.exe"
    if (-not (Test-Path $exePath)) {
        throw "stronghold.exe not found after extraction in $InstallDir"
    }

    if (-not $SkipPath) {
        Write-Host "[3/4] Ensuring $InstallDir is on User PATH..." -ForegroundColor Gray
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $entries = @()
        if ($userPath) {
            $entries = $userPath.Split(";") | Where-Object { $_.Trim() -ne "" }
        }
        $already = $entries | Where-Object { $_.TrimEnd("\").ToLowerInvariant() -eq $InstallDir.TrimEnd("\").ToLowerInvariant() }
        if (-not $already) {
            $newUserPath = (($entries + $InstallDir) -join ";")
            [Environment]::SetEnvironmentVariable("Path", $newUserPath, "User")
        }
        if (-not ($env:Path.ToLowerInvariant().Contains($InstallDir.TrimEnd("\").ToLowerInvariant()))) {
            $env:Path = "$InstallDir;$env:Path"
        }
    } else {
        Write-Host "[3/4] Skipping User PATH modification (-SkipPath)." -ForegroundColor Gray
    }

    $verOut = & $exePath --version 2>&1
    Write-Host "[4/4] Installed cleanly: $verOut" -ForegroundColor Green

    if (-not $SkipSetup) {
        Write-Host ""
        & $exePath setup
    } else {
        Write-Host ""
        Write-Host "Install complete! Run 'stronghold setup' to configure your provider & API key, then 'stronghold start'." -ForegroundColor Green
    }
} finally {
    $ProgressPreference = $prevProgress
    Remove-Item -Path $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}
