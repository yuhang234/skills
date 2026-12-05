[CmdletBinding()]
param(
    [ValidateSet('Check','NewRun','Spawn','StartMonitor','Status','Notify','Send','Keys','ReplyBlocked','Events','StopMonitor')]
    [string]$Command = 'Check',
    [string]$ProjectPath,
    [string]$RunId,
    [string]$SpecPath,
    [string]$Target,
    [string]$Message,
    [string[]]$Keys,
    [string]$Title = 'Caption',
    [string]$Body = '',
    [ValidateSet('none','request','done')]
    [string]$Sound = 'none'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ($env:LOCALAPPDATA) {
    $script:StateRoot = Join-Path $env:LOCALAPPDATA 'Caption'
}
else {
    $script:StateRoot = Join-Path $HOME '.caption'
}

$script:HerdrCommand = Get-Command herdr -ErrorAction SilentlyContinue
if ($script:HerdrCommand) {
    if ($script:HerdrCommand.Source) { $script:HerdrPath = $script:HerdrCommand.Source }
    elseif ($script:HerdrCommand.Path) { $script:HerdrPath = $script:HerdrCommand.Path }
    else { $script:HerdrPath = 'herdr' }
}
else {
    $script:HerdrPath = $null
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
    $json = ConvertTo-Json -InputObject $Object -Depth 20
    Write-Utf8File -Path $Path -Text $json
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

function Get-Config {
    if (-not (Test-Path -LiteralPath $script:StateRoot)) {
        New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
    }
    $configPath = Join-Path $script:StateRoot 'config.json'
    if (Test-Path -LiteralPath $configPath) {
        return (Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json)
    }
    return [pscustomobject]@{
        schema_version = 1
        supervision = [pscustomobject]@{
            poll_seconds = 60
            stall_after_minutes = 10
            max_parallel_workers = 3
            max_recovery_attempts = 2
            read_lines = 80
        }
        workers = [pscustomobject]@{
            agent_kind = 'pi'
            create_worktrees = $true
            local_commit_on_completion = $true
        }
        notifications = [pscustomobject]@{
            enabled = $true
            sound_enabled = $true
            attention_sound = 'request'
            completion_sound = 'done'
            notify_worker_settled = $true
            notify_suspected_error = $true
        }
    }
}

function Get-WorkerStatus {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -ErrorAction Stop) }
    catch { return $null }
}

function Assert-HerdrEnvironment {
    if ($env:OS -ne 'Windows_NT') {
        throw 'Caption requires native Windows PowerShell in the Windows Herdr environment.'
    }
    if ($env:HERDR_ENV -ne '1') {
        throw 'Caption must run inside a Herdr-managed pane. HERDR_ENV is not 1. Start Pi from Herdr and invoke Caption there.'
    }
    if (-not $env:HERDR_PANE_ID) {
        throw 'HERDR_PANE_ID is missing. This Pi session is not associated with a Herdr pane.'
    }
    if (-not $script:HerdrPath) {
        throw 'The herdr executable is not on PATH. Open a new Herdr/PowerShell terminal after installing Herdr.'
    }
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
    param([string[]]$HerdrArgs, [switch]$AllowFailure)
    $raw = Invoke-HerdrText -HerdrArgs $HerdrArgs -AllowFailure:$AllowFailure
    if (-not $raw) { return $null }
    try {
        return ($raw | ConvertFrom-Json -ErrorAction Stop)
    }
    catch {
        if ($AllowFailure) { return $null }
        throw "Herdr did not return valid JSON for: herdr $($HerdrArgs -join ' '). Output: $raw"
    }
}

function Get-SafeSlug {
    param([string]$Value)
    $slug = ([string]$Value).ToLowerInvariant() -replace '[^a-z0-9-]+','-'
    $slug = $slug.Trim('-')
    if (-not $slug) { $slug = 'task' }
    if ($slug.Length -gt 24) { $slug = $slug.Substring(0,24).Trim('-') }
    return $slug
}

