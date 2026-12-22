# ADR 0001 — What agent-signal is

- **Status:** Accepted
- **Date:** 2026-12-21, accepted 2026-12-22
- **Depends on:** —

## Context

A developer runs several coding agents at once, each in a terminal they are not looking at. An
agent that waits for an answer or an approval stays blocked until someone happens to look; an
agent that finished leaves its result unread. Each agent can already say "I need you" or "I am
done", but each in its own way:

| Agent | Waiting for the user | Turn finished | Mechanism |
| --- | --- | --- | --- |
| Claude Code | `Notification` hook (permission or question, after about 6 s without an answer) | `Stop` hook | `settings.json` hooks, JSON on stdin |
| Codex CLI | approval requests (terminal notifications) | `notify` program, called with a JSON `agent-turn-complete` | `config.toml` |
| Gemini CLI | hooks, to check against the installed version | hooks, to check against the installed version | `settings.json` |
| OpenCode | plugin event on permission requests | plugin event when the session goes idle | JS plugin |
| any other CLI | terminal bell, OSC 9 / OSC 777 | idle output | none |

Tools exist that cover part of this (menu bar apps for one agent, notifiers tied to one
multiplexer). None found covers any CLI agent through a wrapper and any terminal.

## Decision

1. **One entry point.** `agent-signal emit --agent <name> --kind question|done [--project <dir>]
   [--message <text>] [--source <terminal id>]`. It returns in well under a second, exits 0 even
   when delivery fails, and logs failures to a file under the user's state directory.
2. **Adapters per agent**, each a few lines that call `emit`: Claude Code hooks, Codex
   `notify`, Gemini CLI hooks, an OpenCode plugin. `agent-signal install [--agent A]` writes
   them only after showing the diff of each file and getting a yes; `uninstall` removes exactly
   what `install` wrote: between markers where the format has comments, and by the command of
   the hook in JSON, which has none. The hooks of Claude Code call `agent-signal hook
   claude-code`, which reads their JSON input and does the same as `emit`.
3. **A wrapper for the rest.** `agent-signal wrap -- <command>` runs the agent in a
   pseudo-terminal, passes everything through, and emits `question` on a terminal bell or an
   OSC 9 / OSC 777 notification and `done` when the process exits; an idle timeout is opt-in.
4. **Delivery on macOS.** v1 uses `terminal-notifier` when installed and working, else `osascript`. The
   notification names the agent and the project, with one sound for a question and another
   for done. Identical signals within a short window are merged. Through `terminal-notifier`, a
   click brings the terminal application back, and the herdr or tmux pane; `osascript` cannot. v2 is a menu bar app that
   lists the agents waiting and brings the right terminal window, tab or multiplexer pane back
   on click; `emit` then talks to it, with the v1 path as a fallback.
5. **Quiet when you are there.** No notification when the terminal that sent the signal is the
   frontmost window. Inside a multiplexer that can say which pane is active (herdr, tmux), the
   pane must be the active one too; elsewhere the frontmost application is enough (v2: the
   exact tab). In doubt, the notification is shown.
6. **An event log anyone can follow.** Every signal `emit` receives is also appended, one JSON
   object per line, to `events.jsonl` in the user's state directory (`$XDG_STATE_HOME` or
   `~/.local/state`, under `agent-signal/`): time, agent, kind, project, message, source. The
   log is the public interface of the tool, kept stable across versions. `agent-signal watch
   [--since <time>] [--json]` prints the new events as they arrive, so that a dashboard, a
   status bar or another agent session can show them. The log is rotated by size and holds no
   command output.
7. **Standard tooling.** A single small executable with no runtime to install beyond what macOS
   ships, distributed through GitHub releases and a Homebrew tap. The language is Swift: its
   runtime is part of macOS, and the menu bar app (v2) needs it anyway.
8. **A reduced first version.** Notification, Claude Code and the event log come first, to be
   used for real; the other agents, the wrapper and the quiet mode follow.

## Rejected options

- **Using an existing tool as is** — the closest ones are bound to one agent or one
  multiplexer; the wrapper and any-terminal support are the point of this project.
- **`osascript` only** — notifications are attributed to Script Editor, cannot bring a terminal
  back and are easily hidden.
- **A long-running daemon in v1** — more to install and to keep alive for a first version that
  works without one.

## Consequences

Every agent gets the same signal with one small adapter, and any other program can follow the
signals through the event log without knowing the agents. The user's agent configuration files
are changed, which is why `install` always shows the diff. The menu bar app (v2) needs code
signing and notarisation to install without a Gatekeeper warning; until then the CLI path is the
supported one. The Gemini CLI and OpenCode event names must be checked against their current
versions before their adapters are written.

## State at the pause (2026-12-22)

- Signals of Claude Code, the event log, `watch`, `install` / `uninstall` and the quiet mode
  worked in real sessions.
- **The click is the open problem.** Through `osascript` it opens Script Editor.
  `terminal-notifier` 3.1.0 from Homebrew was refused by macOS when started from a terminal; the
  question came up only when it was started as an application, and ended as denied. A click was
  never seen working. `agent-signal focus` is written, but tested only up to the shell command.
- **To resume:** start with a minimal app of our own (`UserNotifications`, ad hoc signature) and
  check two things before anything else: that macOS asks for the permission, and that a click
  runs `agent-signal focus`. The menu bar list comes after.

## Tasks

- [x] Choose the implementation language (single executable, nothing to install on macOS): Swift.
- [x] `agent-signal emit` with `terminal-notifier` and `osascript` delivery, merging and logging.
- [x] Claude Code adapter (`Notification`, `Stop`) and `install` / `uninstall` with diff.
- [ ] A minimal app of our own for the notification and its click (first task when resuming).
- [ ] Codex adapter (`notify`), without replacing a `notify` program already set; find how to get
  its approval requests.
- [ ] OpenCode adapter (plugin), event names checked against the current version.
- [ ] Gemini CLI adapter, hook names checked against the current version.
- [ ] `agent-signal wrap -- <command>` (bell, OSC 9 / OSC 777, exit).
- [x] Quiet when the sending terminal is frontmost, and its herdr or tmux pane active.
- [x] Event log `events.jsonl` and `agent-signal watch`.
- [ ] Release `v0.1.0` with a Homebrew tap.
