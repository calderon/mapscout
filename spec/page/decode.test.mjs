// docs/contribute/decode.js (#174): the contribution page reads a text before sending it
import assert from "node:assert/strict";
import test from "node:test";
import { deflateRawSync, deflateSync } from "node:zlib";

import { GROUPS, KINDS, findParts, readAll, readText } from "../../docs/contribute/decode.js";

const HEADER = "contribution\t1\tab12cd34\tesES\t2.6.0\t1.60.1.71139";

function plain(text) {
  return `-----BEGIN MAPSCOUT 1 PLAIN-----\n${text}\n-----END MAPSCOUT-----`;
}

function deflate(text, pack = deflateRawSync) {
  const body = pack(Buffer.from(text, "utf-8")).toString("base64").match(/.{1,76}/g).join("\n");
  return `-----BEGIN MAPSCOUT 1 DEFLATE-----\n${body}\n-----END MAPSCOUT-----`;
}

const TEXT = [
  HEADER,
  "npc\t2455\tesES\tOlivia Burnside\tAlliance\tBanquera\tbank\t\t1453\t0.62\t0.74\t1453:0.62:0.74:00A1",
  "quest\t12\tesES\tLas Milicias del Pueblo\t9",
  "questtext\t12\ttext\t2\tHola, chico\\nAdiós",
  "questwho\t12\tgiver\tnpc\t823\tAlguacil Dughan\t",
  "object\tmeetingstone\t\t1426\t0.3\t0.4",
  "objectactivities\t799 800",
  "kill\t40\tesES\tMinero kóbold\t3\t\t1429\t0.4\t0.5\thostile",
  "kill\t40\tesES\tMinero kóbold\t3\t\t1429\t0.41\t0.5\thostile",
  "loot\t40\t12\t\t2589::9:11",
].join("\n");

test("reads a plain text: every record by kind, a quest's own lines inside it", async () => {
  const read = await readAll(plain(TEXT));
  assert.equal(read.ok, true);
  assert.deepEqual(read.problems, []);
  assert.equal(read.parts, 1);
  assert.equal(read.records, 6);
  assert.deepEqual(read.byGroup.services, ["Olivia Burnside"]);
  assert.deepEqual(read.byGroup.quests, ["Las Milicias del Pueblo"]);
  assert.deepEqual(read.byGroup.kills, ["Minero kóbold", "Minero kóbold"]);
  assert.deepEqual(read.byGroup.objects, ["meetingstone"]);
  assert.equal(read.locale, "esES");
  assert.equal(read.contributors, 1);
});

test("reads a compressed text as the game makes it (raw Deflate), and zlib's too", async () => {
  for (const pack of [deflateRawSync, deflateSync]) {
    const read = await readAll(deflate(TEXT, pack));
    assert.equal(read.ok, true);
    assert.equal(read.records, 6);
    assert.deepEqual(read.byGroup.loot, ["40"]);
  }
});

test("joins a text sent in parts", async () => {
  const second = [HEADER, "drop\t2589\tesES\tPaño de lino\tnpc\t40\t1429\t0.4\t0.5\t"].join("\n");
  const read = await readAll(`${deflate(TEXT)}\n\n${plain(second)}\n`);
  assert.equal(read.parts, 2);
  assert.equal(read.records, 7);
  assert.equal(read.contributors, 1);
});

test("shows kinds of a newer MapScout instead of failing", async () => {
  const read = await readAll(plain(`${HEADER}\nrocket\t1\t2\nrocket\t3\nkill\t40\tesES\tLobo`));
  assert.equal(read.ok, true);
  assert.deepEqual(read.newer, { rocket: 2 });
  assert.equal(read.records, 1);
});

