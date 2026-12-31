# FleetBar

macOS menu bar app that tracks a local AI-agent fleet running in tmux — Claude Code,
Codex, Kimi — with per-window **process-tree** resource accounting and a crash
envelope derived from a real 2026-07-17 Jetsam OOM post-mortem.

Built because ~20 unreaped agent sessions + local LLM servers once drained the
battery 100%→14% and Jetsam-killed a 48 GB MacBook Pro.

## Requirements

- macOS 14.0+ (Sonoma or newer)
- Swift 6.0 / Xcode Command Line Tools (`swift build`, `swift test`, `codesign`)
- `tmux` (for fleet inventory and actions)
- [Ghostty](https://ghostty.org/) (optional; used by the **Focus** action)

## What it shows

- Menu bar: status symbol + agent count (`● <count>`) — kept compact to survive
  crowded or notched menu bars; the symbol carries envelope state (`circle.fill`
  green, `exclamationmark.circle.fill` yellow, `flame.fill` red).
- Dock mode (enabled by default): opens a translucent window with a Dock icon;
  also reachable via `open fleetbar://show`.
- Per tmux window: harness (`C` / `Cx` / `K`), live state (working / waiting /
  idle shell / infra), and RSS + CPU of the **whole pane process tree** — MCP
  server children included. Grouped `v-*` viewer sessions dedupe into one row
  per real window.
- Header: headline agent count, power-profile caption, capsule envelope gauge,
  RAM free %, swap used, AC/battery %, and local-LLM RSS when active.

## Envelope ([`EnvelopeEngine.swift`](Sources/FleetBar/EnvelopeEngine.swift))

| Context | Green | Yellow | Red |
|---|---|---|---|
| AC, no local LLM | ≤8 agents | 9–10 | >10 |
| AC + local LLM | ≤4 | 5–6 | >6 |
| Battery | ≤1 and no LLM servers | 2 (no LLM) | >2 or any LLM |
| Memory free <10% | — | — | always red |
| Swap >4 GB | — | always yellow (stale-swap warn) | — |

## Actions

- **Focus** — selects the window in its viewer sessions and raises Ghostty
- **Reap** — kills a window by exact name; `claude-home`, `Codex-home`,
  `infra-home` are protected; attached windows refuse unless forced
- **Reap idle** — bulk-reap bare-shell (finished-but-unreaped) windows
- **Kill LLM servers** — `llama-server` / `llama-cli` / `ollama` / `Ollama` / `LM Studio`
- **Restore fleet…** — scans `~/.claude/projects`, `~/.codex/sessions`,
  `~/.kimi-code/session_index.jsonl` for sessions active in the last 24h and
  respawns selected ones staggered (3s apart, `env -u CLAUDECODE`, Kimi
  `session_` prefix preserved, `<teammate-message` transcripts skipped)

## Build / install

```sh
git clone https://github.com/CrimsonSithria/FleetBar.git
cd FleetBar

swift build          # build debug executable
swift test           # run XCTest suite against Fixtures/
./Scripts/bundle.sh  # release build → FleetBar.app (ad-hoc signed)
./Scripts/install.sh # → ~/Applications + LaunchAgent io.github.crimsonsithria.fleetbar
```

`FleetBar --dump` prints one JSON snapshot + envelope to stdout (headless
verification seam; phase 2 can publish this to a remote backend).

To regenerate the 1024×1024 icon source PNG, run `swift Scripts/make-icon.swift`
(writes `/tmp/fleetbar-icon-1024.png`, which can then be packaged into
`Resources/AppIcon.icns` using `iconutil`).

### Uninstall

```sh
launchctl bootout "gui/$(id -u)/io.github.crimsonsithria.fleetbar" 2>/dev/null || true
rm -f ~/Library/LaunchAgents/io.github.crimsonsithria.fleetbar.plist
rm -rf ~/Applications/FleetBar.app
```

## Architecture

SwiftUI `MenuBarExtra` + optional Dock-mode `NSWindow` (SwiftPM executable, no
`.xcodeproj`). Pure parsers (`TmuxInventory`, `ProcessTree`, `VitalsParser`) fed
by one `ps` snapshot + `tmux list-panes`. The `FleetBackend` protocol is the
cloud seam — v1 ships `LocalTmuxBackend`, leaving room for an optional remote
backend publishing the same `Codable` `FleetSnapshot`. No third-party
dependencies.

## License

MIT — see [LICENSE](LICENSE).
