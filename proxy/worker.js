const UPSTREAM_URL = "https://api.typesafe.ai/v1/systemone";
const MAX_BODY_BYTES = 64 * 1024;

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });
}

function timingSafeEqual(a, b) {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) {
    diff |= ab[i] ^ bb[i];
  }
  return diff === 0;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({ ok: true, service: "sievebar-proxy" }, 200);
    }

    if (request.method !== "POST" || url.pathname !== "/v1/systemone") {
      return jsonResponse({ error: "Not found" }, 404);
    }

    if (env.PROXY_AUTH_TOKEN) {
      const auth = request.headers.get("Authorization") || "";
      const expected = `Bearer ${env.PROXY_AUTH_TOKEN}`;
      if (!timingSafeEqual(auth, expected)) {
        return jsonResponse({ error: "Unauthorized" }, 401);
      }
    }

    if (!env.TYPESAFE_API_KEY) {
      return jsonResponse({ error: "Upstream API key is not configured" }, 500);
    }

    const rawBody = await request.text();
    if (new TextEncoder().encode(rawBody).length > MAX_BODY_BYTES) {
      return jsonResponse({ error: "Payload too large" }, 413);
    }

    let parsed;
    try {
      parsed = JSON.parse(rawBody);
    } catch {
      return jsonResponse({ error: "Invalid JSON" }, 400);
    }

    if (!parsed || typeof parsed.state !== "string" || !parsed.questions || typeof parsed.questions !== "object") {
      return jsonResponse({ error: "Missing required fields: state, questions" }, 400);
    }

    const upstreamResp = await fetch(UPSTREAM_URL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.TYPESAFE_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(parsed),
    });

    const upstreamText = await upstreamResp.text();
    return new Response(upstreamText, {
      status: upstreamResp.status,
      headers: {
        "Content-Type": upstreamResp.headers.get("Content-Type") || "application/json; charset=utf-8",
      },
    });
  },
};
