// MapScout home page: its texts in both languages, the language button and the
// little map of the header. Nothing is stored in the browser.
"use strict";

const TEXTS = {
  en: {
    other: "Español",
    spots: ["Bank", "Flight master", "Copper vein", "45 67"],
    pageTitle: "Find anything on the world map",
    sections: "Sections",
    features: "Features",
    install: "Install",
    api: "API",
    contribute: "Contribute",
    title: "Find anything on the world map",
    lead: "MapScout is a search bar built into WoW Forever’s world map. Type a zone, a bank, a flight master, a quest, an item or some coordinates, and see where it is, right on the map.",
    facts: "Free · For WoW Forever · In English and Spanish",
    get: "Get it on CurseForge",
    how: "How to install",
    screenshots: "Screenshots",
    full: "Full instructions",
    app: "With the CurseForge app",
    recommended: "(recommended)",
    appText: "Search for <strong>MapScout</strong> under World of Warcraft (WoW Forever) and click <strong>Install</strong>. The app keeps it up to date.",
    hand: "By hand",
    data: "Data",
    known: "What MapScout already knows",
    knownText: "Noted down one by one while playing WoW Forever. Every version brings more.",
    knownQuests: "quests",
    knownQuestsText: "with their text, objectives and rewards",
    knownCreatures: "creatures",
    knownCreaturesText: "where they live and what they drop",
    knownItems: "items",
    knownItemsText: "where they drop or where to buy them",
    knownSpells: "spells",
    knownSpellsText: "who teaches them and for how much",
    knownMore: "See everything it knows",
    helpTitle: "Help improve its data",
    helpText: "If you want, MapScout notes down what you discover while playing, and you send it from our page. It’s <strong>100% anonymous</strong> and off until you turn it on.",
    helpButton: "Send what you found",
    helpImpact: "See what players’ data has added",
    apiTitle: "For addon authors",
    apiText: "Any addon can add its own results and actions to the search with the public API, <code>MapScoutAPI</code>.",
    apiButton: "Read the API",
    links: "Links",
    bug: "Report a bug",
    languages: "Spanish when the game is in Spanish (Spain or Mexico), English in any other language.",
    legal: "MapScout is not affiliated with Blizzard Entertainment. All Rights Reserved; using its public API is free.",
    feature1: "One bar for everything",
    feature1Text: "Places, dungeons and raids, flights, boats and zeppelins, city services, trainers, quests, creatures, items, veins, herbs, chests and fishing pools.",
    feature2: "Near you first",
    feature2Text: "What is in the zone you are looking at comes first, with its distance.",
    feature3: "See it before you go",
    feature3Text: "Hover a result and its spot glows on the map; click it and MapScout opens its map.",
    feature4: "Say what you are after with @",
    feature4Text: "<code>@bank</code>, <code>@quest</code>, <code>@trainer</code>… narrow the search to one kind of thing.",
    feature5: "Creatures and items",
    feature5Text: "Where creatures roam, coloured by their level for you; where an item drops, how often, and who sells it.",
    feature6: "A card for each result",
    feature6Text: "Right-click › See details: a creature’s 3D model, an item’s sources, a quest’s objectives, rewards and chain.",
    feature7: "Light and fast",
    feature7Text: "Turn off what you don’t use and it isn’t even loaded.",
    feature8: "Better with your addons",
    feature8Text: "QuestieDB, GatherMate2 and AllTheThings add their data, only if you have them.",
    shot1: "Where to find wool cloth in the Barrens",
    shot1Alt: "The map of the Barrens with “paño de lana” (wool cloth) in the search bar: beside it, the chests and creatures that give it, with their distance",
    shot2: "A highlighted result and its spots on the map",
    shot2Alt: "A creature highlighted in the list, with the spots where it roams marked on the map",
    shot3: "An item’s card: where it comes from",
    shot3Alt: "The card of an item, linen cloth, with the creatures that drop it",
    shot4: "A trainer’s card: what it teaches",
    shot4Alt: "The card of Waldor, a leatherworking trainer: his 3D model, where he is and what he teaches",
    shot5: "A creature’s card: where it roams and what it drops",
    shot5Alt: "The card of a creature: its 3D model, where it roams, how many you have killed and what it drops",
    step1: "Close the game.",
    step2: "Download the zip from CurseForge and copy all its folders into <code>World of Warcraft/<wbr>_forever_/<wbr>Interface/<wbr>AddOns/</code>.",
    step3: "Start the game: the chat says <code class=\"whole\">MapScout: v… loaded</code>. Open the map and type.",
  },
  es: {
    other: "English",
    spots: ["Banco", "Maestro de vuelo", "Filón de cobre", "45 67"],
    pageTitle: "Encuentra lo que sea en el mapa del mundo",
    sections: "Secciones",
    features: "Funciones",
    install: "Instalar",
    api: "API",
    contribute: "Contribuir",
    title: "Encuentra lo que sea en el mapa del mundo",
    lead: "MapScout es un buscador integrado en el mapa del mundo de WoW Forever. Escribe una zona, un banco, un maestro de vuelo, una misión, un objeto o unas coordenadas, y mira dónde está, en el propio mapa.",
    facts: "Gratis · Para WoW Forever · En español e inglés",
    get: "Descárgalo en CurseForge",
    how: "Cómo instalarlo",
    screenshots: "Capturas",
    full: "Instrucciones completas",
    app: "Con la aplicación de CurseForge",
    recommended: "(recomendado)",
    appText: "Busca <strong>MapScout</strong> en World of Warcraft (WoW Forever) y pulsa <strong>Instalar</strong>. La aplicación lo mantiene al día.",
    hand: "A mano",
    data: "Datos",
    known: "Lo que ya sabe MapScout",
    knownText: "Apuntado uno a uno mientras jugamos a WoW Forever. Cada versión trae más.",
    knownQuests: "misiones",
    knownQuestsText: "con su texto, objetivos y recompensas",
    knownCreatures: "criaturas",
    knownCreaturesText: "dónde viven y qué sueltan",
    knownItems: "objetos",
    knownItemsText: "dónde caen o dónde se compran",
    knownSpells: "hechizos",
    knownSpellsText: "quién los enseña y por cuánto",
    knownMore: "Mira todo lo que sabe",
    helpTitle: "Ayuda a mejorar sus datos",
    helpText: "Si quieres, MapScout apunta lo que descubres jugando y lo envías desde nuestra página. Es <strong>100% anónimo</strong> y está apagado hasta que lo enciendes.",
    helpButton: "Envía lo que has descubierto",
    helpImpact: "Mira lo que han aportado los datos de los jugadores",
    apiTitle: "Para autores de addons",
    apiText: "Cualquier addon puede añadir sus propios resultados y acciones a la búsqueda con la API pública, <code>MapScoutAPI</code>.",
    apiButton: "Ver la API",
    links: "Enlaces",
    bug: "Informar de un error",
    languages: "En español si el juego está en español (de España o de México), en inglés en cualquier otro idioma.",
    legal: "MapScout no está afiliado a Blizzard Entertainment. Todos los derechos reservados; usar su API pública es libre.",
    feature1: "Una barra para todo",
    feature1Text: "Lugares, mazmorras y bandas, vuelos, barcos y zepelines, servicios de las ciudades, instructores, misiones, criaturas, objetos, menas, hierbas, cofres y bancos de peces.",
    feature2: "Primero lo que tienes cerca",
    feature2Text: "Lo que está en la zona que miras sale primero, con su distancia.",
    feature3: "Míralo antes de ir",
    feature3Text: "Pasa el ratón por un resultado y su sitio brilla en el mapa; púlsalo y MapScout abre su mapa.",
    feature4: "Di qué buscas con @",
    feature4Text: "<code>@banco</code>, <code>@mision</code>, <code>@instructor</code>… limitan la búsqueda a un tipo de cosa.",
    feature5: "Criaturas y objetos",
    feature5Text: "Dónde andan las criaturas, del color de su nivel para ti; dónde cae un objeto, cada cuánto y quién lo vende.",
    feature6: "Una ficha para cada resultado",
    feature6Text: "Clic derecho › Ver detalles: el modelo 3D de una criatura, las fuentes de un objeto, los objetivos, recompensas y cadena de una misión.",
    feature7: "Ligero y rápido",
    feature7Text: "Apaga lo que no uses y ni siquiera se carga.",
    feature8: "Mejor con tus addons",
    feature8Text: "QuestieDB, GatherMate2 y AllTheThings añaden sus datos, solo si los tienes.",
    shot1: "Dónde encontrar paño de lana en Los Baldíos",
    shot1Alt: "El mapa de Los Baldíos con «paño de lana» en el buscador: al lado, los cofres y las criaturas que lo dan, con su distancia",
    shot2: "Un resultado resaltado y sus sitios en el mapa",
    shot2Alt: "La criatura Cazador Lomopelo resaltada en la lista y los puntos donde anda señalados en el mapa",
    shot3: "La ficha de un objeto: de dónde sale",
    shot3Alt: "La ficha del paño de lino, con las criaturas que lo sueltan",
    shot4: "La ficha de un instructor: lo que enseña",
    shot4Alt: "La ficha de Waldor, oficial peletero: su modelo 3D, dónde está y lo que enseña",
    shot5: "La ficha de una criatura: dónde anda y lo que suelta",
    shot5Alt: "La ficha del Cazador Lomopelo: su modelo 3D, dónde anda, cuántos has matado y lo que suelta",
    step1: "Cierra el juego.",
    step2: "Descarga el zip de CurseForge y copia todas sus carpetas en <code>World of Warcraft/<wbr>_forever_/<wbr>Interface/<wbr>AddOns/</code>.",
    step3: "Arranca el juego: el chat dice <code class=\"whole\">MapScout: v… cargada</code>. Abre el mapa y escribe.",
  },
};

