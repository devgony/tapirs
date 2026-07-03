# Tapirs

![Tapirs logo](./images/tapirs-logo.png)

Tapirs is a tiny native macOS menu bar app for watching AI coding quota limits.

It is designed for one focused job: show the most constrained quota across one Claude Code account and two Codex accounts, then reveal the full 5-hour and weekly breakdown when clicked.

Status: local-snapshot MVP implementation.

## Why Tapirs

Claude Code and Codex quota windows are easy to miss when you use more than one account. Tapirs keeps the most important signal in the menu bar without turning quota tracking into a dashboard.

The menu bar should stay quiet most of the time. When a quota window gets low, Tapirs should make that visible immediately.

## Core Idea

Tapirs tracks six quota windows:

```text
Claude   5h, 1w
Codex A  5h, 1w
Codex B  5h, 1w
```

The menu bar shows only the lowest remaining percentage across all six windows.

```text
T 09
```

That means the most constrained quota window has 9% left. Click the menu bar item to see which account and window produced that value.

## Menu Bar Behavior

The displayed value is computed as:

```text
min(
  Claude 5h,
  Claude 1w,
  Codex A 5h,
  Codex A 1w,
  Codex B 5h,
  Codex B 1w
)
```

Example:

```text
Claude   5h 82%   1w 41%
Codex A  5h 55%   1w 77%
Codex B  5h 09%   1w 31%
```

Menu bar:

```text
T 09
```

## Popover

Clicking the menu bar item opens a compact popover:

```text
Tapirs

Most constrained
Codex B 5h    09% left    resets 20:05

Claude
5h 82% left   resets 14:20
1w 41% left   resets Jul 08

Codex A
5h 55% left   resets 18:12
1w 77% left   resets Jul 09

Codex B
5h 09% left   resets 20:05
1w 31% left   resets Jul 10

Last refresh 2m ago
Refresh
Quit
```

## Alerts

Tapirs uses the lowest remaining quota as the main health signal.

| State     | Condition        | Behavior                         |
| --------- | ---------------- | -------------------------------- |
| Normal    | 31% or more      | Default menu bar color           |
| Warning   | 11% to 30%       | Orange menu bar state            |
| Critical  | 1% to 10%        | Red menu bar state               |
| Exhausted | 0%               | Red state and macOS notification |
| Unknown   | No readable data | `T --`                           |

Notifications should be sent when a quota window first crosses warning, critical, or exhausted thresholds, and when a window resets.

## Data Sources

### Claude Code

Tapirs should read Claude Code account quota from the OAuth credentials Claude Code stores in the macOS Keychain, then fetch server-side usage data.

This is preferred because Claude plan limits can be shared across Claude Code, Claude Desktop, and claude.ai.

### Codex

Tapirs should track two Codex accounts. Codex does not currently provide the same simple public usage API boundary, so the MVP should start with account-specific quota snapshots.

Possible sources:

- CodexBar-compatible local quota snapshots
- Codex local session logs containing rate limit events
- Codex app local SQLite/header snapshots
- A small Tapirs-managed account snapshot format

The first implementation should favor the most reliable local snapshot source and clearly show when Codex data is stale.

## Privacy

Tapirs should be local-first.

- Do not upload quota data.
- Do not display tokens, refresh tokens, cookies, or API keys.
- Do not log sensitive authentication material.
- Mask account email addresses when shown.
- Keep account switching out of the MVP.

## MVP Scope

Included:

- Native macOS menu bar app
- `T 09` style lowest-quota display
- Claude 5h and 1w quota
- Two Codex accounts with 5h and 1w quota
- Compact popover with all tracked windows
- Warning, critical, and exhausted states
- macOS notifications
- Manual refresh
- Login at startup

Not included:

- Token usage analytics
- Cost tracking
- Project-level reports
- Charts
- Cloud sync
- Team features
- Windows or Linux support

## Technology

Tapirs should be built as a Swift macOS app.

Likely APIs:

- `NSStatusItem` for the menu bar item
- `NSPopover` for the detailed view
- Keychain Services for local credential access
- `URLSession` for usage refreshes
- `UserNotifications` for threshold alerts
- `ServiceManagement` for launch-at-login support

## Product Requirements

The full Korean PRD is available in [tapirs-prd.md](./tapirs-prd.md).

## Current Implementation

The repository now contains a Swift Package with two targets:

- `TapirsCore`: quota models, config loading, local snapshot parsing, threshold calculation, and notification dedupe policy
- `Tapirs`: AppKit menu bar app with an `NSStatusItem`, SwiftUI popover, refresh timer, macOS notifications, and launch-at-login hook

The first provider reads local JSON quota snapshots for Claude, Codex A, and Codex B. This keeps the MVP useful without storing or printing OAuth tokens. Direct Claude/Codex endpoint integration can be added behind the same provider boundary after the exact quota sources are verified.

## Build and Test

Run the test suite:

```sh
swift test
```

Run the app directly during development:

```sh
swift run Tapirs
```

Build an ad-hoc signed menu bar app bundle:

```sh
./scripts/build-app.sh
```

The bundle is written to:

```text
.build/Tapirs.app
```

## Configuration

On first launch, Tapirs creates:

```text
~/Library/Application Support/Tapirs/config.json
```

The default config tracks:

```text
~/Library/Application Support/Tapirs/claude-quota.json
~/Library/Application Support/Tapirs/codex-a-quota.json
~/Library/Application Support/Tapirs/codex-b-quota.json
```

An example config is available at `Examples/tapirs-config.json`.

## Snapshot Format

Each account snapshot can use this shape:

```json
{
  "observedAt": "2026-07-04T11:00:00Z",
  "windows": {
    "5h": {
      "remainingPercent": 9,
      "resetAt": "2026-07-04T20:05:00Z"
    },
    "1w": {
      "remainingPercent": 31,
      "resetAt": "2026-07-10T00:00:00Z"
    }
  }
}
```

Tapirs also accepts snake_case fields such as `remaining_percent`, `reset_at`, and `observed_at`. Missing or unreadable snapshots are shown as `T --` / unknown instead of inventing quota values.

## Logo

The logo shows a tapir draped over a horizontal branch that subtly resembles a macOS menu bar, watching a small AI robot below. The image is intended to capture the product mood: quiet, watchful, and focused on AI agents without becoming a noisy monitoring dashboard.

## Disclaimer

Tapirs is not affiliated with Anthropic, OpenAI, Claude, or Codex. It is intended to read the user's own local account and quota information.
