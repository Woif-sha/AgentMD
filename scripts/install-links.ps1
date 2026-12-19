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

$operations = @()
foreach ($entry in $entries) {
    $target = [System.IO.Path]::GetFullPath($entry.Target)
    $link = [System.IO.Path]::GetFullPath($entry.Link)

    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
        throw "Managed source does not exist: $target"
    }

    $item = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
    if ($item.PSIsContainer) {
        throw "Expected a file or symbolic link: $link"
    }
    if ($item.LinkType -eq 'SymbolicLink') {
        $existingTarget = Get-LinkTarget -Item $item -Link $link
        if ($existingTarget -ne $target) {
            throw "Refusing to replace an unexpected symbolic link: $link -> $existingTarget"
        }
    }

    if ($entry.Kind -eq 'Instruction') {
        $updated = $template
        if ($null -ne $item -and $item.LinkType -ne 'SymbolicLink') {
            $content = [IO.File]::ReadAllText($link)
            $updated = Get-InstructionContent -Path $link -Content $content -Template $template
            if (!$item.LinkType -and [string]::Equals($content, $updated)) {
                Write-Host "Instruction is current: $link"
                continue
            }
        }
        $operations += [pscustomobject]@{ Action = 'WriteInstruction'; Link = $link; Content = $updated }
        continue
    }

    if ($null -eq $item -or $item.LinkType -eq 'SymbolicLink') {
        $action = if ($null -eq $item) { 'CreateLink' } else { 'UnchangedLink' }
        $operations += [pscustomobject]@{ Action = $action; Link = $link; Target = $target }
        continue
    }

    $sourceContent = [System.IO.File]::ReadAllText($target)
    $installedContent = [System.IO.File]::ReadAllText($link)
    $action = if ([string]::Equals($installedContent, $sourceContent)) { 'UnchangedCopy' } else { 'UpdateRuleCopy' }
    $operations += [pscustomobject]@{ Action = $action; Link = $link; Target = $target }
}

foreach ($operation in $operations) {
    switch ($operation.Action) {
        'CreateLink' {
            $parent = Split-Path -Parent $operation.Link
            if (-not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent | Out-Null
            }
            New-Item -ItemType SymbolicLink -Path $operation.Link -Target $operation.Target | Out-Null
            Write-Host "Linked: $($operation.Link) -> $($operation.Target)"
        }
        'WriteInstruction' {
            # Replace the directory entry so writes never follow a legacy link.
            $parent = Split-Path -Parent $operation.Link
            [IO.Directory]::CreateDirectory($parent) | Out-Null
            $temp = Join-Path $parent ([IO.Path]::GetRandomFileName())
            try {
                [IO.File]::WriteAllText($temp, $operation.Content)
                [IO.File]::Move($temp, $operation.Link, $true)
            }
            finally {
                [IO.File]::Delete($temp)
            }
            Write-Host "Installed independent instruction: $($operation.Link)"
        }
        'UpdateRuleCopy' {
            Copy-Item -LiteralPath $operation.Target -Destination $operation.Link -Force
            Write-Host "Updated managed rule copy: $($operation.Link)"
        }
        'UnchangedLink' {
            Write-Host "Already linked: $($operation.Link) -> $($operation.Target)"
        }
        'UnchangedCopy' {
            Write-Host "Managed copy is current: $($operation.Link)"
        }
    }
}
