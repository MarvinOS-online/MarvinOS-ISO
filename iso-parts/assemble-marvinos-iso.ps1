# Reassemble the MarvinOS ISO from the parts in this directory.
# Verifies each part and the finished ISO with MD5.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\assemble-marvinos-iso.ps1
#   powershell -ExecutionPolicy Bypass -File .\assemble-marvinos-iso.ps1 -OutPath C:\Temp\MarvinOS.iso

[CmdletBinding()]
param(
    [string]$OutPath = ""
)

$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Manifest = Join-Path $Here "MD5SUMS"

if (-not (Test-Path -LiteralPath $Manifest)) {
    throw "Missing $Manifest"
}

function Get-Md5([string]$Path) {
    return (Get-FileHash -Algorithm MD5 -LiteralPath $Path).Hash.ToLowerInvariant()
}

$isoName = $null
$isoMd5 = $null
$parts = @()

foreach ($line in Get-Content -LiteralPath $Manifest) {
    if ($line -match '^# source:\s+(\S+)') {
        $isoName = $Matches[1]
        continue
    }
    if ($line -match '^\s*#' -or $line -match '^\s*$') {
        continue
    }
    if ($line -match '^([0-9a-fA-F]{32})\s+(\S+)$') {
        $hash = $Matches[1].ToLowerInvariant()
        $name = $Matches[2]
        if ($isoName -and $name -eq $isoName) {
            $isoMd5 = $hash
        } else {
            $parts += [pscustomobject]@{ Name = $name; Hash = $hash }
        }
    }
}

if (-not $isoName -or -not $isoMd5 -or $parts.Count -eq 0) {
    throw "MD5SUMS is missing the ISO name, part hashes, or the ISO hash"
}

if (-not $OutPath) {
    $OutPath = Join-Path $Here $isoName
}

Write-Host "Checking $($parts.Count) parts..."
foreach ($part in $parts) {
    $path = Join-Path $Here $part.Name
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing part $($part.Name)"
    }
    $got = Get-Md5 $path
    if ($got -ne $part.Hash) {
        throw "MD5 mismatch for $($part.Name): expected $($part.Hash), got $got"
    }
    Write-Host "  OK  $($part.Name)"
}

Write-Host "Assembling $OutPath"
if (Test-Path -LiteralPath $OutPath) {
    Remove-Item -LiteralPath $OutPath -Force
}

$out = [System.IO.File]::Create($OutPath)
try {
    foreach ($part in $parts) {
        $path = Join-Path $Here $part.Name
        $in = [System.IO.File]::OpenRead($path)
        try {
            $in.CopyTo($out)
        } finally {
            $in.Dispose()
        }
    }
} finally {
    $out.Dispose()
}

$gotIso = Get-Md5 $OutPath
if ($gotIso -ne $isoMd5) {
    throw "Assembled ISO MD5 mismatch: expected $isoMd5, got $gotIso"
}

Write-Host "Assembled $OutPath"
Write-Host "MD5 $gotIso"