// Where each search of the header's map is, in the drawing's units
const SPOTS = [{ x: 404, y: 236 }, { x: 512, y: 214 }, { x: 470, y: 112 }, { x: 392, y: 312 }];
const LENS = 92; // the lens's radius
const TIP = { x: 207, y: 276 }; // the end of the spyglass

const $ = (id) => document.getElementById(id);
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const rows = [...document.querySelectorAll(".row")];

let language = (navigator.language || "en").toLowerCase().startsWith("es") ? "es" : "en";
let chosen = 0;
let at = { ...SPOTS[0] };
let frame = 0;
let known = null;

function renderTexts() {
  const t = TEXTS[language];
  document.documentElement.lang = language;
  document.title = `MapScout · ${t.pageTitle}`;
  // The texts are ours, above: some carry <code>, <strong> or <wbr>
  for (const node of document.querySelectorAll("[data-t]")) node.innerHTML = t[node.dataset.t];
  for (const node of document.querySelectorAll("[data-alt]")) node.alt = t[node.dataset.alt];
  for (const node of document.querySelectorAll("[data-label]")) node.setAttribute("aria-label", t[node.dataset.label]);
  $("language").textContent = t.other;
  $("language").lang = language === "es" ? "en" : "es";
  rows.forEach((row, i) => { row.lastElementChild.textContent = t.spots[i]; });
  renderFigures();
  renderChosen();
}