function Get-RunDirectory {
    param([string]$Id)
    if (-not $Id -or $Id -notmatch '^[a-zA-Z0-9-]{6,64}$') {
        throw 'RunId is missing or contains unsupported characters.'
    }
    return (Join-Path (Join-Path $script:StateRoot 'runs') $Id)
}

function Get-WorkspaceIds {
    param($Response)
    $workspaceId = Get-FirstValue -Object $Response -Paths @(
        'result.workspace.workspace_id',
        'result.workspace.id',
        'result.workspace_id'
    )
    $paneId = Get-FirstValue -Object $Response -Paths @(
        'result.root_pane.pane_id',
        'result.workspace.root_pane.pane_id',
        'result.pane.pane_id',
        'result.root_pane.id'
    )
    if (-not $paneId -and $workspaceId) {
        $panesResponse = Invoke-HerdrJson -HerdrArgs @('pane','list','--workspace',[string]$workspaceId)
        $panes = Get-FirstValue -Object $panesResponse -Paths @('result.panes','result')
        if ($panes -and $panes.Count -gt 0) {
            $paneId = Get-FirstValue -Object $panes[0] -Paths @('pane_id','id')
        }
    }
    if (-not $paneId) {
        throw 'Herdr created the workspace but did not return a root pane ID. Inspect the Herdr response before retrying.'
    }
    return [pscustomobject]@{ workspace_id = [string]$workspaceId; pane_id = [string]$paneId }
}

function New-Run {
    param([string]$Path)
    Assert-HerdrEnvironment
    if (-not $Path) { throw 'NewRun requires -ProjectPath.' }
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    $id = $RunId
    if (-not $id) {
        $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0,6))
    }
    $runDir = Get-RunDirectory -Id $id
    if (Test-Path -LiteralPath $runDir) { throw "Run already exists: $id" }
    New-Item -ItemType Directory -Path $runDir -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $runDir 'tasks') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $runDir 'events') -Force | Out-Null
    $run = [pscustomobject]@{
        schema_version = 1
        run_id = $id
        status = 'running'
        project_path = $resolved
        parent_pane_id = [string]$env:HERDR_PANE_ID
        parent_workspace_id = [string]$env:HERDR_WORKSPACE_ID
        created_at = [DateTime]::UtcNow.ToString('o')
    }
    Write-JsonFile -Path (Join-Path $runDir 'run.json') -Object $run
    Write-Output (ConvertTo-Json -InputObject ([pscustomobject]@{ run_id = $id; run_dir = $runDir; parent_pane_id = $env:HERDR_PANE_ID }) -Compress)
}

