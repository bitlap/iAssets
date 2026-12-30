// Only known documentation/assets and website files may skip Flutter. Unknown paths run all checks.
function lightweight(path) {
  return /^(README(?:\.[^/]+)?\.md|AGENTS\.md|RELEASE_CHECKLIST\.md|LICENSE)$/.test(path) ||
    path === 'scripts/README.md' || path === '.github/workflows/website.yml' ||
    path.startsWith('site/') ||
    /^docs\/.*\.(md|png|webp|jpg|jpeg|json)$/.test(path) ||
    /^(?:changelog|release-copy)\/.*\.(md|txt|json)$/.test(path);
}

function needsFlutter(files, { force = false, incomplete = false } = {}) {
  return force || incomplete || files.length === 0 || files.some(file =>
    !lightweight(file.filename) ||
    (file.previous_filename && !lightweight(file.previous_filename)));
}

module.exports = { needsFlutter };
