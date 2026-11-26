const DEFAULT_UPSTREAM_URL = "https://api.typesafe.ai/v1/systemone";
const MAX_BODY_BYTES = 65536;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
};

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      ...CORS_HEADERS,
    },
  });
}

export default {
  async fetch(request, env = {}) {
    const url = new URL(request.url);
    const pathname = url.pathname;

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (request.method === "GET" && pathname === "/health") {
      return jsonResponse({ ok: true, service: "sievebar-proxy" }, 200);
    }

    const isSystemOneRoute = pathname === "/" || pathname === "/v1/systemone";
    if (!isSystemOneRoute) {
      return jsonResponse({ error: "Not found" }, 404);
    }

    if (request.method !== "POST") {
      return jsonResponse({ error: "Method not allowed" }, 405);
    }

    const expectedToken = (env.PROXY_AUTH_TOKEN || "").trim();
    if (expectedToken) {
      const authHeader = request.headers.get("Authorization") || "";
      if (authHeader !== `Bearer ${expectedToken}`) {
        return jsonResponse({ error: "Unauthorized" }, 401);
      }
    }

    const apiKey = (env.TYPESAFE_API_KEY || "").trim();
    if (!apiKey) {
      return jsonResponse({ error: "TYPESAFE_API_KEY is not configured" }, 500);
    }

    const rawBody = await request.text();
    if (new TextEncoder().encode(rawBody).byteLength > MAX_BODY_BYTES) {
      return jsonResponse({ error: "Payload too large" }, 413);
    }

    let parsed;
    try {
      parsed = JSON.parse(rawBody);
    } catch {
      return jsonResponse({ error: "Invalid JSON body" }, 400);
    }

    if (
      !parsed ||
      typeof parsed !== "object" ||
      typeof parsed.state !== "string" ||
      !parsed.questions ||
      typeof parsed.questions !== "object" ||
      Array.isArray(parsed.questions)
    ) {
      return jsonResponse(
        { error: "Request must include string 'state' and object 'questions'" },
        400
      );
    }

    const upstreamURL = (env.TYPESAFE_UPSTREAM_URL || DEFAULT_UPSTREAM_URL).trim();
    const upstreamPayload = {
      model: typeof parsed.model === "string" && parsed.model.trim() ? parsed.model.trim() : "jev-latest",
      state: parsed.state,
      questions: parsed.questions,
    };

    const upstreamResponse = await fetch(upstreamURL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(upstreamPayload),
    });

    const responseText = await upstreamResponse.text();
    return new Response(responseText, {
      status: upstreamResponse.status,
      headers: {
        "Content-Type": "application/json",
        ...CORS_HEADERS,
      },
    });
  },
};