function Spawn-Worker {
    param([string]$Path)
    Assert-HerdrEnvironment
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { throw 'Spawn requires an existing -SpecPath.' }
    $spec = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $id = [string](Get-Value $spec 'run_id')
    if (-not $id) { $id = $RunId }
    $runDir = Get-RunDirectory -Id $id
    $runFile = Join-Path $runDir 'run.json'
    if (-not (Test-Path -LiteralPath $runFile)) { throw "Run not found: $id. Create it with NewRun first." }
    $run = Get-Content -LiteralPath $runFile -Raw | ConvertFrom-Json
    $config = Get-Config
    $maxParallel = 3
    $configuredParallel = Get-Value $config 'supervision.max_parallel_workers'
    if ($configuredParallel) { $maxParallel = [Math]::Max(1,[int]$configuredParallel) }
    $activeTasks = @()
    foreach ($existingFile in Get-ChildItem -LiteralPath (Join-Path $runDir 'tasks') -Filter 'task.json' -Recurse -ErrorAction SilentlyContinue) {
        try {
            $existingTask = Get-Content -LiteralPath $existingFile.FullName -Raw | ConvertFrom-Json
            $existingStatus = Get-WorkerStatus -Path ([string]$existingTask.status_path)
            $existingState = [string](Get-Value $existingStatus 'status')
            if ($existingState -notin @('complete','failed')) { $activeTasks += $existingTask }
        }
        catch { $activeTasks += $existingFile.FullName }
    }
    if ($activeTasks.Count -ge $maxParallel) {
        throw "Caption has reached max_parallel_workers=$maxParallel. Wait for a worker to settle or verify and close a task before dispatching another."
    }

    $taskId = Get-SafeSlug -Value ([string](Get-Value $spec 'task_id'))
    $titleValue = [string](Get-Value $spec 'title')
    if (-not $titleValue) { $titleValue = $taskId }
    $project = [string](Get-Value $spec 'project_path')
    if (-not $project) { $project = [string]$run.project_path }
    $project = (Resolve-Path -LiteralPath $project).Path
    $mode = [string](Get-Value $spec 'mode')
    if (-not $mode) { $mode = 'code' }
    if ($mode -notin @('code','readonly','shared')) { throw "Unsupported task mode: $mode" }

    $taskDir = Join-Path (Join-Path $runDir 'tasks') $taskId
    if ((Test-Path -LiteralPath (Join-Path $taskDir 'task.json')) -or
        (Test-Path -LiteralPath (Join-Path $taskDir 'status.json'))) {
        throw "Task already exists in this run: $taskId"
    }
    New-Item -ItemType Directory -Path $taskDir -Force | Out-Null

    $instructions = [string](Get-Value $spec 'instructions')
    $goal = [string](Get-Value $spec 'goal')
    $criteria = Get-Value $spec 'acceptance_criteria'
    $dependencies = Get-Value $spec 'dependencies'
    $constraints = Get-Value $spec 'constraints'
    $taskMarkdown = @(
        "# $titleValue",
        '',
        '## Goal',
        $(if ($goal) { $goal } else { $titleValue }),
        '',
        '## Instructions',
        $instructions,
        '',
        '## Acceptance criteria',
        $(if ($criteria) { ($criteria | ForEach-Object { '- ' + [string]$_ }) -join [Environment]::NewLine } else { '- Caption will verify the requested outcome.' }),
        '',
        '## Dependencies',
        $(if ($dependencies) { ($dependencies | ForEach-Object { '- ' + [string]$_ }) -join [Environment]::NewLine } else { '- None' }),
        '',
        '## Constraints',
        $(if ($constraints) { ($constraints | ForEach-Object { '- ' + [string]$_ }) -join [Environment]::NewLine } else { '- Do not contact the user or parent agent.' })
    ) -join [Environment]::NewLine
    $taskFile = Join-Path $taskDir 'TASK.md'
    Write-Utf8File -Path $taskFile -Text $taskMarkdown

    $suffix = $id.Substring([Math]::Max(0,$id.Length - 6))
    $agentName = ('cap-' + $suffix + '-' + $taskId)
    if ($agentName.Length -gt 32) { $agentName = $agentName.Substring(0,32).TrimEnd('-') }
    $label = ('Caption ' + $taskId)
    $workspaceId = ''
    $paneId = ''
    $worktreePath = ''
    $branch = ''

    $gitRoot = $null
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $gitRootOutput = & git -C $project rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitRootOutput) { $gitRoot = [string]$gitRootOutput }
    }

    if ($mode -eq 'code') {
        if (-not $gitRoot) {
            throw 'This is not a Git repository. For write tasks, initialize Git or serialize the work and explicitly use mode=shared. Caption will not launch concurrent writers into one directory.'
        }
        $createWorktrees = [bool](Get-Value $config 'workers.create_worktrees')
        if (-not $createWorktrees) { throw 'Worktree creation is disabled. Use mode=shared only for a single writer, or enable workers.create_worktrees.' }
        $worktreeRoot = Join-Path $script:StateRoot 'worktrees'
        New-Item -ItemType Directory -Path $worktreeRoot -Force | Out-Null
        $worktreePath = Join-Path $worktreeRoot ($id + '-' + $taskId)
        if (Test-Path -LiteralPath $worktreePath) { throw "Worktree path already exists; inspect it before retrying: $worktreePath" }
        $branch = 'caption/' + $id + '-' + $taskId
        $response = Invoke-HerdrJson -HerdrArgs @('worktree','create','--cwd',$project,'--branch',$branch,'--path',$worktreePath,'--label',$label,'--no-focus')
        $ids = Get-WorkspaceIds -Response $response
        $workspaceId = $ids.workspace_id
        $paneId = $ids.pane_id
    }
    else {
        if ($mode -eq 'shared') {
            $otherWriters = @(Get-ChildItem -LiteralPath (Join-Path $runDir 'tasks') -Filter 'task.json' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    $otherTask = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
                    $otherStatus = Get-WorkerStatus -Path ([string]$otherTask.status_path)
                    [pscustomobject]@{ mode = $otherTask.mode; status = [string](Get-Value $otherStatus 'status') }
                }
                catch { $null }
            } | Where-Object { $_ -and $_.mode -eq 'shared' -and $_.status -notin @('complete','failed') })
            if ($otherWriters.Count -gt 0) { throw 'A shared write task is already running. Verify it is complete before starting another writer.' }
        }
        $response = Invoke-HerdrJson -HerdrArgs @('workspace','create','--cwd',$project,'--label',$label,'--no-focus')
        $ids = Get-WorkspaceIds -Response $response
        $workspaceId = $ids.workspace_id
        $paneId = $ids.pane_id
    }

    $statusPath = Join-Path $taskDir 'status.json'
    $resultPath = Join-Path $taskDir 'result.md'
    $taskRecord = [pscustomobject]@{
        schema_version = 1
        run_id = $id
        task_id = $taskId
        title = $titleValue
        mode = $mode
        project_path = $project
        worktree_path = $worktreePath
        branch = $branch
        workspace_id = $workspaceId
        pane_id = $paneId
        agent_name = $agentName
        task_file = $taskFile
        status_path = $statusPath
        result_path = $resultPath
        status = 'starting'
        recovery_attempts = 0
        started_at = [DateTime]::UtcNow.ToString('o')
    }
    Write-JsonFile -Path (Join-Path $taskDir 'task.json') -Object $taskRecord
    Write-JsonFile -Path $statusPath -Object ([pscustomobject]@{
        task_id = $taskId
        status = 'queued'
        progress = 'Worker workspace created; waiting for Pi startup.'
        updated_at = [DateTime]::UtcNow.ToString('o')
        blocker = $null
        error = $null
    })

    $agentKind = [string](Get-Value $config 'workers.agent_kind')
    if (-not $agentKind) { $agentKind = 'pi' }
    $null = Invoke-HerdrJson -HerdrArgs @('agent','start',$agentName,'--kind',$agentKind,'--pane',$paneId,'--timeout','60000')

    $commitInstruction = '- Do not create commits; preserve changes for Caption to inspect.'
    if ($mode -eq 'code' -and [bool](Get-Value $config 'workers.local_commit_on_completion')) {
        $commitInstruction = '- After tests pass, create a local commit only on your assigned Caption branch. Never push, merge, rebase shared branches, deploy, delete data, or remove the worktree.'
    }
    $workerPrompt = @"
