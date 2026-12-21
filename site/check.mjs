// Run against a local static server, never against production.
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs/promises';

const require = createRequire(path.resolve(process.argv[2], 'package.json'));
const { chromium } = require('playwright');
const origin = 'http://127.0.0.1:8765/';
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' });
async function newTestPage(options) {
  const page = await browser.newPage(options);
  await page.route('https://api.github.com/repos/bitlap/iAssets/releases?per_page=100', route => route.fulfill({json:[]}));
  return page;
}
const dir = process.argv[3] || 'output/site-preview';
await fs.mkdir(dir, {recursive:true});

async function selectPreview(page, device) {
  await page.locator(`[data-platform=${device.startsWith('android') ? 'android' : 'ios'}]`).click();
  await page.locator(`[data-device=${device}]`).click();
}

async function checkLanguages(errors) {
  const scenarios = [
    ['zh', 'zh-Hans'], ['zh-CN', 'zh-Hans'], ['zh-SG', 'zh-Hans'],
    ['zh-TW', 'zh-Hant'], ['zh-HK', 'zh-Hant'], ['zh-MO', 'zh-Hant'],
    ['zh-Hans-HK', 'zh-Hans'], ['zh-Hant-CN', 'zh-Hant'],
    ['en-US', 'en'], ['ja-JP', 'en'],
  ];
  const folders = {en: '', 'zh-Hans': 'zh-hans/', 'zh-Hant': 'zh-hant/'};
  for (const [locale, expected] of scenarios) {
    const page = await newTestPage({locale});
    page.on('pageerror', error => errors.push(error.message));
    const visit = async (path, code, target = path) => {
      await page.goto(origin + path, {waitUntil:'commit'});
      await page.waitForURL(origin + target, {timeout:5000});
      assert.equal(await page.locator('html').getAttribute('lang'), code, locale);
    };
    const select = async code => {
      await page.locator(`nav a[lang="${code}"]`).click();
      await page.waitForURL(origin + (folders[code] || '?lang=en'), {timeout:5000});
      assert.equal(await page.locator('html').getAttribute('lang'), code);
    };
    const suffix = '?utm_source=test#features';
    await visit(suffix, expected, folders[expected] + suffix);
    await visit('privacy/' + suffix, expected, 'privacy/' + folders[expected] + suffix);
    if (locale === 'zh-TW') {
      await page.locator('nav a[lang="zh-Hans"]').click();
      await visit('privacy/', 'zh-Hans', 'privacy/zh-hans/');
      await visit('privacy/?lang=en', 'en');
      await visit('zh-hant/', 'zh-Hant');
      await select('zh-Hans');
      await visit('', 'zh-Hans', 'zh-hans/');
      await visit('zh-hant/', 'zh-Hant');
      await visit('?lang=en', 'en');
      await visit('', 'zh-Hans', 'zh-hans/');
      await select('en');
      await visit('', 'en');
      await select('zh-Hant');
      await visit('', 'zh-Hant', 'zh-hant/');
    }
    if (locale === 'zh-CN') {
      await page.addInitScript(() => Object.defineProperty(window, 'localStorage', {
        get() { throw new DOMException('Storage blocked', 'SecurityError'); },
      }));
      await visit('', 'zh-Hans', 'zh-hans/');
      await select('en');
      await select('zh-Hant');
      await visit('privacy/', 'zh-Hans', 'privacy/zh-hans/');
      await page.locator('nav a[lang="en"]').click();
      assert.equal(page.url(), origin + 'privacy/?lang=en');
    }
    await page.close();
  }
  const plain = await newTestPage({locale:'zh-CN', javaScriptEnabled:false});
  await plain.goto(origin);
  assert.equal(await plain.locator('html').getAttribute('lang'), 'en');
  await plain.locator('nav a[lang="zh-Hans"]').click();
  assert.equal(plain.url(), origin + 'zh-hans/');
  await plain.locator('footer a').last().click();
  assert.equal(plain.url(), origin + 'privacy/zh-hans/');
  await plain.locator('nav a[lang="zh-Hant"]').click();
  assert.equal(plain.url(), origin + 'privacy/zh-hant/');
  assert.equal(await plain.locator('article h2').count(), 11);
  await plain.close();
  console.log('Language routing, manual preference, direct links and fallbacks passed');
}

