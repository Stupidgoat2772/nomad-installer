#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Project N.O.M.A.D. — One-line Windows installer.
.DESCRIPTION
    Installs Docker Desktop (if missing), configures the N.O.M.A.D. stack,
    pulls images, and starts all containers. Designed for standard Windows 10/11 PCs.
.NOTES
    Run as Administrator. One-liner:
    Set-ExecutionPolicy Bypass -Scope Process -Force; iwr -useb 'https://YOUR_HOST/Install-Nomad.ps1' | iex
#>

$ErrorActionPreference = 'Stop'
$NomadDir = 'C:\project-nomad'
$ComposeFile = "$NomadDir\compose.yml"
$EnvFile = "$NomadDir\.env"

# --- Helpers -----------------------------------------------------------

function Write-Step($n, $total, $msg) {
    Write-Host "`n[$n/$total] $msg" -ForegroundColor Cyan
}

function New-RandomPassword([int]$Length = 32) {
    $bytes = [byte[]]::new($Length)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    return ([Convert]::ToBase64String($bytes) -replace '[^A-Za-z0-9]','').Substring(0, $Length)
}

function Test-DockerRunning {
    try {
        $null = & docker info 2>&1
        return $LASTEXITCODE -eq 0
    } catch { return $false }
}

function Wait-ForDocker([int]$TimeoutSeconds = 300) {
    Write-Host "  Waiting for Docker Engine to start..." -NoNewline
    $elapsed = 0
    while ($elapsed -lt $TimeoutSeconds) {
        if (Test-DockerRunning) {
            Write-Host " Ready." -ForegroundColor Green
            return $true
        }
        Start-Sleep -Seconds 5
        $elapsed += 5
        Write-Host "." -NoNewline
    }
    Write-Host ""
    return $false
}

# --- Pre-flight --------------------------------------------------------

$totalSteps = 8
Write-Host ""
Write-Host "===================================================================" -ForegroundColor Green
Write-Host "  Project N.O.M.A.D. — Windows Installer" -ForegroundColor Green
Write-Host "===================================================================" -ForegroundColor Green

# --- Step 1: Docker Desktop -------------------------------------------

Write-Step 1 $totalSteps "Checking Docker Desktop..."

$dockerInstalled = Get-Command docker -ErrorAction SilentlyContinue

if (-not $dockerInstalled) {
    Write-Host "  Docker Desktop not found. Installing..." -ForegroundColor Yellow

    $installerUrl = 'https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe'
    $installerPath = "$env:TEMP\DockerDesktopInstaller.exe"

    Write-Host "  Downloading Docker Desktop..."
    Invoke-WebRequest -Uri $installerUrl -OutFile $installerPath -UseBasicParsing

    Write-Host "  Running Docker Desktop installer (silent)..."
    Start-Process -FilePath $installerPath -ArgumentList 'install','--quiet','--accept-license' -Wait -NoNewWindow

    Remove-Item $installerPath -Force -ErrorAction SilentlyContinue

    # Refresh PATH so docker command is found
    $env:Path = [System.Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [System.Environment]::GetEnvironmentVariable('Path', 'User')

    # Start Docker Desktop
    $dockerExe = "${env:ProgramFiles}\Docker\Docker\Docker Desktop.exe"
    if (Test-Path $dockerExe) {
        Write-Host "  Launching Docker Desktop..."
        Start-Process $dockerExe
    }

    if (-not (Wait-ForDocker)) {
        Write-Host "`n  ERROR: Docker did not start within 5 minutes." -ForegroundColor Red
        Write-Host "  Please start Docker Desktop manually, then re-run this script." -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "  Docker Desktop found."
    if (-not (Test-DockerRunning)) {
        Write-Host "  Docker not running. Attempting to start..." -ForegroundColor Yellow
        $dockerExe = "${env:ProgramFiles}\Docker\Docker\Docker Desktop.exe"
        if (Test-Path $dockerExe) { Start-Process $dockerExe }
        if (-not (Wait-ForDocker)) {
            Write-Host "`n  ERROR: Docker did not start." -ForegroundColor Red
            exit 1
        }
    } else {
        Write-Host "  Docker is running." -ForegroundColor Green
    }
}

# --- Step 2: Docker Compose check -------------------------------------

Write-Step 2 $totalSteps "Verifying Docker Compose..."
& docker compose version 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "  ERROR: Docker Compose v2 not available. Update Docker Desktop." -ForegroundColor Red
    exit 1
}
Write-Host "  Docker Compose v2 available." -ForegroundColor Green

# --- Step 3: Create install directory ----------------------------------

Write-Step 3 $totalSteps "Creating install directory..."
New-Item -ItemType Directory -Path "$NomadDir\storage\logs" -Force | Out-Null
New-Item -ItemType File -Path "$NomadDir\storage\logs\admin.log" -Force | Out-Null
Write-Host "  $NomadDir created."

# --- Step 4: Download compose file ------------------------------------

Write-Step 4 $totalSteps "Downloading compose file..."

$composeUrl = 'https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/refs/heads/main/install/management_compose.yaml'
$composeContent = (Invoke-WebRequest -Uri $composeUrl -UseBasicParsing).Content
Set-Content -Path $ComposeFile -Value $composeContent -Encoding UTF8
Write-Host "  compose.yml downloaded."

# --- Step 5: Generate credentials & .env -------------------------------

Write-Step 5 $totalSteps "Generating credentials..."

$appKey = New-RandomPassword
$dbRootPassword = New-RandomPassword
$dbPassword = New-RandomPassword

# Get local IP for URL
$localIP = (Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.InterfaceAlias -notmatch 'Loopback' -and $_.PrefixOrigin -ne 'WellKnown' } |
    Select-Object -First 1).IPAddress
