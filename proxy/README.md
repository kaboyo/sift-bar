# SieveBar Proxy

Optional zero-dependency relay for `POST /v1/systemone` so your `TYPESAFE_API_KEY` stays on a local server or Cloudflare Worker instead of the macOS client.

## Option 1: Local Node.js (18+)

```bash
TYPESAFE_API_KEY="your-key" node server.mjs
# Optional client auth token:
TYPESAFE_API_KEY="your-key" PROXY_AUTH_TOKEN="local-secret" PORT=8787 node server.mjs
```

In SieveBar → **Manage Sieves → Jev Engine & Proxy**:
- Set **Endpoint Mode** to **Custom Proxy**
- Set **Proxy URL** to `http://127.0.0.1:8787/v1/systemone`
- If `PROXY_AUTH_TOKEN` is set, enter it in **Proxy Token**

## Option 2: Cloudflare Workers

```bash
npx wrangler secret put TYPESAFE_API_KEY
npx wrangler secret put PROXY_AUTH_TOKEN   # recommended for public deployments
npx wrangler deploy
```

Then set SieveBar's **Proxy URL** to `https://<your-worker>.workers.dev/v1/systemone` and **Proxy Token** to the token you configured.
