// MapScout contribution page (#174): the player pastes the text the game gave
// them, sees what it holds and sends it. Nothing is stored in the browser: no
// cookies of our own, no analytics.
//
// Sending (#175): POST WORKER_URL with JSON { text, turnstile }: text is what
// was pasted (every part, with its marks), turnstile the check's token. The
// Worker answers JSON { ok: true } or { ok: false, error: "<code>" }, code
// turnstile, invalid, long, busy or server (dev/contribution-worker).

import { GROUPS, readAll } from "./decode.js";
import { TURNSTILE_SITE_KEY, WORKER_URL } from "./config.js";

const TEXTS = {
  en: {
    lang: "en",
    title: "Send what you found",
    anonymous: ["It's 100% anonymous:", " no names of characters, guilds or realms, and no account needed."],
    steps: ["In the game, type ", "Copy the text of the window and paste it here.", "We'll show you what it holds before you send it."],
    paste: "Your MapScout text",
    placeholder: "-----BEGIN MAPSCOUT 1 DEFLATE-----\n...\n-----END MAPSCOUT-----",
    holds: "What it holds",
    parts: (n) => (n === 1 ? "1 text" : `${n} texts`),
    records: (n) => (n === 1 ? "1 entry" : `${n} entries`),
    newer: (kind, n) => `${n} × «${kind}»: from a newer MapScout, sent as it is`,
    more: (n) => `… and ${n} more`,
    unnamed: "(no name)",
    send: "Send",
    sending: "Sending…",
    soon: "Sending opens very soon. You can already check your text here.",
    thanks: "Thank you!",
    got: "We got it.",
    next: ["Back in the game, press ", "«I sent it»", " so MapScout marks those entries as sent."],
    again: "Send another text",
    impact: "See what players' data has added, and yours, from next Monday",
    failed: "It couldn't be sent: ",
    check: "Please complete the check above first.",
    other: "Español",
    footer: "MapScout only uses what you send to improve its data for everyone. Nothing is stored in your browser.",
    problems: {
      none: "This doesn't look like a MapScout text: it should start with «-----BEGIN MAPSCOUT».",
      cut: (p) => `Text ${p.part} is cut: its end mark «-----END MAPSCOUT-----» is missing. Copy it again, all of it.`,
      marks: (p) => `Text ${p.part} comes from a newer MapScout than this page knows. Reload the page and try again.`,
      how: (p) => `Text ${p.part} isn't in a form this page knows.`,
      broken: (p) => `Text ${p.part} is damaged: something changed while copying it. Copy it again from the game.`,
      header: (p) => `Text ${p.part} has no MapScout header: copy it again from the game.`,
      newer: (p) => `Text ${p.part} comes from a newer MapScout than this page knows. Reload the page and try again.`,
      format: (p) => `Text ${p.part} is in an old form this page doesn't read.`,
      long: "This is much longer than any MapScout text. Paste only what the game gave you.",
      empty: "This text holds nothing to send.",
    },
    errors: { turnstile: "the check failed, try again", invalid: "the text isn't valid", busy: "too many texts right now, try again in a minute", long: "the text is too long", server: "our side failed, try again later", network: "no connection, try again" },
  },
  es: {
    lang: "es",
    title: "Envía lo que has descubierto",
    anonymous: ["Es 100% anónimo:", " ni nombres de personajes, hermandades o reinos, ni hace falta cuenta."],
    steps: ["En el juego, escribe ", "Copia el texto de la ventana y pégalo aquí.", "Te enseñamos lo que contiene antes de enviarlo."],
    paste: "Tu texto de MapScout",
    placeholder: "-----BEGIN MAPSCOUT 1 DEFLATE-----\n...\n-----END MAPSCOUT-----",
    holds: "Lo que contiene",
    parts: (n) => (n === 1 ? "1 texto" : `${n} textos`),
    records: (n) => (n === 1 ? "1 dato" : `${n} datos`),
    newer: (kind, n) => `${n} × «${kind}»: de un MapScout más nuevo, se envía tal cual`,
    more: (n) => `… y ${n} más`,
    unnamed: "(sin nombre)",
    send: "Enviar",
    sending: "Enviando…",
    soon: "El envío se abre muy pronto. Ya puedes comprobar tu texto aquí.",
    thanks: "¡Gracias por colaborar!",
    got: "Lo hemos recibido.",
    next: ["En el juego, pulsa ", "«Ya lo he enviado»", " para que MapScout marque esos datos como enviados."],
    again: "Enviar otro texto",
    impact: "Mira lo que han aportado los datos de los jugadores, y los tuyos, desde el lunes",
    failed: "No se ha podido enviar: ",
    check: "Completa antes la comprobación de arriba.",
    other: "English",
    footer: "MapScout solo usa lo que envías para mejorar sus datos para todos. No se guarda nada en tu navegador.",
    problems: {
      none: "Esto no parece un texto de MapScout: debería empezar por «-----BEGIN MAPSCOUT».",
      cut: (p) => `El texto ${p.part} está cortado: le falta la marca del final «-----END MAPSCOUT-----». Cópialo otra vez, entero.`,
      marks: (p) => `El texto ${p.part} viene de un MapScout más nuevo que esta página. Recarga la página y prueba otra vez.`,
      how: (p) => `El texto ${p.part} no tiene una forma que esta página conozca.`,
      broken: (p) => `El texto ${p.part} está dañado: algo cambió al copiarlo. Cópialo otra vez desde el juego.`,
      header: (p) => `Al texto ${p.part} le falta el principio de MapScout: cópialo otra vez desde el juego.`,
      newer: (p) => `El texto ${p.part} viene de un MapScout más nuevo que esta página. Recarga la página y prueba otra vez.`,
      format: (p) => `El texto ${p.part} tiene una forma antigua que esta página no lee.`,
      long: "Esto es mucho más largo que cualquier texto de MapScout. Pega solo lo que te dio el juego.",
      empty: "Este texto no tiene nada que enviar.",
    },
    errors: { turnstile: "la comprobación falló, prueba otra vez", invalid: "el texto no es válido", busy: "demasiados envíos ahora mismo, prueba en un minuto", long: "el texto es demasiado largo", server: "ha fallado algo por nuestra parte, prueba más tarde", network: "sin conexión, prueba otra vez" },
  },
};

