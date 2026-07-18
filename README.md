# FleetBar

macOS menu bar app that tracks a local AI-agent fleet running in tmux — Claude Code,
Codex, Kimi — with per-window **process-tree** resource accounting and a crash
envelope derived from a real 2026-07-17 Jetsam OOM post-mortem.

Built because ~20 unreaped agent sessions + local LLM servers once drained the
battery 100%→14% and Jetsam-killed a 48 GB MacBook Pro.

## What it shows

- Menu bar: `● <agents> · <fleet RSS>` — symbol changes with envelope state
  (`circle.fill` green, `exclamationmark.circle.fill` yellow, `flame.fill` red)
- Per tmux window: harness (C/Cx/K), live state (working / waiting / idle shell),
  RSS + CPU of the **whole pane process tree** — MCP server children included.
  Grouped `v-*` viewer sessions dedupe into one row per real window.
- Header: RAM free %, swap, AC/battery, local-LLM RSS, envelope `n/max agents`

## Envelope (EnvelopeEngine.swift)

| Context | Green | Yellow | Red |
|---|---|---|---|
| AC, no local LLM | ≤8 agents | 9–10 | >10 |
| AC + local LLM | ≤4 | 5–6 | >6 |
| Battery | ≤2 and no LLM servers | — | >2 or any LLM |
| Memory free <10% | — | — | always red |
| Swap >4 GB | — | always yellow (stale-swap warn) | — |

## Actions

- **Focus** — selects the window in its viewer sessions and raises Ghostty
- **Reap** — kills a window by exact name; `claude-home`, `Codex-home`,
  `infra-home` are protected; attached windows refuse unless forced
- **Reap idle** — bulk-reap bare-shell (finished-but-unreaped) windows
- **Kill LLM servers** — llama-server / llama-cli / ollama / Ollama / LM Studio
- **Restore fleet…** — scans `~/.claude/projects`, `~/.codex/sessions`,
  `~/.kimi-code/session_index.jsonl` for sessions active in the last 24h and
  respawns selected ones staggered (3s apart, `env -u CLAUDECODE`, Kimi
  `session_` prefix preserved, `<teammate-message` transcripts skipped)

## Build / install

```sh
swift build          # or swift test for the suite
./Scripts/bundle.sh  # release build → FleetBar.app (LSUIElement, ad-hoc signed)
./Scripts/install.sh # → ~/Applications + LaunchAgent io.github.crimsonsithria.fleetbar
```

`FleetBar --dump` prints one JSON snapshot + envelope to stdout (headless
verification seam; phase 2 publishes this to Supabase for the cloud fleet).

## Architecture

SwiftUI `MenuBarExtra` (SwiftPM executable, no xcodeproj). Pure parsers
(`TmuxInventory`, `ProcessTree`, `VitalsParser`) fed by one `ps` snapshot +
`tmux list-panes`; `FleetBackend` protocol is the cloud seam — v1 ships
`LocalTmuxBackend`, phase 2 adds `SupabaseBackend` (optional remote backend).
No third-party dependencies.
