# Changelog

All notable changes to **SiftBar** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.3.1] - 2026-12-05

### Added
- **Smart Popover Search & One-Click Save**: Popover search now supports multi-word, quoted (`"..."`), and `-exclude` queries, plus a **`Save`** / **`Monitor "<query>"`** action to convert any search straight into a persistent Search Case.
- **Quick Popover Customization Menu**: Added an inline `slider.horizontal.3` menu on the active Search Case to switch `Off` / `Balanced` / `Strict`, toggle noise/dedup rules, or jump straight to that Search Case in Settings.
- **Smarter Keychain Handling**: Skips reading the direct API Keychain item at startup when using Proxy mode and adds a **Clear Stored Keys** button in Engine & Proxy settings to avoid unnecessary macOS Keychain password prompts across ad-hoc builds.

## [1.3.0] - 2026-12-05

### Added
- **Multi-Stage Task-Aware Noise Sieve (`NoiseSieve.swift`)**:
  - **Local Pre-Sieve**: Detects task-specific noise across Fellowships, Scholarships, Jobs, and Grants (advice essays, listicles, past-winner/recap posts, policy/layoff chatter) before spending API calls.
  - **Deadline Extractor**: Parses closing dates (`Due MMM d`), flags expired deadlines as noise, and highlights urgent deadlines (≤ 14 days).
  - **Cross-Feed Deduplicator**: Strips UTM/tracking parameters and deduplicates syndicated mirrors within each search case.
  - **4-Signal Jev Sieve**: Adds a task-specific `is_actionable` anti-noise gate alongside `is_opportunity`, `track`, and `fit` in a single `/v1/systemone` call, computing a composite `signalScore` (0–100%) and human-readable `reason` badges.
  - **AND-Term Keyword Syntax & Best-Signal Sorting**: Supports `+required` keyword matching and toggling between `Newest` and `Best Signal` sort order in the popover.

## [1.2.0] - 2026-12-04

### Added
- **Customizable Search Cases**: Search Case templates (`Climate & Impact Funding`, `Conferences & CFPs`, `Product & Brand Mentions`, `Blank Custom Search`, and built-in tracks), editable search case name/SF Symbol icon, channel-wide include/exclude keywords, and **Duplicate** support.
- **Custom Tracks Editor & Threshold Calibration**: Add/edit/remove custom Jev classifier tracks per search case, calibrated `Balanced (≥ 45%)` / `Strict (≥ 70%)` thresholds for `jev-1.14.0`, and per-case **Custom Min Confidence** override (`10%–95%`).
- **Search Topic → RSS Builder & In-Place Feed Editing**: Generate Google News or Hacker News RSS feeds directly from a topic query and edit existing feed titles, URLs, and keywords in place.
- **Portable `.siftcase.json` Export / Import**: Share and import custom search cases with automatic HTTP(S) URL safety validation.

## [1.1.1] - 2026-12-04

### Fixed
- **Live TypeSafe `score` Decoding**: Updated `JevAnswer` in `JevSieve.swift` to decode both numeric `Double` scores (with `legend` mapping, as returned by live `jev-1.14.0` `/v1/systemone`) and string score labels.

## [1.1.0] - 2026-12-03

### Added
- **Saved / Bookmarked Opportunities**: Star button, `Saved` filter pill, and right-click context menu (`Open in Browser`, `Bookmark`, `Copy Link`, `Copy Title & Link`) with persistent storage.
- **Engine Connection Test**: **Test Connection** button in **Manage Sieves → Jev Engine & Proxy** supporting both Direct TypeSafe API probes and Proxy `/health` checks.
- **Public Release**: Renamed repository slug to `kaboyo/sift-bar` and transitioned to a public repository.

## [1.0.0] - 2026-11-27

### Added
- Unified multi-channel macOS 13+ menu bar app (`Fellowships`, `Scholarships`, `Jobs`, `Grants`, and custom channels).
- Channel-scoped RSS 2.0 and Atom parser with HTML entity decoding, CDATA support, XXE protection, and RFC 2822 / ISO-8601 date parsing.
- Per-channel **Jev Sieve** integration (`POST /v1/systemone`) supporting `noul`, `choice`, and `score` primitives, `off`/`balanced`/`strict` modes, custom prompts, and target tracks.
- **Direct** and **Custom Proxy** engine modes with macOS Keychain storage (`com.local.siftbar.typesafe`) and environment variable fallbacks.
- Zero-dependency TypeSafe AI relay in `proxy/` (`server.mjs` for Node.js, `worker.js` for Cloudflare Workers) with `/health`, optional `PROXY_AUTH_TOKEN`, and 64 KB request limit.
- Swift Testing unit test suites (`RSSParserTests`, `JevSieveTests`, `SieveManagerTests`) using mocked transports and isolated temporary storage.
- GitHub Actions CI (`ci.yml`), DMG release workflow (`release.yml`), and repository documentation (`README.md`, `SECURITY.md`).
