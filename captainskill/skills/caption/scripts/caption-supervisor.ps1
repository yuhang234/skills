[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RunId
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ($env:OS -ne 'Windows_NT' -or $env:HERDR_ENV -ne '1' -or -not $env:HERDR_PANE_ID) {
    exit 2
}

if ($env:LOCALAPPDATA) {
    $script:StateRoot = Join-Path $env:LOCALAPPDATA 'Caption'
}
else {
    $script:StateRoot = Join-Path $HOME '.caption'
}

$script:HerdrCommand = Get-Command herdr -ErrorAction SilentlyContinue
if ($script:HerdrCommand -and $script:HerdrCommand.Source) {
    $script:HerdrPath = $script:HerdrCommand.Source
}
elseif ($script:HerdrCommand -and $script:HerdrCommand.Path) {
    $script:HerdrPath = $script:HerdrCommand.Path
}
else {
    $script:HerdrPath = 'herdr'
}

function Write-Utf8File {
    param([string]$Path, [string]$Text)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $encoding = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function Write-JsonFile {
    param([string]$Path, $Object)
    Write-Utf8File -Path $Path -Text (ConvertTo-Json -InputObject $Object -Depth 20)
}

function Get-Value {
    param($Object, [string]$Path)
    $current = $Object
    foreach ($part in $Path.Split('.')) {
        if ($null -eq $current) { return $null }
        $property = $current.PSObject.Properties[$part]
        if ($null -eq $property) { return $null }
        $current = $property.Value
    }
    return $current
}

function Get-FirstValue {
    param($Object, [string[]]$Paths)
    foreach ($path in $Paths) {
        $value = Get-Value -Object $Object -Path $path
        if ($null -ne $value -and [string]$value -ne '') { return $value }
    }
    return $null
}

function Invoke-HerdrText {
    param([string[]]$HerdrArgs, [switch]$AllowFailure)
    $output = & $script:HerdrPath @HerdrArgs 2>&1
    $exitCode = $LASTEXITCODE
    $text = (@($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim()
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw ("Herdr command failed with exit code " + $exitCode + ": herdr " + ($HerdrArgs -join ' ') + [Environment]::NewLine + $text)
    }
    return $text
}

function Invoke-HerdrJson {
    param([string[]]$HerdrArgs)
    $raw = Invoke-HerdrText -HerdrArgs $HerdrArgs -AllowFailure
    if (-not $raw) { return $null }
    try { return ($raw | ConvertFrom-Json -ErrorAction Stop) }
    catch { return $null }
}

function Get-Hash {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Write-Log {
    param([string]$Path, [string]$Message)
    $line = [DateTime]::UtcNow.ToString('o') + ' ' + $Message + [Environment]::NewLine
    Add-Content -LiteralPath $Path -Value $line -Encoding UTF8
}

function Get-AgentState {
    param($Response)
    if ($null -eq $Response) { return 'missing' }
    $agent = Get-FirstValue -Object $Response -Paths @('result.agent','result','agent')
    if ($null -eq $agent) {
        $errorCode = Get-FirstValue -Object $Response -Paths @('error.code','error','result.error')
        if ($errorCode) { return 'missing' }
        return 'unknown'
    }
    $state = Get-FirstValue -Object $agent -Paths @('status','state','lifecycle_state')
    if ($state -is [System.Management.Automation.PSCustomObject]) {
        $state = Get-FirstValue -Object $state -Paths @('state','status','name')
    }
    if (-not $state) { return 'unknown' }
    return ([string]$state).ToLowerInvariant()
}

function Get-GitFingerprint {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path) -or -not (Get-Command git -ErrorAction SilentlyContinue)) {
        return ''
    }
    $output = & git -C $Path status --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) { return '' }
    $head = & git -C $Path log -1 --format=%H 2>$null
    return ((@($output) -join [Environment]::NewLine) + '|' + [string]$head)
}

function Get-WorkerStatus {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -ErrorAction Stop) }
    catch { return $null }
}

