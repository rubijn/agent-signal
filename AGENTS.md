# AGENTS.md

Instructions for AI agents working in `rubijn/agent-signal`. Read this file in full before
changing anything. `CLAUDE.md` imports it and adds only Claude Code specifics.

## What this repo is

`agent-signal` shows one macOS notification when any coding agent (Claude Code, Codex, Gemini
CLI, OpenCode, or any CLI through a wrapper) asks a question or finishes its turn. It is a public
repository, at the design stage: ADR 0001 is proposed and no code exists yet.

## Commands

None yet. The first commands come with the v1 (ADR 0001, Tasks).

## Where things are

| Path | Role |
| --- | --- |
| `README.md` | What the tool does, for a person who finds the repository. |
| `docs/adr/` | Architecture decision records: `NNNN-slug.md`, each with a `Tasks` checklist. An unticked task is not built. |
| `.ai/` | Working material of agents, versioned: see [`.ai/README.md`](.ai/README.md). Hidden in Finder and skipped by some tools; read it from here. |

## Decided and built

The ADRs are the reference; this table summarises them. Where it disagrees with an ADR, the ADR
wins and this table needs fixing.

| Topic | ADR | Built now? |
| --- | --- | --- |
| What agent-signal is: one command, adapters per agent, a wrapper, macOS delivery, an event log | 0001 | No (proposed, 0/10) |

## Rules

- **Public repository.** No organisation name, internal host, internal repository name, account
  or personal detail in code, docs, fixtures, commit messages, branch names, issues or pull
  requests. Examples use fictional projects.
- **Never touch the user's agent files without asking.** `install` and `uninstall` show the
  diff of every file they change (`~/.claude/settings.json`, `~/.codex/config.toml`, the
  OpenCode and Gemini CLI configuration) and wait for a yes. Tests use a temporary home.
- **Fail silent.** A hook must never break or slow the agent: `emit` returns fast, exits 0 when
  delivery fails, and logs the failure instead.
- **No secret** in a file or a log; the notification text carries no command output.
- Branches: `git switch --no-track -c <branch> origin/main`, push with an explicit refspec, one
  pull request per change, Conventional Commits.
