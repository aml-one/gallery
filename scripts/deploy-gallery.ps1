# Deploy the Gallery album API to Frankfurt (Docker on :4070 + Caddy).
# Server only — never builds or publishes the client.
#
# Usage (from the gallery repo root):
#   .\scripts\deploy-gallery.ps1
#   .\scripts\deploy-gallery.ps1 -SkipCaddy
#   .\scripts\deploy-gallery.ps1 -SkipTests

param(
    [string]$SshTarget = $(if ($env:GALLERY_SSH) { $env:GALLERY_SSH } else { 'ambrus@frankfurt.aml.one' }),
    [int]$SshPort = $(if ($env:GALLERY_SSH_PORT) { [int]$env:GALLERY_SSH_PORT } else { 717 }),
    [string]$RemoteDir = '/home/ambrus/apps/gallery',
    [switch]$SkipCaddy,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path $PSScriptRoot -Parent
Set-Location -LiteralPath $RepoRoot

function Get-OpenSshBin {
    param([Parameter(Mandatory)][ValidateSet('ssh', 'scp')][string]$Name)
    $system = Join-Path $env:WINDIR "System32/OpenSSH/$Name.exe"
    if (Test-Path -LiteralPath $system) { return $system }
    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if (-not $command) { throw "$Name not found on PATH." }
    return $command.Source
}

function Invoke-RemoteBashScript {
    param(
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][int]$Port,
        [Parameter(Mandatory)][string[]]$Lines
    )

    $scriptText = ($Lines -join "`n") + "`n"
    $stdinBytes = [System.Text.Encoding]::UTF8.GetBytes($scriptText)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-OpenSshBin -Name ssh)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.Arguments = "-p $Port -o StrictHostKeyChecking=accept-new $Target bash -s"

    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $stdin = $proc.StandardInput.BaseStream
        $stdin.Write($stdinBytes, 0, $stdinBytes.Length)
        $stdin.Flush()
        $proc.StandardInput.Close()

        $stdout = $proc.StandardOutput.ReadToEnd()
        $stderr = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()

        if ($stdout) { Write-Host $stdout }
        if ($stderr) { Write-Host $stderr -ForegroundColor Yellow }
        if ($proc.ExitCode -ne 0) {
            throw "Remote bash script failed (ssh exit $($proc.ExitCode))."
        }
    } finally {
        if (-not $proc.HasExited) { $proc.Kill() }
        $proc.Dispose()
    }
}

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

if (-not $SkipTests) {
    Write-Step 'Running album API tests'
    Push-Location (Join-Path $RepoRoot 'server')
    try {
        & npm test
        if ($LASTEXITCODE -ne 0) { throw 'Gallery server tests failed. Deploy aborted.' }
    } finally {
        Pop-Location
    }
}

$archive = Join-Path $RepoRoot 'deploy-gallery.tgz'
Write-Step "Packaging Gallery -> $archive"
if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force }

$tar = Get-Command tar -ErrorAction SilentlyContinue
if (-not $tar) { throw 'tar not found on PATH.' }

& tar -czf $archive `
    --exclude=node_modules `
    --exclude=app `
    --exclude=graphify-out `
    --exclude=data `
    --exclude=.env `
    --exclude=deploy-gallery.tgz `
    -C $RepoRoot `
    docker-compose.yml `
    Caddyfile.example `
    server `
    scripts
if ($LASTEXITCODE -ne 0) { throw "tar failed (exit $LASTEXITCODE)." }

Write-Step "Ensuring remote dir $RemoteDir"
Invoke-RemoteBashScript -Target $SshTarget -Port $SshPort -Lines @(
    'set -euo pipefail',
    "mkdir -p '$RemoteDir' /home/ambrus/www/aml/gallery.aml.one/downloads"
)

Write-Step "Uploading to ${SshTarget}:${RemoteDir}"
$remoteTgz = "$($RemoteDir.TrimEnd('/'))/deploy-gallery.tgz"
$scp = Get-OpenSshBin -Name scp
& $scp -P $SshPort -o StrictHostKeyChecking=accept-new $archive "${SshTarget}:${remoteTgz}"
if ($LASTEXITCODE -ne 0) { throw "scp failed (exit $LASTEXITCODE)." }

$caddyLine = if ($SkipCaddy) {
    'echo Skipping Caddy update'
} else {
    'bash scripts/frankfurt-caddy-gallery.sh'
}

Write-Step 'Extracting and rebuilding gallery container'
Invoke-RemoteBashScript -Target $SshTarget -Port $SshPort -Lines @(
    'set -euo pipefail',
    "cd '$RemoteDir'",
    'tar xzf deploy-gallery.tgz --overwrite',
    'sed -i "s/\r$//" scripts/deploy-remote.sh scripts/frankfurt-caddy-gallery.sh',
    'chmod +x scripts/deploy-remote.sh scripts/frankfurt-caddy-gallery.sh',
    $caddyLine,
    'bash scripts/deploy-remote.sh',
    'if [ -x /home/ambrus/apps/messageme/scripts/drop-missing-download-links.sh ]; then bash /home/ambrus/apps/messageme/scripts/drop-missing-download-links.sh; fi'
)

Write-Step 'Public smoke checks'
$health = Invoke-WebRequest -Uri 'https://gallery.aml.one/health' -UseBasicParsing
if ($health.StatusCode -ne 200) { throw "public /health HTTP $($health.StatusCode)" }
$body = $health.Content
if ($body -notmatch 'gallery') { throw "unexpected /health body: $body" }
Write-Host "  /health -> $($health.StatusCode) $body"

$create = Invoke-WebRequest -Uri 'https://gallery.aml.one/api/albums' -Method POST `
    -ContentType 'application/json' `
    -Body '{"title":"deploy-smoke","memberCount":1}' `
    -UseBasicParsing
if ($create.StatusCode -ne 201) { throw "public POST /api/albums HTTP $($create.StatusCode)" }
Write-Host "  POST /api/albums -> $($create.StatusCode)"

Write-Host 'Gallery album API is live on https://gallery.aml.one' -ForegroundColor Green
