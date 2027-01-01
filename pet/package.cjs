// Build download files locally from the same two sprite banks as the offline page.
const fs = require('node:fs/promises');
const path = require('node:path');
const orb = require('./shuffle/engine.js');

async function build() {
  const out = path.resolve(__dirname, '..', 'downloads');
  const read = name => fs.readFile(path.join(__dirname, name));
  const [answers, rows, classic, manifest] = await Promise.all(
    ['answers.json', 'rows.png', 'classic.png', 'pet.json'].map(read));
  const data = { answers: JSON.parse(answers), rows, classic };
  const save = async (name, blob) =>
    fs.writeFile(path.join(out, name), Buffer.from(await blob.arrayBuffer()));
  await fs.mkdir(out, {recursive: true});
  // The default edition and its preview both use the first fortune.
  const desktop = await orb.sheet(data, 0, true);
  await save('Eightball-Codex-Pet.zip', await orb.desktopZip(manifest.toString('utf8'), desktop));
  await save('Eightball-Web.png', await orb.sheet(data, 0, false));
}
build().catch(error => { console.error(error.message); process.exitCode = 1; });
