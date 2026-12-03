#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

function Assert-Prompt([string]$Prompt, [string[]]$Present, [string[]]$Absent) {
    foreach ($text in $Present) {
        if (-not $Prompt.Contains($text)) { throw "评审输入缺少：$text" }
    }
    foreach ($text in $Absent) {
        if ($Prompt.Contains($text)) { throw "评审输入不应包含：$text" }
    }
}

$root = Split-Path $PSScriptRoot -Parent
$build = [IO.Directory]::CreateDirectory((Join-Path $root 'build'))
$fixtureName = 'gtd-review-' + [guid]::NewGuid().ToString('N')
$fixture = $build.CreateSubdirectory($fixtureName)
$pwsh = (Get-Process -Id $PID).Path
$oldPi = $env:GTD_PI_COMMAND
Push-Location -LiteralPath $fixture.FullName
try {
    New-Item -ItemType Directory -Path tool, lib, test, docs/contracts, docs/references | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'tool/review_docs.ps1') -Destination tool
    @'
$ProgressPreference = 'SilentlyContinue'
$inputPath = $args[-1].Substring(1)
Copy-Item -LiteralPath $inputPath -Destination 'prompt.txt'
Write-Output '# 文档评审'
Write-Output '未发现可证实的问题。'
exit 0
'@ | Set-Content -LiteralPath fake-pi.ps1
    $env:GTD_PI_COMMAND = Join-Path $fixture.FullName 'fake-pi.ps1'

    git init --quiet
    git config core.hooksPath .fixture-hooks
    git config user.name 'Review Test'
    git config user.email 'review@example.invalid'
    git config commit.gpgsign false
    Set-Content -LiteralPath AGENTS.md -Value 'ROOT_RULES'
    Set-Content -LiteralPath docs/AGENTS.md -Value 'DOC_RULES'
    Set-Content -LiteralPath docs/guide.md -Value @(
        '# Guide', '[Contract](contracts/routine.md)', 'Old wording', '',
        'Context 1', 'Context 2', 'Context 3', 'Context 4', 'FULL_DOCUMENT_TAIL'
    )
    Set-Content -LiteralPath docs/contracts/routine.md -Value '# ROUTINE_CONTRACT

Related code: `lib/routine_store.dart`.'
    Set-Content -LiteralPath docs/routine-store.md -Value '# TOPIC_MATCHED_CONTRACT'
    Set-Content -LiteralPath docs/references/research.md -Value 'RESEARCH_MUST_BE_EXCLUDED `lib/routine_store.dart`'
    Set-Content -LiteralPath lib/routine_store.dart -Value 'const retention = 5; // IMPLEMENTATION'
    Set-Content -LiteralPath test/routine_store_test.dart -Value 'import "../lib/routine_store.dart"; // BEHAVIOR_TEST'
    git add -- AGENTS.md docs lib test
    git commit --quiet -m 'baseline'

    (Get-Content -LiteralPath docs/guide.md -Raw).Replace('Old wording', 'New wording') |
        Set-Content -LiteralPath docs/guide.md -NoNewline
    git add -- docs/guide.md
    git commit --quiet -m 'docs only'
    Set-Content -LiteralPath docs/guide.md -Value 'UNCOMMITTED_DOCUMENT'
    & $pwsh -NoProfile -File tool/review_docs.ps1 -Commit HEAD -Model test/model | Out-Null
    $prompt = Get-Content -LiteralPath prompt.txt -Raw
    Assert-Prompt $prompt @('ROOT_RULES', 'DOC_RULES', 'New wording', 'FULL_DOCUMENT_TAIL',
        'ROUTINE_CONTRACT', 'IMPLEMENTATION', 'BEHAVIOR_TEST') @('UNCOMMITTED_DOCUMENT', 'RESEARCH_MUST_BE_EXCLUDED')
    if (($prompt -split 'FULL_DOCUMENT_TAIL').Count -ne 2) { throw '应通过全文提供 diff 之外的末尾段落。' }

    git restore -- docs/guide.md
    Set-Content -LiteralPath lib/routine_store.dart -Value 'const retention = 10; // COMMITTED_CHANGE'
    git add -- lib/routine_store.dart
    git commit --quiet -m 'code only'
    Set-Content -LiteralPath lib/routine_store.dart -Value 'const retention = 20; // WORKTREE_CHANGE'
    & $pwsh -NoProfile -File tool/review_docs.ps1 -Commit HEAD -Model test/model | Out-Null
    Assert-Prompt (Get-Content -LiteralPath prompt.txt -Raw) @('COMMITTED_CHANGE',
        'ROUTINE_CONTRACT', 'TOPIC_MATCHED_CONTRACT', 'BEHAVIOR_TEST') @('WORKTREE_CHANGE', 'RESEARCH_MUST_BE_EXCLUDED')
    & $pwsh -NoProfile -File tool/review_docs.ps1 -Model test/model | Out-Null
    Assert-Prompt (Get-Content -LiteralPath prompt.txt -Raw) @('WORKTREE_CHANGE', 'ROUTINE_CONTRACT') @('RESEARCH_MUST_BE_EXCLUDED')

    git restore -- lib/routine_store.dart
    Add-Content -LiteralPath docs/references/research.md -Value 'Outside scope'
    $before = @(Get-ChildItem docs/pi-reviews -Filter '*.log').Count
    & $pwsh -NoProfile -File tool/review_docs.ps1 -Model test/model | Out-Null
    if ($before -ne 3 -or @(Get-ChildItem docs/pi-reviews -Filter '*.log').Count -ne $before) {
        throw '三次有效评审应生成记录，参考资料单独改动应跳过。'
    }
    Write-Output 'Pi 评审证据测试通过。'
}
finally {
    Pop-Location
    $env:GTD_PI_COMMAND = $oldPi
    $resolved = (Resolve-Path -LiteralPath $fixture.FullName).Path
    if ($resolved -eq (Join-Path $build.FullName $fixtureName)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
