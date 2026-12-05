# Caption worker and event protocol

## Authority model

- User <-> Caption parent Pi: the only conversational channel.
- Caption parent -> worker: task assignment and explicit follow-up instructions.
- Worker -> local task files: progress, blocker, and result.
- Caption -> blocked worker: only the user's explicit answer, sent after inspecting the exact blocked UI.
- Supervisor -> Caption parent: compact event prompts containing an event-file path.
- Worker -> user or parent: prohibited.

A worker is never given the parent's pane ID or agent name. The worker must not use Herdr agent messaging, notification, or pane-input commands. When enabled in configuration, a code worker may create a local commit on its own assigned Caption branch; it must never push or merge.

This is a logical orchestration boundary, not an OS security sandbox: workers share the same Herdr CLI and Windows user account. They are not given the parent target and are instructed to report only through task files, but a process with the same account could still inspect Herdr. Use a separate Windows account or sandbox if hard adversarial isolation is required.

## Task directory

Each run is stored below %LOCALAPPDATA%\Caption\runs\<run-id>\.

~~~text
runs/
  <run-id>/
    run.json
    monitor.pid
    monitor.log
    stop.request
    events/
      <event-id>.json
    tasks/
      <task-id>/
        spec.json
        TASK.md
        status.json
        result.md
        supervisor.json
~~~

## Worker status schema

The worker updates status.json at meaningful milestones:

~~~json
{
  "task_id": "api",
  "status": "working",
  "progress": "Implemented request validation; adding integration tests.",
  "updated_at": "2026-12-02T12:00:00Z",
  "blocker": null,
  "error": null
}
~~~

Allowed status values:

- queued
- working
- blocked
- complete
- failed

For blocked status, include a concise blocker string and stop before taking the blocked action. For failed status, include an error summary and preserve partial work. For complete status, result.md must exist and acceptance criteria must have been checked.

## Result file

result.md must contain:

1. Summary
2. Files changed
3. Commands and tests actually run, including exit status
4. Acceptance criteria checked
5. Remaining risks or blockers
6. Suggested next step

## Supervisor event schema

~~~json
{
  "event_id": "api-stalled-20261202T120000Z",
  "run_id": "20261202-115500",
  "task_id": "api",
  "kind": "stalled",
  "severity": "require_input",
  "created_at": "2026-12-02T12:00:00Z",
  "agent_name": "cap-115500-api",
  "pane_id": "w2:p1",
  "herdr_state": "working",
  "summary": "No observable progress for 10 minutes.",
  "evidence": {
    "last_progress_at": "2026-12-02T11:50:00Z",
    "worker_status": "working",
    "recent_output_excerpt": "..."
  }
}
~~~

Event severities:

- require_input: a worker is blocked at a question/approval boundary; Caption inspects and asks the user if needed. Uses the attention sound.
- notify: a meaningful worker handoff or completion claim; Caption validates it. Uses the completion sound.
- internal: stalled, missing, failed, or suspicious signals that Caption can often recover without user input. Wakes Caption but stays silent to the user.

Event kinds:

- checkpoint: worker progress text changed at a meaningful milestone; wakes Caption silently for direction/acceptance-criteria drift review.
- blocked: Herdr or worker status indicates an approval/question/blocker.
- stalled: worker remains working but has no observable output, status, or Git progress past the threshold.
- suspected_error: recent output contains a likely error marker; Caption must inspect before classifying it as a failure.
- worker_settled: Herdr moved from working to idle/done; result awaits verification.
- worker_reported_complete: worker status file says complete; result awaits verification.
- worker_reported_failed: worker status file says failed.
- agent_missing: Herdr can no longer resolve the named worker; Caption checks process and pane evidence.

## State interpretation

- working is not proof of progress.
- blocked always requires inspection; never send approval keys blindly.
- unknown is not success.
- idle/done means ready for input, not that acceptance criteria passed.
- missing means unavailable, not necessarily crashed until process/pane evidence is checked.
- suspected_error is a hint, not a final diagnosis.
- only Caption can decide retry, reassign, integrate, ask the user, or mark the task verified.

## Event delivery

The Supervisor writes the event JSON first, then:
1. sends a Herdr notification with request/done sound according to severity;
2. submits one compact event pointer to the parent pane with herdr agent prompt.

If the parent prompt fails, the event file remains available and the notification is still attempted. Repeated identical states are deduplicated in supervisor.json.
