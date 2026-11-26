# CLAUDE.md

## Building, testing, and running

```bash
# Run unit tests (RSSParser, RSSDateParser, HTMLEntityDecoder, JevSieve, SieveManager)
bash test.sh

# Production app bundle (required for UNUserNotificationCenter and Keychain UX)
bash build.sh

# Install and run the bundled app
cp -R SieveBar.app /Applications/
open /Applications/SieveBar.app

# Build a versioned DMG
bash package.sh
```

## Architecture

- `Sources/SieveBarCore/` — library target (`Models.swift`, `RSSParser.swift`, `JevSieve.swift`, `SieveManager.swift`, `ContentView.swift`, `ManageSievesView.swift`)
- `Sources/SieveBar/` — `@main` SwiftUI menu bar app (`SieveBarApp.swift`, `AppDelegate.swift`)
- `Tests/SieveBarTests/` — Swift Testing suite (`RSSParserTests.swift`, `JevSieveTests.swift`, `SieveManagerTests.swift`) with mocked transports and isolated storage
- `proxy/` — optional zero-dependency TypeSafe AI relay (`worker.js` for Cloudflare Workers, `server.mjs` for local Node.js)

## Channels & Jev Sieve (TypeSafe AI)

`SieveBar` organizes RSS/Atom feeds into configurable channels (`Fellowships`, `Scholarships`, `Jobs`, `Grants`, or custom channels), each with its own `SieveMode` (`off`, `balanced`, `strict`), opportunity prompt, track definitions, and selection criteria.

`JevSieveClient` posts to either `https://api.typesafe.ai/v1/systemone` (Direct mode) or a user-configured `proxy/` URL (Proxy mode) using `noul` (`is_opportunity`), `choice` (`track`), and `score` (`fit`) questions. Credentials are saved in macOS Keychain (`com.local.sievebar.typesafe`) with fallback to `TYPESAFE_API_KEY` / `SIEVEBAR_PROXY_TOKEN`. Channel configuration persists in `~/Library/Application Support/com.local.sievebar/config.json`, while seen item IDs and cached Jev decisions persist in `UserDefaults` (`com.local.sievebar`).
