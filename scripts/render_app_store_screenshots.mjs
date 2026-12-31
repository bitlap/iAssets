#!/usr/bin/env node
// 用真实截图和 HTML 版式生成展示图；原图目录必须与输出目录分离。
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
if (args.length !== 3) {
  throw new Error('用法：node scripts/render_app_store_screenshots.mjs <原图根目录> <PNG输出目录> <安装playwright的目录>');
}
const [sourceRoot, outputRoot, playwrightRoot] = args.map(p => path.resolve(p));
const relativeOutput = path.relative(path.join(root, 'output'), outputRoot);
if (relativeOutput === '..' || relativeOutput.startsWith('..' + path.sep) || path.isAbsolute(relativeOutput)) {
  throw new Error('商店排版图只能保存在 output/ 下');
}
if (sourceRoot === outputRoot) throw new Error('原图与输出目录必须分离');
const require = createRequire(path.join(playwrightRoot, 'package.json'));
const { chromium } = require('playwright');
const manifest = JSON.parse(await fs.readFile(path.join(sourceRoot, 'manifest.json'), 'utf8'));
const copy = JSON.parse(await fs.readFile(path.join(root, 'scripts/app_store/screenshots.json'), 'utf8'));
const regional = JSON.parse(await fs.readFile(path.join(root, 'scripts/app_store/regional_pages.json'), 'utf8'));
for (const [locale, scenes] of Object.entries(regional)) {
  copy.languages[locale] = { scenes: Object.fromEntries(copy.order.map(key => {
    const [title, caption] = scenes[key];
    return [key, {title, caption}];
  })) };
}
const template = await fs.readFile(path.join(root, 'scripts/app_store/screenshot.html'), 'utf8');
const icon = 'data:image/png;base64,' + (await fs.readFile(path.join(root, 'ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png'))).toString('base64');
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
const checks = [];
try {
  for (const entry of manifest.files) {
    const language = entry.language === 'zh_Hant' ? 'zh-hant' : entry.language;
    const text = copy.languages[language].scenes[entry.scene];
    const page = await browser.newPage({ viewport: { width: entry.width, height: entry.height }, deviceScaleFactor: 1 });
    await page.setContent(template);
    const source = 'data:image/webp;base64,' + (await fs.readFile(path.join(sourceRoot, entry.path))).toString('base64');
    await page.evaluate(({ text, icon, source, entry, language, order }) => {
      document.documentElement.lang = language === 'zh-hant' ? 'zh-Hant' : language;
      if (entry.device.includes('ipad')) document.querySelector('.page').classList.add('ipad');
      document.querySelector('#icon').src = icon;
      document.querySelector('#screen').src = source;
      document.querySelector('h1').replaceChildren(...text.title.map(line => {
        const span = document.createElement('span'); span.textContent = line; return span;
      }));
      if (entry.device.includes('ipad') && language.startsWith('zh')) document.querySelector('h1 span').textContent += '，';
      document.querySelector('.caption').textContent = text.caption;
      document.querySelector('.number').textContent = `${String(order.indexOf(entry.scene) + 1).padStart(2, '0')} / ${String(order.length).padStart(2, '0')}`;
    }, { text, icon, source, entry, language, order: copy.order });
    await page.evaluate(async () => {
      await document.fonts.ready;
      await Promise.all([...document.images].map(img => img.decode()));
    });
    const bounds = await page.evaluate(() => {
      const rect = selector => {
        const el = document.querySelector(selector), r = el.getBoundingClientRect();
        return { x: r.x, y: r.y, right: r.right, bottom: r.bottom, scrollWidth: el.scrollWidth, width: r.width };
      };
      return { title: rect('h1'), caption: rect('.caption'), screen: rect('#screen') };
    });
    for (const [name, box] of Object.entries(bounds)) {
      if (box.x < 0 || box.right > entry.width + 1 || box.bottom > entry.height + 1 || box.scrollWidth > box.width + 1) throw new Error(`${entry.path}: ${name} 越界`);
    }
    if (bounds.caption.bottom + 12 > bounds.screen.y) throw new Error(`${entry.path}: 标题与截图重叠`);
    const target = path.join(outputRoot, entry.path.replace(/\.webp$/, '.png'));
    await fs.mkdir(path.dirname(target), { recursive: true });
    await page.screenshot({ path: target });
    checks.push({ path: entry.path, width: entry.width, height: entry.height, bounds });
    await page.close();
  }
} finally {
  await browser.close();
}
await fs.writeFile(path.join(outputRoot, 'layout-checks.json'), JSON.stringify(checks, null, 2) + '\n');
console.log(`已渲染并检查 ${checks.length} 张展示图。`);
