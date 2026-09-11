<p align="center">
  <img src="./images/tapirs-logo.png" alt="Tapirs logo" width="128">
</p>

<h1 align="center">Tapirs</h1>

Tapirs is a tiny native macOS menu bar app for watching AI coding quota limits.

It is designed for one focused job: show the most constrained quota across the Claude and Codex accounts you add, then reveal the full 5-hour and weekly breakdown when clicked.

Status: direct-auth MVP implementation.

<p align="center">
  <img src="./images/tapirs-example.png" alt="Tapirs popover showing remaining Claude and Codex quotas across multiple accounts" width="412">
</p>

## Install

Tapirs requires macOS 13 or later and supports both Apple Silicon and Intel Macs.

1. Download the latest `Tapirs-<version>.dmg` from [GitHub Releases](https://github.com/devgony/tapirs/releases/latest).
2. Open the DMG and drag `Tapirs.app` to `Applications`.
3. Launch Tapirs and add Claude or Codex accounts from Settings.

Current GitHub Release builds use ad-hoc code signing and are not notarized yet. If macOS blocks the first launch, approve Tapirs in `System Settings` -> `Privacy & Security`, then open it again. Developer ID signing and notarization are planned for a later release.

## Why Tapirs

Claude Code and Codex quota windows are easy to miss when you use more than one account. Tapirs keeps the most important signal in the menu bar without turning quota tracking into a dashboard.

The menu bar should stay quiet most of the time. When a quota window gets low, Tapirs should make that visible immediately.

## Core Idea

Tapirs tracks quota windows for every enabled account:

```text
Claude (Personal)  5h, 1w
Codex (Work)       5h, 1w
Codex (Personal)   5h, 1w
```

The menu bar shows only the lowest remaining percentage across all known windows.

```text
09
```

That means the most constrained quota window has 9% left. Click the menu bar item to see which account and window produced that value.

## Menu Bar Behavior

The displayed value is computed as:

```text
min(
  Claude (Personal) 5h,
  Claude (Personal) 1w,
  Codex (Work) 5h,
  Codex (Work) 1w,
  Codex (Personal) 5h,
  Codex (Personal) 1w
)
```

Example:

```text
Claude (Personal)  5h 82%   1w 41%
Codex (Work)       5h 55%   1w 77%
Codex (Personal)   5h 09%   1w 31%
```

Menu bar:

```text
09
```

## Popover

Clicking the menu bar item opens a compact popover:

```text
Tapirs

Most constrained
Codex (Personal) 5h    09% left    07/04 20:05

Claude (Personal)
5h 82% left   07/04 14:20
1w 41% left   07/08 00:00

Codex (Work)
5h 55% left   07/04 18:12
1w 77% left   07/09 00:00

Codex (Personal)
5h 09% left   07/04 20:05
1w 31% left   07/10 00:00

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
| Unknown   | No readable data | `--`                             |

Notifications should be sent when a quota window first crosses warning, critical, or exhausted thresholds, and when a window resets.

## Data Sources

### Near-real-time refresh strategy

Tapirs combines event-driven updates with conservative polling so the menu bar follows active coding sessions closely without repeatedly hitting provider usage endpoints.

| Path | Trigger | Refresh behavior |
| ---- | ------- | ---------------- |
| Claude Code live | Every completed Claude response | Reads the `rate_limits` values delivered to the status line and updates Tapirs without another usage API request |
| OpenCode live | OpenCode `session.idle` | Refreshes Codex immediately with a 10-second minimum interval; refreshes Claude when its 5-minute minimum interval has elapsed |
| Codex activity | Changes under `~/.codex` | Waits for activity to settle for 2 seconds, then refreshes with a 10-second minimum interval without reading transcripts |
| Periodic fallback | No supported tool or no recent activity | Refreshes Claude every 5 minutes and Codex every 30 seconds |

Refreshes are isolated by provider, so a Claude cooldown does not delay Codex and a Codex refresh does not replace newer Claude values. Live Claude samples merge only the windows they contain, and the last successful quota remains visible when a request fails.

The Claude usage endpoint has extra protection because repeated requests can produce HTTP 422 or 429 responses. Tapirs normally limits those requests to one every 5 minutes. Consecutive throttle responses increase the cooldown to 15, 30, and then 60 minutes; a successful response resets the interval to 5 minutes. Existing configs that still contain the old 10-minute default are migrated to 5 minutes when loaded.

### Claude Code

Tapirs reads Claude account quota with locally available OAuth credentials, then fetches server-side usage data with `URLSession`.

For near-real-time updates with Claude Code 2.1.80 or later, click `Claude Code` for one Claude account in Tapirs Settings. Tapirs registers a Claude Code status line collector that receives the 5-hour and 7-day rate-limit values after each Claude response. If a status line command already exists, Tapirs preserves its configuration and forwards the same input and output through it. Disabling `CC Live` restores the previous status line configuration.

The direct usage endpoint remains a fallback and reconciliation source. While Tapirs is running, it calls the endpoint no more than once every 5 minutes under normal operation. An HTTP 422 or 429 response starts the adaptive cooldown described above while the last successful values remain visible.

The default lookup order is:

- `CLAUDE_CODE_OAUTH_TOKEN`
- `ANTHROPIC_AUTH_TOKEN`
- `~/Library/Application Support/Tapirs/claude-auth.json`
- configured macOS Keychain service names

Use `Settings` -> `Add` -> `Claude`, set an account name, then click `Connect` to create a Tapirs-managed OAuth token file without running the Claude CLI. Claude's web flow shows a code after sign-in; paste that code into Tapirs to finish.

Claude account metadata such as organization UUID is read from `~/.claude.json` when needed.

### OpenCode

Tapirs also supports Claude and Codex sessions run through OpenCode; Claude Code does not need to be installed. Click `OpenCode` in Tapirs Settings to install a small global plugin at:

- `~/.config/opencode/plugins/tapirs-live.js`

The plugin listens only for OpenCode's `session.idle` event and signals the running Tapirs app after a response. It does not read prompts, responses, transcripts, or credentials. Restart OpenCode after enabling the plugin if OpenCode is already running.

OpenCode does not include provider quota values in that event. Tapirs therefore refreshes Codex immediately, subject to a 10-second minimum interval, and refreshes Claude only when at least 5 minutes have passed since the previous Claude request. This keeps OpenCode-driven Claude usage responsive while retaining throttle protection.

Disabling `OpenCode Live` removes the plugin only when it still matches the file Tapirs installed. A pre-existing plugin at the same path is never overwritten, and a plugin edited after installation is preserved.

Both live integrations are optional. If Claude Code and OpenCode are absent, disabled, or not running, Claude still refreshes on the 5-minute fallback timer. Codex continues its independent 30-second polling and activity-based refresh because its usage endpoint does not have the same restriction.

### Codex

Tapirs tracks Codex accounts by reading per-account auth JSON files directly and calling ChatGPT/Codex usage endpoints.

Codex usage is refreshed independently from Claude. Tapirs polls every 30 seconds and watches `~/.codex` for filesystem activity without reading transcript contents. After Codex activity settles for 2 seconds, Tapirs requests a fresh usage snapshot, with a 10-second minimum interval between activity-triggered requests.

Tapirs-managed Codex accounts use auth files like:

- `~/Library/Application Support/Tapirs/codex-xxxxxxxx-auth.json`

Use `Settings` -> `Add` -> `Codex`, set an account name, then click `Connect` to open the OpenAI web auth flow and save tokens directly. Tapirs reads `tokens.access_token` and `tokens.account_id` from those auth files. The account id is sent as `ChatGPT-Account-Id`.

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
- `09` style lowest-quota display
- Claude 5h and 1w quota
- Dynamic Claude and Codex accounts with 5h and 1w quota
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

The repository contains a Swift Package with two targets:

- `TapirsCore`: quota models, config loading, direct auth resolution, usage response parsing, local snapshot parsing, threshold calculation, and notification dedupe policy
- `Tapirs`: AppKit menu bar app with an `NSStatusItem`, SwiftUI popover, refresh timer, macOS notifications, and launch-at-login hook

The default `claude` and `codex` providers make direct authenticated requests. The `localSnapshot` provider still exists for debugging or fallback config, but it is no longer the default data source.

## Build and Test

Common development commands:

```sh
make test       # Run the test suite
make run        # Run Tapirs from source
make build      # Build the signed app bundle
make dmg        # Build a distributable DMG
make install    # Build and install to /Applications
make reinstall  # Install, stop the old app, and launch the new app
make release    # Select a major, minor, or patch release and publish its tag
```

The bundle is written to:

```text
.build/Tapirs.app
.build/Tapirs-0.1.0.dmg
```

Running `make release` prompts for a major, minor, or patch version bump, runs the test suite, and pushes the resulting version tag. Pushing a version tag such as `v0.1.0` runs the release workflow, builds a universal DMG, and uploads it with a SHA-256 checksum to GitHub Releases.

## Configuration

On first launch, Tapirs creates:

```text
~/Library/Application Support/Tapirs/config.json
```

New configs start with an empty account list. Add accounts from the settings window:

```text
Claude  direct OAuth usage lookup
Codex   direct OAuth usage lookup
```

An example config is available at `Examples/tapirs-config.json`.

To force a snapshot-only account, set that account's `provider` to `localSnapshot` and set `snapshotPath`.

## Built-In OAuth Login

Tapirs includes OAuth flows for Claude and Codex:

1. Open the Tapirs popover.
2. Click the gear icon.
3. Click `Connect` or `Reconnect` for an account.
4. Complete the web sign-in in the browser.
5. For Claude, paste the code shown by the Claude page back into Tapirs.

Tapirs uses PKCE, exchanges the authorization code itself, and writes the resulting token JSON to the account's Tapirs-managed auth path. Codex uses a one-shot loopback callback server. Claude uses Anthropic's code page and a paste-back prompt. Tapirs does not invoke `claude`, `codex`, or any other CLI during login.

Claude OAuth token requests use Anthropic's JSON token endpoint format. Codex OAuth uses a loopback callback on `http://localhost:1455/auth/callback`, matching the Codex CLI redirect URI, and token requests use the standard form-encoded format.

### Token Refresh

Tapirs refreshes an access token about a minute before it expires. Both providers issue a new refresh token with every successful refresh and reject the previous one, so Tapirs coalesces refreshes per account: when several triggers fire at once they share a single token request instead of each spending the same refresh token.

A refresh token that the provider reports as expired, revoked, or unknown cannot be recovered, so that account shows `Sign-in expired; reconnect in Settings` until you click `Reconnect`. Other refresh failures, such as throttling, keep the last successful quota and retry on the next cycle.

If a refresh succeeds but its token file cannot be written, the rotated token is already spent and the next refresh would fail, so Tapirs keeps serving quota from the token it just received and shows `Credentials could not be saved; reconnect in Settings`.

## Direct Auth Config

Each account can override its direct connection and OAuth settings:

```json
{
  "provider": "codex",
  "direct": {
    "authPaths": [
      "~/Library/Application Support/Tapirs/codex-work-auth.json"
    ],
    "accessTokenPath": "tokens.access_token",
    "accountIDPath": "tokens.account_id",
    "baseURL": "https://chatgpt.com/backend-api",
    "quotaPaths": [
      "/api/codex/usage",
      "/codex/usage",
      "/wham/usage"
    ],
    "oauth": {
      "authorizationURL": "https://auth.openai.com/oauth/authorize",
      "tokenURL": "https://auth.openai.com/oauth/token",
      "clientID": "app_EMoamEEZ73f0CkXaXp7hrann",
      "redirectHost": "localhost",
      "redirectPort": 1455,
      "redirectPath": "/auth/callback",
      "scopes": [
        "openid",
        "profile",
        "email",
        "offline_access",
        "api.connectors.read",
        "api.connectors.invoke"
      ]
    }
  }
}
```

Tapirs never prints tokens, refresh tokens, cookies, or API keys. Endpoint failures are shown as safe status text such as `No OAuth token found`, `Usage endpoint returned HTTP 403`, or `Sign-in expired; reconnect in Settings`.

## Snapshot Format

Snapshot files are optional and are used only when an account uses `provider: "localSnapshot"`.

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

Tapirs also accepts snake_case fields such as `remaining_percent`, `reset_at`, and `observed_at`. Missing or unreadable snapshots are shown as `--` / unknown instead of inventing quota values.

## Logo

The logo shows a tapir draped over a horizontal branch that subtly resembles a macOS menu bar, watching a small AI robot below. The image is intended to capture the product mood: quiet, watchful, and focused on AI agents without becoming a noisy monitoring dashboard.

## Disclaimer

Tapirs is not affiliated with Anthropic, OpenAI, Claude, or Codex. It is intended to read the user's own local account and quota information.
