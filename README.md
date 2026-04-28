# Project N.O.M.A.D. — Windows Installer

One-line PowerShell installer for [Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) on Windows.

## Quick Install

Open **PowerShell as Administrator** and run:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force; irm 'https://raw.githubusercontent.com/Stupidgoat2772/nomad-installer/main/Install-Nomad.ps1' | iex
```

## What It Does

1. Installs Docker Desktop silently (if not already installed)
2. Waits for Docker Engine to start
3. Downloads the official N.O.M.A.D. Docker Compose stack
4. Generates secure credentials
5. Downloads a welcome/getting-started guide
6. Pulls all container images and starts the stack
7. Opens the welcome guide in your browser
8. Creates a desktop shortcut to the Command Center

## Requirements

- Windows 10/11 (64-bit)
- Administrator access
- Internet connection (first run only)
- ~10 GB free disk space

## After Install

- **Command Center:** http://localhost:8080
- **Container Logs:** http://localhost:9999
- **Start:** `C:\project-nomad\start_nomad.bat`
- **Stop:** `C:\project-nomad\stop_nomad.bat`
- **Install path:** `C:\project-nomad\`

## License

Installer scripts: MIT. Project N.O.M.A.D. itself is licensed under Apache 2.0.
