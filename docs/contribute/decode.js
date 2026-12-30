// MapScout contribution page (#174): reading the text the contribution mode
// makes (Core/ContributeExport.lua), in the browser, before it is sent.
// Pure: no page, no network (tested with Node: spec/page/).
//
// A copied text is one or more parts, each between its marks:
//   -----BEGIN MAPSCOUT 1 PLAIN-----     the text as it is, or
//   -----BEGIN MAPSCOUT 1 DEFLATE-----   compressed (raw Deflate) in Base64
//   ...
//   -----END MAPSCOUT-----
// Inside, format 1: a header line "contribution  1  id  locale  pack  build"
// and one line per record, fields separated by tabs, the kind first.

export const MARKS = 1;
export const FORMAT = 1;
export const MAX_LETTERS = 400000; // more than any real text: a few parts of 30,000 each

// Every kind of line format 1 can carry and the group it is shown in: the
// groups, their order and names are the game's own "See data" window's
// (UI/ContributeView.lua View.GROUPS, CONTRIBUTE_GROUP_* in Locales; a test
// keeps them the same). A record's name is shown in the details. Lines that
// belong to the one before them (a quest's texts, a meeting stone's
// activities) are not records of their own.
export const GROUPS = [
  { id: "services", en: "Services", es: "Servicios" },
  { id: "trainers", en: "Trainers", es: "Instructores" },
  { id: "objects", en: "Mailboxes, anvils, forges and meeting stones", es: "Buzones, yunques, forjas y rocas de encuentro" },
  { id: "directions", en: "Guards' directions", es: "Indicaciones de guardias" },
  { id: "entrances", en: "Dungeon entrances", es: "Entradas de mazmorras" },
  { id: "graveyards", en: "Graveyards", es: "Cementerios" },
  { id: "quests", en: "Quests", es: "Misiones" },
  { id: "questitems", en: "Quest items", es: "Objetos de misión" },
  { id: "kills", en: "Enemies", es: "Enemigos" },
  { id: "sightings", en: "Creatures seen", es: "Criaturas vistas" },
  { id: "opened", en: "Chests and objects opened", es: "Cofres y objetos abiertos" },
  { id: "pools", en: "Fishing pools", es: "Bancos de peces" },
  { id: "drops", en: "Loot", es: "Botín" },
  { id: "stock", en: "Vendors' goods", es: "Lo que venden los vendedores" },
  { id: "training", en: "What trainers teach", es: "Lo que enseñan los instructores" },
  { id: "loot", en: "How often items drop", es: "Cada cuánto cae cada objeto" },
  { id: "skinning", en: "What creatures give when skinned", es: "Lo que da cada criatura al desollarla" },
  { id: "questtimes", en: "How long quests take", es: "Cuánto tardan las misiones" },
  { id: "deaths", en: "Where you died", es: "Dónde has muerto" },
  { id: "nothing", en: "Searches that found nothing", es: "Búsquedas sin resultados" },
];

// kind of line -> its group (a function of its fields: an NPC who trains is
// a trainer, as in the game) and its name
export const KINDS = {
  npc: { group: (f) => ((f[5] || "").split(" ").includes("trainer") ? "trainers" : "services"), name: (f) => f[2] },
  object: { group: () => "objects", name: (f) => f[0] },
  entrance: { group: () => "entrances", name: (f) => f[1] },
  direction: { group: () => "directions", name: (f) => [f[1], f[2]].filter(Boolean).join(" · ") },
  graveyard: { group: () => "graveyards", name: (f) => f[0] },
  quest: { group: () => "quests", name: (f) => f[2] },
  questitem: { group: () => "questitems", name: (f) => f[2] },
  kill: { group: () => "kills", name: (f) => f[2] },
  sighting: { group: () => "sightings", name: (f) => f[2] },
  opened: { group: () => "opened", name: (f) => f[2] || f[0] },
  pool: { group: () => "pools", name: (f) => f[1] },
  drop: { group: () => "drops", name: (f) => f[2] },
  stock: { group: () => "stock", name: (f) => f[2] },
  training: { group: () => "training", name: (f) => f[2] },
  loot: { group: () => "loot", name: (f) => f[0] },
  skin: { group: () => "skinning", name: (f) => f[0] },
  questtime: { group: () => "questtimes", name: (f) => f[0] },
  death: { group: () => "deaths", name: (f) => f[0] },
  nothing: { group: () => "nothing", name: (f) => f[0] },
};
export const FOLLOWERS = new Set(["objectactivities", "questtext", "questobjective", "questwho"]);

const BEGIN = /-----BEGIN MAPSCOUT (\d+) ([A-Z]+)-----/g;
const END = "-----END MAPSCOUT-----";

