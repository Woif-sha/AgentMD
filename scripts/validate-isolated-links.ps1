[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'

function Remove-ValidationProfile {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $profile = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $profile) {
        return
    }
    if (-not $profile.PSIsContainer -or $profile.LinkType -eq 'SymbolicLink') {
        throw "Refusing to clean an unexpected validation path: $Path"
    }

    # Delete files through the file API so a broken or external symlink is
    # removed as a link object rather than followed to its target.
    $items = @(Get-ChildItem -LiteralPath $Path -Recurse -Force)
    foreach ($item in ($items | Where-Object { -not $_.PSIsContainer } | Sort-Object { $_.FullName.Length } -Descending)) {
        [System.IO.File]::Delete($item.FullName)
    }

    foreach ($directory in ($items | Where-Object { $_.PSIsContainer } | Sort-Object { $_.FullName.Length } -Descending)) {
        [System.IO.Directory]::Delete($directory.FullName, $false)
    }
    [System.IO.Directory]::Delete($Path, $false)
}

$validationRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agentmd-validation-' + [guid]::NewGuid().ToString('N'))
$validationRepository = Join-Path $validationRoot 'repository'
$validationProfile = Join-Path $validationRoot 'profile'

New-Item -ItemType Directory -Path $validationRoot | Out-Null

try {
    New-Item -ItemType Directory -Path (Join-Path $validationRepository 'global\rules') -Force | Out-Null
    New-Item -ItemType Directory -Path $validationProfile -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'AGENTS.md') -Destination (Join-Path $validationRepository 'AGENTS.md')
    Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'global\AGENTS.md') -Destination (Join-Path $validationRepository 'global\AGENTS.md')
    Get-ChildItem -LiteralPath (Join-Path $RepositoryRoot 'global\rules') -Filter '*.md' -File |
        Copy-Item -Destination (Join-Path $validationRepository 'global\rules')
    New-Item -ItemType SymbolicLink -Path (Join-Path $validationRepository 'CLAUDE.md') -Target 'AGENTS.md' | Out-Null
    New-Item -ItemType SymbolicLink -Path (Join-Path $validationRepository 'global\CLAUDE.md') -Target 'AGENTS.md' | Out-Null

    $paths = @{ RepositoryRoot = $validationRepository; UserProfilePath = $validationProfile }
    $install = Join-Path $PSScriptRoot 'install-links.ps1'
    $validate = Join-Path $PSScriptRoot 'validate-links.ps1'
    $source = Join-Path $validationRepository 'global\AGENTS.md'
    $codex = Join-Path $validationProfile '.codex\AGENTS.md'
    $buddy = Join-Path $validationProfile '.workbuddy\rules\AGENTS.md'
    $claude = Join-Path $validationProfile '.claude\CLAUDE.md'
    $original = [IO.File]::ReadAllText($source).Replace('<!-- AGENTMD_END -->', "Case test`n<!-- AGENTMD_END -->")
    [IO.File]::WriteAllText($source, $original)

    function Assert-Instruction([string]$Path, [string]$Expected) {
        if ((Get-Item -LiteralPath $Path).LinkType -or ![string]::Equals([IO.File]::ReadAllText($Path), $Expected)) {
            throw "Expected an independent file with the exact instruction content: $Path"
        }
    }

    function Assert-ValidationFailure([string]$Message) {
        try {
            & $validate @paths 6>$null
        }
        catch {
            if (!$_.Exception.Message.Contains($Message)) { throw }
            return
        }
        throw "Validation did not report: $Message"
    }

    & $install @paths
    foreach ($path in $codex, $buddy, $claude) { Assert-Instruction $path $original }

    # Recreate the legacy layout, including a shared tool block.
    $suffix = "`r`n<!-- fastsh:start -->`r`nCodex`r`n<!-- fastsh:end -->"
    [IO.File]::AppendAllText($codex, $suffix)
    Assert-Instruction $buddy $original
    Assert-Instruction $source $original
    [IO.File]::Delete($claude)
    New-Item -ItemType SymbolicLink -Path $claude -Target (Join-Path $validationRepository 'global\CLAUDE.md') | Out-Null
    Assert-ValidationFailure 'SymbolicLink'
    [IO.File]::Delete($buddy)
    New-Item -ItemType HardLink -Path $buddy -Target $codex | Out-Null
    Assert-ValidationFailure 'HardLink'
    & $install @paths
    Assert-Instruction $codex ($original + $suffix)
    Assert-Instruction $buddy ($original + $suffix)
    Assert-Instruction $claude $original

    $prefix = "WorkBuddy only`n"
    [IO.File]::WriteAllText($buddy, $prefix + $original)
    Assert-Instruction $codex ($original + $suffix)
    Assert-Instruction $source $original
    $updated = $original.Replace('Case test', 'CASE TEST')
    [IO.File]::WriteAllText($source, $updated)
    Assert-ValidationFailure 'Outdated AgentMD instruction'
    foreach ($pass in 1, 2) {
        & $install @paths
        Assert-Instruction $codex ($updated + $suffix)
        Assert-Instruction $buddy ($prefix + $updated)
        Assert-Instruction $claude $updated
        Assert-Instruction $source $updated
    }
    & $validate @paths
}
finally {
    Remove-ValidationProfile -Path $validationRoot
}