function Publish-Event {
    param(
        $Run,
        $Task,
        [string]$RunDir,
        [string]$Kind,
        [string]$Severity,
        [string]$Summary,
        [string]$HerdrState,
        [string]$Output,
        $WorkerStatus,
        [string]$LastProgressAt
    )
    $eventsDir = Join-Path $RunDir 'events'
    if (-not (Test-Path -LiteralPath $eventsDir)) {
        New-Item -ItemType Directory -Path $eventsDir -Force | Out-Null
    }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $eventId = ([string]$Task.task_id) + '-' + $Kind + '-' + $stamp
    $eventPath = Join-Path $eventsDir ($eventId + '.json')
    $excerpt = [string]$Output
    if ($excerpt.Length -gt 1800) { $excerpt = $excerpt.Substring($excerpt.Length - 1800) }
    $event = [pscustomobject]@{
        event_id = $eventId
        run_id = $Run.run_id
        task_id = $Task.task_id
        kind = $Kind
        severity = $Severity
        created_at = [DateTime]::UtcNow.ToString('o')
        agent_name = $Task.agent_name
        pane_id = $Task.pane_id
        herdr_state = $HerdrState
        worker_status = [string](Get-Value $WorkerStatus 'status')
        summary = $Summary
        event_file = $eventPath
        evidence = [pscustomobject]@{
            last_progress_at = $LastProgressAt
            worker_progress = [string](Get-Value $WorkerStatus 'progress')
            blocker = [string](Get-Value $WorkerStatus 'blocker')
            error = [string](Get-Value $WorkerStatus 'error')
            recent_output_excerpt = $excerpt
            worktree_path = $Task.worktree_path
            result_path = $Task.result_path
        }
    }
    Write-JsonFile -Path $eventPath -Object $event
    Write-Log -Path (Join-Path $RunDir 'monitor.log') -Message ("EVENT " + $Kind + " task=" + $Task.task_id + " file=" + $eventPath)

    $config = Get-Content -LiteralPath (Join-Path $script:StateRoot 'config.json') -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json -ErrorAction SilentlyContinue
    $notificationsEnabled = $true
    $soundEnabled = $true
    $attentionSound = 'request'
    $completionSound = 'done'
    if ($config) {
        $value = Get-Value $config 'notifications.enabled'
        if ($null -ne $value) { $notificationsEnabled = [bool]$value }
        $value = Get-Value $config 'notifications.sound_enabled'
        if ($null -ne $value) { $soundEnabled = [bool]$value }
        $value = Get-Value $config 'notifications.attention_sound'
        if ($value) { $attentionSound = [string]$value }
        $value = Get-Value $config 'notifications.completion_sound'
        if ($value) { $completionSound = [string]$value }
    }

    if ($notificationsEnabled -and $Severity -ne 'internal') {
        $sound = 'none'
        if ($soundEnabled) {
            if ($Severity -eq 'require_input') { $sound = $attentionSound }
            elseif ($Severity -eq 'notify') { $sound = $completionSound }
        }
        $title = 'Caption: ' + $Task.title
        $body = $Summary
        $null = Invoke-HerdrText -HerdrArgs @('notification','show',$title,'--body',$body,'--sound',$sound) -AllowFailure
    }

    $parentPane = [string]$Run.parent_pane_id
    if ($parentPane) {
        $parentMessage = '[CAPTION SUPERVISOR EVENT] kind=' + $Kind +
            '; severity=' + $Severity +
            '; task=' + $Task.task_id +
            '; summary=' + $Summary +
            '; event_file=' + $eventPath +
            '. Read the event file and inspect the worker evidence. You are Caption, the only coordinator. Decide the next safe action; do not blindly retry or approve anything.'
        $null = Invoke-HerdrText -HerdrArgs @('agent','prompt',$parentPane,$parentMessage) -AllowFailure
    }
}

$runDir = Join-Path (Join-Path $script:StateRoot 'runs') $RunId
$runFile = Join-Path $runDir 'run.json'
if (-not (Test-Path -LiteralPath $runFile)) { exit 2 }
$run = Get-Content -LiteralPath $runFile -Raw | ConvertFrom-Json
$monitorLog = Join-Path $runDir 'monitor.log'
$lockPath = Join-Path $runDir 'monitor.lock'
$lockStream = $null

try {
    $lockStream = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
}
catch {
    exit 0
}

$pidFile = Join-Path $runDir 'monitor.pid'
Write-Utf8File -Path $pidFile -Text ([string]$PID)
Write-Log -Path $monitorLog -Message ('Supervisor started for run ' + $RunId)

