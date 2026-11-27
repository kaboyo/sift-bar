import http from "node:http";
import crypto from "node:crypto";

const UPSTREAM_URL = "https://api.typesafe.ai/v1/systemone";
const MAX_BODY_BYTES = 64 * 1024;
const PORT = Number(process.env.PORT || 8787);
const HOST = "127.0.0.1";

function sendJSON(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(body),
  });
  res.end(body);
}

function timingSafeEqualString(a, b) {
  const ab = Buffer.from(a, "utf8");
  const bb = Buffer.from(b, "utf8");
  if (ab.length !== bb.length) return false;
  return crypto.timingSafeEqual(ab, bb);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on("data", (chunk) => {
      total += chunk.length;
      if (total > MAX_BODY_BYTES) {
        reject(Object.assign(new Error("Payload too large"), { statusCode: 413 }));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);

    if (req.method === "GET" && url.pathname === "/health") {
      return sendJSON(res, 200, { ok: true, service: "sievebar-proxy" });
    }

    if (req.method !== "POST" || url.pathname !== "/v1/systemone") {
      return sendJSON(res, 404, { error: "Not found" });
    }

    const proxyToken = process.env.PROXY_AUTH_TOKEN;
    if (proxyToken) {
      const auth = String(req.headers.authorization || "");
      const expected = `Bearer ${proxyToken}`;
      if (!timingSafeEqualString(auth, expected)) {
        return sendJSON(res, 401, { error: "Unauthorized" });
      }
    }

    const apiKey = process.env.TYPESAFE_API_KEY;
    if (!apiKey) {
      return sendJSON(res, 500, { error: "Upstream API key is not configured" });
    }

    let rawBody;
    try {
      rawBody = await readBody(req);
    } catch (err) {
      if (err && err.statusCode === 413) {
        return sendJSON(res, 413, { error: "Payload too large" });
      }
      throw err;
    }

    let parsed;
    try {
      parsed = JSON.parse(rawBody);
    } catch {
      return sendJSON(res, 400, { error: "Invalid JSON" });
    }

    if (!parsed || typeof parsed.state !== "string" || !parsed.questions || typeof parsed.questions !== "object") {
      return sendJSON(res, 400, { error: "Missing required fields: state, questions" });
    }

    const upstreamResp = await fetch(UPSTREAM_URL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(parsed),
    });

    const upstreamText = await upstreamResp.text();
    res.writeHead(upstreamResp.status, {
      "Content-Type": upstreamResp.headers.get("content-type") || "application/json; charset=utf-8",
    });
    res.end(upstreamText);
  } catch {
    if (!res.headersSent) {
      sendJSON(res, 502, { error: "Upstream request failed" });
    }
  }
});

server.listen(PORT, HOST, () => {
  console.log(`SieveBar proxy listening on http://${HOST}:${PORT}`);
});
