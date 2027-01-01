# MapScout

> *[Versión en español más abajo](#espanol)*

## English

**MapScout** is a search bar built into the world map. Type what you are looking for (a zone, a bank, a flight master, a dungeon, a quest from your log, an item, some coordinates…) and MapScout shows you where it is, right on the map.

It is **light and fast**: it looks like part of the game, and anything you turn off in its options is not loaded at all.

![Searching for a bank in Stormwind](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/banco.jpg)

### ✨ Features

* **One bar for everything**: places, dungeons and raids, flight masters, boats, zeppelins, trams and lifts, city services, trainers, spirit healers, meeting stones, quests, creatures, items, mining veins, herbs, treasure chests, fishing pools and books.
* **Results near you first**: what is in the zone you are looking at comes first, with its distance; the rest of the world below, grouped by continent and zone.
* **Preview on the map**: hover a result and a marker pulses on the spot, without changing the map. Click it and MapScout opens its map and keeps it highlighted (hidden while you hover another result, so only one shows).
* **Choose what to search with @**: `@bank`, `@zone`, `@quest`, `@trainer`… narrow the search to one kind of thing. Add `level:10-15` to keep only creatures and quests of those levels.
* **Coordinates**: type `45 67` (or `Elwynn 42 65`) and go to that point.
* **Forgives typos**: *"stormwnd"* still finds Stormwind.
* **Your quests**: the quests in your log, where to do them or where to turn them in.
* **Things that move**: an NPC who walks a route shows that route; a vein or an herb that can appear in several spots shows all of them; a creature shows the areas where it is found.
* **Creatures**: where they are found, as see-through areas in the colour of their level for you (grey, green, yellow, orange, red, as the quest log); their tooltip says whether they attack on sight. Rares and world bosses players have seen have their own words, `@rare` and `@boss`.
* **Your kills**: a creature's tooltip and card say how many of it you have killed (for a rare one, when you last did) and how many times it has killed you. Counted per character from the day you install MapScout; it stays on your computer.
* **Items**: where an item drops, what drops it and how often each creature drops it, which creatures give it when skinned, which vendors sell it and for how much, and the herbs and veins it is gathered from, the nearest source first.
* **A card for each result**: right-click › *See details*. A creature shows its 3D model, level, where it is found and how many you have killed; an item, its sources, those that drop it most first, with how often (a dungeon too, when it drops inside one), and the best places to farm it: the subzones where it drops most, with their creatures' level, those for your level first; hovering one draws it on the map and clicking goes there; a quest, who gives it and who takes it, the reputation it needs, how long it usually takes and whether players often die on it (from what players send, once enough of them have), its objectives and rewards, and its chain: the quests before and after it, only your faction's, marking the ones you have done and the ones still to do. A trainer shows what it teaches with its price: what you can't learn yet shows in red what it needs (a level or a profession's rank), what you already know comes last, marked in green, and a trainer of another class says so. A dungeon shows what drops inside it and its quests, with how many you've done and a progress bar, in groups that fold (ready to turn in, in progress, to take, done, not for your character), each with an icon for its state, what to do next and its level in its difficulty's colour; quests that follow one another are one row, "Part 1 of 2", and a click unfolds its parts with "See on the map" and "Share". Buttons on the card do what the right-click menu does.
* **Favorites and sharing**: right-click a result to keep it as a favorite (always first) or to share it in the chat.
* **Beside the map**: on the windowed map the search has its own panel next to it (with the quest log open, its own tab, the first one). With the box empty it shows your favorites, recent searches and suggestions, and, if you help improve its data, what is waiting to be sent.
* **Light**: untick a whole group in the options and MapScout stops loading it. Since 2.0 it uses about a third less memory, never stalls the game while you log in, and searches stay quick as you type, from two letters on, with typos or several words.
* **Works with QuestieDB, GatherMate2, AllTheThings, Bagnon and Auctionator, only if you have them**: each one has its own small connector, already in the download. Without the addon, its connector doesn't even load.
* **Helps improve itself**: if you want, it notes down what you discover while playing so you can send it (off by default, see below).

---

### ⚙️ Installation

**With the CurseForge app (recommended):** search for **MapScout** in the CurseForge app, under World of Warcraft (WoW Forever), and click **Install**. The app keeps it up to date.

**By hand:**

1. Close the game.
2. Download the zip from the CurseForge page. It has **seven folders**, `MapScout`, `MapScout_Data_Forever`, `MapScout_QuestieDB`, `MapScout_GatherMate2`, `MapScout_ATT`, `MapScout_Inventory` and `MapScout_Auction`: copy all of them into `World of Warcraft/<your version>/Interface/AddOns/`. *(On WoW Forever, `<your version>` is the Forever folder, for example `_forever_`).*
   * **On Mac**, the folder is usually in `/Applications/World of Warcraft/`. If you can't find it: Battle.net app → game's gear icon → **Show in Finder**.
3. Start the game. The chat should show: `MapScout: v… loaded`.

> `MapScout_Data_Forever` holds MapScout's data (dungeons, services, trainers…). It is loaded only when a search needs it: keep it enabled in the addon list.
>
> `MapScout_QuestieDB`, `MapScout_GatherMate2`, `MapScout_ATT`, `MapScout_Inventory` and `MapScout_Auction` connect MapScout with those addons (see *Synergies*). The game loads each one only when its addon is installed: without it, the addon list shows it as missing a dependency, and that's fine. If you turn one of those addons off and later on again, tick its connector again in the addon list too: the game unticks it.

---

### 🖱️ Usage

