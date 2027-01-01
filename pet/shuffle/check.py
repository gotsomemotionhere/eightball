"""Check offline exports against the source pixels. Requires Node 20+ and Pillow."""
import io
import json
from pathlib import Path
import subprocess
import zipfile

from PIL import Image

ROOT = Path(__file__).resolve().parent
PET = ROOT.parent

# Exercise the actual bundled engine without a browser, filesystem writes or network.
EXPORT = r"""
const assert = require('node:assert/strict');
const html = require('node:fs').readFileSync('../build/Shuffle.html', 'utf8');
const scripts = [...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)].map(m => m[1]);
assert.equal(scripts.length, 3);
const data = JSON.parse(scripts[0]);
// Hide Node globals so the HTML exercises its portable browser code path.
const orb = new Function('require', 'process', 'Buffer', scripts[1] + '\nreturn Eightball;')();
new Function(scripts[2]); // Syntax-check UI code without executing it.
assert.deepEqual(data.answers, JSON.parse(require('node:fs').readFileSync('../answers.json', 'utf8')));
const count = orb.answerCount(data.answers);
assert.ok(html.includes('Shuffle through ' + count + ' predictions.'));
const rare = data.answers.findIndex(a => a.first === 'ASK A PRO' && a.second === 'I’M A BALL');
assert.ok(rare >= 0);
const next = orb.deck(data.answers);
let lastOrdinary;
for (let pass = 0; pass < 100; pass++) {
  const seen = new Set();
  for (let i = 0; i < count - 1; i++) {
    let pick = next();
    if (pick === rare) pick = next();
    assert.ok(Number.isInteger(pick) && pick >= 0 && pick < count);
    assert.notEqual(pick, rare);
    assert.notEqual(pick, lastOrdinary);
    seen.add(pick);
    lastOrdinary = pick;
  }
  assert.equal(seen.size, count - 1);
}
(async () => {
  const jobs = JSON.parse(process.argv[1]);
  for (const engine of [orb, require('./engine.js')]) {
    for (const [pick, desktop] of jobs) {
      const png = await engine.sheet(data, pick, desktop);
      const file = desktop ? await engine.desktopZip(data.manifest, png) : png;
      const size = Buffer.alloc(4);
      size.writeUInt32BE(file.size);
      process.stdout.write(size);
      if (!process.stdout.write(Buffer.from(await file.arrayBuffer()))) {
        await require('node:events').once(process.stdout, 'drain');
      }
    }
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
"""


def check():
    classic = Image.open(PET / 'classic.png').convert('RGBA')
    rows = Image.open(PET / 'rows.png').convert('RGBA')
    answers = json.loads((PET / 'answers.json').read_text('utf-8'))
    count = len(answers)
    paired = sum(a['second'] is not None for a in answers)
    assert 0 < paired < count and all(a['second'] for a in answers[:paired])
    assert rows.size == (4 * 1152, ((count + 3) // 4) * 208)
    # The PNG filter fast path assumes zero-valued pixels at every boundary.
    for image in (rows, classic):
        for x in range(1152, image.width + 1, 1152):
            assert not any(image.crop((x - 1, 0, x, image.height)).tobytes())
        for y in range(208, image.height + 1, 208):
            assert not any(image.crop((0, y - 1, image.width, y)).tobytes())
    for index in range(count):
        x, y = (index % 4) * 1152, (index // 4) * 208
        first = rows.crop((x, y, x + 192, y + 208))
        last = rows.crop((x + 5 * 192, y, x + 1152, y + 208))
        assert first.getbbox() is not None and first.tobytes() == last.tobytes()
    if count % 4:
        padding = rows.crop(((count % 4) * 1152, rows.height - 208, rows.width, rows.height))
        assert padding.getbbox() is None
    picks = (None, *range(count))
    jobs = [(pick, desktop) for pick in picks for desktop in (True, False)]
    # Exercise repeated exports against the same browser and Node data objects.
    with subprocess.Popen(['node', '-e', EXPORT, json.dumps(jobs)], cwd=ROOT, stdout=subprocess.PIPE) as proc:
        for pick, desktop in jobs * 2:
            size = int.from_bytes(proc.stdout.read(4), 'big')
            assert 0 < size < 20 * 1024**2
            raw = proc.stdout.read(size)
            if desktop:
                with zipfile.ZipFile(io.BytesIO(raw)) as bundle:
                    assert bundle.namelist() == ['eightball/pet.json', 'eightball/spritesheet.png']
                    assert bundle.testzip() is None
                    assert bundle.read('eightball/pet.json') == (PET / 'pet.json').read_bytes()
                    raw = bundle.read('eightball/spritesheet.png')
            assert len(raw) < 20 * 1024**2
            actual = Image.open(io.BytesIO(raw)).convert('RGBA')
            expected = classic.crop((0, 0, 1536, 2288 if desktop else 1872))
            if pick is not None:
                x, y = (pick % 4) * 1152, (pick // 4) * 208
                expected.paste(rows.crop((x, y, x + 1152, y + 208)), (0, 0))
            if not desktop:
                expected.paste((0, 0, 0, 0), (1152, 0, 1536, 208))
            assert actual.size == expected.size and actual.tobytes() == expected.tobytes()
        assert not proc.stdout.read() and proc.wait() == 0
    print(f'100 shuffle cycles passed. All {len(jobs) * 2} exports match source pixels and package layouts.')


if __name__ == '__main__':
    check()
