# SieveBar

A unified macOS 13+ menu bar app that monitors RSS and Atom feeds across **Fellowships**, **Scholarships**, **Remote & AI Jobs**, **Research Grants**, and custom channels—with optional **Jev (TypeSafe AI) Sieve** decision filtering and an optional zero-dependency **proxy relay**.

Derived from [GrantBar](https://github.com/stephenturner/grantbar) under GNU AGPL v3.0.

## Architecture

```mermaid
flowchart LR
    A[RSS & Atom Feeds] --> B[SieveManager]
    B --> C[Include / Exclude Keyword Filters]
    C --> D{Jev Sieve Mode?}
    D -- Off --> G[Menu Bar Popover & macOS Notifications]
    D -- Balanced / Strict --> E[JevSieveClient]
    E -- Direct Mode --> F[TypeSafe /v1/systemone]
    E -- Proxy Mode --> P[proxy/server.mjs or worker.js]
    P --> F
    F --> G
```

## Features

- **Multi-channel menu bar popover (`460 × 580`)**: Filter opportunities by channel (`All`, `Fellowships`, `Scholarships`, `Jobs`, `Grants`, or custom channels) and live text search.
- **Per-channel Jev Sieve (`POST /v1/systemone`)**: Uses TypeSafe's `noul` (`is_opportunity`), `choice` (`track`), and `score` (`fit`) primitives with customizable prompts, tracks, selection criteria, and **Balanced (≥ 60%)** / **Strict (≥ 80%)** / **Off** thresholds.
- **Direct or Proxy Engine**: Connect directly to `https://api.typesafe.ai/v1/systemone` via macOS Keychain, or point SieveBar at the included `proxy/` relay (`server.mjs` locally or `worker.js` on Cloudflare Workers) so your API key stays off client devices.
- **Native desktop notifications**: Builds a silent baseline on first launch and alerts when new matching opportunities arrive; clicking a single-item alert opens it in your browser.
- **Hardened parsing & links**: Disables XML external entity resolution (`shouldResolveExternalEntities = false`) and permits only `http://` and `https://` URLs.

## Default Channels & Feeds

| Channel | Default Feeds |
|---------|---------------|
| **Fellowships** | ProFellow, Opportunity Desk — Fellowships, Opportunities For Africans — Fellowships, EURAXESS Research & MSCA |
| **Scholarships** | Scholars4Dev, Opportunities For Africans — Scholarships, IOScholarships, Opportunities Corners |
| **Remote & AI Jobs** | Himalayas Remote Jobs, We Work Remotely — Programming, Remotive — AI & ML, Remotive — All Remote Jobs |
| **Research Grants** | NIH Funding Opportunities, NSF Funding Announcements |

Additional one-click presets (including Google News scholarship/fellowship queries and NSF/NIH filtered feeds) are built into **Manage Sieves → Channels & Feeds → Add Preset...**.

## Build, Test & Install

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
# Run unit tests (Swift Testing)
bash test.sh

# Build signed SieveBar.app bundle
bash build.sh

# Install to /Applications and launch
rm -rf /Applications/SieveBar.app && cp -R SieveBar.app /Applications/SieveBar.app
open /Applications/SieveBar.app

# Package a distributable DMG
bash package.sh 1.0.0
```

## Jev Sieve Setup (Direct vs. Proxy)

### Direct Mode
1. Open the menu bar icon → **Manage Sieves → Jev Engine & Proxy**.
2. Keep **Endpoint Mode** set to **Direct (TypeSafe API)**.
3. Enter your `TYPESAFE_API_KEY` (stored in macOS Keychain under `com.local.sievebar.typesafe`, with `TYPESAFE_API_KEY` environment variable fallback) and click **Save & Re-sieve**.

### Proxy Mode
See [proxy/README.md](proxy/README.md) and [proxy/.env.example](proxy/.env.example) for running locally (`node proxy/server.mjs`) or deploying to Cloudflare Workers (`proxy/worker.js`). Then switch **Endpoint Mode** to **Custom Proxy** and enter your proxy URL (e.g. `http://127.0.0.1:8787/v1/systemone`) and optional Bearer token.

## Repository Structure

```text
sieve-bar/
├── .github/workflows/       # CI (macOS Swift tests + proxy smoke check) & DMG release
├── Sources/
│   ├── SieveBarCore/        # Models, RSSParser, JevSieve, SieveManager, SwiftUI views
│   └── SieveBar/            # @main menu bar app & AppDelegate
├── Tests/SieveBarTests/     # Swift Testing suites (RSSParser, JevSieve, SieveManager)
├── proxy/                   # Zero-dependency Node.js & Cloudflare Worker relay
├── build.sh / test.sh / package.sh / make_icon.swift
├── CHANGELOG.md / SECURITY.md / CLAUDE.md / LICENSE
```

## Security

See [SECURITY.md](SECURITY.md) for URL validation, XML hardening, Keychain secret handling, and proxy security controls.

## License

GNU Affero General Public License v3.0 (see [LICENSE](LICENSE)).
