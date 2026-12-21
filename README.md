# agent-signal

One macOS notification when any coding agent asks you a question or finishes its turn, whatever
app you are in.

You run several agents at once (Claude Code, Codex, Gemini CLI, OpenCode, or any other CLI) in
terminals you are not looking at. Each of them knows when it waits for you, but each says it in
its own way. `agent-signal` turns all of those signals into the same notification, so that you
come back when you are needed, and only then.

> Status: design. Nothing is built yet; the design is in
> [`docs/adr/0001-what-agent-signal-is.md`](docs/adr/0001-what-agent-signal-is.md).

## How it works (planned)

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
