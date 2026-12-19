[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$UserProfilePath = [Environment]::GetFolderPath('UserProfile')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'managed-files.ps1')

$authoritativeFile = Join-Path $RepositoryRoot 'global\AGENTS.md'
$template = Get-InstructionTemplate $authoritativeFile
$entries = Get-ManagedFiles $RepositoryRoot $UserProfilePath

function Assert-RepositoryLink {
    param(
        [string]$Link,
        [string]$Target
    )

    $linkPath = [System.IO.Path]::GetFullPath($Link)
    $targetPath = [System.IO.Path]::GetFullPath($Target)
    $item = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $item -or $item.LinkType -ne 'SymbolicLink') {
        throw "Expected a symbolic link: $linkPath"
    }
    $actualTarget = Get-LinkTarget -Item $item -Link $linkPath
    if ($actualTarget -ne $targetPath) {
        throw "Unexpected target for ${linkPath}: $actualTarget (expected $targetPath)"
    }
    Write-Host "Valid repository link: $linkPath -> $targetPath"
}

function Assert-InstalledFile {
    param(
        [string]$Kind,
        [string]$Link,
        [string]$Target,
        [string]$Template
    )

    $linkPath = [System.IO.Path]::GetFullPath($Link)
    $targetPath = [System.IO.Path]::GetFullPath($Target)
    $item = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $item -or $item.PSIsContainer) {
        throw "Expected an installed file or symbolic link: $linkPath"
    }

    if ($Kind -eq 'Instruction') {
        if ($item.LinkType) {
            throw "Expected an independent instruction file: $linkPath ($($item.LinkType))"
        }
        $content = [IO.File]::ReadAllText($linkPath)
        $expected = Get-InstructionContent -Path $linkPath -Content $content -Template $Template
        if (![string]::Equals($content, $expected)) {
            throw "Outdated AgentMD instruction: $linkPath"
        }
        Write-Host "Valid independent instruction: $linkPath"
        return
    }

    if ($item.LinkType -eq 'SymbolicLink') {
        $actualTarget = Get-LinkTarget -Item $item -Link $linkPath
        if ($actualTarget -ne $targetPath) {
            throw "Unexpected target for ${linkPath}: $actualTarget (expected $targetPath)"
        }
        Write-Host "Valid linked ${Kind}: $linkPath -> $targetPath"
        return
    }

    $installedContent = [System.IO.File]::ReadAllText($linkPath)
    $sourceContent = [System.IO.File]::ReadAllText($targetPath)
    if (![string]::Equals($installedContent, $sourceContent)) {
        throw "Outdated managed rule copy: $linkPath"
    }
    Write-Host "Valid managed rule copy: $linkPath"
}

Assert-RepositoryLink `
    -Link (Join-Path $RepositoryRoot 'CLAUDE.md') `
    -Target (Join-Path $RepositoryRoot 'AGENTS.md')
Assert-RepositoryLink `
    -Link (Join-Path $RepositoryRoot 'global\CLAUDE.md') `
    -Target $authoritativeFile

foreach ($entry in $entries) {
    Assert-InstalledFile `
        -Kind $entry.Kind `
        -Link $entry.Link `
        -Target $entry.Target `
        -Template $template
}

$markdownFiles = Get-ChildItem -LiteralPath $RepositoryRoot -Filter '*.md' -File -Recurse
$inlineLinkPattern = [regex]'!?(?:\[[^\]]*\])\((?:<(?<angle>[^>]+)>|(?<plain>[^\s\)]+))(?:\s+["''][^"'']*["''])?\)'
$referenceLinkPattern = [regex]'^\s{0,3}\[[^\]]+\]:\s*(?:<(?<angle>[^>]+)>|(?<plain>\S+))'

foreach ($markdownFile in $markdownFiles) {
    $inFence = $false
    $lineNumber = 0

    foreach ($line in Get-Content -LiteralPath $markdownFile.FullName) {
        $lineNumber++
        if ($line -match '^\s*(```|~~~)') {
            $inFence = -not $inFence
            continue
        }
        if ($inFence) {
            continue
        }

        $linkMatches = @($inlineLinkPattern.Matches($line))
        $referenceMatch = $referenceLinkPattern.Match($line)
        if ($referenceMatch.Success) {
            $linkMatches += $referenceMatch
        }

        foreach ($match in $linkMatches) {
            $destination = if ($match.Groups['angle'].Success) {
                $match.Groups['angle'].Value
            } else {
                $match.Groups['plain'].Value
            }

            if ($destination.StartsWith('#') -or $destination -match '^[a-z][a-z0-9+.-]*:') {
                continue
            }

            $pathPart = ($destination -split '[?#]', 2)[0]
            if ([string]::IsNullOrEmpty($pathPart)) {
                continue
            }

            $decodedPath = [Uri]::UnescapeDataString($pathPart)
            $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $markdownFile.DirectoryName $decodedPath))
            if (-not (Test-Path -LiteralPath $resolvedPath)) {
                $relativeSource = [System.IO.Path]::GetRelativePath($RepositoryRoot, $markdownFile.FullName)
                throw "Broken Markdown link in ${relativeSource}:${lineNumber}: $destination"
            }
        }
    }
}

Write-Host "Valid local Markdown links in $($markdownFiles.Count) files"
