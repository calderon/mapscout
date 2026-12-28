// MapScout: what players' contributions have added (#681). Reads data.json
// (made by the weekly import, dev/tools/datagen/impact.py): totals, one row
// per week, and per player counts under a hash of their anonymous ID. A
// pasted ID is hashed here (SHA-256, the first 16 hex letters, as impact.py
// does) and looked up: the ID never leaves the browser, and nothing is kept.
// A link from the contribution page's thanks may carry it: #id=<id>.

export const TEXTS = {
  en: {
    lang: "en",
    title: "What your data has added",
    intro: "Every week, what players send is checked: what enough of them agree on goes into MapScout's data for everyone. Only counts are shown here, never anyone's data.",
    totals: "So far",
    players: (n) => (n === 1 ? "1 player" : `${n} players`),
    texts: (n) => (n === 1 ? "1 text sent" : `${n} texts sent`),
    categories: { creatures: "Creatures", quests: "Quests", items: "Items", places: "Places" },
    weeks: "Week by week",
    week: "Week of",
    who: "Players",
    added: "Added",
    noWeeks: "Nothing yet: the first import runs on Monday.",
    yours: "Your impact",
    yoursHelp: ["Type ", "/ms contribute status", " in the game: it shows your anonymous ID. Paste it here."],
    idLabel: "Your anonymous ID",
    find: "Find",
    found: (e) => `You sent ${e.texts === 1 ? "1 text" : `${e.texts} texts`} with ${e.records === 1 ? "1 entry" : `${e.records} entries`}; ${e.agreed === 1 ? "1 of them is" : `${e.agreed} of them are`} in MapScout's data now. Thank you!`,
    since: (first, last) => (first === last ? `Sent on ${first}.` : `From ${first} to ${last}.`),
    notFound: "We have nothing from that ID yet. Texts are brought in every Monday: if you sent one this week, look again next week.",
    badId: "That doesn't look like a MapScout ID: it is 16 letters and numbers, like 3f9a0c1d7e2b4a65.",
    updated: (day) => `Updated on ${day}.`,
    other: "Español",
    footer: "MapScout only uses what you send to improve its data for everyone. Nothing is stored in your browser.",
  },
  es: {
    lang: "es",
    title: "Lo que han aportado tus datos",
    intro: "Cada semana se revisa lo que envían los jugadores: lo que confirman bastantes de ellos entra en los datos de MapScout para todos. Aquí solo se ven recuentos, nunca los datos de nadie.",
    totals: "Hasta ahora",
    players: (n) => (n === 1 ? "1 jugador" : `${n} jugadores`),
    texts: (n) => (n === 1 ? "1 texto enviado" : `${n} textos enviados`),
    categories: { creatures: "Criaturas", quests: "Misiones", items: "Objetos", places: "Lugares" },
    weeks: "Semana a semana",
    week: "Semana del",
    who: "Jugadores",
    added: "Añadido",
    noWeeks: "Aún nada: la primera importación es el lunes.",
    yours: "Lo que has aportado tú",
    yoursHelp: ["Escribe ", "/ms contribute status", " en el juego: te enseña tu identificador anónimo. Pégalo aquí."],
    idLabel: "Tu identificador anónimo",
    find: "Buscar",
    found: (e) => `Enviaste ${e.texts === 1 ? "1 texto" : `${e.texts} textos`} con ${e.records === 1 ? "1 dato" : `${e.records} datos`}; ${e.agreed === 1 ? "1 de ellos ya está" : `${e.agreed} de ellos ya están`} en los datos de MapScout. ¡Gracias!`,
    since: (first, last) => (first === last ? `Enviado el ${first}.` : `Del ${first} al ${last}.`),
    notFound: "Aún no tenemos nada de ese identificador. Los textos se importan cada lunes: si enviaste uno esta semana, vuelve a mirar la semana que viene.",
    badId: "Eso no parece un identificador de MapScout: son 16 letras y números, como 3f9a0c1d7e2b4a65.",
    updated: (day) => `Actualizado el ${day}.`,
    other: "English",
    footer: "MapScout solo usa lo que envías para mejorar sus datos para todos. No se guarda nada en tu navegador.",
  },
};

export const CATEGORIES = ["creatures", "quests", "items", "places"];

// An anonymous ID as typed or pasted: its 16 hex letters, or null
export function cleanId(text) {
  const id = String(text || "").trim().toLowerCase();
  return /^[0-9a-f]{16}$/.test(id) ? id : null;
}

// How data.json lists an ID: the first 16 hex letters of its SHA-256
export async function idHash(id, subtle = globalThis.crypto && globalThis.crypto.subtle) {
  const digest = await subtle.digest("SHA-256", new TextEncoder().encode(id));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("").slice(0, 16);
}

