# AGENTS.md

Instructions for AI agents working in `rubijn/agent-signal`. Read this file in full before
changing anything. `CLAUDE.md` imports it and adds only Claude Code specifics.

## What this repo is

`agent-signal` shows one macOS notification when any coding agent (Claude Code, Codex, Gemini
CLI, OpenCode, or any CLI through a wrapper) asks a question or finishes its turn. It is a public
repository. The first version covers Claude Code only; the rest of ADR 0001 is not built yet.
**Paused on 2026-12-22**: read "State at the pause" in ADR 0001 before going on.

## Commands

```bash
swift build                  # debug build
swift test                   # unit tests, needs Xcode
swift build -c release       # the executable: $(swift build -c release --show-bin-path)/agent-signal
```

With the Command Line Tools only, `swift test` does not find the macros of Swift Testing. Add
`-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.
If system modules fail to build, unset `CPATH`.

Run the tests before every pull request: the CI runs only on demand (`gh workflow run ci.yml
--ref <branch>`), for example before a release.

To try the tool without touching real files, set `HOME` and `XDG_STATE_HOME` to a temporary folder.

## Where things are

| Path | Role |
| --- | --- |
| `README.md` | What the tool does, for a person who finds the repository. |
| `Sources/AgentSignalCore/` | All the code: `CLI` (commands), `Event`, `Store` (log, merging, failures), `Watcher`, `Notifier`, `Presence` (quiet mode), `Focus` (click on a notification), `ClaudeCode` (hooks and settings), `JSONTree` (order-preserving JSON). |
| `Sources/agent-signal/` | The entry point of the executable. |
| `Tests/` | Unit tests. |
| `docs/adr/` | Architecture decision records: `NNNN-slug.md`, each with a `Tasks` checklist. An unticked task is not built. |
| `.ai/` | Working material of agents, versioned: see [`.ai/README.md`](.ai/README.md). Hidden in Finder and skipped by some tools; read it from here. |

## Decided and built

The ADRs are the reference; this table summarises them. Where it disagrees with an ADR, the ADR
wins and this table needs fixing.

| Topic | ADR | Built now? |
| --- | --- | --- |
| What agent-signal is: one command, adapters per agent, a wrapper, macOS delivery, an event log | 0001 | In part (accepted, 5/11, paused): `emit`, quiet mode, Claude Code, `install`, event log, `watch` |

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
