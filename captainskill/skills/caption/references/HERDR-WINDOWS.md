# Herdr on Windows: Caption command reference

Caption uses the documented Herdr CLI rather than controlling terminal windows with simulated keystrokes.

## Runtime guard

The parent Pi must run inside a Herdr-managed pane:

~~~powershell
$env:HERDR_ENV
$env:HERDR_PANE_ID
herdr --version
herdr status
herdr integration status
~~~

HERDR_ENV must equal 1. Do not run bare herdr as a discovery command because it launches or attaches to the TUI.

Install the Pi integration once, if missing:

~~~powershell
herdr integration install pi
~~~

## Create a worker workspace

For code tasks, create a Git worktree and let Herdr open it as a workspace:

~~~powershell
herdr worktree create --cwd C:\work\project --branch caption\run-task --path "$env:LOCALAPPDATA\Caption\worktrees\run-task" --label "Caption task" --no-focus
~~~

For read-only work:

~~~powershell
herdr workspace create --cwd C:\work\project --label "Caption research" --no-focus
~~~

Creation returns JSON. Parse the actual workspace and root pane IDs from the response. Never predict them. A worktree create may be rejected by Git's safe-directory protection; do not automatically add trust or pass trust flags. Ask the user to verify the repository before using a per-command trust option.

## Start and prompt Pi

~~~powershell
herdr agent start cap-task --kind pi --pane w2:p1 --timeout 60000
herdr agent prompt cap-task "Read the task brief and execute the assigned work."
~~~

The agent name must be unique among live agents and match [a-z][a-z0-9_-]{0,31}. Use the exact pane ID returned by workspace/worktree creation.

## Inspect a worker

~~~powershell
herdr agent get cap-task
herdr agent read cap-task --source recent-unwrapped --lines 80
herdr agent wait cap-task --until blocked --timeout 120000
~~~

Herdr states include working, blocked, idle, done, and unknown. A blocked agent must be inspected before any input is sent. A timeout or agent_prompt_stalled does not prove the prompt was not delivered; read the agent before retrying.

## Send a follow-up

Only Caption may send follow-up instructions:

~~~powershell
herdr agent prompt cap-task "Continue from the last verified checkpoint. Fix the failing test only."
~~~

Use agent send-keys only for deliberate UI control. Do not use pane send-text to bypass a recognized agent's blocked state.

## Notify the user

~~~powershell
herdr notification show "Caption needs your decision" --body "Choose the compatibility option." --sound request
herdr notification show "Caption task verified" --body "The implementation and tests passed." --sound done
~~~

The notification command uses Herdr's configured toast delivery. The sound values request and done use the built-in attention and completion sounds. Windows Herdr supports system notifications and sound playback, but the actual toast/sound depends on Herdr and Windows notification settings.

## Windows notes

- Herdr has native Windows support and uses ConPTY.
- Local persistent sessions continue after the client detaches or its terminal window closes.
- Keep background work in Herdr-managed workspaces; do not start unrelated hidden terminal windows.
- Use PowerShell 5.1+ for the bundled helper scripts.
- Herdr CLI commands return JSON for automation; capture IDs from responses.
- Do not stop the Herdr server or close workspaces/panes that Caption did not create.
