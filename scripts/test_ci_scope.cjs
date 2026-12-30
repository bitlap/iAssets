const assert = require('node:assert/strict');
const { test } = require('node:test');
const { needsFlutter } = require('./ci_scope.cjs');
const files = (...paths) => paths.map(filename => ({ filename }));

test('documentation, screenshots and store metadata skip Flutter', () => {
  assert.equal(needsFlutter(files('README.md', 'README.en.md', 'AGENTS.md',
    'docs/release-checks/index.md', 'docs/images/en/stock.webp',
    'docs/images/manifest.json', 'changelog/3.0.0.md',
    'release-copy/app_store/en.txt', 'release-copy/app_store/metadata.json')), false);
});

test('code, dependencies, workflows, scripts and unknown paths run Flutter', () => {
  for (const path of ['lib/main.dart', 'test/widget_test.dart', 'pubspec.yaml',
    'pubspec.lock', 'ios/Runner/AppDelegate.swift', 'analysis_options.yaml',
    '.github/workflows/flutter-ci.yml', 'scripts/check_release_notes.py',
    'docs/example.dart', 'assets/data.json', 'new-configuration']) {
    assert.equal(needsFlutter(files('README.md', path)), true, path);
  }
});

test('renaming code into documentation cannot bypass checks', () => {
  assert.equal(needsFlutter([{ filename: 'docs/old.md', previous_filename: 'lib/old.dart' }]), true);
  assert.equal(needsFlutter([{ filename: 'docs/new.md', previous_filename: 'docs/old.md' }]), false);
});

test('tags, missing files and truncated comparisons run the full suite', () => {
  assert.equal(needsFlutter(files('README.md'), { force: true }), true);
  assert.equal(needsFlutter(files('README.md'), { incomplete: true }), true);
  assert.equal(needsFlutter([]), true);
});

test('website, shared images and release docs do not require Flutter', () => {
  const site = ['site/build.py', 'site/check.sh', 'site/check.mjs', 'site/copy.tsv', 'site/style.css'];
  assert.equal(needsFlutter(files(...site)), false);
  assert.equal(needsFlutter(files(...site, 'docs/images/manifest.json', 'site/README.md',
    'scripts/README.md', 'RELEASE_CHECKLIST.md', '.github/workflows/website.yml')), false);
  for (const path of ['lib/main.dart', 'ios/Runner/Info.plist', 'scripts/release_ios.sh', 'site-other/file']) {
    assert.equal(needsFlutter(files(...site, path)), true);
  }
  assert.equal(needsFlutter([{ filename: 'site/new.js', previous_filename: 'lib/main.dart' }]), true);
  assert.equal(needsFlutter(files(...site), { force: true }), true);
  assert.equal(needsFlutter(files(...site), { incomplete: true }), true);
});

// Check the workflow triggers too. A skipped workflow never reaches needsFlutter().
test('website-only pushes and PRs bypass app jobs and release drafts', () => {
  const { readFileSync } = require('node:fs');
  const { join } = require('node:path');
  const triggers = name => readFileSync(join(__dirname, '../.github/workflows', name + '.yml'), 'utf8')
    .split(/^on:\s*$/m)[1].split(/^permissions:/m)[0];
  const event = (name, key) => triggers(name).split('\n  ' + key + ':')[1].split(/\n  \w/)[0];
  for (const key of ['push', 'pull_request']) {
    assert.match(event('flutter-ci', key), /paths-ignore:.*'site\/\*\*'/);
    const site = event('website', key);
    for (const path of ['site/**', 'docs/images/manifest.json', 'docs/images/iphone-17-pro/**',
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_60@2x.png']) {
      assert.ok(site.includes("'" + path + "'"), path);
    }
  }
  assert.match(event('release-drafter', 'push'), /paths-ignore:.*'site\/\*\*'/);
  assert.match(event('flutter-ci', 'push'), /tags:.*'\*\*'/);
  assert.deepEqual(triggers('ios-testflight').match(/^  \w+:/gm), ['  workflow_dispatch:']);
});

test('each master commit keeps its Flutter validation for Android publication', () => {
  const { readFileSync } = require('node:fs');
  const { join } = require('node:path');
  const yaml = readFileSync(join(__dirname, '../.github/workflows/flutter-ci.yml'), 'utf8');
  const concurrency = yaml.match(/^concurrency:\n([\s\S]*?)(?=\n\w)/m)[1];
  const group = concurrency.match(/^  group: (.+)$/m)[1];
  const cancel = concurrency.match(/^  cancel-in-progress: \$\{\{ (.+) \}\}$/m)[1];
  // These expressions use string comparisons, booleans and startsWith, whose
  // semantics agree with JavaScript for these GitHub context fixtures.
  const evaluate = (expression, github) => Function('github', 'startsWith', `return (${expression})`)(
    github, (value, prefix) => value.startsWith(prefix));
  const policy = github => ({
    group: group.replace(/\$\{\{\s*(.*?)\s*\}\}/g, (_, expression) => evaluate(expression, github)),
    cancel: evaluate(cancel, github),
  });
  const context = (ref, sha, number = null) => ({
    workflow: 'Flutter CI', event_name: number ? 'pull_request' : 'push',
    event: { pull_request: { number } }, ref, sha,
  });
  const master = ['a', 'b', 'c'].map(sha => policy(context('refs/heads/master', sha)));
  assert.equal(new Set(master.map(item => item.group)).size, 3);
  assert.ok(master.every(item => item.cancel === false));
  for (const [ref, number] of [['refs/pull/1/merge', 1], ['refs/heads/develop', null]]) {
    const first = policy(context(ref, 'a', number));
    const next = policy(context(ref, 'b', number));
    assert.equal(first.group, next.group);
    assert.equal(next.cancel, true);
  }
  assert.equal(policy(context('refs/tags/v3.3.0', 'a')).cancel, false);
});
