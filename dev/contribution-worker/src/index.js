// MapScout contribution Worker (#175): receives what the contribution page
// (docs/contribute/, #174) sends and keeps it in the repository, as one file
// per submission on the "contributions" branch (#176 brings them in).
//
// POST / with JSON { text, turnstile }:
//   text       what the player pasted: one or more parts with their marks
//   turnstile  the Cloudflare Turnstile token of the page's check
// Answers JSON { ok: true } or { ok: false, error }, error one of:
//   turnstile  the check failed or is missing
//   invalid    not a text MapScout made, cut, damaged or empty
//   long       bigger than MAX_BYTES
//   busy       too many submissions this minute (for everyone: no IP is kept)
//   server     GitHub didn't take it; try again later
//
// The text is read with the page's own reader (docs/contribute/decode.js),
// so both apply the same rules. Only the parts themselves are kept (what was
// pasted around them is dropped), in a file named by the day and a random ID:
// no IP address, no time of day, nothing about who sent it.
//
// Settings (wrangler.toml): ALLOWED_ORIGINS, REPOSITORY, BRANCH; secrets:
// TURNSTILE_SECRET, CONTRIBUTIONS_TOKEN (fine-grained: contents read and write on
// this repository only); binding LIMITER (rate limit, optional).

import { readAll } from "../../../docs/contribute/decode.js";

export const MAX_BYTES = 450000;
const SITEVERIFY = "https://challenges.cloudflare.com/turnstile/v0/siteverify";
const PART = /-----BEGIN MAPSCOUT \d+ [A-Z]+-----[\s\S]*?-----END MAPSCOUT-----/g;

function origins(env) {
  return String(env.ALLOWED_ORIGINS || "").split(",").map((o) => o.trim()).filter(Boolean);
}

function headers(request, env) {
  const origin = request.headers.get("Origin") || "";
  const out = { "Content-Type": "application/json", Vary: "Origin" };
  if (origins(env).includes(origin)) {
    out["Access-Control-Allow-Origin"] = origin;
    out["Access-Control-Allow-Methods"] = "POST, OPTIONS";
    out["Access-Control-Allow-Headers"] = "Content-Type";
    out["Access-Control-Max-Age"] = "86400";
  }
  return out;
}

function answer(request, env, status, body) {
  return new Response(JSON.stringify(body), { status, headers: headers(request, env) });
}

async function passesTurnstile(token, env) {
  if (!token || !env.TURNSTILE_SECRET) {
    return false;
  }
  const form = new FormData();
  form.append("secret", env.TURNSTILE_SECRET);
  form.append("response", token); // no remote IP: we never pass it on
  try {
    const response = await fetch(SITEVERIFY, { method: "POST", body: form });
    const result = await response.json();
    return result.success === true;
  } catch {
    return false;
  }
}

function base64(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(binary);
}

// contributions/2026/12/2026-12-22-<random>.txt: the day only, never the time
export function fileName(now, id) {
  const day = now.toISOString().slice(0, 10);
  return `contributions/${day.slice(0, 4)}/${day.slice(5, 7)}/${day}-${id}.txt`;
}

async function keep(text, env, now = new Date()) {
  const path = fileName(now, crypto.randomUUID());
  const response = await fetch(`https://api.github.com/repos/${env.REPOSITORY}/contents/${path}`, {
    method: "PUT",
    headers: {
      Authorization: `Bearer ${env.CONTRIBUTIONS_TOKEN}`,
      Accept: "application/vnd.github+json",
      "User-Agent": "mapscout-contributions",
      "X-GitHub-Api-Version": "2022-11-28",
    },
    body: JSON.stringify({ message: "contribution", content: base64(text), branch: env.BRANCH || "contributions" }),
  });
  return response.ok;
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: headers(request, env) });
    }
    if (request.method !== "POST") {
      return answer(request, env, 405, { ok: false, error: "invalid" });
    }
    const size = Number(request.headers.get("Content-Length") || 0);
    if (size > MAX_BYTES) {
      return answer(request, env, 413, { ok: false, error: "long" });
    }
    const raw = await request.text();
    if (raw.length > MAX_BYTES) {
      return answer(request, env, 413, { ok: false, error: "long" });
    }
    let body;
    try {
      body = JSON.parse(raw);
    } catch {
      return answer(request, env, 400, { ok: false, error: "invalid" });
    }
    if (env.LIMITER) {
      const { success } = await env.LIMITER.limit({ key: "all" }); // everyone together: no IP kept
      if (!success) {
        return answer(request, env, 429, { ok: false, error: "busy" });
      }
    }
    if (!(await passesTurnstile(body && body.turnstile, env))) {
      return answer(request, env, 403, { ok: false, error: "turnstile" });
    }
    const text = typeof body.text === "string" ? body.text : "";
    const read = await readAll(text);
    if (!read.ok) {
      return answer(request, env, 400, { ok: false, error: "invalid" });
    }
    const parts = text.match(PART) || [];
    if (!(await keep(parts.join("\n\n") + "\n", env))) {
      return answer(request, env, 502, { ok: false, error: "server" });
    }
    return answer(request, env, 200, { ok: true });
  },
};
