// Only known documentation/assets may skip Flutter. Unknown paths run all checks.
function documentationOnly(path) {
  return /^(README(?:\.[^/]+)?\.md|AGENTS\.md|LICENSE)$/.test(path) ||
    /^docs\/.*\.(md|png|webp|jpg|jpeg|json)$/.test(path) ||
    /^changelog\/.*\.(md|txt|json)$/.test(path);
}

function needsFlutter(files, { force = false, incomplete = false } = {}) {
  return force || incomplete || files.length === 0 || files.some(file =>
    !documentationOnly(file.filename) ||
    (file.previous_filename && !documentationOnly(file.previous_filename)));
}

module.exports = { needsFlutter };
