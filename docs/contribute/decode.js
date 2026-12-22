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

// Every kind of line format 1 can carry: its label and the name a record
// shows in the details. Lines that belong to the one before them (a quest's
// texts, a meeting stone's activities) are not records of their own.
export const KINDS = {
  npc: { en: "Service NPCs", es: "PNJ de servicio", name: (f) => f[2] },
  object: { en: "Mailboxes, anvils and meeting stones", es: "Buzones, yunques y rocas de encuentro", name: (f) => f[0] },
  entrance: { en: "Dungeon entrances", es: "Entradas de mazmorras", name: (f) => f[1] },
  direction: { en: "City guards' directions", es: "Indicaciones de guardias", name: (f) => [f[1], f[2]].filter(Boolean).join(" · ") },
  graveyard: { en: "Graveyards", es: "Cementerios", name: (f) => f[0] },
  quest: { en: "Quests", es: "Misiones", name: (f) => f[2] },
  questitem: { en: "Quest items", es: "Objetos de misión", name: (f) => f[2] },
  kill: { en: "Creatures killed", es: "Criaturas derrotadas", name: (f) => f[2] },
  sighting: { en: "Rares and world bosses seen", es: "Raros y jefes del mundo vistos", name: (f) => f[2] },
  opened: { en: "Chests and objects opened", es: "Cofres y objetos abiertos", name: (f) => f[2] || f[0] },
  pool: { en: "Fishing pools", es: "Bancos de peces", name: (f) => f[1] },
  drop: { en: "Items looted", es: "Objetos despojados", name: (f) => f[2] },
  stock: { en: "What vendors sell", es: "Lo que venden los vendedores", name: (f) => f[2] },
  training: { en: "What trainers teach", es: "Lo que enseñan los instructores", name: (f) => f[2] },
  loot: { en: "How often items drop", es: "Cada cuánto cae cada objeto", name: (f) => f[0] },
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

// Everything in a pasted text: { parts, records, byKind: { kind: [names] },
// newer: { kind: count }, locale, pack, build, contributors, problems }.
// ok: there is something to send and nothing wrong
export async function readAll(text) {
  const out = { parts: 0, records: 0, byKind: {}, newer: {}, locale: "", pack: "", build: "", contributors: 0, problems: [] };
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
    out.locale = out.locale || read.locale;
    out.pack = out.pack || read.pack;
    out.build = out.build || read.build;
    for (const record of read.records) {
      const spec = KINDS[record.kind];
      (out.byKind[record.kind] = out.byKind[record.kind] || []).push(spec.name(record.fields) || "");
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
