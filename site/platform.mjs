// Public release metadata only; Android remains a test build on every release.
export const releasesAPI = 'https://api.github.com/repos/bitlap/iAssets/releases?per_page=100';
const repo = 'https://github.com/bitlap/iAssets';
export function latestAPK(releases) {
  if (!Array.isArray(releases)) throw new TypeError('Invalid releases response');
  const candidates = [];
  for (const release of releases) {
    if (release.draft !== false || !/^v\d+\.\d+\.\d+$/.test(release.tag_name) || !Number.isFinite(Date.parse(release.published_at))) continue;
    for (const asset of release.assets || []) {
      const match = /^iAssets-(\d+\.\d+\.\d+)-internal-(\d+)-([a-f0-9]{12})\.apk$/.exec(asset.name || '');
      if (!match || 'v' + match[1] !== release.tag_name || asset.state !== 'uploaded' || !(asset.size > 0)) continue;
      const url = `${repo}/releases/download/${release.tag_name}/${asset.name}`;
      if (asset.browser_download_url !== url) continue;
      candidates.push({version:match[1], build:Number(match[2]), url, notes:`${repo}/releases/tag/${release.tag_name}`, date:Date.parse(release.published_at)});
    }
  }
  return candidates.sort((a,b) => b.date-a.date || b.build-a.build)[0] || null;
}
function preview() {
  const buttons = document.querySelectorAll('[data-platform]');
  function select(platform) {
    for (const button of buttons) button.setAttribute('aria-pressed', String(button.dataset.platform === platform));
    for (const node of document.querySelectorAll('[data-ios][data-android]')) {
      const src = node.dataset[platform];
      if (node.classList.contains('device')) {
        node.classList.toggle('android', platform === 'android');
        node.querySelector('img').src = src;
        if (node.tagName === 'A') node.href = src;
      } else node.href = src;
    }
    try {localStorage.setItem('iassets-preview-platform', platform);} catch {}
  }
  let initial = 'ios';
  try {if (localStorage.getItem('iassets-preview-platform') === 'android') initial = 'android';} catch {}
  select(initial);
  for (const button of buttons) button.addEventListener('click', () => select(button.dataset.platform));
}
async function downloads() {
  const status = document.querySelector('.android-status');
  if (!status) return;
  try {
    let releases;
    try {
      const cache = JSON.parse(localStorage.getItem('iassets-public-releases'));
      if (cache && Date.now() - cache.time >= 0 && Date.now() - cache.time < 300000) releases = cache.releases;
    } catch {}
    if (!Array.isArray(releases)) {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 6000);
      try {
        const response = await fetch(releasesAPI, {signal:controller.signal, credentials:'omit', headers:{Accept:'application/vnd.github+json'}});
        if (!response.ok) throw new Error('Release lookup failed');
        releases = await response.json();
        latestAPK(releases); // Validate before caching.
        releases = releases.map(({draft, tag_name, published_at, assets}) => ({draft, tag_name, published_at,
          assets:(assets || []).map(({name, state, size, browser_download_url}) => ({name, state, size, browser_download_url}))}));
        try {localStorage.setItem('iassets-public-releases', JSON.stringify({time:Date.now(), releases}));} catch {}
      } finally {clearTimeout(timeout);}
    }
    const apk = latestAPK(releases);
    if (!apk) {status.textContent = status.dataset.pending;return;}
    for (const link of document.querySelectorAll('.android-download')) {
      link.href = apk.url; link.textContent = link.dataset.label;
    }
    document.querySelector('.release-notes').href = apk.notes;
    status.textContent = `Android · ${apk.version} (${apk.build})`;
  } catch {status.textContent = status.dataset.fallback;}
}
if (typeof document !== 'undefined') {preview(); downloads();}
