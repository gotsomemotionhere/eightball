'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const Eightball = require('./shuffle/engine.js');

const asset = name => fs.readFileSync(join(__dirname, name));
const answers = JSON.parse(asset('answers.json'));
const rare = answers.find(a => a.first === 'ASK A PRO' && a.second === 'I’M A BALL');

test('rare odds follow the words even after reordering, without consecutive hits', () => {
  assert.ok(rare);
  const normal = answers.filter(a => a !== rare).slice(0, 4);
  for (const position of [0, 2, 4]) {
    const bank = normal.slice();
    bank.splice(position, 0, rare);
    const ordinary = bank.indexOf(normal[0]);
    // Enumerate every possible rarity roll, with no statistical tolerance.
    for (const previous of [undefined, null, 59, ordinary, position]) {
      const denominator = previous === ordinary ? 197 : 200;
      let hits = 0;
      for (let roll = 0; roll < denominator; roll++) {
        const draw = Eightball.deck(bank, previous, n => {
          if (n <= normal.length) return 0;
          assert.equal(n, denominator);
          return roll;
        });
        const pick = draw();
        assert.notEqual(pick, previous);
        if (pick === position) hits++;
      }
      assert.equal(hits, previous === position ? 0 : 3);
    }
  }
});

test('partial atlas rows and rare interruptions preserve ordinary shuffle cycles', () => {
  const normal = answers.filter(a => a !== rare);
  for (const size of [4, 5, 6, 7, normal.length]) {
    for (const bank of [normal.slice(0, size), [...normal.slice(0, size), rare]]) {
      const draw = Eightball.deck(bank, undefined, () => 0); // Force every eligible rare draw.
      let last;
      for (let cycle = 0; cycle < 5; cycle++) {
        const seen = new Set();
        for (let i = 0; i < size; i++) {
          if (bank.includes(rare)) assert.equal(bank[draw()], rare);
          const pick = draw();
          assert.notEqual(pick, last);
          assert.ok(pick >= 0 && pick < size);
          seen.add(pick);
          last = pick;
        }
        assert.equal(seen.size, size);
      }
    }
  }
});