Open the world map (**M** key). On the windowed map, the search is in a panel next to the map (with the quest log open, click its tab, the spyglass, the first one); on the maximized map, the bar is at the top, next to the zone name. A gear button beside it opens the options.

| What you want to do | Windows | Mac |
|---|---|---|
| Search | Click the bar and type | Same |
| See where a result is (the map doesn't change) | Hover over it | Same |
| Go to a result | **Click** on it | Same |
| Select a result | **↑ / ↓** while typing (also a folded group: **Enter** or **→** unfolds it, **←** folds it) | Same |
| Jump to the next group of results | **Tab** (**Shift + Tab** goes back) | Same |
| Go to the selected result (or the first one) | **Enter** | **Return** |
| Clear the text / leave the bar | **Esc** (once clears, twice leaves) | Same |
| See your recent searches | Click the **empty** bar: **Enter** or a click goes there again, **Tab** puts what you typed back. The last row (or the options) clears them | Same |
| More about a result: details, favorite, share | **Right-click** on it (**Shift + Enter** on the selected one) | Same |
| Options | The **gear** next to the bar, or `/ms` | Same |
| Copy a text from a MapScout window | **Ctrl + C** | **⌘ Cmd + C** |

#### Reading the results

* **In <zone>**: results in the map you have open (a capital city and the zone around it count as one: Orgrimmar with Durotar, Ironforge with Dun Morogh…), with how far they are, the nearest first (your favorites always on top). Standing in that zone, what is within 150 yards of you just over a border (about what the minimap shows) is listed here too, with its zone named. The nearest 10 are shown; "Show N more" lists the rest.
* **Elsewhere**: the rest of the world, as a tree: each continent, then its zones, both by name. Continents start folded: click one to unfold it. A row doesn't repeat the zone its header already names.
* Something found both here and in other zones (an item many vendors sell, a creature) shows twice: under **In <zone>** with only its places there, and under **Elsewhere** with the rest.
* Each result has an icon, its name and, below, what it is and where.
* Going to a result opens its map and leaves a golden halo on the spot until you close the map or change it.

#### Choosing what to search: @ words

Start with `@` and a word to search only one kind of thing. You can add more text after it: `@bank ironforge`, `@trainer mage`. Words work in English and in the game's language.

| Search | Examples |
|---|---|
| Places | `@place`, `@zone`, `@city`, `@town`, `@subzone`, `@continent` |
| Dungeons and raids | `@instance`, `@dungeon`, `@raid` |
| Travel | `@flight`, `@transport`, `@boat`, `@zeppelin`, `@tram`, `@lift` |
| Services | `@service`, `@bank`, `@auction`, `@inn`, `@mailbox`, `@repair`, `@stable`, `@vendor`, `@barber`… |
| Trainers | `@trainer`, `@class`, `@profession`, `@riding`, `@weapon`, `@mage`, `@alchemy`, `@tailoring`… |
| Quests | `@quest`, `@available` |
| Others | `@spirithealer`, `@meetingstone`, `@creature`, `@rare`, `@boss`, `@item`, `@ore`, `@herb`, `@chest`, `@fishing`, `@book` |

Typing `@` shows the words you can use, with what each one searches: keep typing to narrow the list, **Up/Down** to choose and **Tab** or **Enter** to complete the word. **Esc** closes the list. Results show up once the word is chosen or you type something after it. Only what is turned on in the options is suggested.

The options page shows the main word for each kind, in your language, and the other words that work in its tooltip.

Add `level:20-25` (or `level:20`) to keep only the creatures and quests of those levels: `@creature level:10-15 elwynn`.

![Trainers in Stormwind with @trainer](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/instructor.jpg)

#### Coordinates

* `45 67`, `45.2 67.8` or `45,2 67,8`: that point in the map you have open.
* `Elwynn 42 65`: that point in the zone you name.

![Going to some coordinates in Loch Modan](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/coordenadas.jpg)

#### Options

Under **What to search**, untick what you don't need (a single kind, or a whole group): it won't show up in the results, and a whole group is not even loaded. **Restore defaults** turns everything back on. Some groups have options of their own, such as which available quests to show. Under **Map**, choose whether the map opens on the search or on the quest log. Under **Updates**, MapScout tells you in the chat when another player in your group or guild has a newer version (untick it to turn the notice off).

---

### ⌨️ Commands

Almost everything is done from the map. `/mapscout` works the same as `/ms`.

| Command | Result |
|---|---|
| `/ms` | Open the options. |
| `/ms help` | List of commands. |
| `/ms version` | Show the installed version. |
| `/ms bug` | Report a problem (see *Contact and bug reports*). |
| `/ms contribute` | Send the data you saved (see *Help improve MapScout's data*). |
| `/ms contribute on` / `off` | Start or stop saving data. |
| `/ms contribute status` | How much is saved, and how much is not sent yet. |
| `/ms contribute clear` | Forget everything saved. |
| `/ms contribute messages on` / `off` | Show or hide the chat line each time something is saved. |
| `/ms contribute reminder on` / `off` | Turn the reminder to send what you saved on or off. |
| `/ms diag` | Game version and MapScout's status (for bug reports). |

---

### 🤝 Synergies

MapScout works on its own, and it gets better with these addons. When they are installed, MapScout uses them by itself (through its connectors, already in the download):

* **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)**: quests you can take now (`@available`), creatures all over the world, vendors, quartermasters, spirit healers, meeting stones and more services.
* **[GatherMate2](https://www.curseforge.com/wow/addons/gathermate2) + [GatherMate2_Data](https://www.curseforge.com/wow/addons/gathermate2_data)** (both needed): mining veins and herbs, even if you don't have the profession. Each one says the skill it needs (*Mining 75*): green if yours is enough, grey if not yet, red if you don't have the profession; within a zone, the ones you can gather come first. Import its data once: `/gathermate` › *Import* › *GatherMate2Data*. It also notes each treasure chest you open and each fishing pool you fish from, and MapScout finds those too.
* **[AllTheThings](https://www.curseforge.com/wow/addons/all-the-things)**: WoW Forever's own quests that nothing else knows, found by name, with who gives them, where, the quest before them and the reputation a quest needs. It only fills in what MapScout and QuestieDB don't know. AllTheThings itself takes about 70 MB of memory; the connector adds little on top.
* **[Bagnon](https://www.curseforge.com/wow/addons/bagnon)**: an item's tooltip says how many you have and where (*You have 3 (bags 2, bank 1)*) and how many your other characters have together; its card lists each character. Each character counts once you have logged in with it (and its bank once you have opened it).
* **[Auctionator](https://www.curseforge.com/wow/addons/auctionator)**: an item's tooltip and card show the last auction price Auctionator saw and how long ago (*Auction: 1g 20s · seen 2 days ago*). Prices come from your scans at the auction house.
* **[Bridge](https://www.curseforge.com/wow/addons/bridge)** (routes of stops on the map): MapScout finds the place, Bridge takes you there. Search for it, click the result and **Alt + click** (**⌥ Option + click** on Mac) on the golden halo to add it as a stop. MapScout puts no pins of its own on the map, so the two never get in each other's way.

![Copper veins in Loch Modan](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/mena.jpg)

---

### 🗺️ Help improve MapScout's data

MapScout can help improve its own data while you play. It is **off** until you turn it on, in the options (*Share data with MapScout*) or with `/ms contribute on`. The first time you log in, a window asks you whether you want to help; *Not now* leaves it off.

**What it saves** (on your computer, and only what MapScout's data is still missing or has in the wrong place):

* where service NPCs are (bank, auction house, innkeeper, stable master, vendors and quartermasters, repairs, barber, guild master, battlemaster, transmogrifier) and trainers, with the skill they teach;
* the places city guards mark on the map when you ask them for directions;
* mailboxes, meeting stones (with the dungeons they serve), dungeon and raid entrances, and graveyards;
* the quests you take and hand in: their texts, objectives and rewards, who gives them and who takes them;
* the items you loot (not money nor poor-quality items), what they came from and where (inside a dungeon or raid, which one), and, for each creature you loot, what its corpse gave, to know how often items drop, and what each creature you skin gave; and where you and your group defeat enemies (which one, its level, whether it attacks on sight, and the quest that asks for it);
* the rare creatures and world bosses you see, and any creature you mark: set it as your focus (better with the focus key binding, in *Key Bindings*, than with `/focus`, which some chat addons block) and walk up to it;
* the chests, books and other objects you open, with their names, and the fishing pools you fish in (by the name the pool shows, where you stood: within casting range of it);
* what vendors sell and trainers teach, and for how much;
* how long each quest took you, in minutes played from taking it to handing it in, and, when a creature kills you, which one, where, your level and the quests you had;
* the searches that found nothing, and on which map: only when every word is part of a name in the game (an item, a zone, a creature…), so a player's name or a typo is never saved;
* your game client's language and a random ID, so the same contribution is not counted twice.

**What it never saves**: your character's, account's, realm's or guild's name, your chat, nor when you played. Inside dungeons, raids and battlegrounds it saves only where you entered and the items you loot, with the creature they came from (which dungeon, never where inside). It does nothing while you are in combat, and keeps a limited amount: once MapScout's data includes what you found, it is forgotten.

**See what was saved**, exactly as it will be sent: the *See data* button in the options, or the link in `/ms contribute status`.

**Send it**: `/ms contribute`, the *Send data* button in the options, or the link in the chat when you log in. A window shows what is new, by group (click one to see what it holds), and a text: copy it and paste it in [MapScout's contribution page](https://calderon.github.io/mapscout/contribute/), in your browser. It shows you what the text holds before you press *Send*. Then press *I sent it* in the game, so the same data is not sent again. If there is a lot, it goes in parts: the next part appears when you send one.

**See what it added**: [the impact page](https://calderon.github.io/mapscout/impact/) shows, week by week, what players' data has added to MapScout. Paste your anonymous ID (`/ms contribute status` shows it) to see how much of yours is in. Only counts, never anyone's data.

* You don't need an account or to sign in, and the page asks only for that text. It sets no cookies of its own and keeps no record of who sends.
* What you send is kept in MapScout's repository, without your IP address or any name. Nothing reaches MapScout's data until several players agree on it and it has been reviewed.
* **Nothing leaves your computer unless you send it yourself.**

**Messages**: while it is on, the chat says when you log in how many new entries you have, with a link to share them, and a short line each time something new is saved. Now and then (once an hour of play at most) it reminds you to send what you have. To hide the lines: `/ms contribute messages off`; to stop the reminder: `/ms contribute reminder off` (both also in the options).

**To stop**: `/ms contribute off` (what was saved is kept). **To forget everything saved**: `/ms contribute clear`.

---

### 🌍 Languages

* **Spanish**: when the game is in Spanish (Spain or Mexico).
* **English**: in any other language.

English @ words always work, whatever the game's language.

---

### 🧩 For developers

* **API**: any addon can add its own results and actions to the search through the public API, `MapScoutAPI`: [API.md](https://github.com/calderon/mapscout/blob/main/API.md) (in English and Spanish). The QuestieDB and GatherMate2 connectors use nothing else: they are examples of how. How MapScout is built: [ARCHITECTURE.md](https://github.com/calderon/mapscout/blob/main/ARCHITECTURE.md).
* **Diagnostics**: `/ms diag` shows the game version, what this client can do and MapScout's memory; `/ms debug` lists developer checks.
* **Saved data**: `World of Warcraft/<your version>/WTF/Account/<ACCOUNT>/SavedVariables/MapScout.lua` (options and contributions) and `…/WTF/Account/<ACCOUNT>/<realm>/<character>/SavedVariables/MapScout.lua` (recent searches, known flight paths, your kill counts, how long your quests in progress have taken). The game writes them when you reload (`/reload`) or log out.
* **License**: MapScout and its data pack are *All Rights Reserved*: their code and data may not be copied, modified or re-uploaded without permission. Using the public API from your own addon is free and needs no permission.

---

### 🐞 Contact and bug reports

* **Bugs**: type `/ms bug` in the game, or press *Report a problem* in the options. A window shows a report: copy it, open the page the window shows ([new bug report](https://github.com/calderon/mapscout/issues/new?template=bug.yml), you need a GitHub account), say what you were doing and what you expected, and paste the report there.
  * The report has MapScout's version and its data's, the game's version and language, the map you are on, the options you changed and the last MapScout errors of this session (also when the game doesn't show Lua errors). It has no names of your character, guild or realm.
* **Ideas and comments**: open an issue at [github.com/calderon/mapscout/issues](https://github.com/calderon/mapscout/issues), or leave a comment on the CurseForge project page.

---

### 🙏 Credits

* **Names, places and maps**: from the WoW Forever game client's own data. World of Warcraft is a trademark of Blizzard Entertainment, Inc.
* **Dungeon entrances**: [DungeonJournal](https://www.curseforge.com/wow/addons/dungeonjournal) by **Exehn**, used with permission. Thank you!
* **Services, quests, creatures and items**: recorded in the game by the players who share their data. Thank you!
* **The skill each vein and herb needs**: from [Wowhead](https://www.wowhead.com/classic) and [Warcraft Wiki](https://warcraft.wiki.gg), checked against the game client's own data.
* **Available quests**: when installed, read in the game from [QuestieDB](https://www.curseforge.com/wow/addons/questiedb), by the Questie team. Mining veins, herbs, treasure chests and fishing pools: from [GatherMate2](https://www.curseforge.com/wow/addons/gathermate2). WoW Forever quests nothing else knows: from [AllTheThings](https://www.curseforge.com/wow/addons/all-the-things). MapScout does not copy their data.

<br>

---
---

<a name="espanol"></a>

## Español

**MapScout** es un buscador integrado en el mapa del mundo. Escribe lo que buscas (una zona, un banco, un maestro de vuelo, una mazmorra, una misión de tu registro, un objeto, unas coordenadas…) y MapScout te enseña dónde está, en el propio mapa.

Es **ligero y rápido**: parece parte del juego, y lo que apagas en sus opciones ni siquiera se carga.

![Buscando un banco en Ventormenta](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/banco.jpg)

### ✨ Funciones

* **Una barra para todo**: lugares, mazmorras y bandas, maestros de vuelo, barcos, zepelines, tranvías y ascensores, servicios de las ciudades, instructores, ángeles de la resurrección, rocas de encuentro, misiones, criaturas, objetos, menas, hierbas, cofres, bancos de peces y libros.
* **Primero lo que tienes cerca**: lo que está en la zona que miras sale primero, con su distancia; el resto del mundo debajo, agrupado por continente y zona.
* **Vista previa en el mapa**: pasa el ratón por un resultado y una marca parpadea en el sitio, sin cambiar el mapa. Pulsa y MapScout abre su mapa y lo deja marcado (se esconde mientras pasas el ratón por otro resultado, para que solo se vea uno).
* **Elige qué buscar con @**: `@banco`, `@zona`, `@mision`, `@instructor`… limitan la búsqueda a un tipo de cosa. Añade `nivel:10-15` para quedarte solo con las criaturas y misiones de esos niveles.
* **Coordenadas**: escribe `45 67` (o `Elwynn 42 65`) y ve a ese punto.
* **Perdona las erratas**: *«ventormneta»* encuentra Ventormenta.
* **Tus misiones**: las misiones de tu registro, dónde hacerlas o dónde entregarlas.
* **Lo que se mueve**: un PNJ que recorre un camino enseña ese camino; una mena o una hierba que puede salir en varios sitios los enseña todos; una criatura enseña las zonas donde se encuentra.
* **Criaturas**: dónde se encuentran, como áreas translúcidas del color de su nivel para ti (gris, verde, amarillo, naranja, rojo, como en el registro de misiones); su descripción dice si te atacan nada más verte. Los raros y jefes del mundo que han visto los jugadores tienen sus propias palabras, `@raro` y `@jefe`.
* **Lo que has matado**: el tooltip y la ficha de una criatura dicen cuántas has matado (si es rara, cuándo fue la última) y cuántas veces te ha matado. Se cuenta por personaje desde el día en que instalas MapScout y no sale de tu ordenador.
* **Objetos**: dónde cae un objeto, qué lo suelta y cada cuánto lo suelta cada criatura, qué criaturas lo dan al desollarlas, qué vendedores lo venden y a qué precio, y de qué hierbas y vetas se recoge, lo más cercano primero.
* **Una ficha para cada resultado**: clic derecho › *Ver detalles*. Una criatura enseña su modelo 3D, su nivel, dónde se encuentra y cuántas has matado; un objeto, sus fuentes, primero las que más lo sueltan, con cada cuánto (también una mazmorra, si cae dentro de una), y los mejores sitios para farmearlo: las subzonas donde más cae, con el nivel de sus criaturas, primero las de tu nivel; al pasar el ratón por una se dibuja en el mapa y con un clic vas allí; una misión, quién la da y quién la recoge, la reputación que pide, cuánto suele llevar y si los jugadores mueren a menudo en ella (con lo que envían los jugadores, cuando ya hay bastantes), sus objetivos y recompensas, y su cadena: las misiones de antes y de después, solo las de tu facción, marcando las que ya hiciste y las que te faltan. La de un instructor dice lo que enseña y su precio: lo que aún no puedes aprender marca en rojo lo que pide (un nivel o un rango de profesión), lo que ya conoces va al final, marcado en verde, y un instructor de otra clase lo avisa. La de una mazmorra enseña lo que cae dentro y sus misiones, con cuántas llevas hechas y una barra de progreso, en grupos que se pliegan (para entregar, en curso, pendientes, completadas, no son para tu personaje), cada una con un icono de su estado, lo siguiente que hay que hacer y su nivel en el color de su dificultad; las que van una detrás de otra son una sola fila, «Parte 1 de 2», y un clic despliega sus partes con «Ver en el mapa» y «Compartir». Los botones de la ficha hacen lo mismo que el menú del clic derecho.
* **Favoritos y compartir**: con el clic derecho guardas un resultado en favoritos (siempre arriba) o lo compartes en el chat.
* **Junto al mapa**: con el mapa en ventana, la búsqueda tiene su propio panel al lado (con el registro de misiones abierto, su propia pestaña, la primera). Con la caja vacía enseña tus favoritos, tus búsquedas recientes y sugerencias, y, si ayudas a mejorar sus datos, lo que tienes sin enviar.
* **Ligero**: desmarca un grupo entero en las opciones y MapScout deja de cargarlo. Desde la 2.0 usa un tercio menos de memoria, no da ningún tirón al entrar al juego y las búsquedas van rápidas mientras escribes, a partir de dos letras, con erratas o con varias palabras.
* **Funciona con QuestieDB, GatherMate2, AllTheThings, Bagnon y Auctionator, solo si los tienes**: cada uno tiene su pequeño conector, que ya viene en la descarga. Sin el addon, su conector ni se carga.
* **Ayuda a mejorarse**: si quieres, apunta lo que descubres jugando para que lo envíes (apagado por defecto, ver más abajo).

---

### ⚙️ Instalación

**Con la aplicación de CurseForge (recomendado):** busca **MapScout** en la aplicación de CurseForge, en World of Warcraft (WoW Forever), y pulsa **Instalar**. La aplicación lo mantiene al día.

**A mano:**

1. Cierra el juego.
2. Descarga el zip de la página de CurseForge. Trae **siete carpetas**, `MapScout`, `MapScout_Data_Forever`, `MapScout_QuestieDB`, `MapScout_GatherMate2`, `MapScout_ATT`, `MapScout_Inventory` y `MapScout_Auction`: cópialas todas en `World of Warcraft/<tu versión>/Interface/AddOns/`. *(En WoW Forever, `<tu versión>` es la carpeta de Forever, por ejemplo `_forever_`).*
   * **En Mac**, la carpeta suele estar en `/Aplicaciones/World of Warcraft/`. Si no la encuentras: aplicación de Battle.net → rueda dentada del juego → **Mostrar en el Finder**.
3. Arranca el juego. En el chat debe salir: `MapScout: v… cargada`.

> `MapScout_Data_Forever` guarda los datos de MapScout (mazmorras, servicios, instructores…). Solo se carga cuando una búsqueda lo necesita: déjalo activado en la lista de addons.
>
> `MapScout_QuestieDB`, `MapScout_GatherMate2`, `MapScout_ATT`, `MapScout_Inventory` y `MapScout_Auction` conectan MapScout con esos addons (mira *Sinergias*). El juego carga cada uno solo si su addon está instalado: si no, la lista de addons dice que le falta una dependencia, y no pasa nada. Si desactivas uno de esos addons y luego lo vuelves a activar, marca también su conector en la lista de addons: el juego lo desmarca.

---

### 🖱️ Uso

Abre el mapa del mundo (tecla **M**). Con el mapa en ventana, la búsqueda está en un panel junto al mapa (con el registro de misiones abierto, pulsa su pestaña, la del catalejo, la primera); con el mapa maximizado, la barra está arriba, junto al nombre de la zona. La rueda dentada de al lado abre las opciones.

| Qué quieres hacer | Windows | Mac |
|---|---|---|
| Buscar | Pulsa en la barra y escribe | Igual |
| Ver dónde está un resultado (el mapa no cambia) | Pasa el ratón por encima | Igual |
| Ir a un resultado | **Clic** en él | Igual |
| Elegir un resultado | **↑ / ↓** mientras escribes (también un grupo plegado: **Intro** o **→** lo despliega, **←** lo pliega) | Igual |
| Saltar al siguiente grupo de resultados | **Tab** (**Mayús + Tab** vuelve atrás) | Igual |
| Ir al resultado elegido (o al primero) | **Intro** | **Retorno** |
| Borrar el texto / salir de la barra | **Esc** (una vez borra, dos sale) | Igual |
| Ver tus búsquedas recientes | Pulsa en la barra **vacía**: **Intro** o un clic te lleva otra vez, **Tab** vuelve a poner lo que escribiste. La última fila (o las opciones) las borra | Igual |
| Más sobre un resultado: detalles, favoritos, compartir | **Clic derecho** en él (**Mayús + Intro** en el elegido) | Igual |
| Opciones | La **rueda dentada** junto a la barra, o `/ms` | Igual |
| Copiar un texto de una ventana de MapScout | **Ctrl + C** | **⌘ Cmd + C** |

#### Cómo leer los resultados

* **En <zona>**: resultados del mapa que tienes abierto (una capital y la zona que la rodea cuentan como una: Orgrimmar con Durotar, Forjaz con Dun Morogh…), con la distancia a la que están, del más cercano al más lejano (tus favoritos, siempre arriba). Si estás en esa zona, lo que tienes a menos de 150 yardas al otro lado de un límite (más o menos lo que enseña el minimapa) sale aquí también, con el nombre de su zona. Salen los 10 más cercanos; «Ver N más» enseña el resto.
* **En el resto del mundo**: lo demás, en árbol: cada continente y, debajo, sus zonas, por orden alfabético. Los continentes salen plegados: pulsa uno para desplegarlo. Una fila no repite la zona que ya dice su cabecera.
* Lo que está aquí y también en otras zonas (un objeto que venden muchos vendedores, una criatura) sale dos veces: en **En <zona>** solo con sus sitios de aquí, y en **En el resto del mundo** con los demás.
* Cada resultado lleva un icono, su nombre y, debajo, qué es y dónde está.
* Al ir a un resultado se abre su mapa y queda un halo dorado en el sitio hasta que cierras el mapa o lo cambias.

#### Elegir qué buscar: palabras @

Empieza con `@` y una palabra para buscar solo un tipo de cosa. Puedes seguir escribiendo detrás: `@banco forjaz`, `@instructor mago`. Las palabras funcionan en español y en inglés.

| Buscar | Ejemplos |
|---|---|
| Lugares | `@lugar`, `@zona`, `@ciudad`, `@pueblo`, `@subzona`, `@continente` |
| Mazmorras y bandas | `@instancia`, `@mazmorra`, `@banda` |
| Viajes | `@vuelo`, `@transporte`, `@barco`, `@zepelin`, `@tranvia`, `@ascensor` |
| Servicios | `@servicio`, `@banco`, `@subasta`, `@posada`, `@buzon`, `@reparar`, `@establo`, `@vendedor`, `@peluqueria`… |
| Instructores | `@instructor`, `@clase`, `@profesion`, `@equitacion`, `@arma`, `@mago`, `@alquimia`, `@costura`… |
| Misiones | `@mision`, `@disponible` |
| Otros | `@angel`, `@roca`, `@criatura`, `@raro`, `@jefe`, `@objeto`, `@mena`, `@hierba`, `@cofre`, `@pesca`, `@libro` |

No hace falta poner tildes. Al escribir `@` salen las palabras que puedes usar y qué busca cada una: sigue escribiendo para acotar la lista, **Arriba/Abajo** para elegir y **Tab** o **Intro** para completar la palabra. **Esc** cierra la lista. Los resultados salen cuando eliges la palabra o escribes algo detrás. Solo se sugiere lo que está activado en las opciones.

La página de opciones enseña la palabra principal de cada tipo y, en su tooltip, las demás que funcionan.

Añade `nivel:20-25` (o `nivel:20`) para quedarte solo con las criaturas y misiones de esos niveles: `@criatura nivel:10-15 elwynn`.

![Instructores de Ventormenta con @instructor](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/instructor.jpg)

#### Coordenadas

* `45 67`, `45.2 67.8` o `45,2 67,8`: ese punto en el mapa que tienes abierto.
* `Elwynn 42 65`: ese punto en la zona que nombras.

![Ir a unas coordenadas en Loch Modan](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/coordenadas.jpg)

#### Opciones

En **Qué buscar**, desmarca lo que no te interese (un tipo suelto o un grupo entero): no saldrá en los resultados, y un grupo entero ni siquiera se carga. **Valores por defecto** lo vuelve a encender todo. Algunos grupos tienen opciones propias, como qué misiones disponibles enseñar. En **Mapa** eliges si el mapa se abre en la búsqueda o en el registro de misiones. En **Actualizaciones**, MapScout te avisa en el chat cuando otro jugador de tu grupo o hermandad tiene una versión más nueva (desmárcalo para quitar el aviso).

---

### ⌨️ Comandos

Casi todo se hace desde el mapa. `/mapscout` funciona igual que `/ms`.

| Comando | Resultado |
|---|---|
| `/ms` | Abrir las opciones. |
| `/ms help` | Lista de comandos. |
| `/ms version` | Ver la versión instalada. |
| `/ms bug` | Informar de un problema (ver *Contacto y errores*). |
| `/ms contribute` | Enviar los datos guardados (ver *Ayudar a mejorar los datos de MapScout*). |
| `/ms contribute on` / `off` | Empezar o dejar de guardar datos. |
| `/ms contribute status` | Cuánto hay guardado y cuánto falta por enviar. |
| `/ms contribute clear` | Olvidar todo lo guardado. |
| `/ms contribute messages on` / `off` | Ver u ocultar la línea del chat cada vez que se guarda algo. |
| `/ms contribute reminder on` / `off` | Encender o apagar el recordatorio de enviar lo guardado. |
| `/ms diag` | Versión del juego y estado de MapScout (para informar de errores). |

---

### 🤝 Sinergias

MapScout funciona solo, y mejora con estos addons. Si están instalados, MapScout los usa por sí mismo (con sus conectores, que ya vienen en la descarga):

* **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)**: misiones que puedes coger ya (`@disponible`), criaturas de todo el mundo, vendedores, intendentes, ángeles de la resurrección, rocas de encuentro y más servicios.
* **[GatherMate2](https://www.curseforge.com/wow/addons/gathermate2) + [GatherMate2_Data](https://www.curseforge.com/wow/addons/gathermate2_data)** (hacen falta los dos): menas y hierbas, aunque no tengas la profesión. Cada una dice la habilidad que pide (*Minería 75*): en verde si la tuya llega, en gris si aún no, en rojo si no tienes la profesión; dentro de cada zona, primero las que puedes recoger. Importa sus datos una vez: `/gathermate` › *Importar* › *GatherMate2Data*. También apunta cada cofre que abres y cada banco de peces en el que pescas, y MapScout los encuentra.
* **[AllTheThings](https://www.curseforge.com/wow/addons/all-the-things)**: las misiones propias de WoW Forever que nadie más conoce, por su nombre, con quién las da, dónde, la misión anterior y la reputación que pide una misión. Solo rellena lo que MapScout y QuestieDB no saben. AllTheThings ocupa por sí solo unos 70 MB de memoria; el conector añade poco encima.
* **[Bagnon](https://www.curseforge.com/wow/addons/bagnon)**: el tooltip de un objeto dice cuántos tienes y dónde (*Tienes 3 (bolsas 2, banco 1)*) y cuántos tienen entre todos tus otros personajes; su ficha los enumera uno a uno. Cada personaje cuenta desde que entras con él (y su banco, desde que lo abres).
* **[Auctionator](https://www.curseforge.com/wow/addons/auctionator)**: el tooltip y la ficha de un objeto muestran el último precio de subasta que vio Auctionator y hace cuánto (*Subasta: 1o 20p · visto hace 2 días*). Los precios salen de tus escaneos en la casa de subastas.
* **[Bridge](https://www.curseforge.com/wow/addons/bridge)** (rutas de paradas en el mapa): MapScout encuentra el sitio y Bridge te lleva. Búscalo, pulsa el resultado y haz **Alt + clic** (**⌥ Opción + clic** en Mac) sobre el halo dorado para añadirlo como parada. MapScout no pone chinchetas propias en el mapa, así que no se estorban.

![Filones de cobre en Loch Modan](https://raw.githubusercontent.com/calderon/mapscout/main/docs/v1/images/mena.jpg)

---

### 🗺️ Ayudar a mejorar los datos de MapScout

MapScout puede ayudar a mejorar sus propios datos mientras juegas. Está **apagado** hasta que lo enciendas, en las opciones (*Compartir datos con MapScout*) o con `/ms contribute on`. La primera vez que entras, una ventana te pregunta si quieres ayudar; *Ahora no* lo deja apagado.

**Qué guarda** (en tu ordenador, y solo lo que a los datos de MapScout todavía les falta, o tienen en un sitio equivocado):

* dónde están los PNJ de servicio (banco, casa de subastas, tabernero, maestro de establos, vendedores e intendentes, reparaciones, peluquería, maestro de hermandad, maestro de batalla, transfigurador) y los instructores, con la habilidad que enseñan;
* los sitios que marcan en el mapa los guardias de las ciudades cuando les preguntas por algo;
* buzones, rocas de encuentro (con las mazmorras a las que llevan), entradas de mazmorras y bandas, y cementerios;
* las misiones que aceptas y entregas: sus textos, objetivos y recompensas, quién las da y a quién se entregan;
* los objetos que consigues (no el dinero ni los objetos de calidad pobre), de dónde salen y dónde (dentro de una mazmorra o banda, cuál), y, de cada criatura que despojas, lo que dio su cuerpo, para saber cada cuánto cae cada objeto, y lo que dio cada criatura que desuellas; y dónde derrotáis a los enemigos tú y tu grupo (cuál, su nivel, si ataca al verte y la misión que lo pide);
* las criaturas raras y los jefes del mundo que ves, y cualquier criatura que marques: ponla de foco (mejor con el atajo de teclado del foco, en *Atajos de teclado*, que con `/focus`, que algunos addons de chat bloquean) y acércate a ella;
* los cofres, libros y otros objetos que abres, con su nombre, y los bancos de peces donde pescas (por el nombre que enseña el banco y dónde estabas: a tiro de caña de él);
* lo que venden los vendedores y enseñan los instructores, y a qué precio;
* cuánto tardaste en cada misión, en minutos jugados desde que la aceptaste hasta que la entregaste, y, cuando te mata una criatura, cuál, dónde, tu nivel y las misiones que llevabas;
* las búsquedas que no encontraron nada, y en qué mapa: solo si cada palabra forma parte de un nombre del juego (un objeto, una zona, una criatura…), así que nunca se guarda el nombre de un jugador ni una errata;
* el idioma de tu juego y un identificador al azar, para no contar dos veces la misma contribución.

**Qué no guarda nunca**: el nombre de tu personaje, tu cuenta, tu reino ni tu hermandad, tu chat ni cuándo jugaste. Dentro de mazmorras, bandas y campos de batalla solo guarda por dónde entraste y los objetos que consigues, con la criatura que los soltó (en qué mazmorra, nunca en qué sitio de dentro). No hace nada mientras estás en combate y guarda una cantidad limitada: cuando los datos de MapScout ya incluyen lo que encontraste, se olvida.

**Ver lo guardado**, tal y como se enviará: el botón *Ver datos* de las opciones o el enlace de `/ms contribute status`.

**Enviarlo**: `/ms contribute`, el botón *Enviar datos* de las opciones o el enlace del chat al entrar en el juego. Una ventana te enseña lo nuevo, por grupos (pulsa uno para ver lo que contiene), y un texto: cópialo y pégalo en [la página de contribuciones de MapScout](https://calderon.github.io/mapscout/contribute/), en tu navegador. Te enseña lo que contiene el texto antes de pulsar *Enviar*. Después pulsa *Ya lo he enviado* en el juego, para no enviar dos veces lo mismo. Si hay mucho, va por partes: al enviar una aparece la siguiente.

**Mira lo que ha aportado**: [la página de aportaciones](https://calderon.github.io/mapscout/impact/) enseña, semana a semana, lo que los datos de los jugadores han añadido a MapScout. Pega tu identificador anónimo (te lo enseña `/ms contribute status`) para ver cuánto de lo tuyo ha entrado. Solo recuentos, nunca los datos de nadie.

* No necesitas cuenta ni iniciar sesión, y la página solo te pide ese texto. No pone cookies propias ni guarda quién envía.
* Lo que envías se guarda en el repositorio de MapScout, sin tu IP ni ningún nombre. Nada llega a los datos de MapScout hasta que varios jugadores coinciden y se ha revisado.
* **Nada sale de tu ordenador si no lo envías tú.**

**Avisos**: mientras está encendido, el chat te dice al entrar en el juego cuántos datos nuevos tienes, con un enlace para compartirlos, y una línea corta cada vez que se guarda algo nuevo. De vez en cuando (como mucho una vez por hora de juego) te recuerda que envíes lo que tienes. Para ocultar las líneas: `/ms contribute messages off`; para quitar el recordatorio: `/ms contribute reminder off` (los dos también en las opciones).

**Para parar**: `/ms contribute off` (lo guardado se conserva). **Para olvidar todo lo guardado**: `/ms contribute clear`.

---

### 🌍 Idiomas

* **Español**: si el juego está en español (de España o de México).
* **Inglés**: en cualquier otro idioma.

Las palabras @ en inglés funcionan siempre, esté el juego en el idioma que esté.

---

### 🧩 Para desarrolladores

* **API**: cualquier addon puede añadir sus propios resultados y acciones al buscador con la API pública, `MapScoutAPI`: [API.md](https://github.com/calderon/mapscout/blob/main/API.md#español) (en inglés y en español). Los conectores de QuestieDB y GatherMate2 no usan nada más: sirven de ejemplo. Cómo está hecho MapScout: [ARCHITECTURE.md](https://github.com/calderon/mapscout/blob/main/ARCHITECTURE.md) (en inglés).
* **Diagnóstico**: `/ms diag` enseña la versión del juego, lo que puede hacer este cliente y la memoria de MapScout; `/ms debug` lista las comprobaciones para desarrolladores.
* **Datos guardados**: `World of Warcraft/<tu versión>/WTF/Account/<CUENTA>/SavedVariables/MapScout.lua` (opciones y contribuciones) y `…/WTF/Account/<CUENTA>/<reino>/<personaje>/SavedVariables/MapScout.lua` (búsquedas recientes, maestros de vuelo conocidos, lo que has matado, cuánto llevas en las misiones en curso). El juego los escribe al recargar (`/reload`) o al salir.
* **Licencia**: MapScout y su paquete de datos son *Todos los derechos reservados*: no se puede copiar, modificar ni volver a subir su código ni sus datos sin permiso. Usar la API pública desde tu propio addon es libre y no necesita permiso.

---

### 🐞 Contacto y errores

* **Errores**: escribe `/ms bug` en el juego, o pulsa *Informar de un problema* en las opciones. Una ventana te enseña un informe: cópialo, abre en tu navegador la página que indica la ventana ([nuevo informe de error](https://github.com/calderon/mapscout/issues/new?template=bug.yml), hace falta una cuenta de GitHub), cuenta qué estabas haciendo y qué esperabas, y pega allí el informe.
  * El informe lleva la versión de MapScout y la de sus datos, la versión y el idioma del juego, el mapa donde estás, las opciones que has cambiado y los últimos errores de MapScout de esta sesión (también si el juego no enseña los errores de Lua). No lleva el nombre de tu personaje, hermandad ni reino.
* **Ideas y comentarios**: abre una issue en [github.com/calderon/mapscout/issues](https://github.com/calderon/mapscout/issues) o deja un comentario en la página del proyecto en CurseForge.

---

### 🙏 Créditos

* **Nombres, lugares y mapas**: de los datos del propio cliente de WoW Forever. World of Warcraft es una marca de Blizzard Entertainment, Inc.
* **Entradas de las mazmorras**: [DungeonJournal](https://www.curseforge.com/wow/addons/dungeonjournal), de **Exehn**, con su permiso. ¡Gracias!
* **Servicios, misiones, criaturas y objetos**: recogidos en el juego por los jugadores que comparten sus datos. ¡Gracias!
* **La habilidad que pide cada veta y cada hierba**: de [Wowhead](https://www.wowhead.com/classic) y [Warcraft Wiki](https://warcraft.wiki.gg), comprobada con los datos del propio cliente del juego.
* **Misiones disponibles**: si está instalado, se leen en el juego de [QuestieDB](https://www.curseforge.com/wow/addons/questiedb), del equipo de Questie. Menas, hierbas, cofres y bancos de peces: de [GatherMate2](https://www.curseforge.com/wow/addons/gathermate2). Misiones de WoW Forever que nadie más conoce: de [AllTheThings](https://www.curseforge.com/wow/addons/all-the-things). MapScout no copia sus datos.