// The figures of what MapScout knows, from data/data.json; the page has the
// ones of when it was written, for when that can't be read
function renderFigures() {
  for (const node of document.querySelectorAll("[data-n]")) {
    const [group, name] = node.dataset.n.split(".");
    const n = known ? known[group][name] : Number(node.textContent.replace(/\D/g, ""));
    node.textContent = new Intl.NumberFormat(language, { useGrouping: "always" }).format(n);
  }
}

function renderChosen() {
  $("typed").textContent = TEXTS[language].spots[chosen].toLowerCase();
  rows.forEach((row, i) => row.setAttribute("aria-pressed", String(i === chosen)));
}

function renderMap() {
  for (const circle of document.querySelectorAll(".at")) {
    circle.setAttribute("cx", at.x);
    circle.setAttribute("cy", at.y);
  }
  $("mark").setAttribute("transform", `translate(${at.x} ${at.y})`);
  const dx = at.x - TIP.x;
  const dy = at.y - TIP.y;
  const far = Math.hypot(dx, dy);
  const x = (-dy / far) * LENS; // the lens's edges, across the beam
  const y = (dx / far) * LENS;
  $("beam").setAttribute("points", `188,236 ${at.x - x},${at.y - y} ${at.x + x},${at.y + y} 226,316`);
}

function lookAt(i) {
  if (i === chosen) return;
  chosen = i;
  renderChosen();
  cancelAnimationFrame(frame);
  const from = at;
  const to = SPOTS[i];
  if (calm.matches) {
    at = { ...to };
    renderMap();
    return;
  }
  let start;
  const step = (now) => {
    start ??= now;
    const part = Math.min((now - start) / 450, 1);
    const eased = 1 - (1 - part) ** 3;
    at = { x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased };
    renderMap();
    if (part < 1) frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
}

rows.forEach((row, i) => {
  row.addEventListener("click", () => lookAt(i));
  row.addEventListener("mouseenter", () => lookAt(i));
});
$("language").addEventListener("click", () => {
  language = language === "es" ? "en" : "es";
  renderTexts();
});
renderTexts();
fetch("data/data.json")
  .then((answer) => (answer.ok ? answer.json() : null))
  .then((figures) => { known = figures; renderFigures(); })
  .catch(() => {});
