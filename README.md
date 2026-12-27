# Stronghold CLI

Compiled native binary releases and 1-command installers for **Stronghold CLI** (no Python required).

## Quick Install (Windows PowerShell)

Open PowerShell and run:

```powershell
irm https://github.com/nandhak6197-a11y/stronghold-releases/releases/latest/download/install.ps1 | iex
```

The installer will:
1. Download the compiled native `stronghold-win-x64.zip` runtime
2. Install it to `%LOCALAPPDATA%\Stronghold\bin` and add `stronghold` to your User `PATH`
3. Launch `stronghold setup` so you can select your LLM provider, paste your API key, and verify connectivity

## Daily Usage

```powershell
stronghold start       # Launch interactive Stronghold CLI
stronghold setup       # Change provider, model, or API key
stronghold doctor      # Check installation, runtime, and credentials
stronghold --version   # Print installed version
```

> This repository hosts compiled distribution binaries and installer scripts only.
