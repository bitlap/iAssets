function preview() {
  const platforms = [...document.querySelectorAll('[data-platform]')];
  const devices = [...document.querySelectorAll('[data-device]')];
  const lastDevice = {ios:'ios', android:'android'};
  let initial = 'ios';
  try {
    localStorage.removeItem('iassets-public-releases');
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
if (typeof document !== 'undefined') preview();
