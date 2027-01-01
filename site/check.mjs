// Run against a local static server, never against production.
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs/promises';

const require = createRequire(path.resolve(process.argv[2], 'package.json'));
const { chromium } = require('playwright');
const origin = 'http://127.0.0.1:8765/';
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' });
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
    const page = await browser.newPage({locale});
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
  const plain = await browser.newPage({locale:'zh-CN', javaScriptEnabled:false});
  await plain.goto(origin);
  assert.equal(await plain.locator('html').getAttribute('lang'), 'en');
  await plain.locator('nav a[lang="zh-Hans"]').click();
  await plain.waitForURL(origin + 'zh-hans/', {waitUntil: 'domcontentloaded'});
  await plain.locator('footer a').last().click();
  await plain.waitForURL(origin + 'privacy/zh-hans/', {waitUntil: 'domcontentloaded'});
  await plain.locator('nav a[lang="zh-Hant"]').click();
  await plain.waitForURL(origin + 'privacy/zh-hant/', {waitUntil: 'domcontentloaded'});
  assert.equal(await plain.locator('article h2').count(), 12);
  await plain.close();
  console.log('Language routing, manual preference, direct links and fallbacks passed');
}

async function checkPreviewPreferences() {
  for (const blocked of [false, true]) {
    const page = await browser.newPage({locale:'en-US'});
    if (blocked) await page.addInitScript(() => Object.defineProperty(window, 'localStorage', {
      get() {throw new DOMException('Storage blocked', 'SecurityError');},
    }));
    await page.goto(origin + '?lang=en');
    assert.deepEqual(await page.locator('.android-download').evaluateAll(nodes => nodes.map(a => a.href)),
      Array(2).fill('https://github.com/bitlap/iAssets/releases'));
    if (!blocked) {
      await page.locator('[data-platform=android]').click();
      await page.locator('nav a[lang="zh-Hant"]').click();
      await page.waitForURL(origin + 'zh-hant/', {waitUntil:'domcontentloaded'});
      await page.locator('[data-platform=android][aria-selected="true"]').waitFor();
      assert.equal(await page.locator('[data-platform=android]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').first().getAttribute('src')).includes('android-zh-hant-light-stocks.png'));
      await selectPreview(page, 'ios');
      await page.locator('[data-device=ios]').press('ArrowRight');
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      await page.locator('nav a[lang="en"]').click();
      await page.waitForURL(origin + '?lang=en', {waitUntil:'domcontentloaded'});
      await page.locator('[data-device=ipad][aria-selected="true"]').waitFor();
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').first().getAttribute('src')).includes('ipad-en-light-stocks.webp'));
      await selectPreview(page, 'androidtablet');
      await page.locator('[data-platform=ios]').click();
      assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
      await page.locator('[data-platform=android]').click();
      assert.equal(await page.locator('[data-device=androidtablet]').getAttribute('aria-selected'), 'true');
      assert.ok((await page.locator('.art img').first().getAttribute('src')).includes('android-tablet-en-light-stocks.png'));
    } else {
      await selectPreview(page, 'androidtablet');
      assert.equal(await page.locator('[data-device=androidtablet]').getAttribute('aria-selected'), 'true');
    }
    await page.close();
  }
  console.log('Release-note entry, storage restrictions and localized device preference passed');
}

try {
  const errors = [];
  await checkLanguages(errors);
  await checkPreviewPreferences();
  const page = await browser.newPage({locale:'en-US'});
  page.on('pageerror', error => errors.push(error.message));
  page.on('response', r => { if (r.status() >= 400) errors.push(r.url()); });
  await page.route('**/*', route => {
    if (route.request().url().startsWith(origin)) return route.continue();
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
    assert.equal(await page.locator('.showcase details:last-of-type a[href*="#explore"]').evaluate(a => a.href), privacy + '#explore');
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
    const scenes = ['stocks','overview','analysis-calendar','analysis-forecast','crypto','explore'];
    const prefix = {en:'en','zh-Hans':'zh','zh-Hant':'zh-hant'}[code];
    assert.ok((await page.locator('meta[property="og:image"]').getAttribute('content')).endsWith('/media/' + prefix + '-light-overview.webp'));
    const platformGroups = page.locator('.closing-platform');
    assert.equal(await platformGroups.count(), 2);
    assert.deepEqual(await platformGroups.nth(0).locator('a').evaluateAll(nodes => nodes.map(a => a.href)),
      ['https://apps.apple.com/app/id6790114856', 'https://testflight.apple.com/join/ZwARcf86']);
    assert.equal(await platformGroups.nth(1).locator('.android-download').count(), 1);
    assert.equal(await platformGroups.nth(1).locator('.ios-test').count(), 0);
    await page.locator('.ipad-feature-link').click();
    assert.equal(await page.locator('[data-device=ipad]').getAttribute('aria-selected'), 'true');
    assert.equal(await page.locator('.art img').first().getAttribute('src'),
      `${lang ? '../' : './'}media/ipad-${prefix}-light-stocks.webp`);
    await selectPreview(page, 'ios');
    assert.equal(await sections.count(), scenes.length);
    await selectPreview(page, 'ios');
    assert.equal(await page.locator('.art img').first().evaluate(img => img.src), origin + 'media/' + prefix + '-light-stocks.webp');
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
      const devicePrefix = {ios:'',ipad:'ipad-',android:'android-',androidtablet:'android-tablet-'}[platform];
      const urlFor = scene => origin + 'media/' + devicePrefix + prefix + '-light-' + scene + (platform.startsWith('android') ? '.png' : '.webp');
      const hero = page.locator('.art img');
      assert.deepEqual(await hero.evaluateAll(imgs => imgs.map(img => img.src)), ['stocks','overview'].map(urlFor));
      for (const img of await hero.all()) {
        assert.ok(await img.isVisible());
        await img.evaluate(el => el.decode());
      }
      for (let step = 1; step <= scenes.length; step++) {
        const index = step % scenes.length;
        await sections.nth(index).click();
        assert.equal(await page.locator('details[open]').count(), 1);
        const preview = page.locator('details[open] a.device');
        const expected = urlFor(scenes[index]);
        assert.equal(await preview.evaluate(a => a.href), expected);
        await preview.locator('img').scrollIntoViewIfNeeded();
        await page.waitForFunction(image => image.complete && image.naturalWidth > 0,
          await preview.locator('img').elementHandle());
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
    assert.equal(ids.length, 12);
    assert.ok(ids.includes('#explore'));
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
  console.log('6 pages, 60 layouts, responsive workflow, privacy navigation, 288 feature selections and full-size links passed');
} finally {
  await browser.close();
}
