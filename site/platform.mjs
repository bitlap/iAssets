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
  const platforms = [...document.querySelectorAll('[data-platform]')];
  const devices = [...document.querySelectorAll('[data-device]')];
  const lastDevice = {ios:'ios', android:'android'};
  let initial = 'ios';
  try {
    const saved = JSON.parse(localStorage.getItem('iassets-preview-devices'));
    if (['ios','ipad'].includes(saved?.ios)) lastDevice.ios = saved.ios;
    if (['android','androidtablet'].includes(saved?.android)) lastDevice.android = saved.android;
    const active = localStorage.getItem('iassets-preview-platform');
    if (devices.some(button => button.dataset.device === active)) initial = active;
  } catch {}
  function mark(buttons, selected, key) {
    for (const button of buttons) {
      const active = button.dataset[key] === selected;
      button.setAttribute('aria-selected', String(active)); button.tabIndex = active ? 0 : -1;
    }
  }
  function select(device) {
    const platform = device.startsWith('android') ? 'android' : 'ios';
    lastDevice[platform] = device;
    mark(platforms, platform, 'platform');
    for (const group of document.querySelectorAll('[data-device-group]')) {
      group.hidden = group.dataset.deviceGroup !== platform;
      mark([...group.querySelectorAll('[data-device]')], lastDevice[group.dataset.deviceGroup], 'device');
    }
    document.querySelector('#device-options').setAttribute('aria-labelledby', `preview-${platform}`);
    document.querySelector('#preview-panel').setAttribute('aria-labelledby', `device-${device}`);
    for (const node of document.querySelectorAll('.device[data-ios][data-android]')) {
      const src = node.dataset[device];
      node.classList.toggle('android', platform === 'android');
      node.classList.toggle('ipad', device === 'ipad');
      node.classList.toggle('android-tablet', device === 'androidtablet');
      const image = node.querySelector('img');
      if (image.getAttribute('src') !== src) image.src = src;
      if (node.tagName === 'A') node.href = src;
    }
    try {
      localStorage.setItem('iassets-preview-platform', device);
      localStorage.setItem('iassets-preview-devices', JSON.stringify(lastDevice));
    } catch {}
  }
  function bindTabs(buttons, action) {
    for (const [index, button] of buttons.entries()) {
      button.addEventListener('click', () => action(button));
      button.addEventListener('keydown', event => {
        const target = {ArrowRight:(index+1)%buttons.length, ArrowLeft:(index+buttons.length-1)%buttons.length,
          Home:0, End:buttons.length-1}[event.key];
        if (target === undefined) return;
        event.preventDefault(); action(buttons[target]); buttons[target].focus();
      });
    }
  }
  bindTabs(platforms, button => select(lastDevice[button.dataset.platform]));
  for (const platform of ['ios','android']) {
    bindTabs(devices.filter(button => (button.dataset.device.startsWith('android') ? 'android' : 'ios') === platform),
      button => select(button.dataset.device));
  }
  select(initial);
  document.querySelector('[data-preview-ipad]').addEventListener('click', () => {
    select('ipad'); document.querySelector('#device-ipad').focus();
    document.querySelector('.preview').scrollIntoView({block:'start'});
  });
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
