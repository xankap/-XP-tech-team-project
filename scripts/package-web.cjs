// Run after flutter build web. Only deploy the resulting build/site directory.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
process.chdir(path.resolve(__dirname, '..'));
const output = 'build/site';
const bundle = 'build/web';
const project = JSON.parse(fs.readFileSync(bundle + '/.vercel/project.json'));
assert.equal(project.projectName, 'xp-gastech-web');
for (const file of ['flutter.js','flutter_bootstrap.js','main.dart.js','assets/AssetManifest.bin.json','canvaskit/canvaskit.wasm']) {
  assert(fs.statSync(bundle + '/' + file).size > 0, file);
}
assert(fs.readFileSync(bundle + '/main.dart.js','utf8').includes('api.xptechltd.com'));
const copy = (src, dest) => fs.cpSync(src, output + '/' + dest, {
  recursive:true, filter: name => !path.basename(name).startsWith('.')
});
for (const name of ['assets','canvaskit','flutter.js','flutter_bootstrap.js','flutter_service_worker.js','main.dart.js','version.json']) {
  copy(bundle + '/' + name, name);
}
for (const name of fs.readdirSync('web')) {
  if (/^[\w-]+\.(html|json|png|ico)$/.test(name) || ['icons','h-garden'].includes(name)) copy('web/' + name, name);
}
copy('web/landing.html','index.html');
// Serve Flutter's matching renderer from this deployment, even on networks blocking gstatic.
const bootstrap = fs.readFileSync(bundle + '/flutter_bootstrap.js','utf8');
assert(bootstrap.includes('_flutter.loader.load();'), 'Check Flutter loader configuration');
fs.writeFileSync(output + '/flutter_bootstrap.js',bootstrap.replace('_flutter.loader.load();',
  '_flutter.loader.load({config:{canvasKitBaseUrl:"/canvaskit/"}});'));
fs.writeFileSync(output + '/app.html',fs.readFileSync('web/index.html','utf8').replace('$FLUTTER_BASE_HREF','/'));
fs.mkdirSync(output + '/.vercel',{recursive:true});
fs.copyFileSync(bundle + '/.vercel/project.json',output + '/.vercel/project.json');
for (const file of ['index.html','app.html','h-garden/index.html','h-garden/styles.css','h-garden/app.js','h-garden/logo.png','h-garden/favicon.svg','vercel.json']) {
  assert(fs.statSync(output + '/' + file).size > 0, file);
}
assert(!fs.readdirSync(output,{recursive:true}).some(name => /(^|[\\/])\.env/.test(name)));
console.log('Packaged landing page, XP GAS and H Garden in build/site');
