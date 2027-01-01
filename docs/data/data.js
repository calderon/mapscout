// MapScout: everything its data pack knows, in figures (data.json, made from
// the pack by dev/tools/site/data_page.py: no figure is written here). Nothing
// is stored in the browser.

const TEXTS = {
  en: {
    other: "Español",
    home: "Home",
    contribute: "Contribute",
    title: "Everything MapScout knows",
    intro: "The quests, creatures, loot, prices, trainers and services of WoW Forever, noted down one by one while playing. Every version brings more.",
    quests: "quests",
    questsText: "With their whole text, objectives and rewards. Their texts are in Spanish only, for now.",
    questsNpcs: "places of NPCs who give or take them",
    questsChained: "with the next one of their chain",
    questsTimed: "with how long they take on average",
    creatures: "creatures",
    creaturesText: "Where they live and what they drop.",
    creaturesAreas: "with their area drawn on the map",
    creaturesRare: "rares",
    creaturesElite: "rare elites",
    creaturesBoss: "world bosses",
    items: "items",
    itemsText: "Where they drop or where to buy them.",
    itemsSold: "that can be bought, with their price",
    itemsSellers: "vendors who sell them",
    itemsChance: "with their chance to drop",
    itemsFarm: "with the best places to farm them",
    learn: "spells",
    learnText: "What can be learned, who teaches it and for how much.",
    learnClasses: "for a class",
    learnRecipes: "recipes",
    learnTrainers: "trainers, by name",
    services: "services",
    servicesText: "What you look for when you reach a town.",
    servicesVendors: "vendors",
    servicesHealers: "spirit healers",
    servicesStones: "meeting stones",
    world: "dungeons and raids",
    worldText: "And the towns, places and routes to get there.",
    worldEntrances: "with their entrance checked in the game",
    worldTowns: "towns and cities",
    worldPlaces: "named places",
    worldSubzones: "subzones",
    worldDocks: "docks of boats, zeppelins, skyships and trams",
    worldLifts: "lifts",
    kinds: { repair: "Repair", mailbox: "Mailboxes", bank: "Banks", inn: "Inns", auction: "Auction houses", others: "Others" },
    levels: { quests: "Quests by level", creatures: "Creatures by level" },
    bin: (from, to, n) => `Levels ${from}–${to}: ${n}`,
    origin: "Where it comes from",
    originText: "Quests, creatures, loot, prices, trainers and services are noted down while playing WoW Forever.",
    originGame: "Names of places and travel routes come from the game itself. Some dungeon entrances come from Exehn’s DungeonJournal, with permission.",
    missing: "Is something missing?",
    missingText: "Turn on contributions, play as always and send us what you find. It’s 100% anonymous.",
    send: "Send what you found",
    impact: "See what players’ data has added",
    footer: "MapScout is not affiliated with Blizzard Entertainment.",
    build: (v) => `Data of the game’s version ${v}.`,
  },
  es: {
    other: "English",
    home: "Inicio",
    contribute: "Contribuir",
    title: "Todo lo que sabe MapScout",
    intro: "Las misiones, criaturas, botín, precios, instructores y servicios de WoW Forever, apuntados uno a uno mientras jugamos. Cada versión trae más.",
    quests: "misiones",
    questsText: "Con sus textos completos, objetivos y recompensas. De momento, los textos están solo en español.",
    questsNpcs: "sitios de PNJ que las dan o las reciben",
    questsChained: "con la siguiente de su cadena",
    questsTimed: "con el tiempo medio que lleva completarlas",
    creatures: "criaturas",
    creaturesText: "Dónde viven y qué sueltan.",
    creaturesAreas: "con su área dibujada en el mapa",
    creaturesRare: "raros",
    creaturesElite: "raros élite",
    creaturesBoss: "jefes del mundo",
    items: "objetos",
    itemsText: "Dónde caen o dónde se compran.",
    itemsSold: "que se compran, con su precio",
    itemsSellers: "vendedores que los venden",
    itemsChance: "con su probabilidad de botín",
    itemsFarm: "con los mejores sitios para farmearlos",
    learn: "hechizos",
    learnText: "Lo que se puede aprender, quién lo enseña y por cuánto.",
    learnClasses: "de clase",
    learnRecipes: "recetas",
    learnTrainers: "instructores, con su nombre",
    services: "servicios",
    servicesText: "Lo que buscas al llegar a una ciudad.",
    servicesVendors: "vendedores",
    servicesHealers: "ángeles de la resurrección",
    servicesStones: "rocas de encuentro",
    world: "mazmorras y bandas",
    worldText: "Y las ciudades, lugares y rutas para llegar.",
    worldEntrances: "con la entrada comprobada en el juego",
    worldTowns: "pueblos y ciudades",
    worldPlaces: "lugares con nombre",
    worldSubzones: "subzonas",
    worldDocks: "muelles de barcos, zepelines, naves y tranvías",
    worldLifts: "ascensores",
    kinds: { repair: "Reparación", mailbox: "Buzones", bank: "Bancos", inn: "Posadas", auction: "Subastas", others: "Otros" },
    levels: { quests: "Misiones por nivel", creatures: "Criaturas por nivel" },
    bin: (from, to, n) => `Niveles ${from}–${to}: ${n}`,
    origin: "De dónde sale",
    originText: "Las misiones, criaturas, botín, precios, instructores y servicios se apuntan jugando a WoW Forever.",
    originGame: "Los nombres de los lugares y las rutas de viaje salen del propio juego. Algunas entradas de mazmorras vienen de DungeonJournal, de Exehn, con su permiso.",
    missing: "¿Falta algo?",
    missingText: "Enciende las colaboraciones, juega como siempre y envíanos lo que encuentres. Es 100% anónimo.",
    send: "Envía lo que has descubierto",
    impact: "Mira lo que han aportado los datos de los jugadores",
    footer: "MapScout no está afiliado a Blizzard Entertainment.",
    build: (v) => `Datos de la versión ${v} del juego.`,
  },
};

