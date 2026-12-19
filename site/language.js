// English first. Order of precedence: ?lang= in the URL, the visitor's last choice, the browser language.
const storageKey = "ledge-language";
const controls = document.querySelector("#language");
const query = new URLSearchParams(location.search).get("lang");
let saved = null;
try {
  saved = localStorage.getItem(storageKey);
} catch {
  // Storage can be blocked in private browsing; the switch still works for this visit.
}

const browser = (navigator.languages?.[0] || navigator.language || "en").toLowerCase().startsWith("pt") ? "pt" : "en";
const choice = query || saved;
const initial = ["pt", "en"].includes(choice) ? choice : browser;

const descriptions = {
  en: "Park files, text and links at the edge of your screen while you get where you are going. Free and open source for macOS.",
  pt: "Guarde arquivos, textos e links na borda da tela enquanto chega aonde precisa. Grátis e de código aberto para macOS.",
};

function showLanguage(language) {
  const pt = language === "pt";
  document.documentElement.lang = pt ? "pt-BR" : "en";
  controls.setAttribute("aria-label", pt ? "Idioma" : "Language");
  document.querySelector('meta[name="description"]').content = descriptions[language];
  for (const element of document.querySelectorAll("[data-pt]")) {
    element.dataset.en ??= element.textContent;
    element.textContent = pt ? element.dataset.pt : element.dataset.en;
  }
  for (const button of controls.querySelectorAll("button")) {
    button.setAttribute("aria-pressed", String(button.value === language));
  }
}

showLanguage(initial);
controls.hidden = false;

for (const button of controls.querySelectorAll("button")) {
  button.addEventListener("click", () => {
    showLanguage(button.value);
    try {
      localStorage.setItem(storageKey, button.value);
    } catch {
      // No persistence when storage is disabled.
    }
    if (query) {
      const url = new URL(location.href);
      url.searchParams.set("lang", button.value);
      history.replaceState(null, "", url);
    }
  });
}
