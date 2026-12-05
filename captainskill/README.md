# Caption

**Caption** is a Pi skill for running a single-supervisor, multi-agent workflow inside **native Windows Herdr**.

You talk to one Pi session: Caption. Caption plans work, creates isolated worker workspaces, starts independent Pi workers in Herdr, supervises them, recovers from problems, and is the only agent allowed to ask you for decisions.

Workers never message the parent agent or the user. They report through small state/result files. A lightweight PowerShell supervisor watches Herdr's agent lifecycle and wakes Caption only for meaningful events.

## Design

- **One conversation:** the user only talks to Caption.
- **Independent workers:** one separate Herdr workspace/agent pane and (for code tasks) one Git worktree per worker. These are separate workspaces inside the same Herdr app, not separate Windows app processes.
- **No worker-to-parent chat:** workers write status/result files only.
- **Quiet supervision:** default 60-second checks; no notification for routine progress.
- **Event-based escalation:** silent milestone checkpoints plus blocked, stalled, failed, missing, and settled worker events are deduplicated.
- **Human gateway:** Caption asks every user-facing question and sends Herdr notifications with a sound.
- **Verified completion:** a worker saying “done” is only a handoff; Caption validates the diff and acceptance criteria.

## Requirements

- Windows 10/11 x64
- PowerShell 5.1 or PowerShell 7+
- Pi CLI installed and available on PATH
- Herdr CLI installed and available on PATH
- Pi started inside a Herdr-managed pane (HERDR_ENV=1)
- Herdr's Pi integration installed (herdr integration install pi)
- Git for isolated parallel coding tasks

Caption does not install or update Herdr, Pi, Git, or project dependencies automatically.

## Install

Clone this private repository, then run:

~~~powershell
.\Install-Caption.ps1
~~~

The installer copies skills/caption to %USERPROFILE%\.pi\agent\skills\caption and creates the default configuration under %LOCALAPPDATA%\Caption. Re-run with .\Install-Caption.ps1 -Force to update the skill; existing user configuration is preserved while new defaults are added.

Caption is explicit-only: invoke it in the top-level parent Pi session, not in worker sessions. This prevents workers from automatically loading the supervisor skill.

Restart Pi or run /reload, then invoke:

~~~text
/skill:caption
~~~

## First use

Start Pi from a Herdr pane in the project directory. Caption checks the environment and the installed Herdr CLI before it creates workers.

Typical request:

> Implement the API endpoints and tests. Split independent work, keep me out of routine progress, and ask me only if a decision or approval is required.

Caption creates a run, writes task briefs, launches workers, starts the supervisor, and keeps the current Pi session as the only user-facing coordinator.

## Defaults

| Setting | Default |
|---|---:|
| Supervisor poll interval | 60 seconds |
| No-progress threshold | 10 minutes |
| Maximum parallel workers | 3 |
| Automatic recovery attempts per task | 2 |
| Worker progress | status file + Herdr state + terminal output + Git changes |
| Worker commits | Local-only commits on isolated task branches |
| Attention sound | Herdr request |
| Completion sound | Herdr done |
| Routine progress notifications | Off |

Edit %LOCALAPPDATA%\Caption\config.json to change defaults.

## Commands

The skill uses the bundled helper:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.pi\agent\skills\caption\scripts\caption.ps1" -Command Status -RunId <run-id>
~~~

Supported helper commands: Check, NewRun, Spawn, StartMonitor, Status, Notify, Send, Keys, ReplyBlocked, Events, and StopMonitor.

## Safety

- Caption never approves a worker's permission prompt on your behalf.
- Destructive, external, irreversible, deployment, credential, and billing actions require explicit user approval.
- A blocked or unknown worker is never treated as successful.
- A worker's completion claim is not accepted until Caption checks the output, changed files, tests, and acceptance criteria.
- Worktree removal and workspace closure are not automatic.
- The supervisor never kills workers; it reports evidence to Caption for a controlled recovery decision.

## Repository layout

- skills/caption/SKILL.md — Pi skill instructions
- skills/caption/scripts/caption.ps1 — Windows/Herdr task and notification helper
- skills/caption/scripts/caption-supervisor.ps1 — detached event-driven supervisor
- skills/caption/config.example.json — default settings
- skills/caption/references/ — protocol and Herdr command notes
- tests/validate.ps1 — static validation

## Validate

Run the static validation on Windows PowerShell:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\validate.ps1
~~~

This checks the skill metadata, JSON defaults, and PowerShell parser output. Runtime behavior must still be verified from a real Pi session inside Herdr because Herdr's local socket and Windows toast delivery are not available in this repository build environment.

## Important limitation

Caption's supervisor detects observable lifecycle and progress signals. It cannot infer semantic correctness from a terminal state alone. Caption (the parent Pi agent) performs the reasoning, diagnoses suspicious output, decides recovery, and validates results.
