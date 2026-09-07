# Regenerate app/lib/core/fun_facts_data.dart from repo stats.
# Run before client publish so Settings > Fun facts stays current.
#
#   .\scripts\update-fun-facts.ps1

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root

function Format-Count([long]$n) {
    return $n.ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Escape-DartString([string]$s) {
    if ($null -eq $s) { return '' }
    return ($s -replace '\\', '\\\\' -replace "'", "\\'")
}

function Get-GalleryVersion {
    $path = Join-Path $Root 'version'
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing version file: $path"
    }
    $raw = (Get-Content -LiteralPath $path -Raw).Trim()
    if ($raw -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid version in $path : '$raw' (expected major.minor.patch)"
    }
    return $raw
}

function Get-SourceLineCount {
    param(
        [Parameter(Mandatory)][string[]]$Paths,
        [string[]]$ExcludeNamePatterns = @()
    )
    $total = 0
    $files = 0
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        Get-ChildItem -LiteralPath $p -Recurse -File | ForEach-Object {
            foreach ($pat in $ExcludeNamePatterns) {
                if ($_.Name -like $pat) { return }
            }
            $files++
            $lines = Get-Content -LiteralPath $_.FullName -ErrorAction SilentlyContinue
            if ($lines) {
                $total += @($lines | Where-Object { $_.Trim().Length -gt 0 }).Count
            }
        }
    }
    return @{ Lines = $total; Files = $files }
}

function Get-FileCount {
    param([Parameter(Mandatory)][string]$Path, [string]$Filter = '*')
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    return @(Get-ChildItem -LiteralPath $Path -Filter $Filter -File -ErrorAction SilentlyContinue).Count
}

function Get-LargestDartFile {
    $best = $null
    Get-ChildItem -LiteralPath (Join-Path $Root 'app/lib') -Recurse -Filter '*.dart' -File |
        Where-Object { $_.Name -ne 'fun_facts_data.dart' } |
        ForEach-Object {
            $lines = @(Get-Content -LiteralPath $_.FullName -ErrorAction SilentlyContinue |
                Where-Object { $_.Trim().Length -gt 0 }).Count
            if (-not $best -or $lines -gt $best.Lines) {
                $best = @{ Name = $_.Name; Lines = $lines }
            }
        }
    if (-not $best) { return @{ Name = 'n/a'; Lines = 0 } }
    return $best
}

function Get-PubDependencyCount {
    $pubspec = Join-Path $Root 'app/pubspec.yaml'
    if (-not (Test-Path -LiteralPath $pubspec)) { return 0 }
    $inDeps = $false
    $count = 0
    foreach ($line in Get-Content -LiteralPath $pubspec) {
        if ($line -match '^dependencies:\s*$') { $inDeps = $true; continue }
        if ($inDeps -and $line -match '^dev_dependencies:\s*$') { break }
        if ($inDeps -and $line -match '^\s{2}[A-Za-z0-9_]+:') { $count++ }
    }
    return $count
}

function Get-ChangelogEntryCount {
    $dir = Join-Path $Root 'changelog'
    if (-not (Test-Path -LiteralPath $dir)) { return 0 }
    $n = 0
    Get-ChildItem -LiteralPath $dir -File -Filter 'gallery-changelog-v*' | ForEach-Object {
        foreach ($line in Get-Content -LiteralPath $_.FullName -Encoding UTF8) {
            if ($line -match '^\[(feature|improvement|bugfix)\]') { $n++ }
        }
    }
    return $n
}

function Get-Emoji([int]$codePoint) {
    return [System.Char]::ConvertFromUtf32($codePoint)
}

