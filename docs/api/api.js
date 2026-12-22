// MapScout's API page (#657): the language shown (the browser's, then the
// button) and a «Copy» button on each code block. The page itself is made
// from API.md by dev/tools/site/api_page.py. Nothing is stored or sent.
(function () {
  const TEXTS = {
    en: { other: "Español", home: "Home", contribute: "Contribute", copy: "Copy", copied: "Copied",
      lead: "Add your own results and actions to the world map search from your addon. Free to use, no permission needed.",
      made: "Made from API.md, always up to date with MapScout.", source: "API.md on GitHub" },
    es: { other: "English", home: "Inicio", contribute: "Contribuir", copy: "Copiar", copied: "Copiado",
      lead: "Añade tus propios resultados y acciones a la búsqueda del mapa del mundo desde tu addon. Libre de usar, sin pedir permiso.",
      made: "Hecha a partir de API.md, siempre al día con MapScout.", source: "API.md en GitHub" },
  };
  let language = (navigator.language || "en").toLowerCase().startsWith("es") ? "es" : "en";
  // a link to a heading of the other language opens that language
  const hash = decodeURIComponent(location.hash.slice(1));
  if (hash.startsWith("es-")) language = "es";
  if (hash.startsWith("en-")) language = "en";

  function render() {
    const t = TEXTS[language];
    document.documentElement.lang = language;
    document.getElementById("language").textContent = t.other;
    for (const el of document.querySelectorAll("[data-t]")) {
      el.textContent = t[el.dataset.t];
    }
    for (const section of document.querySelectorAll("[data-lang]")) {
      section.hidden = section.dataset.lang !== language;
    }
    for (const button of document.querySelectorAll(".copy")) {
      button.textContent = t.copy;
    }
  }

  for (const pre of document.querySelectorAll("pre")) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "copy";
    button.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(pre.querySelector("code").textContent);
        button.textContent = TEXTS[language].copied;
        setTimeout(() => { button.textContent = TEXTS[language].copy; }, 1500);
      } catch {
        // no clipboard here: the code can still be selected by hand
      }
    });
    pre.append(button);
  }
  document.getElementById("language").addEventListener("click", () => {
    language = language === "es" ? "en" : "es";
    render();
  });
  render();
})();
