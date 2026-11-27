# SiftBar Promotion & Product Monitoring Campaign

## 1. Core Positioning & Hook

- **One-liner**: *Stop checking 15 tabs and wading through career-advice spam. **SiftBar** watches fellowship, scholarship, grant, and remote/AI job feeds from your macOS menu bar and filters out everything except real opportunities.*
- **Hero visual (create first)**: A 15–20 second screen recording showing:
  1. Clicking the menu bar filter icon → switching channel pills (`Fellowships`, `Scholarships`, `Jobs`, `Grants`).
  2. Toggling `+N sieved` to show noisy career-advice blogs/webinars hidden vs. real calls kept with fit badges.
  3. Clicking a desktop notification straight into an open application page.

---

## 2. Four-Week Promotion Rollout

| Phase | Channels | Angle / Deliverable | Goal |
| :--- | :--- | :--- | :--- |
| **Week 1: Private Beta** | Lab Slacks, PhD/AI Discords, 10–15 direct DMs to researchers & students | Share signed `SiftBar-1.0.0.dmg` + ask for 3 real feed URLs they check weekly | Validate feed quality, catch onboarding friction, collect 3–5 quotes/screenshots |
| **Week 2: Public Launch** | **Hacker News (`Show HN`)**, **X / Bluesky (`#AcademicSky`)**, **LinkedIn** | Technical angle for HN (native SwiftUI, typed `noul`/`choice`/`score` sieving, zero-dependency Cloudflare Worker proxy, XXE/URL hardening); demo GIF for X/LinkedIn | Drive first spike of GitHub stars, DMG downloads, and preset PRs |
| **Week 3: Niche Communities** | `r/macapps`, `r/PhD`, `r/GradSchool`, `r/bioinformatics`, `r/scholarships` | Tailored use-case posts (*"How I stopped missing NIH F31/K99 & MSCA postdoc calls"*) + open feed presets | High-intent installs from core users |
| **Week 4: Product Hunt & Loops** | Product Hunt + Mac/academic newsletters | Ship `v1.1` with Week 2–3 feedback + publish curated **"2026 Feed Packs"** | Sustained organic discovery and repeat shares |

---

## 3. UTM Attribution Links

Use distinct UTM tags when sharing the repository or landing page so you know which channel drives downloads:

| Channel | Link Template |
| :--- | :--- |
| **Hacker News (`Show HN`)** | `?utm_source=hn&utm_medium=launch&utm_campaign=v1` |
| **X / Bluesky** | `?utm_source=x&utm_medium=social&utm_campaign=demo_gif` |
| **LinkedIn** | `?utm_source=linkedin&utm_medium=social&utm_campaign=launch_v1` |
| **Reddit (`r/PhD`, `r/macapps`, etc.)** | `?utm_source=reddit&utm_medium=community&utm_campaign=subreddit` |
| **Product Hunt** | `?utm_source=producthunt&utm_medium=launch&utm_campaign=v1` |

---

## 4. Privacy-First Product Monitoring Stack

SiftBar intentionally avoids telemetry inside the macOS binary. Monitor product health and campaign performance through four zero-bloat channels:

1. **GitHub Traffic, Releases & CI (`scripts/monitor_metrics.sh`)**
   Run weekly:
   ```bash
   bash scripts/monitor_metrics.sh kaboyo/sieve-bar
   ```
   Tracks stars, forks, open issues, 14-day views & clones, top referrers, `SiftBar-*.dmg` download counts, and GitHub Actions CI health.
2. **Cookieless Landing Page Analytics**
   Pair any landing page with Cloudflare Web Analytics, Plausible, or Umami to track UTM source → DMG click-through rate.
3. **Proxy Observability (`proxy/worker.js`)**
   If hosting a shared Cloudflare Worker relay, monitor aggregated Worker analytics only (never log prompts or keys): daily unique callers (hashed bucket), `POST /v1/systemone` volume, status breakdown (`401`, `413`, `429`, `502`), and p95 latency.
4. **Dogfooding Inside SiftBar ("Product Mentions" Presets)**
   Create a custom channel in SiftBar (**Manage Sieves → + → Custom**) and add the built-in **Add Preset...** feeds:
   - **Hacker News Mentions (SiftBar)**
   - **Reddit Mentions (SiftBar)**
   - **Google News Mentions (SiftBar)**
   - **Product Hunt (New Launches)**

---

## 5. Weekly KPI Scorecard (First 30 Days)

| Stage | Metric | Target |
| :--- | :--- | :--- |
| **Awareness** | README / landing page unique visitors (by UTM source) | 1,500+ visits |
| **Acquisition** | `SiftBar-*.dmg` downloads & GitHub stars | 150+ downloads / 100+ stars |
| **Activation** | % of beta respondents configuring ≥ 1 custom feed or Jev key | ≥ 40% |
| **Retention** | Week-2 active proxy callers / repeat community feedback | ≥ 25% |
| **Quality** | Critical bugs per 100 downloads & CI green rate | < 5 / 100% pass |

---

## 6. Starter Launch Copy (`Show HN` / Social)

> **Show HN: SiftBar – A native macOS menu bar app that filters fellowship, grant, scholarship, and AI job feeds**
>
> Most opportunity RSS feeds mix real calls with generic advice essays, webinars, and expired roundups. I built **SiftBar** (SwiftUI, macOS 13+, derived from GrantBar under AGPL v3) to organize feeds into channels (`Fellowships`, `Scholarships`, `Jobs`, `Grants`, or custom) and optionally run a typed decision filter (`is_opportunity`, `track`, `fit`) either directly via macOS Keychain or through an included zero-dependency Cloudflare Worker / Node.js proxy so API keys stay off client Macs.