$appVersion = Get-GalleryVersion
$libRoot = Join-Path $Root 'app/lib'
$dart = Get-SourceLineCount -Paths @($libRoot) -ExcludeNamePatterns @('fun_facts_data.dart')
$dropRoot = Join-Path (Split-Path $Root -Parent) 'onedrop/app/lib'
$drop = Get-SourceLineCount -Paths @($dropRoot)
$widgets = Get-FileCount -Path (Join-Path $libRoot 'widgets') -Filter '*.dart'
$screens = Get-FileCount -Path (Join-Path $libRoot 'screens') -Filter '*.dart'
$deps = Get-PubDependencyCount
$biggest = Get-LargestDartFile
$notes = Get-ChangelogEntryCount
$generatedOn = (Get-Date).ToString('yyyy-MM-dd')

$eHeart = Get-Emoji 0x1F499
$eGreen = Get-Emoji 0x1F7E2
$ePuzzle = Get-Emoji 0x1F9E9
$ePhone = Get-Emoji 0x1F4F1
$eDrop = Get-Emoji 0x1F4A7
$eMobile = Get-Emoji 0x1F4F2
$eBox = Get-Emoji 0x1F4E6
$eLift = Get-Emoji 0x1F3CB
$eRocket = Get-Emoji 0x1F680
$eScroll = Get-Emoji 0x1F4DC

$facts = @(
    @{ emoji = $eHeart; label = 'Client lines of code'; value = (Format-Count $dart.Lines); quip = "$($dart.Files) Dart files in app/lib" }
    @{ emoji = $eGreen; label = 'Sibling OneDrop lines'; value = (Format-Count $drop.Lines); quip = "$($drop.Files) Dart files in the OneDrop app" }
    @{ emoji = $ePuzzle; label = 'Reusable widgets'; value = (Format-Count $widgets); quip = 'Little UI bricks stacked into Recents.' }
    @{ emoji = $ePhone; label = 'Screens'; value = (Format-Count $screens); quip = 'Each one is a doorway into the library.' }
    @{ emoji = $eDrop; label = 'OneDrop receive modes'; value = '3'; quip = 'Ask, Known, and Everyone.' }
    @{ emoji = $eMobile; label = 'Client platforms'; value = '2'; quip = 'Android and Ubuntu Touch.' }
    @{ emoji = $eBox; label = 'Package dependencies'; value = (Format-Count $deps); quip = 'Packages doing the heavy lifting.' }
    @{ emoji = $eLift; label = 'Heaviest Dart file'; value = "$($biggest.Lines.ToString('N0')) lines"; quip = "$($biggest.Name) carries the crown." }
    @{ emoji = $eRocket; label = 'App version'; value = "v$appVersion"; quip = 'From the repo version file.' }
    @{ emoji = $eScroll; label = 'Changelog notes'; value = (Format-Count $notes); quip = 'Features, polish, and fixes in the log.' }
)

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('// GENERATED by scripts/update-fun-facts.ps1 - do not edit by hand.')
[void]$sb.AppendLine('// Re-run before every client publish (see .cursor/rules/fun-facts.mdc).')
[void]$sb.AppendLine('')
[void]$sb.AppendLine("import 'fun_facts.dart';")
[void]$sb.AppendLine('')
[void]$sb.AppendLine(('const funFactsSnapshotVersion = ''{0}'';' -f $appVersion))
[void]$sb.AppendLine(('const funFactsGeneratedOn = ''{0}'';' -f $generatedOn))
[void]$sb.AppendLine('')
[void]$sb.AppendLine('const kFunFacts = <FunFact>[')

foreach ($fact in $facts) {
    $emoji = Escape-DartString $fact.emoji
    $label = Escape-DartString $fact.label
    $value = Escape-DartString $fact.value
    $quip = Escape-DartString $fact.quip
    [void]$sb.AppendLine("  FunFact(emoji: '$emoji', label: '$label', value: '$value', quip: '$quip'),")
}

[void]$sb.AppendLine('];')
[void]$sb.AppendLine('')

$outPath = Join-Path $Root 'app/lib/core/fun_facts_data.dart'
[System.IO.File]::WriteAllText($outPath, $sb.ToString(), [System.Text.UTF8Encoding]::new($false))

Write-Host "Updated $outPath ($($facts.Count) facts, v$appVersion, $generatedOn)" -ForegroundColor Green