async function checkDownloads() {
  const api = 'https://api.github.com/repos/bitlap/iAssets/releases?per_page=100';
  const repo = 'https://github.com/bitlap/iAssets';
  const name = 'iAssets-3.4.0-internal-100020-abcdef012345.apk';
  const url = `${repo}/releases/download/v3.4.0/${name}`;
  const fixture = {draft:false, tag_name:'v3.4.0', published_at:'2026-12-21T00:00:00Z',
    assets:[{name, state:'uploaded', size:100, browser_download_url:url}]};
  for (const scenario of ['available', 'pending', 'failed', 'blocked-storage']) {
    const page = await newTestPage({locale:'en-US'});
    let calls = 0;
    await page.route(api, route => {
      calls++;
      if (scenario === 'failed') return route.fulfill({status:503, body:'unavailable'});
      return route.fulfill({json:scenario === 'pending' ? [] : [fixture]});
    });
    if (scenario === 'blocked-storage') await page.addInitScript(() => Object.defineProperty(window, 'localStorage', {
      get() {throw new DOMException('Storage blocked', 'SecurityError');},
    }));
    await page.goto(origin + '?lang=en', {waitUntil:'networkidle'});
    if (scenario !== 'failed') await page.waitForFunction(() => {
      const status = document.querySelector('.android-status');
      return status.textContent !== status.dataset.fallback;
    });
    const links = await page.locator('.android-download').evaluateAll(nodes => nodes.map(a => a.href));
    assert.deepEqual(links, Array(2).fill(scenario === 'available' || scenario === 'blocked-storage'
      ? url : `${repo}/actions/workflows/android.yml?query=branch%3Amaster`));
    assert.ok(await page.locator('.hero .badge').isVisible());
    if (scenario === 'available') {
      await page.locator('[data-platform=android]').click();
      await page.locator('nav a[lang="zh-Hant"]').click();
      await page.waitForFunction(() => document.querySelector('.android-download').href.includes('/v3.4.0/'));
      assert.equal(calls, 1, 'Public metadata should be cached across languages');
      assert.equal(await page.locator('[data-platform=android]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').first().getAttribute('src')).includes('android-zh-hant-light-stocks.png'));
      await selectPreview(page, 'ios');
      await page.locator('[data-device=ios]').press('ArrowRight');
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      await page.locator('nav a[lang="en"]').click();
      await page.waitForFunction(() => document.querySelector('[data-device=ipad]').getAttribute('aria-selected') === 'true');
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').last().getAttribute('src')).includes('ipad-en-light-analysis-annual.webp'));
      await selectPreview(page, 'androidtablet');
      await page.locator('[data-platform=ios]').click();
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      await page.locator('[data-platform=android]').click();
      assert.equal(await page.locator('[data-device=androidtablet]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').last().getAttribute('src')).includes('android-tablet-en-light-analysis-annual.png'));
    }
    await page.close();
  }
  console.log('APK download, CI fallback, cache, storage restrictions and localized platform preference passed');
}

