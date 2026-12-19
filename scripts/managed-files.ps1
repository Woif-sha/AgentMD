function Get-ManagedBlock {
    param(
        [string]$Content,
        [string]$Source
    )

    $startMarker = '<!-- AGENTMD_START -->'
    $endMarker = '<!-- AGENTMD_END -->'
    $starts = @([regex]::Matches($Content, [regex]::Escape($startMarker)))
    $ends = @([regex]::Matches($Content, [regex]::Escape($endMarker)))
    if ($starts.Count -ne 1 -or $ends.Count -ne 1 -or $ends[0].Index -le $starts[0].Index) {
        throw "Expected one complete AgentMD managed block in: $Source"
    }

    $endIndex = $ends[0].Index + $endMarker.Length
    [pscustomobject]@{
        Block = $Content.Substring($starts[0].Index, $endIndex - $starts[0].Index)
        Start = $starts[0].Index
        Length = $endIndex - $starts[0].Index
    }
}

function Get-LinkTarget {
    param(
        [System.IO.FileSystemInfo]$Item,
        [string]$Link
    )

    $rawTarget = $Item.Target | Select-Object -First 1
    if ([System.IO.Path]::IsPathRooted($rawTarget)) {
        return [System.IO.Path]::GetFullPath($rawTarget)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Link) $rawTarget))
}

function Get-InstructionTemplate {
    param([string]$Path)

    $content = [IO.File]::ReadAllText($Path)
    $managed = Get-ManagedBlock -Content $content -Source $Path
    if ([string]::Equals($content.Trim(), $managed.Block)) { return $content }
    return $managed.Block
}

function Get-InstructionContent {
    param([string]$Path, [string]$Content, [string]$Template)

    $managed = Get-ManagedBlock -Content $Content -Source $Path
    $outside = $Content.Remove($managed.Start, $managed.Length)
    if ([string]::IsNullOrWhiteSpace($outside)) {
        return $Template
    }
    return $outside.Insert($managed.Start, $Template.Trim())
}

function Get-ManagedFiles {
    param([string]$RepositoryRoot, [string]$UserProfilePath)

    $entries = @(
        [pscustomobject]@{
            Kind = 'Instruction'
            Link = Join-Path $UserProfilePath '.codex\AGENTS.md'
            Target = Join-Path $RepositoryRoot 'global\AGENTS.md'
        },
        [pscustomobject]@{
            Kind = 'Instruction'
            Link = Join-Path $UserProfilePath '.workbuddy\rules\AGENTS.md'
            Target = Join-Path $RepositoryRoot 'global\AGENTS.md'
        },
        [pscustomobject]@{
            Kind = 'Instruction'
            Link = Join-Path $UserProfilePath '.claude\CLAUDE.md'
            Target = Join-Path $RepositoryRoot 'global\CLAUDE.md'
        }
    )

    $ruleFiles = Get-ChildItem -LiteralPath (Join-Path $RepositoryRoot 'global\rules') -Filter '*.md' -File
    foreach ($hostDirectory in @('.codex', '.claude')) {
        foreach ($ruleFile in $ruleFiles) {
            $entries += [pscustomobject]@{
                Kind = 'Rule'
                Link = Join-Path $UserProfilePath "$hostDirectory\rules\$($ruleFile.Name)"
                Target = $ruleFile.FullName
            }
        }
    }
    return $entries
}