You are a Caption worker. Read and follow this task brief: $taskFile

Your status file is: $statusPath
Your result file is: $resultPath

Rules:
- Work only on this assigned task and its acceptance criteria.
- Never contact the user, the parent Pi, or another worker. Do not use Herdr agent messaging or notifications.
- If you need a decision, permission, clarification, or human intervention, stop and write status=blocked plus the exact blocker in the status file. Do not guess or approve.
- Update status.json after meaningful milestones with task_id, status, progress, updated_at (UTC ISO-8601), blocker, and error.
- Write result.md with summary, changed files, tests actually run and exit codes, acceptance checks, remaining risks, and next step.
- Set status=complete only after the acceptance criteria are met. Set status=failed if the task cannot be completed safely.
$commitInstruction
"@
    $null = Invoke-HerdrText -HerdrArgs @('agent','prompt',$agentName,$workerPrompt)
    $taskRecord.status = 'running'
    Write-JsonFile -Path (Join-Path $taskDir 'task.json') -Object $taskRecord
    $currentWorkerStatus = Get-WorkerStatus -Path $statusPath
    if ([string](Get-Value $currentWorkerStatus 'status') -eq 'queued') {
        Write-JsonFile -Path $statusPath -Object ([pscustomobject]@{
            task_id = $taskId
            status = 'working'
            progress = 'Task prompt submitted to Pi worker.'
            updated_at = [DateTime]::UtcNow.ToString('o')
            blocker = $null
            error = $null
        })
    }
    Write-Output (ConvertTo-Json -InputObject $taskRecord -Depth 10 -Compress)
}

