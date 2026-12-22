# agent-signal

One macOS notification when any coding agent asks you a question or finishes its turn, whatever
app you are in.

You run several agents at once (Claude Code, Codex, Gemini CLI, OpenCode, or any other CLI) in
terminals you are not looking at. Each of them knows when it waits for you, but each says it in
its own way. `agent-signal` turns all of those signals into the same notification, so that you
come back when you are needed, and only then.

> Status: **paused** (2026-12-22). First version, for Claude Code only. Detection and the event log
> work; a click on a notification does not reliably bring the agent back, which needs our own
> app. That app, the other agents and `wrap` are planned in
> [`docs/adr/0001-what-agent-signal-is.md`](docs/adr/0001-what-agent-signal-is.md).

## Install

There is no release yet: build it with Swift 6 (macOS 13 or later), and put it in a folder that
stays, because the hooks keep its path.

```bash
swift build -c release
mkdir -p ~/.local/bin
cp "$(swift build -c release --show-bin-path)/agent-signal" ~/.local/bin/
~/.local/bin/agent-signal emit --agent demo --kind question   # shows a notification
~/.local/bin/agent-signal install                             # shows the diff, then asks
```

`agent-signal uninstall` removes the hooks, and only them.

Install `terminal-notifier` 3 or later too (`brew install terminal-notifier`): a click on a
notification then brings back the terminal and, inside herdr or tmux, the pane of the agent.
Without it, or when it fails, notifications go through `osascript`, and a click opens Script
Editor.

macOS must ask once for the permission of `terminal-notifier`, which it may refuse to do from a
terminal. Start it as an application, then answer the question:

```bash
open -n "$(brew --prefix terminal-notifier)/terminal-notifier.app" --args -title agent-signal -message Hello
terminal-notifier -diagnose     # authorization must be granted
```

## Use

Claude Code sends a signal when it has waited about six seconds for an answer or an approval,
and when it finishes its turn. A turn that ends while a subagent still works is not a finish.

Nothing is shown when you are already looking: the terminal is the frontmost application and,
inside herdr or tmux, the pane of the agent is the active one. Tabs of other terminals are not
told apart yet. The signal is in the log either way.

```bash
agent-signal watch                       # new signals, as they arrive
agent-signal watch --since 2h --json     # the last two hours too, one JSON object per line
```

The log is `~/.local/state/agent-signal/events.jsonl` (or under `$XDG_STATE_HOME`). Delivery
failures are in `errors.log`, next to it.

## How it works

The Claude Code adapter, `emit`, `install` and `watch` exist; the rest is planned.

```text
Claude Code hooks ─┐
Codex notify ──────┤
Gemini CLI hooks ──┼─► agent-signal emit --agent A --kind question|done ─► macOS notification
OpenCode plugin ───┤
any CLI (wrap) ────┘
```

- **One command**, `agent-signal emit`, called by every agent through its own mechanism.
- **Adapters** for each agent, installed by `agent-signal install` after showing the diff of every
  file it touches.
- **`agent-signal wrap -- <command>`** for agents without hooks: it watches the terminal bell,
  OSC 9 / OSC 777 notifications and idle output.
- **An event log**, `agent-signal watch`: every signal is also a JSON line that any other
  program can follow.
- **Delivery**: first `terminal-notifier`, later a small menu bar app that lists the agents
  waiting for you and brings the right terminal back on click.

## Licence

MIT, see [`LICENSE`](LICENSE).