try {
    $configPath = Join-Path $script:StateRoot 'config.json'
    $config = $null
    if (Test-Path -LiteralPath $configPath) {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    }
    $pollSeconds = 60
    $stallMinutes = 10
    $readLines = 80
    if ($config) {
        $value = Get-Value $config 'supervision.poll_seconds'
        if ($value) { $pollSeconds = [Math]::Max(15,[int]$value) }
        $value = Get-Value $config 'supervision.stall_after_minutes'
        if ($value) { $stallMinutes = [Math]::Max(2,[int]$value) }
        $value = Get-Value $config 'supervision.read_lines'
        if ($value) { $readLines = [Math]::Max(20,[int]$value) }
    }
    $stallSeconds = $stallMinutes * 60

    while ($true) {
        if (Test-Path -LiteralPath (Join-Path $runDir 'stop.request')) {
            Write-Log -Path $monitorLog -Message 'Stop request received.'
            break
        }

        $tasksRoot = Join-Path $runDir 'tasks'
        $taskFiles = @(Get-ChildItem -LiteralPath $tasksRoot -Filter 'task.json' -Recurse -ErrorAction SilentlyContinue)
        foreach ($taskFile in $taskFiles) {
            try {
                $task = Get-Content -LiteralPath $taskFile.FullName -Raw | ConvertFrom-Json
                $taskDir = Split-Path -Parent $taskFile.FullName
                $statePath = Join-Path $taskDir 'supervisor.json'
                $state = $null
                if (Test-Path -LiteralPath $statePath) {
                    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
                }
                if (-not $state) {
                    $state = [pscustomobject]@{
                        last_output_hash = ''
                        last_git_hash = ''
                        last_status_stamp = ''
                        last_progress_at = [string]$task.started_at
                        observed_working = $false
                        last_herdr_state = ''
                        last_event_signature = ''
                        last_error_hash = ''
                        last_worker_progress = ''
                    }
                }
                if ($null -eq $state.PSObject.Properties['last_worker_progress']) {
                    $state | Add-Member -MemberType NoteProperty -Name last_worker_progress -Value ''
                }

                $agentResponse = Invoke-HerdrJson -HerdrArgs @('agent','get',[string]$task.agent_name)
                $herdrState = Get-AgentState -Response $agentResponse
                $output = Invoke-HerdrText -HerdrArgs @('agent','read',[string]$task.agent_name,'--source','recent-unwrapped','--lines',[string]$readLines) -AllowFailure
                $outputHash = Get-Hash -Text $output
                $gitFingerprint = Get-GitFingerprint -Path ([string]$task.worktree_path)
                $gitHash = Get-Hash -Text $gitFingerprint
                $workerStatus = Get-WorkerStatus -Path ([string]$task.status_path)
                $statusStamp = ''
                if (Test-Path -LiteralPath $task.status_path) {
                    $statusStamp = (Get-Item -LiteralPath $task.status_path).LastWriteTimeUtc.Ticks.ToString()
                }

                $now = [DateTime]::UtcNow
                $lastProgress = $now.AddMinutes(-$stallMinutes)
                try {
                    if ($state.last_progress_at) {
                        $lastProgress = [DateTimeOffset]::Parse([string]$state.last_progress_at).UtcDateTime
                    }
                }
                catch { $lastProgress = $now.AddMinutes(-$stallMinutes) }

                $activityChanged = (
                    $outputHash -ne [string]$state.last_output_hash -or
                    $gitHash -ne [string]$state.last_git_hash -or
                    $statusStamp -ne [string]$state.last_status_stamp
                )
                if ($activityChanged) {
                    $state.last_progress_at = $now.ToString('o')
                    if ([string]$state.last_event_signature -like 'stalled:*' -or
                        [string]$state.last_event_signature -like 'unknown-stalled:*' -or
                        [string]$state.last_event_signature -like 'prompt-not-started:*') {
                        $state.last_event_signature = ''
                    }
                    $lastProgress = $now
                }

                if ($herdrState -eq 'working') {
                    $state.observed_working = $true
                    if ([string]$state.last_event_signature -in @('blocked:active','missing:active','stalled:active','unknown-stalled:active','prompt-not-started:active','settled:active','complete:active','failed:active')) {
                        $state.last_event_signature = ''
                    }
                }

                $workerState = [string](Get-Value $workerStatus 'status')
                $workerProgress = [string](Get-Value $workerStatus 'progress')
                $signature = ''
                $kind = ''
                $severity = 'internal'
                $summary = ''

                if ($herdrState -eq 'blocked' -or $workerState -eq 'blocked') {
                    $kind = 'blocked'
                    $signature = 'blocked:active'
                    $severity = 'require_input'
                    $summary = [string](Get-Value $workerStatus 'blocker')
                    if (-not $summary) { $summary = 'Worker is blocked or waiting at a question/approval screen. Caption must inspect it and ask the user if a decision is required.' }
                }
                elseif ($workerState -eq 'failed') {
                    $kind = 'worker_reported_failed'
                    $signature = 'failed:active'
                    $severity = 'internal'
                    $summary = [string](Get-Value $workerStatus 'error')
                    if (-not $summary) { $summary = 'Worker reported a task failure. Inspect partial work and logs before deciding whether to recover.' }
                }
                elseif ($workerState -eq 'complete') {
                    $kind = 'worker_reported_complete'
                    $signature = 'complete:active'
                    $severity = 'notify'
                    $summary = 'Worker reports completion. Caption must inspect the result and verify acceptance criteria.'
                }
                elseif ($workerState -eq 'working' -and $workerProgress -and
                        $workerProgress -ne 'Task prompt submitted to Pi worker.' -and
                        $workerProgress -ne [string]$state.last_worker_progress) {
                    $kind = 'checkpoint'
                    $signature = 'checkpoint:' + (Get-Hash -Text $workerProgress)
                    $severity = 'internal'
                    $summary = 'Worker milestone: ' + $workerProgress
                }
                elseif ($herdrState -eq 'missing' -and [bool]$state.observed_working) {
                    $kind = 'agent_missing'
                    $signature = 'missing:active'
                    $severity = 'internal'
                    $summary = 'Herdr can no longer resolve this worker. Inspect the pane, process, and partial work before restarting.'
                }
                elseif (($herdrState -eq 'idle' -or $herdrState -eq 'done') -and [bool]$state.observed_working) {
                    $notifySettled = $true
                    if ($config) {
                        $value = Get-Value $config 'notifications.notify_worker_settled'
                        if ($null -ne $value) { $notifySettled = [bool]$value }
                    }
                    if ($notifySettled) {
                        $kind = 'worker_settled'
                        $signature = 'settled:active'
                        $severity = 'notify'
                        $summary = 'Herdr reports the worker is ready for input after running. Treat this as a handoff, not verified completion.'
                    }
                }
                elseif (($herdrState -eq 'idle' -or $herdrState -eq 'done') -and $workerState -eq 'working' -and -not [bool]$state.observed_working -and (($now - $lastProgress).TotalSeconds -ge 120)) {
                    $kind = 'prompt_not_started'
                    $signature = 'prompt-not-started:active'
                    $severity = 'internal'
                    $summary = 'The worker prompt was submitted, but Herdr has not observed the worker enter working state. Inspect the pane before resubmitting.'
                }
                elseif (($herdrState -eq 'working' -or $herdrState -eq 'unknown') -and (($now - $lastProgress).TotalSeconds -ge $stallSeconds)) {
                    if ($herdrState -eq 'unknown') {
                        $kind = 'unknown_stalled'
                        $signature = 'unknown-stalled:active'
                        $summary = 'Herdr cannot classify this worker and no observable progress has occurred for ' + $stallMinutes + ' minutes.'
                    }
                    else {
                        $kind = 'stalled'
                        $signature = 'stalled:active'
                        $summary = 'No observable terminal, status-file, or Git progress for ' + $stallMinutes + ' minutes while the worker remains working.'
                    }
                    $severity = 'internal'
                }
                else {
                    $errorPattern = '(?i)Traceback \(most recent call last\)|Unhandled exception|fatal error|Build failed|npm ERR!|error TS[0-9]+|command failed|test failures?'
                    $errorLines = @($output -split '\r?\n' | Where-Object { $_ -match $errorPattern })
                    if ($errorLines.Count -gt 0) {
                        $notifyError = $true
                        if ($config) {
                            $value = Get-Value $config 'notifications.notify_suspected_error'
                            if ($null -ne $value) { $notifyError = [bool]$value }
                        }
                        $errorFingerprint = Get-Hash -Text ([string]$errorLines[$errorLines.Count - 1])
                        if ($notifyError -and $errorFingerprint -ne [string]$state.last_error_hash) {
                            $kind = 'suspected_error'
                            $signature = 'error:' + $errorFingerprint
                            $severity = 'internal'
                            $summary = 'Recent worker output contains a likely error marker. Caption must inspect the evidence before classifying or retrying.'
                            $state.last_error_hash = $errorFingerprint
                        }
                    }
                }

                if ($kind -and $signature -ne [string]$state.last_event_signature) {
                    Publish-Event -Run $run -Task $task -RunDir $runDir -Kind $kind -Severity $severity -Summary $summary -HerdrState $herdrState -Output $output -WorkerStatus $workerStatus -LastProgressAt ([string]$state.last_progress_at)
                    $state.last_event_signature = $signature
                }

                $state.last_output_hash = $outputHash
                $state.last_git_hash = $gitHash
                $state.last_status_stamp = $statusStamp
                $state.last_worker_progress = $workerProgress
                $state.last_herdr_state = $herdrState
                Write-JsonFile -Path $statePath -Object $state
            }
            catch {
                Write-Log -Path $monitorLog -Message ('Task monitor error for ' + $taskFile.FullName + ': ' + $_.Exception.Message)
            }
        }

        $monitorState = [pscustomobject]@{
            run_id = $RunId
            pid = $PID
            last_poll_at = [DateTime]::UtcNow.ToString('o')
            task_count = $taskFiles.Count
        }
        Write-JsonFile -Path (Join-Path $runDir 'monitor-state.json') -Object $monitorState
        Start-Sleep -Seconds $pollSeconds
    }
}
catch {
    Write-Log -Path $monitorLog -Message ('Supervisor fatal error: ' + $_.Exception.Message)
}
finally {
    Write-Log -Path $monitorLog -Message 'Supervisor stopped.'
    if ($lockStream) { $lockStream.Dispose() }
}
