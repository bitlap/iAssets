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
  const paths = ['', 'zh-hans/', 'zh-hant/'];
  for (const lang of paths) {
    await page.goto(origin + lang);
    assert.equal(await page.locator('link[hreflang]').count(), 4);
    assert.equal(await page.locator('meta[name="apple-itunes-app"]').getAttribute('content'), 'app-id=6790114856');
    assert.deepEqual(await page.locator('nav a').evaluateAll(nodes => nodes.map(a => a.href)), paths.map(p => origin+p));
    assert.deepEqual(await page.locator('.download').evaluateAll(nodes => nodes.map(a => a.href)), Array(2).fill('https://apps.apple.com/app/id6790114856'));
    assert.equal(await page.locator('script,input,form').count(), 0);
    const sections = page.locator('summary');
    assert.equal(await sections.count(), 7);
    for (const [width, height, colorScheme] of [[320,700,'light'],[390,844,'dark'],[1280,920,'light']]) {
      await page.setViewportSize({width, height});
      await page.emulateMedia({colorScheme});
      for (const index of [1,2,3,4,5,6,0]) {
        await sections.nth(index).click();
        assert.equal(await page.locator('details[open]').count(), 1);
        await page.locator('details[open] img').evaluate(img => img.decode());
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), lang+width);
      }
      await page.evaluate(() => Promise.all([...document.querySelectorAll('.art img')].map(image => image.decode())));
      await page.setViewportSize({width, height:await page.evaluate(() => document.documentElement.scrollHeight)});
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await page.screenshot({path:dir+'/'+(lang.slice(0,-1)||'en')+'-'+width+'.png', fullPage:true});
    }
  }
  assert.deepEqual(errors, []);
  console.log('3 pages, 9 layouts, 63 feature selections passed');
} finally {
  await browser.close();
}
