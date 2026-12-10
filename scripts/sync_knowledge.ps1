[CmdletBinding()]
param(
    [string]$LlmVlaRoot = "E:\workspace\src\LLM_VLA",
    [string]$RagPrivateRoot = "E:\workspace\src\RAG-private"
)

$ErrorActionPreference = "Stop"
$KnowledgeRoot = Join-Path (Split-Path -Parent $PSScriptRoot) "knowledge"

function Import-MarkdownRepository {
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [Parameter(Mandatory)][string]$Scope,
        [Parameter(Mandatory)][string]$RepositoryUrl
    )

    $sourcePath = (Resolve-Path -LiteralPath $SourceRoot).Path
    & git -C $sourcePath diff-index --quiet HEAD -- "*.md"
    if ($LASTEXITCODE -ne 0) {
        throw "Tracked Markdown changes must be committed before creating a source snapshot: $sourcePath"
    }
    $trackedMarkdown = @(& git -C $sourcePath -c core.quotePath=false ls-files -- "*.md")
    if ($LASTEXITCODE -ne 0 -or $trackedMarkdown.Count -eq 0) {
        throw "No Markdown source files found under $sourcePath"
    }

    $scopeRoot = Join-Path $KnowledgeRoot $Scope
    $upstreamRoot = Join-Path $scopeRoot "upstream"
    New-Item -ItemType Directory -Path $upstreamRoot -Force | Out-Null
    $resolvedKnowledgeRoot = [System.IO.Path]::GetFullPath($KnowledgeRoot).TrimEnd('\') + '\'
    $resolvedUpstreamRoot = [System.IO.Path]::GetFullPath($upstreamRoot)
    if (-not $resolvedUpstreamRoot.StartsWith($resolvedKnowledgeRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to import outside the local knowledge directory: $resolvedUpstreamRoot"
    }

    $copiedPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($relativePath in $trackedMarkdown) {
        $sourceFile = Join-Path $sourcePath $relativePath
        if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) {
            throw "Tracked Markdown source file is missing: $sourceFile"
        }
        $destination = Join-Path $upstreamRoot $relativePath
        $destinationParent = Split-Path -Parent $destination
        New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
        Copy-Item -LiteralPath $sourceFile -Destination $destination -Force
        $copiedPaths.Add([System.IO.Path]::GetFullPath($destination)) | Out-Null
    }

    foreach ($oldFile in Get-ChildItem -LiteralPath $upstreamRoot -File -Recurse -Filter "*.md") {
        if (-not $copiedPaths.Contains([System.IO.Path]::GetFullPath($oldFile.FullName))) {
            Remove-Item -LiteralPath $oldFile.FullName -Force
        }
    }

    $branch = (& git -C $sourcePath branch --show-current).Trim()
    $commit = (& git -C $sourcePath rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $commit) {
        throw "Unable to identify the Git revision for $sourcePath"
    }
    if (-not $branch) {
        $branch = "detached HEAD"
    }

    $snapshotRoot = Join-Path $scopeRoot "version_snapshots"
    New-Item -ItemType Directory -Path $snapshotRoot -Force | Out-Null
    $snapshot = @(
        "# $Scope source snapshot",
        "",
        "- Source: ``$RepositoryUrl``",
        "- Imported branch: ``$branch``",
        "- Imported commit: ``$commit``",
        "- Imported on: ``$(Get-Date -Format 'yyyy-MM-dd')`` (local time)",
        "- Local source checkout: ``$sourcePath``",
        "- Knowledge scope: ``$Scope``",
        "- Imported Markdown files: $($trackedMarkdown.Count)",
        "- Refresh with ``scripts/sync_knowledge.ps1`` after reviewing the source changes, then rebuild ``.rag/project.sqlite``."
    ) -join "`n"
    $snapshotPath = Join-Path $snapshotRoot "source_state.md"
    [System.IO.File]::WriteAllText($snapshotPath, "$snapshot`n", [System.Text.UTF8Encoding]::new($false))

    Write-Host "Imported $($trackedMarkdown.Count) Markdown files into '$Scope' from $branch@$commit"
}

Import-MarkdownRepository -SourceRoot $LlmVlaRoot -Scope "llm_vla" `
    -RepositoryUrl "https://github.com/Destiny916/LLM_VLA"
Import-MarkdownRepository -SourceRoot $RagPrivateRoot -Scope "rag_private" `
    -RepositoryUrl "https://github.com/Destiny916/RAG-private"
