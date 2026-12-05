# Why I Built SiftBar: Filtering Signal from Noisy Fellowship, Grant, Scholarship, and Job Feeds on macOS

If you apply for fellowships, scholarships, research grants, or remote technical roles, you probably recognize this routine: fifteen browser tabs, a handful of RSS feeds or newsletter digests, and an endless stream of *"5 Tips to Write a Winning Personal Statement"* blog posts mixed in with the few real calls you actually care about.

Most RSS readers show you everything or force you to maintain fragile regex rules. What I wanted instead was something quieter—a native macOS menu bar app that watches multiple opportunity streams in the background, strips out the noise, and lets me customize every search case without writing code.

So, building on [GrantBar](https://github.com/stephenturner/grantbar) (under GNU AGPL v3.0), I built **[SiftBar](https://github.com/kaboyo/sift-bar)**—a lightweight macOS 13+ SwiftUI menu bar app with customizable **Search Cases**, optional typed AI decision filtering via **Jev (`POST /v1/systemone`)**, and a zero-dependency **Cloudflare Workers / Node.js proxy**.

---

## The Problem with Opportunity Feeds

Opportunity aggregators are noisy in two distinct ways:

1. **Format noise**: Many fellowship and scholarship feeds publish career-advice essays, loan policy news, and informational webinars right alongside real funded calls.
2. **Domain drift**: Even when an announcement *is* real, a PhD student looking for predoctoral fellowships, a postdoc hunting European MSCA calls, and a founder tracking non-dilutive climate grants have completely different definitions of "relevant."

Keyword matching helps, but keywords alone struggle to distinguish *"How to win a postdoctoral fellowship"* from *"MSCA Postdoctoral Fellowship 2026 — Applications Open."*

---

## How SiftBar Solves It

### 1. Menu Bar Speed, Zero Bloat
SiftBar lives in your macOS menu bar (`NSStatusItem` + `NSPopover`). It refreshes enabled feeds automatically every **30 minutes** (and when you open the popover if data is more than 5 minutes old), sends native desktop notifications when new matching opportunities arrive, and lets you bookmark (`Saved`) or right-click to copy links right from the popover.

### 2. Every Channel Is a Customizable Search Case (`v1.2.0`)
Out of the box, SiftBar starts with **Fellowships**, **Scholarships**, **Remote & AI Jobs**, and **Research Grants**, each preloaded with verified live feeds (ProFellow, EURAXESS, Scholars4Dev, Himalayas, We Work Remotely, Jobicy, UKRI, NSF, and more).

Beyond the defaults, you can tailor SiftBar to **any search case you want**:

- **Search Case Templates**: Spin up *Climate & Impact Funding*, *Conferences & CFPs*, *Product & Brand Mentions*, or a *Blank Custom Search* in two clicks.
- **Topic-to-RSS Builder**: Don't have an XML feed URL? Type a plain-English topic (for example, `East Africa genomics fellowship`) and generate a Google News RSS or Hacker News (`hnrss.org`) feed directly inside the app.
- **Channel & Feed Keyword Rules**: Combine channel-wide include/exclude keywords with per-feed edits in place.
- **Custom Classifier Tracks**: Define your own classification labels and descriptions per search case (such as `non_dilutive_grant`, `accelerator`, and `policy_fellowship`) and pick a target track.
- **Portable `.siftcase.json` Export/Import**: Share a tuned search case with labmates or teammates as a single JSON file (URLs are strictly validated to `http://` and `https://` on import, and API keys are never included).

### 3. Typed AI Filtering with Jev (`noul`, `choice`, `score`)
When you want filtering beyond keywords, SiftBar pairs each search case with TypeSafe's `POST /v1/systemone` endpoint using three typed questions instead of brittle free-text scraping:

- `is_opportunity` (**`noul`**): Evaluates whether the item is an actionable opportunity matching your custom prompt rather than an advice post or news roundup.
- `track` (**`choice`**): Classifies the announcement into your search case's custom tracks (or `other`).
- `fit` (**`score`**): Rates alignment (`poor`, `partial`, `strong`, `exact`) against your target track and selection focus.

SiftBar exposes **Off (Keywords only)**, **Balanced (≥ 45%)**, **Strict (≥ 70%)**, and a per-search-case **Custom Min Confidence** slider (`10%–95%`), plus a `+N sieved` toggle in the popover so you can always inspect what was filtered out.

---

## What Live Testing Taught Me

Building against a live inference endpoint immediately surfaced two real-world lessons that unit tests with mocked strings would have missed:

1. **Numeric `score` + `legend` responses**: While our early mocks used string score labels like `"strong"`, live responses from `jev-1.14.0` returned `"score": 2.91` alongside `"legend": {"0": "poor", "1": "partial", "2": "strong", "3": "exact"}`. Supporting both string and numeric+legend decoding in `JevAnswer` fixed live evaluation and became a permanent regression test.
2. **Threshold calibration on short RSS snippets**: Short RSS titles and descriptions carry less context than full web pages—on live `jev-1.14.0` calls, a real MSCA postdoctoral fellowship scored `0.53` on `noul` while a fellowship-tips essay scored `0.08–0.13`. Recalibrating the defaults (`Balanced ≥ 45%`, `Strict ≥ 70%`) and exposing a per-case confidence slider made real-world filtering dramatically more accurate.

---

## Direct Mode vs. Zero-Dependency Proxy Relay

SiftBar supports two ways to run Jev Sieve:

- **Direct Mode**: Stores your `TYPESAFE_API_KEY` in the **macOS Keychain** (`com.local.siftbar.typesafe`)—never in `config.json` or `UserDefaults`—and posts directly to `https://api.typesafe.ai/v1/systemone`.
- **Custom Proxy Mode**: Routes requests through the included zero-dependency relay in `proxy/`—either `server.mjs` (local Node.js 18+) or `worker.js` (Cloudflare Workers)—so `TYPESAFE_API_KEY` stays off client Macs behind an optional Bearer token and a 64 KB payload limit.

---

## Security & Privacy Defaults

- **No telemetry in the macOS app**: Feed checks go straight from your Mac to the RSS/Atom endpoints you configure.
- **Safe URL handling**: `validatedHTTPURL` and `openFeedURL` accept only `http://` and `https://` links with non-empty hosts, rejecting `file://`, `javascript:`, and `applescript://`.
- **XXE protection**: `RSSParser` disables XML external entity resolution (`shouldResolveExternalEntities = false`).

---

## Try SiftBar

- **Source Code & Documentation**: [github.com/kaboyo/sift-bar](https://github.com/kaboyo/sift-bar) (GNU AGPL v3.0)
- **Latest macOS Release (`v1.2.0`)**: [Download `SiftBar-1.2.0.dmg`](https://github.com/kaboyo/sift-bar/releases/tag/v1.2.0) *(requires macOS 13+)*

If you build a great `.siftcase.json` search pack for your field—or have a high-signal RSS feed preset to add—feel free to open an issue or pull request on GitHub!
