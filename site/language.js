// The product and privacy roots each auto-select a language within their own directory.
(() => {
  const key = 'iAssets.site.language';
  const folders = new Map([['en', ''], ['zh-Hans', 'zh-hans/'], ['zh-Hant', 'zh-hant/']]);

  function browserLanguage() {
    const tag = navigator.languages?.[0] || navigator.language || 'en';
    const [language, scriptOrRegion] = tag.toLowerCase().split(/[-_]/);
    if (language !== 'zh') return 'en';
    return ['hant', 'tw', 'hk', 'mo'].includes(scriptOrRegion) ? 'zh-Hant' : 'zh-Hans';
  }

  // Direct links never change the visitor's preference.
  document.addEventListener('click', event => {
    const language = event.target.closest('nav a[hreflang]')?.hreflang;
    if (!folders.has(language) || event.defaultPrevented) return;
    try {
      localStorage.setItem(key, language);
    } catch {
      // The links still work when storage is disabled.
    }
  });

  if (document.documentElement.lang !== 'en' ||
      new URLSearchParams(location.search).get('lang') === 'en') return;

  let saved;
  try {
    saved = localStorage.getItem(key);
  } catch {
    // Use the browser preference for this visit.
  }
  const folder = folders.get(folders.has(saved) ? saved : browserLanguage());
  if (folder) location.replace(folder + location.search + location.hash);
})();