const SHOWN = 8; // names per kind, then "… and N more"
const $ = (id) => document.getElementById(id);

let language = (navigator.language || "en").toLowerCase().startsWith("es") ? "es" : "en";
let last = null; // the last text read
let token = ""; // Turnstile's
let sent = false; // the last text went through: the thanks are shown

// The map beside the title: how far the spyglass sees in each state
const LENS = { x: 430, y: 172, radius: { empty: 104, wrong: 104, read: 138, sent: 620 } };

function renderState() {
  const state = sent ? "sent" : !last ? "empty" : last.ok ? "read" : "wrong";
  document.body.dataset.state = state;
  $("form").hidden = sent;
  $("thanks").hidden = !sent;
  const radius = LENS.radius[state];
  for (const circle of document.querySelectorAll(".lens")) {
    circle.setAttribute("r", radius);
  }
  const x = 0.423 * radius; // the lens's edges, across the spyglass's direction
  const y = 0.906 * radius;
  $("beam").setAttribute("points", `188,236 ${LENS.x - x},${LENS.y - y} ${LENS.x + x},${LENS.y + y} 226,316`);
}

function t() {
  return TEXTS[language];
}

function problemText(problem) {
  const text = t().problems[problem.code] || t().problems.none;
  return typeof text === "function" ? text(problem) : text;
}

function canSend() {
  return Boolean(WORKER_URL && TURNSTILE_SITE_KEY);
}

function renderStatic() {
  const s = t();
  document.documentElement.lang = s.lang;
  document.title = `MapScout · ${s.title}`;
  $("title").textContent = s.title;
  $("anonymous").textContent = s.anonymous[0];
  $("anonymous-rest").textContent = s.anonymous[1];
  s.steps.forEach((step, i) => { $(`step-${i + 1}`).textContent = step; });
  $("thanks-title").textContent = s.thanks;
  $("thanks-got").textContent = s.got;
  $("next-before").textContent = s.next[0];
  $("next-button").textContent = s.next[1];
  $("next-after").textContent = s.next[2];
  $("again").textContent = s.again;
  $("impact").textContent = s.impact;
  $("paste-label").textContent = s.paste;
  $("text").placeholder = s.placeholder;
  $("language").textContent = s.other;
  $("language").lang = language === "es" ? "en" : "es";
  $("footer").textContent = s.footer;
  $("send").textContent = s.send;
  $("soon").textContent = canSend() ? "" : s.soon;
  $("soon").hidden = canSend();
}