function sandbox(t) {
  const root = fs.mkdtempSync(join(tmpdir(), 'eightball-test-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const home = join(root, 'empty codex'), pets = join(home, 'pets'), pet = join(pets, 'eightball');
  const manifest = join(pet, 'pet.json'), sheet = join(pet, 'spritesheet.png');
  const record = join(home, '.eightball-install.json');
  function run(args = [], code = 0, target = home) {
    const result = spawnSync(process.execPath, [join(__dirname, 'install.cjs'), ...args], {
      cwd: root, encoding: 'utf8',
      env: { ...process.env, HOME: root, USERPROFILE: root, CODEX_HOME: target }
    });
    assert.equal(result.status, code, result.stderr || result.stdout);
    return code ? result.stderr : result.stdout;
  }
  return { root, home, pets, pet, manifest, sheet, record, run };
}

test('successive shuffles install distinct complete sheets and match the printed answers', async t => {
  const { pet, manifest, sheet, record, run } = sandbox(t);
  const data = { answers, classic: asset('classic.png').toString('base64'), rows: asset('rows.png').toString('base64') };
  let last;
  for (const legacy of [false, false, true]) {
    const output = run(legacy ? ['--legacy'] : []);
    const { index } = JSON.parse(fs.readFileSync(record));
    assert.ok(Number.isInteger(index) && index >= 0 && index < answers.length);
    assert.notEqual(index, last);
    last = index;
    assert.ok(output.includes(answers[index].first));
    assert.match(output, /Settings → Pets → Refresh → Eightball\nShow it with \/pet\n$/);
    assert.deepEqual(fs.readdirSync(pet).sort(), ['pet.json', 'spritesheet.png']);
    const meta = JSON.parse(asset('pet.json'));
    assert.equal(meta.id, 'eightball');
    assert.equal(meta.displayName, 'Eightball');
    if (legacy) delete meta.spriteVersionNumber;
    assert.deepEqual(JSON.parse(fs.readFileSync(manifest)), meta);
    const bytes = fs.readFileSync(sheet);
    assert.deepEqual([bytes.readUInt32BE(16), bytes.readUInt32BE(20)], [1536, legacy ? 1872 : 2288]);
    const expected = await Eightball.sheet(data, index, !legacy);
    assert.ok(bytes.equals(Buffer.from(await expected.arrayBuffer())));
  }
  run(['--classic']);
  assert.ok(fs.readFileSync(sheet).equals(asset('classic.png')));
  assert.ok(fs.readFileSync(manifest).equals(asset('pet.json')));
  run(['--legacy', '--classic']);
  assert.equal(fs.readFileSync(sheet).readUInt32BE(20), 1872);
  assert.ok(!('spriteVersionNumber' in JSON.parse(fs.readFileSync(manifest))));
});

test('reject out-of-range receipts and keep a valid installation until reshuffle', t => {
  const { record, sheet, run } = sandbox(t);
  run();
  const saved = JSON.parse(fs.readFileSync(record));
  const original = fs.readFileSync(sheet);
  const writeIndex = index => fs.writeFileSync(record, JSON.stringify({ ...saved, index }) + '\n');
  writeIndex(answers.length);
  assert.match(run(['--ensure'], 1), /modified/);
  writeIndex(answers.length - 1);
  const before = fs.readFileSync(record);
  assert.match(run(['--ensure']), /already installed/);
  assert.deepEqual(fs.readFileSync(record), before);
  assert.deepEqual(fs.readFileSync(sheet), original);
  fs.writeFileSync(sheet, 'edited');
  assert.match(run([], 1), /modified/);
  assert.equal(fs.readFileSync(sheet, 'utf8'), 'edited');
  fs.writeFileSync(sheet, original);
  const output = run();
  const { index } = JSON.parse(fs.readFileSync(record));
  assert.ok(Number.isInteger(index) && index >= 0 && index < answers.length);
  assert.ok(output.includes(answers[index].first));
});

test('reject invalid picks and mismatched fortune lists before export', async () => {
  for (const index of [-1, 0.5, answers.length]) {
    await assert.rejects(Eightball.sheet({ answers }, index, true), /Invalid fortune index/);
  }
  for (const invalid of [[], [{ first: ' ' }], Array(4).fill(answers[0])]) {
    assert.throws(() => Eightball.answerCount(invalid), /distinct fortunes/);
  }
  const rows = asset('rows.png').toString('base64');
  await assert.rejects(Eightball.sheet({ answers: answers.slice(4), rows }, 0, true), /source dimensions/);
});

test('an agent can install twice without changing a random, classic or legacy pet', t => {
  const { home, record, manifest, sheet, run } = sandbox(t);
  const files = [record, manifest, sheet];
  const snapshot = () => files.map(path => [
    fs.statSync(path).ino, fs.statSync(path).mtimeMs, fs.readFileSync(path)
  ]);
  assert.match(run(['--ensure']), /Installed Eightball/);
  assert.ok(Number.isInteger(JSON.parse(fs.readFileSync(record)).index));
  for (const flags of [null, ['--classic'], ['--legacy']]) {
    if (flags) run(flags);
    const before = snapshot();
    assert.match(run(['--ensure']), /already installed/);
    assert.deepEqual(snapshot(), before);
    assert.deepEqual(fs.readdirSync(home).sort(), ['.eightball-install.json', 'pets']);
  }
  fs.writeFileSync(manifest, 'edited');
  assert.match(run(['--ensure'], 1), /modified/);
  assert.equal(fs.readFileSync(manifest, 'utf8'), 'edited');
});

test('reject invalid arguments, empty or relative homes, and a concurrent install', t => {
  const { root, home, run } = sandbox(t);
  assert.match(run(['--wrong'], 1), /Usage/);
  assert.match(run(['--ensure', '--classic'], 1), /Usage/);
  for (const value of ['', 'relative']) assert.match(run([], 1, value), /absolute/);
  assert.deepEqual(fs.readdirSync(root), []);
  const lock = join(home, '.eightball-install.lock');
  fs.mkdirSync(lock, { recursive: true });
  run(['--classic'], 1);
  assert.ok(fs.existsSync(lock));
});

test('preserve unmanaged pets, altered files, extra entries and unrelated user content', t => {
  const { home, pet, manifest, sheet, record, run } = sandbox(t);
  run(['--classic']);
  const unrelated = join(home, 'other.txt');
  fs.writeFileSync(unrelated, 'untouched');
  for (const path of [record, manifest, sheet]) {
    const original = fs.readFileSync(path);
    fs.unlinkSync(path);
    run(['--classic'], 1);
    assert.equal(fs.existsSync(path), false);
    fs.writeFileSync(path, 'custom');
    run(['--classic'], 1);
    assert.equal(fs.readFileSync(path, 'utf8'), 'custom');
    fs.writeFileSync(path, original);
  }
  fs.writeFileSync(join(pet, 'art'), 'custom');
  run(['--classic'], 1);
  assert.equal(fs.readFileSync(join(pet, 'art'), 'utf8'), 'custom');
  assert.equal(fs.readFileSync(unrelated, 'utf8'), 'untouched');
});

test('refuse linked directories and linked files even with matching bytes', t => {
  const { root, home, pets, pet, manifest, sheet, record, run } = sandbox(t);
  run(['--classic']);
  const actual = join(root, 'actual');
  for (const path of [home, pets, pet, manifest, sheet, record]) {
    fs.renameSync(path, actual);
    fs.symlinkSync(actual, path, fs.statSync(actual).isDirectory() ? 'dir' : 'file');
    run(['--classic'], 1);
    assert.ok(fs.lstatSync(path).isSymbolicLink());
    fs.unlinkSync(path);
    fs.renameSync(actual, path);
  }
});