function Start-Monitor {
    Assert-HerdrEnvironment
    $runDir = Get-RunDirectory -Id $RunId
    $runFile = Join-Path $runDir 'run.json'
    if (-not (Test-Path -LiteralPath $runFile)) { throw "Run not found: $RunId" }
    $stopFile = Join-Path $runDir 'stop.request'
    if (Test-Path -LiteralPath $stopFile) { Remove-Item -LiteralPath $stopFile -Force }
    $pidFile = Join-Path $runDir 'monitor.pid'
    if (Test-Path -LiteralPath $pidFile) {
        $existingPid = 0
        [void][int]::TryParse((Get-Content -LiteralPath $pidFile -Raw).Trim(), [ref]$existingPid)
        if ($existingPid -gt 0 -and (Get-Process -Id $existingPid -ErrorAction SilentlyContinue)) {
            Write-Output ("Supervisor already running for run " + $RunId + " (PID " + $existingPid + ").")
            return
        }
    }
    $monitorScript = Join-Path $PSScriptRoot 'caption-supervisor.ps1'
    if (-not (Test-Path -LiteralPath $monitorScript)) { throw "Supervisor script not found: $monitorScript" }
    $exePath = (Get-Process -Id $PID).Path
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $monitorScript + '" -RunId "' + $RunId + '"'
    $process = Start-Process -FilePath $exePath -ArgumentList $arguments -WindowStyle Hidden -PassThru
    Write-Utf8File -Path $pidFile -Text ([string]$process.Id)
    Write-Output ("Started Caption Supervisor for run " + $RunId + " (PID " + $process.Id + ").")
}

function Show-Status {
    Assert-HerdrEnvironment
    $runDir = Get-RunDirectory -Id $RunId
    $tasksRoot = Join-Path $runDir 'tasks'
    if (-not (Test-Path -LiteralPath $tasksRoot)) { throw "No tasks found for run $RunId" }
    $items = @()
    foreach ($file in Get-ChildItem -LiteralPath $tasksRoot -Filter 'task.json' -Recurse) {
        $task = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
        $agent = Invoke-HerdrJson -HerdrArgs @('agent','get',[string]$task.agent_name) -AllowFailure
        $agentObject = Get-FirstValue -Object $agent -Paths @('result.agent','result','agent')
        $state = Get-FirstValue -Object $agentObject -Paths @('status','state','lifecycle_state')
        $workerStatus = $null
        if (Test-Path -LiteralPath $task.status_path) {
            $workerStatus = Get-WorkerStatus -Path ([string]$task.status_path)
        }
        $items += [pscustomobject]@{
            task_id = $task.task_id
            title = $task.title
            agent = $task.agent_name
            herdr_state = [string]$state
            worker_status = [string](Get-Value $workerStatus 'status')
            progress = [string](Get-Value $workerStatus 'progress')
            workspace_id = $task.workspace_id
            pane_id = $task.pane_id
            result_path = $task.result_path
            recovery_attempts = [int](Get-Value $task 'recovery_attempts')
        }
    }
    Write-Output (ConvertTo-Json -InputObject $items -Depth 10)
}

