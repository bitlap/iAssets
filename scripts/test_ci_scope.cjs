const assert = require('node:assert/strict');
const { test } = require('node:test');
const { needsFlutter } = require('./ci_scope.cjs');
const files = (...paths) => paths.map(filename => ({ filename }));

test('documentation, screenshots and store metadata skip Flutter', () => {
  assert.equal(needsFlutter(files('README.md', 'README.en.md', 'AGENTS.md',
    'docs/release-checks/index.md', 'docs/images/en/stock.webp',
    'docs/images/manifest.json', 'changelog/3.0.0.md',
    'changelog/app_store/en.txt', 'changelog/app_store/metadata.json')), false);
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
