# Caption Windows/Herdr smoke test

Run these checks in a disposable Git repository from a native Windows Herdr session. Do not use a production working tree for the first run.

## 1. Static checks

From the repository root:

~~~powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\validate.ps1
~~~

Expected: Caption static validation passed.

## 2. Runtime prerequisites

Start Herdr, open a workspace in the disposable Git repository, and start Pi in a Herdr-managed pane. Confirm:

~~~powershell
$env:HERDR_ENV
$env:HERDR_PANE_ID
herdr --version
herdr integration status
~~~

HERDR_ENV must be 1 and HERDR_PANE_ID must be present. If the Pi integration is missing, install it once:

~~~powershell
herdr integration install pi
~~~

Restart Pi after installing the integration.

## 3. Install and activate

Install the skill:

~~~powershell
.\Install-Caption.ps1 -Force
~~~

Restart Pi or run /reload, then invoke /skill:caption in the parent session.

## 4. Verify isolated worker creation

Ask Caption to create one small code task in the disposable Git repository. Confirm:

- A new Herdr workspace appears without stealing focus.
- A Git worktree is created under %LOCALAPPDATA%\Caption\worktrees.
- The worker is a Pi agent with a unique cap-* name.
- The task directory contains spec.json, TASK.md, status.json, and eventually result.md.
- The worker updates status.json and creates a local commit on its assigned branch when enabled.
- The parent session remains the only user-facing conversation.

## 5. Verify completion and sound

Let the worker finish. Confirm the Supervisor records a worker_reported_complete or worker_settled event, sends a compact event pointer to the parent, and plays the configured done sound. Caption must inspect the result and tests before calling the task complete.

## 6. Verify human decision routing

Assign a disposable task that requires a harmless design choice. The worker must write status=blocked and stop. Confirm:

- The worker does not ask the user directly.
- The Supervisor records a blocked event and triggers the Herdr request sound.
- Caption presents the decision in the parent conversation.
- After the user answers, Caption sends only that answer to the worker.
- The worker resumes and records the result.

## 7. Verify silent supervision and recovery signals

Temporarily set stall_after_minutes to 2 in %LOCALAPPDATA%\Caption\config.json and run a worker that deliberately waits without making progress. Confirm the Supervisor writes a stalled event and wakes Caption without a user-facing toast or sound. Caption should inspect evidence before deciding whether to nudge, recover, or ask the user.

Restore stall_after_minutes to 10 after the test.

## 8. Stop and inspect

Ask Caption to stop the Supervisor. Confirm stop.request exists and monitor.log records the stop. Keep worktrees and event files until you have inspected them; Caption does not delete them automatically.
