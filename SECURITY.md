# Security Policy

## Security Architecture

SieveBar implements the following safeguards by design:

- **URL scheme validation**: `validatedHTTPURL` and `openFeedURL` accept only `http://` and `https://` URLs with a non-empty host, blocking `file://`, `javascript:`, `applescript://`, and other custom schemes.
- **XML external entity (XXE) protection**: `RSSParser` sets `parser.shouldResolveExternalEntities = false` on `XMLParser`.
- **Credential isolation**: Direct `TYPESAFE_API_KEY` and optional `PROXY_TOKEN` secrets are stored in macOS Keychain (`com.local.sievebar.typesafe`), never written to `config.json` or `UserDefaults`.
- **Proxy hardening (`proxy/`)**:
  - Local `server.mjs` binds strictly to `127.0.0.1`.
  - Both `server.mjs` and `worker.js` enforce a 64 KB JSON payload limit (`413 Payload too large`), validate `state` and `questions` fields, and support constant-time Bearer token verification via `PROXY_AUTH_TOKEN`.
  - Upstream `TYPESAFE_API_KEY` stays in server environment/Worker secrets and is never returned in proxy responses.

## Reporting a Vulnerability

Please do not open public issues for security vulnerabilities. Report security concerns privately to the repository owner via GitHub Security Advisories or private contact.