function renderResult() {
  const s = t();
  const box = $("result");
  const send = $("send");
  renderState();
  box.replaceChildren();
  $("message").textContent = "";
  $("message").className = "message";
  if (!last) {
    box.hidden = true;
    send.disabled = true;
    return;
  }
  box.hidden = false;
  if (last.problems.length > 0) {
    const list = document.createElement("ul");
    list.className = "problems";
    for (const problem of last.problems) {
      const item = document.createElement("li");
      item.textContent = problemText(problem);
      list.append(item);
    }
    box.append(list);
  }
  if (last.records > 0 || Object.keys(last.newer).length > 0) {
    const top = document.createElement("div");
    top.className = "holds";
    const head = document.createElement("h2");
    head.textContent = s.holds;
    const sum = document.createElement("p");
    sum.className = "summary";
    sum.textContent = `${s.parts(last.parts)} · ${s.records(last.records)}`;
    top.append(head, sum);
    box.append(top);
    for (const group of GROUPS) {
      const names = last.byGroup[group.id];
      if (!names) {
        continue;
      }
      const details = document.createElement("details");
      const summary = document.createElement("summary");
      const label = document.createElement("span");
      label.textContent = group[language];
      const count = document.createElement("span");
      count.className = "count";
      count.textContent = names.length;
      summary.append(label, count);
      const list = document.createElement("ul");
      const unique = [...new Set(names.map((name) => name || s.unnamed))];
      for (const name of unique.slice(0, SHOWN)) {
        const item = document.createElement("li");
        item.textContent = name;
        list.append(item);
      }
      if (unique.length > SHOWN) {
        const item = document.createElement("li");
        item.className = "more";
        item.textContent = s.more(unique.length - SHOWN);
        list.append(item);
      }
      details.append(summary, list);
      box.append(details);
    }
    for (const [kind, n] of Object.entries(last.newer)) {
      const note = document.createElement("p");
      note.className = "note";
      note.textContent = s.newer(kind, n);
      box.append(note);
    }
  }
  send.disabled = !(last.ok && canSend());
}

async function check() {
  const text = $("text").value;
  last = text.trim() ? await readAll(text) : null;
  renderResult();
}

async function send() {
  const s = t();
  if (!last || !last.ok || !canSend()) {
    return;
  }
  const message = $("message");
  if (!token) {
    message.textContent = s.check;
    message.className = "message wrong";
    return;
  }
  const button = $("send");
  button.disabled = true;
  button.textContent = s.sending;
  try {
    const response = await fetch(WORKER_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ text: $("text").value, turnstile: token }),
    });
    const answer = await response.json().catch(() => ({}));
    if (response.ok && answer.ok) {
      // the impact page finds this player's counts by the ID in the link (#681): nothing is stored here
      $("impact").href = last.id ? `../impact/#id=${encodeURIComponent(last.id)}` : "../impact/";
      $("text").value = "";
      last = null;
      sent = true;
      renderResult();
      $("thanks-title").focus();
    } else {
      message.textContent = s.failed + (s.errors[answer.error] || answer.error || response.status);
      message.className = "message wrong";
      button.disabled = false;
    }
  } catch {
    message.textContent = s.failed + s.errors.network;
    message.className = "message wrong";
    button.disabled = false;
  } finally {
    button.textContent = s.send;
    if (window.turnstile) {
      window.turnstile.reset();
      token = "";
    }
  }
}

function startTurnstile() {
  if (!canSend()) {
    return;
  }
  window.onTurnstileReady = () => {
    window.turnstile.render("#turnstile", {
      sitekey: TURNSTILE_SITE_KEY,
      theme: "light", // the panel is always light
      callback: (value) => { token = value; },
      "expired-callback": () => { token = ""; },
    });
  };
  const script = document.createElement("script");
  script.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?onload=onTurnstileReady&render=explicit";
  script.async = true;
  document.head.append(script);
}

let timer = null;
$("text").addEventListener("input", () => {
  clearTimeout(timer);
  timer = setTimeout(check, 250);
});
$("send").addEventListener("click", send);
$("again").addEventListener("click", () => {
  sent = false;
  renderResult();
  $("text").focus();
});
$("language").addEventListener("click", () => {
  language = language === "es" ? "en" : "es";
  renderStatic();
  renderResult();
});

renderStatic();
renderResult();
startTurnstile();
