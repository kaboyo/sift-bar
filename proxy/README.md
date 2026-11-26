# SieveBar Jev Proxy

Optional zero-dependency relay for `POST /v1/systemone` so your `TYPESAFE_API_KEY` stays on a server or local relay instead of being stored on client Macs.

## Endpoints

- `GET /health` → `{"ok": true, "service": "sievebar-proxy"}`
- `POST /` or `POST /v1/systemone` → validates `{ model, state, questions }` (max 64 KB) and forwards to `https://api.typesafe.ai/v1/systemone` with `TYPESAFE_API_KEY`.

## Option 1: Local Node.js (`server.mjs`)

Requires Node.js 18+ (uses built-in `node:http` and `fetch`, no `npm install` needed):

```bash
TYPESAFE_API_KEY="ts_live_..." node server.mjs
```

Optional environment variables:

- `HOST` (default `127.0.0.1`)
- `PORT` (default `8787`)
- `PROXY_AUTH_TOKEN` (optional shared bearer token required from SieveBar clients)
- `TYPESAFE_UPSTREAM_URL` (default `https://api.typesafe.ai/v1/systemone`)

## Option 2: Cloudflare Workers (`worker.js`)

```bash
cd proxy
npx wrangler secret put TYPESAFE_API_KEY
# Optional client token:
npx wrangler secret put PROXY_AUTH_TOKEN
npx wrangler deploy
```

## Configuring SieveBar

1. Open SieveBar → **gear icon** → **Jev Engine & API**.
2. Switch **Connection** to **Custom Proxy**.
3. Set **Proxy Endpoint URL** to `http://127.0.0.1:8787/v1/systemone` (local) or `https://<your-worker>.workers.dev/v1/systemone` (Cloudflare).
4. If you configured `PROXY_AUTH_TOKEN`, enter it in **Proxy Auth Token** (or set `SIEVEBAR_PROXY_TOKEN`).
5. Click **Save Engine Settings**.