const MAIN_KINDS = ["repair", "mailbox", "bank", "inn", "auction"];
const $ = (id) => document.getElementById(id);

let language = (navigator.language || "en").toLowerCase().startsWith("es") ? "es" : "en";
let data = null;

const number = (n) => new Intl.NumberFormat(language, { useGrouping: "always" }).format(n);

function make(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function renderTexts() {
  const t = TEXTS[language];
  document.documentElement.lang = language;
  document.title = `MapScout · ${t.title}`;
  for (const node of document.querySelectorAll("[data-t]")) node.textContent = t[node.dataset.t];
  $("language").textContent = t.other;
  $("language").lang = language === "es" ? "en" : "es";
}

function renderFigures() {
  if (!data) return;
  const t = TEXTS[language];
  for (const node of document.querySelectorAll("[data-n]")) {
    const [group, name] = node.dataset.n.split(".");
    node.textContent = number(data[group][name]);
  }
  for (const figure of document.querySelectorAll("[data-levels]")) renderLevels(figure, t);
  const kinds = data.services.kinds;
  const rows = MAIN_KINDS.map((kind) => [t.kinds[kind], kinds[kind] || 0]);
  rows.push([t.kinds.others, data.services.total - rows.reduce((sum, row) => sum + row[1], 0)]);
  const most = Math.max(...rows.map((row) => row[1]));
  $("kinds").replaceChildren(...rows.map(([name, n]) => {
    const row = make("li");
    const bar = make("i");
    bar.style.width = `${(n / most) * 80}%`;
    const line = make("div");
    line.append(bar, make("span", number(n)));
    row.append(make("span", name), line);
    return row;
  }));
  $("build").textContent = t.build(data.build);
}

// How many quests or creatures for each five levels; the caption says the
// one under the mouse (or with the focus), the highest otherwise
function renderLevels(figure, t) {
  const kind = figure.dataset.levels;
  const counts = data[kind].levels;
  const most = Math.max(...counts);
  const caption = make("figcaption");
  const say = (i) => {
    caption.textContent = i === null ? t.levels[kind] : `${t.levels[kind]} · ${t.bin(i * 5 + 1, i * 5 + 5, number(counts[i]))}`;
  };
  const bars = make("div", undefined, "bars");
  const axis = make("div", undefined, "axis");
  axis.setAttribute("aria-hidden", "true");
  counts.forEach((n, i) => {
    const bar = make("div", undefined, "bar");
    bar.tabIndex = 0;
    bar.setAttribute("role", "img");
    bar.setAttribute("aria-label", t.bin(i * 5 + 1, i * 5 + 5, number(n)));
    const fill = make("i");
    fill.style.height = `${(n / most) * 100}%`;
    bar.append(fill);
    for (const event of ["mouseenter", "focus"]) bar.addEventListener(event, () => say(i));
    for (const event of ["mouseleave", "blur"]) bar.addEventListener(event, () => say(null));
    bars.append(bar);
    axis.append(make("span", i % 2 === 1 ? String(i * 5 + 5) : ""));
  });
  say(null);
  figure.replaceChildren(caption, bars, axis);
}

$("language").addEventListener("click", () => {
  language = language === "es" ? "en" : "es";
  renderTexts();
  renderFigures();
});

renderTexts();
const answer = await fetch("data.json");
if (answer.ok) {
  data = await answer.json();
  data.world.instances = data.world.dungeons + data.world.raids;
  renderFigures();
}
