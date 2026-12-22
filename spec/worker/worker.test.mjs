// dev/contribution-worker (#175): what the contribution page sends, kept in the repository
import assert from "node:assert/strict";
import test from "node:test";

import worker, { MAX_BYTES, fileName } from "../../dev/contribution-worker/src/index.js";

const ENV = {
  ALLOWED_ORIGINS: "https://calderon.github.io",
  REPOSITORY: "calderon/mapscout",
  BRANCH: "contributions",
  TURNSTILE_SECRET: "secret",
  CONTRIBUTIONS_TOKEN: "token",
};
const TEXT = "-----BEGIN MAPSCOUT 1 PLAIN-----\ncontribution\t1\tab12\tesES\t2.6\t1.60\nkill\t40\tesES\tLobo\t3\t\t1429\t0.4\t0.5\t\n-----END MAPSCOUT-----";

// Fakes Turnstile and GitHub: { calls, turnstile: bool, github: status }
function fake(state) {
  state.calls = [];
  globalThis.fetch = async (url, options) => {
    state.calls.push({ url: String(url), options });
    if (String(url).includes("turnstile")) {
      const sent = Object.fromEntries(options.body.entries());
      state.sentToTurnstile = sent;
      return new Response(JSON.stringify({ success: state.turnstile !== false }));
    }
    return new Response("{}", { status: state.github || 201 });
  };
  return state;
}

function post(body, origin = "https://calderon.github.io") {
  return new Request("https://worker.example/", {
    method: "POST",
    headers: { "Content-Type": "application/json", Origin: origin },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

async function send(body, env = ENV, origin) {
  const response = await worker.fetch(post(body, origin), env);
  return { status: response.status, body: await response.json(), headers: response.headers };
}

test("keeps a valid text on the contributions branch, only its parts, named by the day", async () => {
  const state = fake({});
  const { status, body, headers } = await send({ text: `Hello!\n${TEXT}\nbye`, turnstile: "tok" });
  assert.equal(status, 200);
  assert.deepEqual(body, { ok: true });
  assert.equal(headers.get("Access-Control-Allow-Origin"), "https://calderon.github.io");
  assert.deepEqual(state.sentToTurnstile, { secret: "secret", response: "tok" }); // no IP passed on
  const put = state.calls.find((c) => c.url.startsWith("https://api.github.com/"));
  assert.match(put.url, /^https:\/\/api\.github\.com\/repos\/calderon\/mapscout\/contents\/contributions\/\d{4}\/\d{2}\/\d{4}-\d{2}-\d{2}-[0-9a-f-]{36}\.txt$/);
  assert.equal(put.options.method, "PUT");
  assert.equal(put.options.headers.Authorization, "Bearer token");
  const sent = JSON.parse(put.options.body);
  assert.equal(sent.branch, "contributions");
  assert.equal(Buffer.from(sent.content, "base64").toString("utf-8"), `${TEXT}\n`); // nothing around the marks
});

test("refuses without the check, a text that isn't valid, one too long, and other methods", async () => {
  fake({ turnstile: false });
  assert.deepEqual((await send({ text: TEXT, turnstile: "tok" })).body, { ok: false, error: "turnstile" });
  const state = fake({});
  assert.deepEqual((await send({ text: TEXT })).body, { ok: false, error: "turnstile" });
  assert.equal(state.calls.length, 0); // no token: Turnstile isn't even asked
  assert.deepEqual((await send({ text: "hello", turnstile: "tok" })).body, { ok: false, error: "invalid" });
  assert.deepEqual((await send({ text: TEXT.slice(0, 60), turnstile: "tok" })).body, { ok: false, error: "invalid" });
  assert.deepEqual((await send("not json")).body, { ok: false, error: "invalid" });
  const long = await send({ text: "x".repeat(MAX_BYTES), turnstile: "tok" });
  assert.deepEqual([long.status, long.body.error], [413, "long"]);
  const get = await worker.fetch(new Request("https://worker.example/"), ENV);
  assert.equal(get.status, 405);
  assert.equal(fake({}).calls.filter((c) => c.url.includes("github")).length, 0);
});

test("says when GitHub didn't take it", async () => {
  fake({ github: 500 });
  const { status, body } = await send({ text: TEXT, turnstile: "tok" });
  assert.deepEqual([status, body], [502, { ok: false, error: "server" }]);
});

test("limits submissions per minute for everyone together, keeping no IP", async () => {
  fake({});
  const keys = [];
  const env = { ...ENV, LIMITER: { limit: async ({ key }) => { keys.push(key); return { success: false }; } } };
  assert.deepEqual((await send({ text: TEXT, turnstile: "tok" }, env)).body, { ok: false, error: "busy" });
  assert.deepEqual(keys, ["all"]);
});

test("answers the browser's preflight only for the contribution page", async () => {
  const ask = (origin) => worker.fetch(new Request("https://worker.example/", { method: "OPTIONS", headers: { Origin: origin } }), ENV);
  const ours = await ask("https://calderon.github.io");
  assert.equal(ours.status, 204);
  assert.equal(ours.headers.get("Access-Control-Allow-Methods"), "POST, OPTIONS");
  const other = await ask("https://evil.example");
  assert.equal(other.headers.get("Access-Control-Allow-Origin"), null);
});

test("names a file by the day, never the time", () => {
  assert.equal(fileName(new Date("2026-12-22T13:45:10Z"), "abc"), "contributions/2026/12/2026-12-22-abc.txt");
});
