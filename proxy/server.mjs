import http from "node:http";
import { pathToFileURL } from "node:url";

const DEFAULT_UPSTREAM_URL = "https://api.typesafe.ai/v1/systemone";
const MAX_BODY_BYTES = 65536;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
};

function sendJSON(res, status, payload) {
  res.writeHead(status, {
    "Content-Type": "application/json",
    ...CORS_HEADERS,
  });
  res.end(JSON.stringify(payload));
}

function readRequestBody(req, maxBytes) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let totalBytes = 0;
    let settled = false;

    req.on("data", (chunk) => {
      if (settled) return;
      totalBytes += chunk.length;
      if (totalBytes > maxBytes) {
        settled = true;
        const err = new Error("Payload too large");
        err.code = "PAYLOAD_TOO_LARGE";
        reject(err);
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });

    req.on("end", () => {
      if (settled) return;
      settled = true;
      resolve(Buffer.concat(chunks).toString("utf8"));
    });

    req.on("error", (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
  });
}

export async function handleProxyRequest(req, res, config = {}) {
  const method = (req.method || "GET").toUpperCase();
  const url = new URL(req.url || "/", "http://localhost");
  const pathname = url.pathname;

  if (method === "OPTIONS") {
    res.writeHead(204, CORS_HEADERS);
    res.end();
    return;
  }

  if (method === "GET" && pathname === "/health") {
    sendJSON(res, 200, { ok: true, service: "sievebar-proxy" });
    return;
  }

  const isSystemOneRoute = pathname === "/" || pathname === "/v1/systemone";
  if (!isSystemOneRoute) {
    sendJSON(res, 404, { error: "Not found" });
    return;
  }

  if (method !== "POST") {
    sendJSON(res, 405, { error: "Method not allowed" });
    return;
  }

  const expectedToken = (config.proxyAuthToken ?? process.env.PROXY_AUTH_TOKEN ?? "").trim();
  if (expectedToken) {
    const authHeader = req.headers.authorization || "";
    if (authHeader !== `Bearer ${expectedToken}`) {
      sendJSON(res, 401, { error: "Unauthorized" });
      return;
    }
  }

  const apiKey = (config.typesafeApiKey ?? process.env.TYPESAFE_API_KEY ?? "").trim();
  if (!apiKey) {
    sendJSON(res, 500, { error: "TYPESAFE_API_KEY is not configured" });
    return;
  }

  let rawBody;
  try {
    rawBody = await readRequestBody(req, MAX_BODY_BYTES);
  } catch (err) {
    if (err && err.code === "PAYLOAD_TOO_LARGE") {
      sendJSON(res, 413, { error: "Payload too large" });
      return;
    }
    sendJSON(res, 400, { error: "Failed to read request body" });
    return;
  }

  let parsed;
  try {
    parsed = JSON.parse(rawBody);
  } catch {
    sendJSON(res, 400, { error: "Invalid JSON body" });
    return;
  }

  if (
    !parsed ||
    typeof parsed !== "object" ||
    typeof parsed.state !== "string" ||
    !parsed.questions ||
    typeof parsed.questions !== "object" ||
    Array.isArray(parsed.questions)
  ) {
    sendJSON(res, 400, {
      error: "Request must include string 'state' and object 'questions'",
    });
    return;
  }

  const upstreamURL = (
    config.upstreamURL ??
    process.env.TYPESAFE_UPSTREAM_URL ??
    DEFAULT_UPSTREAM_URL
  ).trim();
  const fetchImpl = config.fetchImpl ?? globalThis.fetch;

  const upstreamPayload = {
    model: typeof parsed.model === "string" && parsed.model.trim() ? parsed.model.trim() : "jev-latest",
    state: parsed.state,
    questions: parsed.questions,
  };

  try {
    const upstreamResponse = await fetchImpl(upstreamURL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(upstreamPayload),
    });

    const responseText = await upstreamResponse.text();
    res.writeHead(upstreamResponse.status, {
      "Content-Type": "application/json",
      ...CORS_HEADERS,
    });
    res.end(responseText);
  } catch (err) {
    sendJSON(res, 502, {
      error: "Upstream request failed",
      detail: err instanceof Error ? err.message : String(err),
    });
  }
}

export function createProxyServer(config = {}) {
  return http.createServer((req, res) => {
    void handleProxyRequest(req, res, config);
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const host = process.env.HOST || "127.0.0.1";
  const port = Number.parseInt(process.env.PORT || "8787", 10);
  const server = createProxyServer();
  server.listen(port, host, () => {
    console.log(`SieveBar proxy listening on http://${host}:${port}`);
  });
}
