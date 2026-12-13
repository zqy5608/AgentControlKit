---
name: codex-conversation-backup
description: Back up Codex conversations through the AgentControlKit CLI. Use when the user asks Codex to back up one conversation, a project, all conversations, configure backup destination, or inspect backup status.
---

# Codex Conversation Backup

Use this skill from the `AgentControlKit` repository when the task is to back up or restore Codex conversations.

## Workflow

1. Run from the AgentControlKit repo root.
2. Prefer the repo wrapper script so the built CLI and installed CLI can both be used:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh status
```

3. Back up a single Codex conversation when the user gives a session/thread id:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh session <session-id>
```

4. Back up all visible Codex conversations under a project path:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh project /path/to/project
```

5. Back up every visible Codex conversation:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh all
```

6. Configure the shared App/CLI backup settings:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh config set --enabled on --destination "$HOME/Downloads/AgentControlCodexBackups" --mode interval --schedule-interval 1 --schedule-unit week --schedule-weekday monday --schedule-time 09:00 --retention-days 90 --retention-max-size-gb 5
```

Set the automatic backup target scope through the same shared config:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh config set --scope project --scope-projects /path/to/project,/path/to/another-project
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh config set --scope session --scope-sessions <session-id>,<another-session-id>
```

List available backup points:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh snapshots
```

Restore a backup point so the conversation appears in Codex Desktop again:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh restore <snapshot-path-or-manifest-path>
```

Restore only selected sessions from a multi-session snapshot:

```bash
./plugins/agent-control-backup/scripts/backup-codex-conversations.sh restore <snapshot-path-or-manifest-path> --session-ids <session-id>,<another-session-id>
```

## Options

- Add `--destination <path>` to override the saved backup path for one run.
- Add `--no-raw` when the user only wants Markdown and JSON metadata.
- Use `config set --enabled on|off` as the shared backup master switch. When off, manual, timed, and completion/failure backups are disabled.
- Backups are snapshot-style for users, while raw JSONL is stored as SHA256-addressed compressed blobs so unchanged conversations are reused across snapshots.
- Use `config set --mode off|interval|on-completion` for automatic backup mode.
- Use `config set --scope all|session|project` to choose whether timed backups target every conversation, selected conversations, or selected projects.
- Use `--scope-sessions <id,id>` with `--scope session`; use `--scope-projects <path,path>` with `--scope project`.
- Legacy single-value flags `--scope-session <session-id>` and `--scope-project <path>` remain supported.
- Use `config set --schedule-interval <n> --schedule-unit minute|hour|day|week|month|year --schedule-time HH:mm` for ReminderFlow-style timed backups.
- For natural calendar schedules, add `--schedule-weekday monday`, `--schedule-month-day 15`, or `--schedule-year 2026 --schedule-year-month 5 --schedule-year-day 14`.
- `config set --schedule "每天"` is still supported for natural schedule text compatibility. Supported examples include `每天`, `每周`, `每两天`, `每 3 小时`, and `every 2 days`.
- Use `config set --retention-enabled on|off --retention-days <n> --retention-max-session <n> --retention-max-project <n> --retention-max-all <n> --retention-max-size-gb <n>` for retention policy. The defaults are 90 days, 10 snapshots per conversation, 20 per project, 10 all-conversation snapshots, and 5GB total size.
- Use `snapshots` to list backup points with their manifest paths.
- Use `restore <snapshot-path-or-manifest-path>` to restore raw JSONL plus Codex Desktop index/state entries so restored conversations can appear in Codex.
- Use `restore ... --session-id <id>` or `restore ... --session-ids <id,id>` to restore selected conversations from a multi-session backup point.
- Use `prune --dry-run` to preview cleanup and `prune` to move selected old snapshots and orphan blobs to Trash.
- The default destination is `$HOME/Downloads/AgentControlCodexBackups`.

## Reporting

After backup finishes, report:

- scope
- number of conversations backed up
- new/reused raw blob counts
- backup directory
- manifest path
- automatic cleanup summary when retention removed old snapshots/blobs

After restore finishes, report:

- restored/skipped/conflicted session counts
- restored session file paths
- safety backup path for pre-restore Codex state files

## Safety

- Do not permanently delete existing backups; cleanup must move old snapshots/blobs to Trash.
- Restore is allowed to write Codex session/index/state files because that is what makes restored conversations visible in Codex Desktop.
- Restore should keep the safety backup path in the report so the user can roll back local Codex state if needed.
- If the destination is not writable, ask the user for a different path.
