#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const { homedir } = require('node:os');
const { isAbsolute, join, resolve } = require('node:path');
const { createHash, randomInt } = require('node:crypto');
const Eightball = require('./shuffle/engine.js');

const usage = 'Usage: node pet/install.cjs --ensure | node pet/install.cjs [--classic] [--legacy]';
const asset = name => fs.readFileSync(join(__dirname, name));
const stat = path => fs.lstatSync(path, { throwIfNoEntry: false });
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const names = ['pet.json', 'spritesheet.png'];

function check(ok, message) {
  if (!ok) throw new Error(message);
}

function directory(path) {
  if (!stat(path)) fs.mkdirSync(path, { recursive: true, mode: 0o700 });
  check(stat(path).isDirectory(), 'Expected a directory, not a file or symlink.');
}

// Keep the receipt outside pets/ so only the two standard files reach Codex.
function receipt(index, manifest, image) {
  return JSON.stringify({ installer: 'eightball-v1', index, manifest: hash(manifest), image: hash(image) }) + '\n';
}

function current(folder, record, count) {
  if (!stat(folder) && !stat(record)) return undefined;
  const error = 'Eightball is unmanaged, incomplete or modified. Move the existing pet and receipt aside first.';
  check(stat(folder)?.isDirectory() && stat(record)?.isFile() && stat(record).size < 512, error);
  const entries = fs.readdirSync(folder);
  check(entries.length === names.length && names.every(name => entries.includes(name)), error);
  const files = names.map(name => join(folder, name));
  const limits = [1024, 16 * 1024 * 1024];
  check(files.every((path, i) => {
    const entry = stat(path);
    return entry?.isFile() && entry.size <= limits[i];
  }), error);
  const saved = fs.readFileSync(record, 'utf8');
  let index;
  try { index = JSON.parse(saved).index; } catch { throw new Error(error); }
  check(index === null || (Number.isInteger(index) && index >= 0 && index < count), error);
  const [manifest, image] = files.map(path => fs.readFileSync(path));
  check(saved === receipt(index, manifest, image), error);
  return { index, saved, title: JSON.parse(manifest).displayName };
}

// Only remove files we stage. Unexpected entries should survive an interruption.
function cleanup(lock, stage, next) {
  if (stat(stage)?.isDirectory()) {
    for (const name of names) {
      const path = join(stage, name);
      if (stat(path)?.isFile()) fs.unlinkSync(path);
    }
    fs.rmdirSync(stage);
  }
  if (stat(next)?.isFile()) fs.unlinkSync(next);
  fs.rmdirSync(lock);
}

async function build(answers, index, legacy) {
  const classic = asset('classic.png');
  const original = asset('pet.json');
  const manifest = JSON.parse(original);
  check(manifest.id === 'eightball' && manifest.spritesheetPath === names[1] &&
        manifest.spriteVersionNumber === 2, 'Invalid bundled pet.json.');
  if (legacy) delete manifest.spriteVersionNumber;
  if (index === null && !legacy) return [original, classic];
  const rows = index === null ? null : asset('rows.png');
  const sheet = await Eightball.sheet({ answers, rows, classic }, index, !legacy);
  return [legacy ? JSON.stringify(manifest, null, 2) + '\n' : original, Buffer.from(await sheet.arrayBuffer())];
}

async function install(args) {
  if (args.includes('--help')) return console.log(usage);
  const ensure = args.length === 1 && args[0] === '--ensure';
  check(ensure || args.every(flag => ['--classic', '--legacy'].includes(flag)), usage);
  check(Number(process.versions.node.split('.')[0]) >= 20, 'Node.js 20 or newer is required.');
  const root = process.env.CODEX_HOME ?? join(homedir(), '.codex');
  check(isAbsolute(root), 'CODEX_HOME must be a nonempty absolute path.');
  const home = resolve(root);
  const pets = join(home, 'pets'), folder = join(pets, 'eightball');
  const record = join(home, '.eightball-install.json'), lock = join(home, '.eightball-install.lock');
  const stage = join(lock, 'new'), backup = join(lock, 'previous'), next = join(lock, 'receipt');
  const answers = JSON.parse(asset('answers.json'));
  const count = Eightball.answerCount(answers);
  const show = title => `Settings → Pets → Refresh → ${title}\nShow it with /pet`;

  directory(home);
  directory(pets);
  fs.mkdirSync(lock, { mode: 0o700 }); // Exclusive, including during PNG generation.
  const workspace = stat(lock);
  const ownsLock = () => {
    const now = stat(lock);
    return now?.isDirectory() && now.dev === workspace.dev && now.ino === workspace.ino;
  };
  try {
    const old = current(folder, record, count);
    if (ensure && old) {
      console.log(`${old.title} is already installed. Kept the existing fortune.\n${show(old.title)}`);
      return;
    }
    const index = args.includes('--classic') ? null : Eightball.deck(answers, old?.index, randomInt)();
    const files = await build(answers, index, args.includes('--legacy'));
    check(ownsLock(), 'Installation workspace changed. Run again.');
    fs.mkdirSync(stage, { mode: 0o700 });
    names.forEach((name, i) => fs.writeFileSync(join(stage, name), files[i], { flag: 'wx' }));
    fs.writeFileSync(next, receipt(index, ...files), { flag: 'wx', mode: 0o600 });

    // Recheck after rendering. Swap complete folders on the same filesystem.
    check(stat(home)?.isDirectory() && stat(pets)?.isDirectory() &&
          current(folder, record, count)?.saved === old?.saved, 'Installation changed. Run again.');
    if (old !== undefined) fs.renameSync(folder, backup);
    try {
      fs.renameSync(stage, folder);
      fs.renameSync(next, record);
    } catch (error) {
      if (!stat(stage)) fs.renameSync(folder, stage);
      if (stat(backup)) fs.renameSync(backup, folder);
      throw error;
    }
    if (stat(backup)) {
      for (const name of names) fs.unlinkSync(join(backup, name));
      fs.rmdirSync(backup);
    }
    const answer = answers[index];
    const label = index === null ? 'Classic' : [answer.first, answer.second].filter(Boolean).join(' → ');
    console.log(`Installed Eightball · ${label}\n${show('Eightball')}`);
  } finally {
    // If rollback itself failed, leave the previous folder available for recovery.
    if (ownsLock() && !stat(backup)) cleanup(lock, stage, next);
  }
}

install(process.argv.slice(2)).catch(error => {
  console.error('Eightball:', error.message);
  process.exitCode = 1;
});
