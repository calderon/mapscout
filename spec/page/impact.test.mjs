// docs/impact/impact.js (#681): the page of what contributions added
import assert from "node:assert/strict";
import test from "node:test";
import { webcrypto } from "node:crypto";

import { TEXTS, cleanId, findId, idFromHash, idHash, weekRows } from "../../docs/impact/impact.js";

const DATA = {
  updated: "2026-12-28",
  totals: { players: 2, texts: 3, agreed: { creatures: 4, quests: 1, items: 9, places: 0 } },
  weeks: [
    { week: "2026-12-21", players: 1, texts: 1, added: { creatures: 2, quests: 0, items: 3, places: 0 } },
    { week: "2026-12-28", players: 2, texts: 2, added: { creatures: 0, quests: 0, items: 0, places: 0 } },
  ],
  ids: { "9d4e1c879f73ceb7": { texts: 2, records: 30, agreed: 12, first: "2026-12-22", last: "2026-12-27" } },
};

test("hashes an ID as the generator does (dev/tools/datagen/impact.py)", async () => {
  assert.equal(await idHash("3f9a0c1d7e2b4a65", webcrypto.subtle), "9d4e1c879f73ceb7");
});

test("finds a pasted ID, says when it has nothing, and when it isn't an ID", async () => {
  assert.deepEqual(await findId(DATA, "  3F9A0C1D7E2B4A65 "), DATA.ids["9d4e1c879f73ceb7"]);
  assert.equal(await findId(DATA, "0000000000000000"), null);
  assert.equal(await findId(DATA, "Iggy"), undefined);
  assert.equal(cleanId("3f9a0c1d7e2b4a6"), null); // one letter short
});

test("reads the ID a link brings", () => {
  assert.equal(idFromHash("#id=3F9A0C1D7E2B4A65"), "3f9a0c1d7e2b4a65");
  assert.equal(idFromHash("#id=nonsense"), "");
  assert.equal(idFromHash(""), "");
});

test("lists the weeks newest first, with what each added", () => {
  assert.deepEqual(weekRows(DATA, TEXTS.es), [
    { week: "2026-12-28", players: 2, added: "—" },
    { week: "2026-12-21", players: 1, added: "Criaturas 2 · Objetos 3" },
  ]);
  assert.deepEqual(weekRows(null, TEXTS.en), []);
});

test("says what a player added in both languages", () => {
  const entry = DATA.ids["9d4e1c879f73ceb7"];
  assert.match(TEXTS.en.found(entry), /You sent 2 texts with 30 entries; 12 of them are in MapScout's data now/);
  assert.match(TEXTS.es.found(entry), /Enviaste 2 textos con 30 datos; 12 de ellos ya están/);
  assert.deepEqual(Object.keys(TEXTS.en).sort(), Object.keys(TEXTS.es).sort());
});
