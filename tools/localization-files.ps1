# Native localization accompanies either an enabled mod or the host-module graft.
# Only this mod's exact filenames are installed/removed; other translations stay.
$BG3AccessLanguages = @('English', 'Russian', 'German', 'Polish', 'French', 'Spanish', 'BrazilianPortuguese')

# BG3 looks in separate directories for Spain and Latin America. Stage the same
# Spanish text for both, including when building a pak from a clean checkout.
function Copy-BG3AccessSpanishVariant {
    param([string]$LocalizationRoot, [string]$FileName = 'bg3access.xml')
    $directory = Join-Path $LocalizationRoot 'LatinSpanish'
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    Copy-Item -LiteralPath (Join-Path $LocalizationRoot "Spanish\$FileName") -Destination (Join-Path $directory $FileName) -Force
}

function Copy-BG3AccessLocalization {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$ModuleRoot,
        [string]$FileName = 'BG3Access.xml')
    foreach ($language in $BG3AccessLanguages) {
        $sourceFile = Join-Path $Source "$language\bg3access.xml"
        if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) { throw "Missing localization: $sourceFile" }
        $directory = Join-Path $ModuleRoot "Localization\$language"
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
        $destination = Join-Path $directory $FileName
        Copy-Item -LiteralPath $sourceFile -Destination $destination -Force
        if ((Get-FileHash -LiteralPath $sourceFile).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
            throw "Localization copy verification failed: $destination"
        }
    }
    Copy-BG3AccessSpanishVariant -LocalizationRoot (Join-Path $ModuleRoot 'Localization') -FileName $FileName
}
function Remove-BG3AccessLocalization {
    param([Parameter(Mandatory)][string]$ModuleRoot)
    foreach ($language in ($BG3AccessLanguages + 'LatinSpanish')) {
        $file = Join-Path $ModuleRoot "Localization\$language\BG3Access.xml"
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
    }
}
function Get-BG3AccessLocalizationHashes {
    param([Parameter(Mandatory)][string]$Source)
    $hashes = @{}
    foreach ($language in $BG3AccessLanguages) {
        $hashes[$language] = (Get-FileHash -LiteralPath (Join-Path $Source "$language\bg3access.xml")).Hash
    }
    return $hashes
}
function Write-BG3AccessLocalizationStamp {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Directory)
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null
    $path = Join-Path $Directory 'localization-installed.json'
    [IO.File]::WriteAllText($path, ((Get-BG3AccessLocalizationHashes -Source $Source) | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}
function Test-BG3AccessLocalizationStamp {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Directory)
    $path = Join-Path $Directory 'localization-installed.json'
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    try { $installed = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } catch { return $false }
    $current = Get-BG3AccessLocalizationHashes -Source $Source
    foreach ($language in $BG3AccessLanguages) {
        if ($installed.$language -ne $current[$language]) { return $false }
    }
    return $true
}
