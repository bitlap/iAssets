import assert from 'node:assert/strict';
import {latestAPK} from './platform.mjs';
const release = (version, date, build=42) => ({draft:false,tag_name:`v${version}`,published_at:date,assets:[{name:`iAssets-${version}-internal-${build}-abcdef012345.apk`,state:'uploaded',size:100,browser_download_url:`https://github.com/bitlap/iAssets/releases/download/v${version}/iAssets-${version}-internal-${build}-abcdef012345.apk`}]});
const old = release('3.3.0','2026-12-20T00:00:00Z');
const next = release('3.4.0','2026-12-21T00:00:00Z');
assert.equal(latestAPK([old,next]).version,'3.4.0');
assert.equal(latestAPK([{...next,draft:true},old]).version,'3.3.0');
assert.equal(latestAPK([{...next,tag_name:'android-test-3.4.0-42'}]),null);
assert.equal(latestAPK([{...next,tag_name:'v3.5.0'}]),null);
for (const change of [{browser_download_url:'https://example.com/evil.apk'},{state:'new'},{size:0}]) {
 assert.equal(latestAPK([{...next,assets:[{...next.assets[0],...change}]}]),null);
}
assert.equal(latestAPK([]),null);
assert.throws(()=>latestAPK({}));
console.log('Public APK selection, draft exclusion and trusted URLs passed');
