# SieveBar

A unified macOS 13+ menu bar app that monitors RSS and Atom feeds across **Fellowships**, **Scholarships**, **Remote/AI Jobs**, **Research Grants**, and custom channels, with optional **Jev (TypeSafe AI) Sieve** decision filtering and an optional **proxy/** relay.

Derived from [GrantBar](https://github.com/stephenturner/grantbar) under GNU AGPL v3.0.

## Features

- **Multi-channel menu bar popover**: Filter announcements by channel (`All`, `Fellowships`, `Scholarships`, `Jobs`, `Grants`, or custom channels) and live text search.
- **Per-channel Jev Sieve (`POST /v1/systemone`)**: Evaluate announcements using TypeSafe's `noul` (`is_opportunity`), `choice` (`track`), and `score` (`fit`) questions with per-channel opportunity prompts, tracks, selection focus, and `Balanced (≥ 60%)` / `Strict (≥ 80%)` / `Off` modes.
- **Direct or Proxy Engine**: Connect directly to `https://api.typesafe.ai/v1/systemone` using a Keychain-stored `TYPESAFE_API_KEY`, or route through the included `proxy/` relay (`server.mjs` locally or `worker.js` on Cloudflare Workers) so API keys stay off client devices.
- **Native desktop notifications**: Builds a baseline on first launch and alerts when new matching opportunities arrive. Clicking a single-item alert opens the announcement in your browser.
- **Safe URL & XML handling**: Rejects non-HTTP(S) links and disables external XML entity resolution.

## Default Channels

1. **Fellowships**: ProFellow, Opportunity Desk — Fellowships, Opportunities For Africans — Fellowships, EURAXESS Research & MSCA
2. **Scholarships**: Scholars4Dev, Opportunities For Africans — Scholarships, IOScholarships, Opportunities Corners
3. **Jobs**: Himalayas Remote Jobs, We Work Remotely — Programming, Remotive — AI & ML, Remotive — All Remote Jobs
4. **Grants**: NIH Funding Opportunities, NSF Funding Announcements

## Build, Test & Install

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
bash test.sh
bash build.sh
rm -rf /Applications/SieveBar.app && cp -R SieveBar.app /Applications/SieveBar.app
open /Applications/SieveBar.app
```

To build a DMG installer:

```bash
bash package.sh 1.0.0
```

## Optional Proxy

See [proxy/README.md](proxy/README.md) for running `server.mjs` locally or deploying `worker.js` to Cloudflare Workers.
