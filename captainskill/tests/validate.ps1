[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$skillRoot = Join-Path $repoRoot 'skills\caption'
$skillFile = Join-Path $skillRoot 'SKILL.md'
$configFile = Join-Path $skillRoot 'config.example.json'

if (-not (Test-Path -LiteralPath $skillFile)) { throw 'Missing skills/caption/SKILL.md' }
if (-not (Test-Path -LiteralPath $configFile)) { throw 'Missing config.example.json' }

$skillText = Get-Content -LiteralPath $skillFile -Raw
if ($skillText -notmatch '(?m)^name:\s*caption\s*$') { throw 'Skill frontmatter name must be caption.' }
if ($skillText -notmatch '(?m)^description:\s*.+

$config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
if ([int]$config.supervision.poll_seconds -lt 15) { throw 'poll_seconds must be at least 15.' }
if ([int]$config.supervision.stall_after_minutes -lt 2) { throw 'stall_after_minutes must be at least 2.' }
if ([int]$config.supervision.max_parallel_workers -lt 1) { throw 'max_parallel_workers must be positive.' }
if ([string]$config.workers.agent_kind -ne 'pi') { throw 'The default worker kind must be pi.' }
if ($null -eq $config.workers.local_commit_on_completion) { throw 'local_commit_on_completion must be configured explicitly.' }
if ([string]$config.notifications.attention_sound -ne 'request' -or [string]$config.notifications.completion_sound -ne 'done') { throw 'Notification sounds must use Herdr request/done values.' }

$helperFile = Join-Path $skillRoot 'scripts\caption.ps1'
$supervisorFile = Join-Path $skillRoot 'scripts\caption-supervisor.ps1'
$helperText = Get-Content -LiteralPath $helperFile -Raw
$supervisorText = Get-Content -LiteralPath $supervisorFile -Raw
foreach ($required in @('function Spawn-Worker','function Start-Monitor','function Get-WorkerStatus','function Send-KeysToWorker','function Reply-ToBlockedPrompt','max_parallel_workers','recovery_attempts')) {
    if (-not $helperText.Contains($required)) { throw "Missing helper capability: $required" }
}
foreach ($required in @('function Publish-Event','checkpoint','stalled','blocked','agent','notification')) {
    if (-not $supervisorText.Contains($required)) { throw "Missing supervisor capability marker: $required" }
}
if (-not $skillText.Contains('Workers do not message the parent.') -or -not $skillText.Contains('Do not contact the user, the parent Pi')) {
    throw 'Worker communication boundary is missing.'
}

$scriptFiles = @(
    (Join-Path $skillRoot 'scripts\caption.ps1'),
    (Join-Path $skillRoot 'scripts\caption-supervisor.ps1'),
    (Join-Path $repoRoot 'Install-Caption.ps1')
)
foreach ($file in $scriptFiles) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Missing PowerShell script: $file" }
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors.Count -gt 0) {
        $details = ($parseErrors | ForEach-Object { $_.Message + ' at line ' + $_.Extent.StartLineNumber }) -join '; '
        throw "PowerShell parse error in $file : $details"
    }
}

Write-Host 'Caption static validation passed.'
Write-Host 'Validated skill metadata, JSON configuration, and PowerShell syntax.'
) { throw 'Skill frontmatter description is required.' }
if ($skillText -notmatch '(?m)^disable-model-invocation:\s*true\s*

$config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
if ([int]$config.supervision.poll_seconds -lt 15) { throw 'poll_seconds must be at least 15.' }
if ([int]$config.supervision.stall_after_minutes -lt 2) { throw 'stall_after_minutes must be at least 2.' }
if ([int]$config.supervision.max_parallel_workers -lt 1) { throw 'max_parallel_workers must be positive.' }
if ([string]$config.workers.agent_kind -ne 'pi') { throw 'The default worker kind must be pi.' }

$scriptFiles = @(
    (Join-Path $skillRoot 'scripts\caption.ps1'),
    (Join-Path $skillRoot 'scripts\caption-supervisor.ps1'),
    (Join-Path $repoRoot 'Install-Caption.ps1')
)
foreach ($file in $scriptFiles) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Missing PowerShell script: $file" }
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors.Count -gt 0) {
        $details = ($parseErrors | ForEach-Object { $_.Message + ' at line ' + $_.Extent.StartLineNumber }) -join '; '
        throw "PowerShell parse error in $file : $details"
    }
}

Write-Host 'Caption static validation passed.'
Write-Host 'Validated skill metadata, JSON configuration, and PowerShell syntax.'
) { throw 'Caption must be explicit-only to prevent automatic worker invocation.' }

$config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
if ([int]$config.supervision.poll_seconds -lt 15) { throw 'poll_seconds must be at least 15.' }
if ([int]$config.supervision.stall_after_minutes -lt 2) { throw 'stall_after_minutes must be at least 2.' }
if ([int]$config.supervision.max_parallel_workers -lt 1) { throw 'max_parallel_workers must be positive.' }
if ([string]$config.workers.agent_kind -ne 'pi') { throw 'The default worker kind must be pi.' }

$scriptFiles = @(
    (Join-Path $skillRoot 'scripts\caption.ps1'),
    (Join-Path $skillRoot 'scripts\caption-supervisor.ps1'),
    (Join-Path $repoRoot 'Install-Caption.ps1')
)
foreach ($file in $scriptFiles) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Missing PowerShell script: $file" }
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors.Count -gt 0) {
        $details = ($parseErrors | ForEach-Object { $_.Message + ' at line ' + $_.Extent.StartLineNumber }) -join '; '
        throw "PowerShell parse error in $file : $details"
    }
}

Write-Host 'Caption static validation passed.'
Write-Host 'Validated skill metadata, JSON configuration, and PowerShell syntax.'