// A player's counts in data.json, or null
export async function findId(data, text) {
  const id = cleanId(text);
  if (!id) {
    return undefined; // not an ID at all
  }
  const ids = (data && data.ids) || {};
  return ids[await idHash(id)] || null;
}

// The ID a link brings (#id=<id>), or ""
export function idFromHash(hash) {
  const match = /(?:^#|&)id=([0-9a-fA-F]{16})(?:&|$)/.exec(String(hash || ""));
  return match ? match[1].toLowerCase() : "";
}

// The weeks, newest first, each with what it added in a line ("Creatures 3 · Items 12"),
// leaving out what added nothing
export function weekRows(data, s) {
  return ((data && data.weeks) || []).slice().reverse().map((week) => ({
    week: week.week,
    players: week.players || 0,
    added: CATEGORIES.filter((c) => (week.added || {})[c] > 0)
      .map((c) => `${s.categories[c]} ${week.added[c]}`).join(" · ") || "—",
  }));
}

// The page ----------------------------------------------------------------------

if (typeof document !== "undefined") {
  const $ = (id) => document.getElementById(id);
  let language = (navigator.language || "en").toLowerCase().startsWith("es") ? "es" : "en";
  let data = null;
  let answer = null; // { kind: "found" | "notFound" | "badId", entry }

  const t = () => TEXTS[language];

  function render() {
    const s = t();
    document.documentElement.lang = s.lang;
    document.title = `MapScout · ${s.title}`;
    $("title").textContent = s.title;
    $("intro").textContent = s.intro;
    $("totals-title").textContent = s.totals;
    $("weeks-title").textContent = s.weeks;
    $("yours-title").textContent = s.yours;
    $("help-before").textContent = s.yoursHelp[0];
    $("help-code").textContent = s.yoursHelp[1];
    $("help-after").textContent = s.yoursHelp[2];
    $("id-label").textContent = s.idLabel;
    $("find").textContent = s.find;
    $("language").textContent = s.other;
    $("language").lang = language === "es" ? "en" : "es";
    $("footer").textContent = s.footer;
    const totals = (data && data.totals) || { players: 0, texts: 0, agreed: {} };
    $("players").textContent = s.players(totals.players || 0);
    $("texts").textContent = s.texts(totals.texts || 0);
    const list = $("agreed");
    list.textContent = "";
    for (const category of CATEGORIES) {
      const item = document.createElement("li");
      const number = document.createElement("strong");
      number.textContent = String((totals.agreed || {})[category] || 0);
      item.append(number, document.createTextNode(` ${s.categories[category]}`));
      list.append(item);
    }
    const rows = weekRows(data, s);
    const body = $("weeks-body");
    body.textContent = "";
    $("weeks-table").hidden = rows.length === 0;
    $("no-weeks").hidden = rows.length > 0;
    $("no-weeks").textContent = s.noWeeks;
    $("head-week").textContent = s.week;
    $("head-who").textContent = s.who;
    $("head-added").textContent = s.added;
    for (const row of rows) {
      const line = document.createElement("tr");
      for (const value of [row.week, String(row.players), row.added]) {
        const cell = document.createElement("td");
        cell.textContent = value;
        line.append(cell);
      }
      body.append(line);
    }
    $("updated").textContent = data && data.updated ? s.updated(data.updated) : "";
    const result = $("result");
    if (!answer) {
      result.hidden = true;
    } else {
      result.hidden = false;
      result.className = answer.kind === "found" ? "result found" : "result wrong";
      result.textContent = answer.kind === "found"
        ? `${s.found(answer.entry)} ${answer.entry.first ? s.since(answer.entry.first, answer.entry.last) : ""}`.trim()
        : s[answer.kind];
    }
  }

  async function find() {
    const entry = await findId(data, $("id").value);
    answer = entry === undefined ? { kind: "badId" } : entry ? { kind: "found", entry } : { kind: "notFound" };
    render();
  }

  $("language").addEventListener("click", () => {
    language = language === "es" ? "en" : "es";
    render();
  });
  $("form").addEventListener("submit", (event) => {
    event.preventDefault();
    find();
  });

  render();
  fetch("data.json", { cache: "no-cache" })
    .then((response) => (response.ok ? response.json() : null))
    .catch(() => null)
    .then(async (loaded) => {
      data = loaded;
      const linked = idFromHash(location.hash);
      if (linked) {
        $("id").value = linked;
        history.replaceState(null, "", location.pathname); // the ID doesn't stay in the address
        await find();
      } else {
        render();
      }
    });
}
