<#
.SYNOPSIS
    Full Gallery client release: bump, Android + Ubuntu Touch, publish to Frankfurt.
#>
[CmdletBinding()]
param(
    [switch]$SkipVersionBump,
    [switch]$SkipPublish,
    [switch]$SkipAndroid,
    [switch]$SkipUbuntuTouch,
    [switch]$SkipGraphify
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path $PSScriptRoot -Parent
Set-Location $RepoRoot
. (Join-Path $PSScriptRoot 'version-lib.ps1')
. (Join-Path $PSScriptRoot 'publish-lib.ps1')

function Invoke-Step([string]$Name, [scriptblock]$Body) {
    Write-Host ""
    Write-Host "======== $Name ========" -ForegroundColor Magenta
    & $Body
}

if (-not $SkipVersionBump) {
    Invoke-Step 'Bump version' {
        $next = Invoke-ProjectVersionBump -Force
        Write-Host "version -> $next"
    }
}

$semver = Get-ProjectVersion
$label = Get-BuildLabel
Write-Host "Gallery release $label"

Invoke-Step 'Fun facts' {
    & (Join-Path $PSScriptRoot 'update-fun-facts.ps1')
}

if (-not $SkipAndroid) {
    Invoke-Step 'Android APK' {
        & (Join-Path $PSScriptRoot 'build-android.ps1') -Arm64Only
        if ($LASTEXITCODE -ne 0) { throw 'Android build failed' }
    }
}

if (-not $SkipUbuntuTouch) {
    Invoke-Step 'Ubuntu Touch via Nova Lima' {
        & (Join-Path $PSScriptRoot 'build-gallery-ubuntu-touch-via-nova.ps1')
        if ($LASTEXITCODE -ne 0) { throw 'Ubuntu Touch build failed' }
    }
}

if (-not $SkipPublish) {
    $pairs = @(
        @{ Skip = $SkipAndroid; Platform = 'galleryAndroid' }
        @{ Skip = $SkipUbuntuTouch; Platform = 'galleryUbuntuTouch' }
    )
    foreach ($pair in $pairs) {
        if ($pair.Skip) { continue }
        Invoke-Step "Publish $($pair.Platform)" {
            & (Join-Path $PSScriptRoot 'publish-gallery.ps1') -Latest -Platform $pair.Platform
        }
    }
}

if (-not $SkipGraphify) {
    Invoke-Step 'graphify update' {
        Set-Location $RepoRoot
        graphify update .
        if ($LASTEXITCODE -ne 0) { throw 'graphify update failed' }
    }
}

Write-Host ""
Write-Host "Gallery $label ready." -ForegroundColor Green
