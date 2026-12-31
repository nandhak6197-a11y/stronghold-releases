<#
.SYNOPSIS
  Stronghold CLI - Customer 1-Command Installer for Windows (PowerShell 5.1 & 7+).
  Includes automatic Mark-of-the-Web unblocking and friendly Smart App Control guidance.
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
        if (-not (Test-Path $LocalZip)) { throw "Local archive not found: $LocalZip" }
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
            & $curlBin.Source -fL --retry 5 --retry-delay 2 --connect-timeout 15 -o $zipPath $DownloadUrl
            if ($LASTEXITCODE -eq 0 -and (Test-Path $zipPath) -and ((Get-Item $zipPath).Length -gt 1024)) {
                $downloaded = $true
            }
        }
        if (-not $downloaded) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $DownloadUrl -OutFile $zipPath -UseBasicParsing
        }
    }

    # Ensure no old stronghold.exe is locking files before extracting
    Get-Process -Name "stronghold" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

    $runtimeDir = Join-Path $InstallDir "runtime"
    Write-Host "[2/4] Extracting compiled runtime to $runtimeDir ..." -ForegroundColor Gray
    if (Test-Path $InstallDir) {
        Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
    Expand-Archive -Path $zipPath -DestinationPath $runtimeDir -Force

    # Clear Mark-of-the-Web on all extracted files automatically
    Get-ChildItem -Path $runtimeDir -Recurse -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue

    $exePath = Join-Path $runtimeDir "stronghold.exe"
    if (-not (Test-Path $exePath)) {
        throw "stronghold.exe not found after extraction in $runtimeDir"
    }

    # Create lightweight stronghold.cmd launcher on PATH so every invocation has
    # a clean Smart App Control pre-check & 1-click Windows Security shortcut.
    $shimPath = Join-Path $InstallDir "stronghold.cmd"
    $shimContent = @'
@echo off
setlocal
set "SH_EXE=%~dp0runtime\stronghold.exe"
"%SH_EXE%" %*
set "SH_RC=%ERRORLEVEL%"
if "%SH_RC%"=="0" exit /b 0
for /f "tokens=3" %%A in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy" /v VerifiedAndReputablePolicyState 2^>nul ^| findstr /i VerifiedAndReputablePolicyState') do set "SAC_STATE=%%A"
if /i "%SAC_STATE%"=="0x1" goto :sac_help
if /i "%SAC_STATE%"=="0x2" goto :sac_help
exit /b %SH_RC%

:sac_help
echo.
echo ============================================================
echo   [!] Windows Smart App Control Notice (Private Release)
echo ============================================================
echo   Stronghold is a private compiled release pending commercial
echo   Windows code-signing, so Smart App Control paused launch.
echo   To allow it, open Windows Security -^> App ^& browser control
echo   -^> Smart App Control settings, then run: stronghold setup
echo ============================================================
set /p "OPEN_SEC=  Open Windows Security -> App & browser control now? [Y/n]: "
if /i "%OPEN_SEC%"=="" start "" "windowsdefender://appbrowser"
if /i "%OPEN_SEC%"=="y" start "" "windowsdefender://appbrowser"
if /i "%OPEN_SEC%"=="yes" start "" "windowsdefender://appbrowser"
exit /b %SH_RC%
'@
    Set-Content -Path $shimPath -Value $shimContent -Encoding ASCII

    if (-not $SkipPath) {
        Write-Host "[3/4] Ensuring $InstallDir is on User PATH..." -ForegroundColor Gray
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $normInstall = $InstallDir.TrimEnd("\").ToLowerInvariant()
        $entries = @()
        if ($userPath) {
            foreach ($part in $userPath.Split(";")) {
                $p = $part.Trim()
                if (-not $p) { continue }
                # Auto-repair any entry previously concatenated without ';'
                $idx = $p.ToLowerInvariant().IndexOf($normInstall)
                if ($idx -gt 0) {
                    $prefix = $p.Substring(0, $idx).TrimEnd(";")
                    if ($prefix) { $entries += $prefix }
                    continue
                }
                $entries += $p
            }
        }
        $already = @($entries | Where-Object { $_.TrimEnd("\").ToLowerInvariant() -eq $normInstall })
        if ($already.Count -eq 0) {
            $entries += $InstallDir
            $newUserPath = ($entries -join ";")
            [Environment]::SetEnvironmentVariable("Path", $newUserPath, "User")
        }
        $inCurPath = @($env:Path.Split(";") | Where-Object { $_.Trim().TrimEnd("\").ToLowerInvariant() -eq $normInstall })
        if ($inCurPath.Count -eq 0) {
            $env:Path = "$InstallDir;$env:Path"
        }

        # Broadcast WM_SETTINGCHANGE so Explorer & newly opened shells reload User PATH immediately
        try {
            if (-not ("StrongholdWin32Env" -as [type])) {
                Add-Type -Namespace "" -Name "StrongholdWin32Env" -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError=true, CharSet=System.Runtime.InteropServices.CharSet.Auto)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, uint Msg, System.UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out System.UIntPtr lpdwResult);
"@ -ErrorAction SilentlyContinue
            }
            $res = [System.UIntPtr]::Zero
            [void][StrongholdWin32Env]::SendMessageTimeout([System.IntPtr]0xffff, 0x001A, [System.UIntPtr]::Zero, "Environment", 2, 5000, [ref]$res)
        } catch {}

        # Also add an idempotent 1-line guard to PowerShell profiles so even new tabs inside an
        # already-open Windows Terminal (which caches stale PATH) resolve `stronghold` immediately.
        try {
            $marker = "# Stronghold CLI PATH"
            $profileLine = "`$shBin = `"`$env:LOCALAPPDATA\Stronghold\bin`"; if ((Test-Path `$shBin) -and -not ((`$env:Path -split ';') -contains `$shBin)) { `$env:Path = `"`$shBin;`$env:Path`" } $marker"
            $docsDir = [Environment]::GetFolderPath("MyDocuments")
            $profiles = @(
                $PROFILE,
                (Join-Path $docsDir "WindowsPowerShell\Microsoft.PowerShell_profile.ps1"),
                (Join-Path $docsDir "PowerShell\Microsoft.PowerShell_profile.ps1")
            ) | Where-Object { $_ } | Select-Object -Unique
            foreach ($pf in $profiles) {
                $pDir = Split-Path -Parent $pf
                if (-not (Test-Path $pDir)) { New-Item -ItemType Directory -Path $pDir -Force | Out-Null }
                $existing = if (Test-Path $pf) { Get-Content -Path $pf -Raw -ErrorAction SilentlyContinue } else { "" }
                if (-not $existing -or ($existing -notlike "*$marker*")) {
                    Add-Content -Path $pf -Value ("`r`n" + $profileLine) -Encoding UTF8
                }
            }
        } catch {}
    }

    try {
        $verOut = & $exePath --version 2>&1
        Write-Host "[4/4] Installed cleanly: $verOut" -ForegroundColor Green
    } catch {
        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Yellow
        Write-Host "  [!] Windows Smart App Control Notice (Private Release)" -ForegroundColor Yellow
        Write-Host "============================================================" -ForegroundColor Yellow
        Write-Host "  Stronghold is a private compiled release and is not yet" -ForegroundColor Yellow
        Write-Host "  code-signed with a commercial Windows certificate, so" -ForegroundColor Yellow
        Write-Host "  Windows 11 Smart App Control paused its first launch." -ForegroundColor Yellow
        Write-Host ""
        Write-Host "  To allow it, open Windows Security -> App & browser control" -ForegroundColor Yellow
        Write-Host "  -> Smart App Control settings, then open a new PowerShell" -ForegroundColor Yellow
        Write-Host "  window and run:  stronghold setup" -ForegroundColor White
        Write-Host "============================================================" -ForegroundColor Yellow
        $openSec = Read-Host "  Open Windows Security -> App & browser control now? [Y/n]"
        if (-not $openSec -or $openSec.Trim().ToLowerInvariant() -in @("y", "yes")) {
            Start-Process "windowsdefender://appbrowser" -ErrorAction SilentlyContinue
        }
        return
    }

    if (-not $SkipSetup) {
        Write-Host ""
        Write-Host "Tip: During setup you can choose your Execution Mode: safe / auto (Recommended) / fast / turbo" -ForegroundColor Cyan
        Write-Host "     Switch anytime inside Stronghold with /mode safe|auto|fast|turbo or Shift+Tab." -ForegroundColor Gray
        & $exePath setup
    } else {
        Write-Host ""
        Write-Host "Install complete! Quickstart:" -ForegroundColor Green
        Write-Host "  stronghold setup                 # pick provider, model & mode (safe/auto/fast/turbo)" -ForegroundColor White
        Write-Host "  stronghold --mode auto           # or switch live via /mode or Shift+Tab" -ForegroundColor White
    }
} finally {
    $ProgressPreference = $prevProgress
    Remove-Item -Path $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}