function Show-Events {
    $runDir = Get-RunDirectory -Id $RunId
    $eventsDir = Join-Path $runDir 'events'
    if (-not (Test-Path -LiteralPath $eventsDir)) { Write-Output '[]'; return }
    $items = @()
    foreach ($file in Get-ChildItem -LiteralPath $eventsDir -Filter '*.json' | Sort-Object LastWriteTimeUtc) {
        $items += (Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json)
    }
    Write-Output (ConvertTo-Json -InputObject $items -Depth 20)
}

function Send-ToWorker {
    Assert-HerdrEnvironment
    if (-not $Target -or -not $Message) { throw 'Send requires -Target and -Message.' }
    $null = Invoke-HerdrText -HerdrArgs @('agent','prompt',$Target,$Message)
    Write-Output ("Submitted follow-up to " + $Target + ".")
}

function Send-KeysToWorker {
    Assert-HerdrEnvironment
    if (-not $Target -or -not $Keys -or $Keys.Count -eq 0) { throw 'Keys requires -Target and one or more -Keys.' }
    $args = @('agent','send-keys',$Target) + $Keys
    $null = Invoke-HerdrText -HerdrArgs $args
    Write-Output ("Sent deliberate UI keys to " + $Target + ".")
}

function Reply-ToBlockedPrompt {
    Assert-HerdrEnvironment
    if (-not $Target -or -not $Message) { throw 'ReplyBlocked requires a pane ID in -Target and the user's exact -Message.' }
    $null = Invoke-HerdrText -HerdrArgs @('pane','send-text',$Target,$Message)
    $null = Invoke-HerdrText -HerdrArgs @('pane','send-keys',$Target,'enter')
    Write-Output ("Submitted the user-approved reply to pane " + $Target + ".")
}

function Send-Notification {
    Assert-HerdrEnvironment
    $config = Get-Config
    $enabled = [bool](Get-Value $config 'notifications.enabled')
    if (-not $enabled) { Write-Output 'Notifications are disabled in Caption config.'; return }
    $soundEnabled = [bool](Get-Value $config 'notifications.sound_enabled')
    if (-not $soundEnabled) { $effectiveSound = 'none' } else { $effectiveSound = $Sound }
    $args = @('notification','show',$Title)
    if ($Body) { $args += @('--body',$Body) }
    $args += @('--sound',$effectiveSound)
    $null = Invoke-HerdrText -HerdrArgs $args
    Write-Output 'Herdr notification submitted.'
}

function Stop-Monitor {
    $runDir = Get-RunDirectory -Id $RunId
    Write-Utf8File -Path (Join-Path $runDir 'stop.request') -Text ([DateTime]::UtcNow.ToString('o'))
    Write-Output ("Stop requested for Caption Supervisor run " + $RunId + ".")
}

switch ($Command) {
    'Check' {
        Assert-HerdrEnvironment
        $version = Invoke-HerdrText -HerdrArgs @('--version') -AllowFailure
        $integration = Invoke-HerdrText -HerdrArgs @('integration','status') -AllowFailure
        $result = [pscustomobject]@{
            ok = $true
            os = $env:OS
            herdr_env = $env:HERDR_ENV
            parent_pane_id = $env:HERDR_PANE_ID
            parent_workspace_id = $env:HERDR_WORKSPACE_ID
            herdr_version = $version
            pi_integration = $integration
            state_root = $script:StateRoot
        }
        Write-Output (ConvertTo-Json -InputObject $result -Depth 10)
    }
    'NewRun' { New-Run -Path $ProjectPath }
    'Spawn' { Spawn-Worker -Path $SpecPath }
    'StartMonitor' { Start-Monitor }
    'Status' { Show-Status }
    'Notify' { Send-Notification }
    'Send' { Send-ToWorker }
    'Keys' { Send-KeysToWorker }
    'ReplyBlocked' { Reply-ToBlockedPrompt }
    'Events' { Show-Events }
    'StopMonitor' { Stop-Monitor }
}