if (-not $localIP) { $localIP = 'localhost' }

# Patch the compose file inline (upstream uses placeholder values)
$compose = Get-Content $ComposeFile -Raw
$compose = $compose -replace 'APP_KEY=replaceme', "APP_KEY=$appKey"
$compose = $compose -replace 'URL=replaceme', "URL=http://${localIP}:8080"
$compose = $compose -replace 'DB_PASSWORD=replaceme', "DB_PASSWORD=$dbPassword"
$compose = $compose -replace 'MYSQL_ROOT_PASSWORD=replaceme', "MYSQL_ROOT_PASSWORD=$dbRootPassword"
$compose = $compose -replace 'MYSQL_PASSWORD=replaceme', "MYSQL_PASSWORD=$dbPassword"
Set-Content -Path $ComposeFile -Value $compose -Encoding UTF8

Write-Host "  Credentials generated and injected."

# --- Step 6: Download helper scripts ----------------------------------

Write-Step 6 $totalSteps "Downloading helper scripts..."

$scripts = @{
    'start_nomad.sh'  = 'https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/refs/heads/main/install/start_nomad.sh'
    'stop_nomad.sh'   = 'https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/refs/heads/main/install/stop_nomad.sh'
    'update_nomad.sh' = 'https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/refs/heads/main/install/update_nomad.sh'
}

foreach ($name in $scripts.Keys) {
    $dest = "$NomadDir\$name"
    Invoke-WebRequest -Uri $scripts[$name] -OutFile $dest -UseBasicParsing
    Write-Host "  $name downloaded."
}

# Also create Windows .bat wrappers
@"
@echo off
docker compose -p project-nomad -f "$ComposeFile" up -d
echo Project N.O.M.A.D. started. Open http://localhost:8080
pause
"@ | Set-Content "$NomadDir\start_nomad.bat" -Encoding ASCII

@"
@echo off
docker compose -p project-nomad -f "$ComposeFile" down
echo Project N.O.M.A.D. stopped.
pause
"@ | Set-Content "$NomadDir\stop_nomad.bat" -Encoding ASCII

Write-Host "  Windows shortcuts created."

# --- Step 7: Download welcome guide ------------------------------------

Write-Step 7 $totalSteps "Downloading welcome guide..."

$welcomeUrl = 'https://raw.githubusercontent.com/Stupidgoat2772/nomad-installer/main/Welcome.html'
$welcomePath = "$NomadDir\Welcome.html"
Invoke-WebRequest -Uri $welcomeUrl -OutFile $welcomePath -UseBasicParsing
Write-Host "  Welcome guide saved to $welcomePath"

# --- Step 8: Start containers -----------------------------------------

Write-Step 8 $totalSteps "Starting Project N.O.M.A.D. containers..."
Write-Host "  This may take several minutes on first run (pulling images)..." -ForegroundColor Yellow

# Remove stale MySQL data if present (credential mismatch prevention)
if (Test-Path "$NomadDir\mysql") {
    Remove-Item "$NomadDir\mysql" -Recurse -Force
}

& docker compose -p project-nomad -f $ComposeFile up -d
if ($LASTEXITCODE -ne 0) {
    Write-Host "`n  ERROR: Failed to start containers." -ForegroundColor Red
    Write-Host "  Check Docker Desktop is running and try again." -ForegroundColor Red
    exit 1
}

# --- Create Desktop shortcut -------------------------------------------

$WshShell = New-Object -ComObject WScript.Shell
$shortcut = $WshShell.CreateShortcut("$([Environment]::GetFolderPath('Desktop'))\Project N.O.M.A.D..url")
$shortcut.TargetPath = 'http://localhost:8080'
$shortcut.Save()

# --- Done --------------------------------------------------------------

Write-Host ""
Write-Host "===================================================================" -ForegroundColor Green
Write-Host "  Project N.O.M.A.D. installed successfully!" -ForegroundColor Green
Write-Host "===================================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  Opening welcome guide..." -ForegroundColor Cyan
Start-Process $welcomePath
Write-Host ""
Write-Host "  Command Center:  http://localhost:8080"
Write-Host "  Also available:  http://${localIP}:8080"
Write-Host "  Container Logs:  http://localhost:9999"
Write-Host ""
Write-Host "  Install path:    $NomadDir"
Write-Host "  Start:           $NomadDir\start_nomad.bat"
Write-Host "  Stop:            $NomadDir\stop_nomad.bat"
Write-Host ""
Write-Host "===================================================================" -ForegroundColor Green
