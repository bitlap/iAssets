// Run against a local static server, never against production.
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs/promises';

const require = createRequire(path.resolve(process.argv[2], 'package.json'));
const { chromium } = require('playwright');
const origin = 'http://127.0.0.1:8765/';
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' });
const expected = {
  dividend: ['45.00', '90.00'], yield: ['2.50%', '5.00%'], deposit: ['150.00', '300.00'],
  cost: ['22.02', '21.212'], currency: ['1,440.00', '2,440.00'], 'passive-income': ['150.00', '250.00']
};
const pages = ['', 'portfolio', 'income-calendar', 'assets', ...Object.keys(expected)];
const dir = 'output/discovery/previews';
await fs.mkdir(dir, {recursive:true});
try {
  const page = await browser.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('response', r => { if (r.status() >= 400) errors.push(r.url()); });
  await page.route('**/*', route => {
    if (route.request().url().startsWith(origin)) return route.continue();
    errors.push(route.request().url());
    return route.abort();
  });
  for (const lang of ['', 'zh-hans/', 'zh-hant/']) {
    for (const name of pages) {
      const url = origin + lang + (name ? name + '/' : '');
      await page.goto(url);
      assert.equal(await page.locator('link[hreflang]').count(), 4);
      assert.equal(await page.locator('meta[name="apple-itunes-app"]').getAttribute('content'), 'app-id=6790114856');
      assert.equal(await page.locator('a.cta').getAttribute('href'), 'https://apps.apple.com/app/id6790114856');
      const data = JSON.parse(await page.locator('script[type="application/ld+json"]').textContent());
      assert.equal(data.url, await page.locator('link[rel="canonical"]').getAttribute('href'));
      assert.equal(data.inLanguage, await page.locator('html').getAttribute('lang'));
      const links = await page.locator('a').evaluateAll(all => all.map(a => a.href));
      for (const link of links.filter(link => link.startsWith(origin))) {
        const target = new URL(link);
        assert.ok(pages.includes(target.pathname.replace(/^\/(zh-hans\/|zh-hant\/)?/, '').replace(/\/$/, '')), link);
        if(target.hash) assert.ok(await page.locator(target.hash).count(), link);
      }
      if (expected[name]) {
        const [initial, doubled] = expected[name];
        const output = page.locator('output');
        assert.equal(await output.textContent(), initial, url);
        const field = page.locator('input').first();
        await field.fill(String(Number(await field.inputValue())*2));
        assert.equal(await output.textContent(), doubled, url);
        for(const field of await page.locator('input').all()) {
          const before = await field.inputValue();
          const badValues = ['', '-1', '1e24'];
          if (Number(await field.getAttribute('min')) > 0) badValues.push('0');
          if (await field.getAttribute('step') === '1') badValues.push('1.5');
          if (await field.getAttribute('max') === '100') badValues.push('101');
          for (const bad of badValues) {
            await field.fill(bad);
            assert.equal(await output.textContent(), '—', url);
          }
          await field.fill(before);
        }
        await page.locator('button').click();
        assert.equal(await output.textContent(), initial, url);
      }
      for (const [width, height, colorScheme] of [[320,700,'light'],[390,844,'dark'],[1280,920,'light']]) {
        await page.setViewportSize({width, height});
        await page.emulateMedia({colorScheme});
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), url + width);
        if (width > 320 && ['', 'deposit', 'cost'].includes(name)) {
          await page.evaluate(() => Promise.all([...document.images].map(image => image.decode())));
          await page.setViewportSize({width, height:await page.evaluate(() => document.documentElement.scrollHeight)});
          await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
          await page.screenshot({path:dir+'/'+(lang.slice(0,-1)||'en')+'-'+(name||'home')+'-'+width+'.png'});
        }
      }
    }
  }
  assert.deepEqual(errors, []);
  console.log('30 pages, 90 layouts, 18 calculators passed');
} finally {
  await browser.close();
}