// The parts of a pasted text: [{ marks, how, body }], and the problems of
// what can't be a part ({ code, ... }: see PROBLEMS in page.js)
export function findParts(text) {
  const parts = [];
  const problems = [];
  const starts = [...String(text || "").matchAll(BEGIN)];
  if (starts.length === 0) {
    return { parts, problems: [{ code: "none" }] };
  }
  starts.forEach((start, i) => {
    const from = start.index + start[0].length;
    const next = i + 1 < starts.length ? starts[i + 1].index : text.length;
    const end = text.indexOf(END, from);
    if (end === -1 || end > next) {
      problems.push({ code: "cut", part: i + 1 });
      return;
    }
    const marks = Number(start[1]);
    if (marks !== MARKS) {
      problems.push({ code: "marks", part: i + 1, marks });
      return;
    }
    if (start[2] !== "PLAIN" && start[2] !== "DEFLATE") {
      problems.push({ code: "how", part: i + 1, how: start[2] });
      return;
    }
    parts.push({ part: i + 1, how: start[2], body: text.slice(from, end).replace(/^\s*\n/, "").replace(/\n\s*$/, "") });
  });
  return { parts, problems };
}

function fromBase64(text) {
  const clean = text.replace(/\s+/g, "");
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean) || clean.length % 4 === 1) {
    throw new Error("not Base64");
  }
  const binary = atob(clean);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function inflate(bytes, format) {
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream(format));
  return new TextDecoder("utf-8", { fatal: true }).decode(await new Response(stream).arrayBuffer());
}

// The text inside a part (a compressed one inflated), or a problem
export async function openPart(part) {
  if (part.how === "PLAIN") {
    return { text: part.body };
  }
  let bytes;
  try {
    bytes = fromBase64(part.body);
  } catch {
    return { problem: { code: "broken", part: part.part } };
  }
  for (const format of ["deflate-raw", "deflate"]) {
    try {
      return { text: await inflate(bytes, format) };
    } catch {
      // the other one, or a broken text
    }
  }
  return { problem: { code: "broken", part: part.part } };
}

// One part's text read: { id, locale, pack, build, records: [{ kind, fields }],
// newer: { kind: lines } } or a problem
export function readText(text, partNumber) {
  const lines = String(text).replace(/\r\n/g, "\n").split("\n");
  const header = lines[0].split("\t");
  if (header[0] !== "contribution" || header.length < 3) {
    return { problem: { code: "header", part: partNumber } };
  }
  const format = Number(header[1]);
  if (format !== FORMAT) {
    return { problem: { code: format > FORMAT ? "newer" : "format", part: partNumber, format: header[1] } };
  }
  if (!header[2]) {
    return { problem: { code: "header", part: partNumber } };
  }
  const read = { id: header[2], locale: header[3] || "", pack: header[4] || "", build: header[5] || "", records: [], newer: {} };
  for (const line of lines.slice(1)) {
    if (!line.trim()) {
      continue;
    }
    const fields = line.split("\t");
    const kind = fields.shift();
    if (FOLLOWERS.has(kind)) {
      continue; // part of the record before it
    }
    if (KINDS[kind]) {
      read.records.push({ kind, fields });
    } else {
      read.newer[kind] = (read.newer[kind] || 0) + 1; // a later MapScout's: kept, not understood here
    }
  }
  return read;
}

// Everything in a pasted text: { parts, records, byGroup: { group: [names] },
// newer: { kind: count }, locale, pack, build, contributors, id (the first
// part's anonymous ID, for the impact page's link, #681), problems }.
// ok: there is something to send and nothing wrong
export async function readAll(text) {
  const out = { parts: 0, records: 0, byGroup: {}, newer: {}, locale: "", pack: "", build: "", contributors: 0, id: "", problems: [] };
  if (String(text || "").length > MAX_LETTERS) {
    out.problems.push({ code: "long" });
    return finish(out);
  }
  const { parts, problems } = findParts(text);
  out.problems.push(...problems);
  const ids = new Set();
  for (const part of parts) {
    const opened = await openPart(part);
    if (opened.problem) {
      out.problems.push(opened.problem);
      continue;
    }
    const read = readText(opened.text, part.part);
    if (read.problem) {
      out.problems.push(read.problem);
      continue;
    }
    out.parts += 1;
    ids.add(read.id);
    out.id = out.id || read.id;
    out.locale = out.locale || read.locale;
    out.pack = out.pack || read.pack;
    out.build = out.build || read.build;
    for (const record of read.records) {
      const spec = KINDS[record.kind];
      const group = spec.group(record.fields);
      (out.byGroup[group] = out.byGroup[group] || []).push(spec.name(record.fields) || "");
      out.records += 1;
    }
    for (const [kind, count] of Object.entries(read.newer)) {
      out.newer[kind] = (out.newer[kind] || 0) + count;
    }
  }
  out.contributors = ids.size;
  return finish(out);
}

function finish(out) {
  out.ok = out.problems.length === 0 && out.records + Object.values(out.newer).reduce((a, b) => a + b, 0) > 0;
  if (out.problems.length === 0 && !out.ok) {
    out.problems.push({ code: "empty" });
  }
  return out;
}