try {
  const errors = [];
  await checkLanguages(errors);
  await checkDownloads();
  const page = await newTestPage({locale:'en-US'});
  page.on('pageerror', error => errors.push(error.message));
  page.on('response', r => { if (r.status() >= 400) errors.push(r.url()); });
  await page.route('**/*', route => {
    if (route.request().url().startsWith(origin)) return route.continue();
    if (route.request().url().startsWith('https://api.github.com/repos/bitlap/iAssets/releases')) return route.fulfill({json:[]});
    errors.push(route.request().url());
    return route.abort();
  });
  const base = 'https://bitlap.org/iAssets/';
  const locales = {en: '', 'zh-Hans': 'zh-hans/', 'zh-Hant': 'zh-hant/'};
  const sourceLabels = {en: 'View source', 'zh-Hans': '查看源代码', 'zh-Hant': '查看原始碼'};
  const paths = Object.values(locales);
  const sitemap = await page.request.get(origin + 'sitemap.xml');
  assert.equal(sitemap.status(), 200);
  assert.deepEqual(Array.from((await sitemap.text()).matchAll(/<loc>(.*?)<\/loc>/g), m => m[1]),
    paths.flatMap(p => [base + p, base + 'privacy/' + p]));
  const layouts = [[320,700,'light'],[390,844,'dark'],[820,1180,'light'],[1280,920,'light']];
  for (const [code, lang] of Object.entries(locales)) {
    await page.goto(origin + lang);
    assert.equal(await page.locator('html').getAttribute('lang'), code);
    assert.equal(await page.locator('link[rel="canonical"]').getAttribute('href'), base + lang);
    for (const [locale, folder] of Object.entries({...locales, 'x-default': ''})) {
      assert.equal(await page.locator(`link[hreflang="${locale}"]`).getAttribute('href'), base + folder);
    }
    const privacy = origin + 'privacy/' + (lang || '?lang=en');
    assert.equal(await page.locator('footer a').last().evaluate(a => a.href), privacy);
    assert.equal(await page.locator('meta[name="apple-itunes-app"]').getAttribute('content'), 'app-id=6790114856');
    assert.deepEqual(await page.locator('nav a').evaluateAll(nodes => nodes.map(a => a.href)), paths.map(p => origin+(p || '?lang=en')));
    assert.deepEqual(await page.locator('.download:not(.android-download):not(.ios-test)').evaluateAll(nodes => nodes.map(a => a.href)), Array(2).fill('https://apps.apple.com/app/id6790114856'));
    assert.deepEqual(await page.locator('.ios-test').evaluateAll(nodes => nodes.map(a => a.href)), Array(2).fill('https://testflight.apple.com/join/ZwARcf86'));
    const source = page.locator('.hero .actions').getByRole('link', {name:sourceLabels[code], exact:true});
    assert.equal(await source.getAttribute('href'), 'https://github.com/bitlap/iAssets');
    assert.equal(await page.locator('input,form').count(), 0);
    assert.equal(await page.locator('script').count(), 2);
    const sections = page.locator('summary');
    const scenes = ['stocks','analysis-annual','analysis-holdings','analysis-calendar','assets','currency','reminders','crypto'];
    const prefix = {en:'en','zh-Hans':'zh','zh-Hant':'zh-hant'}[code];
    const platformGroups = page.locator('.closing-platform');
    assert.equal(await platformGroups.count(), 2);
    assert.deepEqual(await platformGroups.nth(0).locator('a').evaluateAll(nodes => nodes.map(a => a.href)),
      ['https://apps.apple.com/app/id6790114856', 'https://testflight.apple.com/join/ZwARcf86']);
    assert.equal(await platformGroups.nth(1).locator('.android-download').count(), 1);
    assert.equal(await platformGroups.nth(1).locator('.ios-test').count(), 0);
    await page.locator('.ipad-feature-link').click();
    assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
    assert.equal(await page.locator('.art img').last().getAttribute('src'),
      `${lang ? '../' : './'}media/ipad-${prefix}-light-analysis-annual.webp`);
    await selectPreview(page, 'ios');
    assert.equal(await sections.count(), scenes.length);
    await selectPreview(page, 'ios');
    assert.equal(await page.locator('.art img').last().evaluate(img => img.src), origin + 'media/' + prefix + '-light-analysis-annual.webp');
    assert.equal(await page.locator('.workflow-card').count(), 3);
    assert.ok((await page.locator('.preview-note').innerText()).trim());
    for (const [width, height, colorScheme] of layouts) {
      await page.setViewportSize({width, height});
      await page.emulateMedia({colorScheme});
      assert.ok(await source.isVisible());
      const link = await source.boundingBox();
      assert.ok(link.x >= 0 && link.x + link.width <= width && link.height >= 44);
      const cards = await page.locator('.workflow-card').evaluateAll(nodes => nodes.map(n => {
        const r = n.getBoundingClientRect();
        return {x:r.x, y:r.y, right:r.right, bottom:r.bottom};
      }));
      assert.ok(cards.every(card => card.x >= 0 && card.right <= width));
      if (width <= 760) assert.ok(cards[1].y >= cards[0].bottom - 1);
      else assert.ok(cards[1].x >= cards[0].right - 1 && cards[1].y === cards[0].y);
      for (const platform of ['ios','ipad','android','androidtablet']) {
      await selectPreview(page, platform);
      for (let step = 1; step <= scenes.length; step++) {
        const index = step % scenes.length;
        await sections.nth(index).click();
        assert.equal(await page.locator('details[open]').count(), 1);
        const preview = page.locator('details[open] a.device');
        const expected = origin + 'media/' + (platform === 'android' ? 'android-' : platform === 'androidtablet' ? 'android-tablet-' : platform === 'ipad' ? 'ipad-' : '') + prefix + '-light-' + scenes[index] + (platform.startsWith('android') ? '.png' : '.webp');
        assert.equal(await preview.evaluate(a => a.href), expected);
        await preview.locator('img').scrollIntoViewIfNeeded();
        assert.equal(await preview.locator('img').evaluate(async img => {
          await img.decode();
          return img.currentSrc;
        }), expected);
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), lang+width);
      }
      await page.evaluate(() => Promise.all([...document.querySelectorAll('.art img')].map(image => image.decode())));
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await page.screenshot({path:dir+'/'+(lang.slice(0,-1)||'en')+'-'+width+'-'+platform+'.png', fullPage:true});
      await page.evaluate(() => scrollTo(0,0));
      await page.screenshot({path:dir+'/'+(lang.slice(0,-1)||'en')+'-'+width+'-'+platform+'-hero.png'});
      if (platform === 'android' && [390,1280].includes(width)) {
        for (const [selector, label] of [['.closing','downloads'],['.tablet-feature','ipad']]) {
          await page.locator(selector).screenshot({path:`${dir}/${lang.slice(0,-1)||'en'}-${width}-${label}.png`});
        }
      }
      }
    }
    await page.locator('footer a').last().click();
    assert.equal(page.url(), privacy);
    assert.equal(await page.locator('html').getAttribute('lang'), code);
    assert.equal(await page.locator('link[rel="canonical"]').getAttribute('href'), base + 'privacy/' + lang);
    assert.deepEqual(await page.locator('nav a').evaluateAll(nodes => nodes.map(a => a.href)),
      paths.map(p => origin + 'privacy/' + (p || '?lang=en')));
    for (const [locale, folder] of Object.entries({...locales, 'x-default': ''})) {
      assert.equal(await page.locator(`link[hreflang="${locale}"]`).getAttribute('href'), base + 'privacy/' + folder);
    }
    assert.equal(await page.locator('article h1').count(), 1);
    const ids = await page.locator('article h2').evaluateAll(nodes => nodes.map(n => '#' + n.id));
    assert.equal(ids.length, 11);
    assert.ok(ids.includes('#android'));
    assert.deepEqual(await page.locator('aside a').evaluateAll(nodes => nodes.map(n => n.hash)), ids);
    assert.equal(await page.locator('.contact a').getAttribute('href'), 'mailto:dreamylost@outlook.com');
    assert.equal(await page.locator('article a[href^="https://"]').count(), 8);
    for (const [width, height, colorScheme] of layouts) {
      await page.setViewportSize({width, height});
      await page.emulateMedia({colorScheme});
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
      assert.ok(await page.locator('article').isVisible());
      await page.screenshot({path:dir+'/privacy-'+(lang.slice(0,-1)||'en')+'-'+width+'.png'});
    }
    await page.locator('aside a[href="#retention"]').click();
    assert.equal(new URL(page.url()).hash, '#retention');
    await page.locator('footer a').last().click();
    assert.equal(new URL(page.url()).hash, '#top');
    await page.locator('header a.brand').click();
    assert.equal(page.url(), origin + (lang || '?lang=en'));
  }
  assert.deepEqual(errors, []);
  console.log('6 pages, 60 layouts, responsive workflow, privacy navigation, 384 feature selections and full-size links passed');
} finally {
  await browser.close();
}