test("rejects what isn't a text, a cut one, a damaged one and unknown versions", async () => {
  const codes = async (text) => (await readAll(text)).problems.map((p) => p.code);
  assert.deepEqual(await codes("hello"), ["none"]);
  assert.deepEqual(await codes(`-----BEGIN MAPSCOUT 1 PLAIN-----\n${HEADER}\nkill\t40`), ["cut"]);
  assert.deepEqual(await codes(deflate(TEXT).replace(/\n[A-Za-z0-9+/]{10}/, "\n!!!!!!!!!!")), ["broken"]);
  assert.deepEqual(await codes(deflate(TEXT).slice(0, 60) + "\n-----END MAPSCOUT-----"), ["broken"]);
  assert.deepEqual(await codes(plain(TEXT).replace("MAPSCOUT 1 PLAIN", "MAPSCOUT 2 PLAIN")), ["marks"]);
  assert.deepEqual(await codes(plain(TEXT.replace("contribution\t1", "contribution\t2"))), ["newer"]);
  assert.deepEqual(await codes(plain("kill\t40")), ["header"]);
  assert.deepEqual(await codes(plain(HEADER)), ["empty"]);
  assert.deepEqual(await codes("x".repeat(400001)), ["long"]);
  const half = await readAll(`${plain(TEXT)}\n-----BEGIN MAPSCOUT 1 PLAIN-----\n${HEADER}`);
  assert.equal(half.ok, false); // one part fine, the other cut: not sent
  assert.equal(half.records, 6);
});

test("knows every kind of line the game's export writes", async () => {
  const fs = await import("node:fs");
  const lua = fs.readFileSync(new URL("../../Core/ContributeExport.lua", import.meta.url), "utf-8");
  const kinds = [...lua.matchAll(/^\t\{ "\w+", "(\w+)", function/gm)].map((m) => m[1]);
  assert.ok(kinds.length >= 15);
  for (const kind of kinds) {
    assert.ok(KINDS[kind], `the page has no label for «${kind}»`);
  }
});

test("an NPC who trains is a trainer, as in the game", async () => {
  const read = await readAll(plain(`${HEADER}\nnpc\t5499\tesES\tLilyssia\t\t\ttrainer vendor\t171\t1453\t0.4\t0.5\t`));
  assert.deepEqual(read.byGroup, { trainers: ["Lilyssia"] });
});

test("shows the same groups as the game's See data window: order and names", async () => {
  const fs = await import("node:fs");
  const read = (path) => fs.readFileSync(new URL(`../../${path}`, import.meta.url), "utf-8");
  const view = read("UI/ContributeView.lua").match(/View\.GROUPS = \{([^}]*)\}/)[1];
  assert.deepEqual(GROUPS.map((g) => g.id), [...view.matchAll(/"(\w+)"/g)].map((m) => m[1]));
  const en = read("Locales/enUS.lua");
  const es = read("Locales/esES.lua");
  for (const group of GROUPS) {
    assert.equal(en.match(new RegExp(`CONTRIBUTE_GROUP_${group.id} = "([^"]*)"`))[1], group.en, group.id);
    assert.equal(es.match(new RegExp(`L\\.CONTRIBUTE_GROUP_${group.id} = "([^"]*)"`))[1], group.es, group.id);
  }
  for (const [kind, spec] of Object.entries(KINDS)) {
    assert.ok(GROUPS.some((g) => g.id === spec.group(["", "", "", "", "", ""])), kind);
  }
});

test("finds the parts in what was pasted, with text around them", () => {
  const { parts, problems } = findParts(`Hi!\n${plain("a")}\nbye ${plain("b")}`);
  assert.deepEqual(parts.map((p) => p.body), ["a", "b"]);
  assert.deepEqual(problems, []);
  assert.equal(readText("contribution\t1\t\tesES").problem.code, "header");
});

test("gives the text's anonymous ID, for the impact page's link (#681)", async () => {
  const read = await readAll(plain(`${HEADER}\nquesttime\t12\t14\t5`));
  assert.equal(read.id, "ab12cd34");
});
