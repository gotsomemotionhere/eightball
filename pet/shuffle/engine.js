// Lossless atlas assembly. Work on straight RGBA bytes so a browser's
// premultiplied canvas colors cannot alter the original translucent edges.
const Eightball = (() => {
  'use strict';
  const zlib = typeof require === 'function' && typeof process !== 'undefined' && process.versions?.node
    ? require('node:zlib') : null;
  const width = 1536, cell = 192, height = 208, strip = 6 * cell, columns = 4;
  const encode = s => new TextEncoder().encode(s);
  const table = Uint32Array.from({length: 256}, (_, n) => {
    for (let i = 0; i < 8; i++) n = (n >>> 1) ^ ((n & 1) ? 0xedb88320 : 0);
    return n;
  });
  function crc(parts) {
    if (zlib?.crc32) return parts.reduce((sum, bytes) => zlib.crc32(bytes, sum), 0);
    let c = -1;
    for (const bytes of parts) {
      for (let i = 0; i < bytes.length; i++) c = table[(c ^ bytes[i]) & 255] ^ (c >>> 8);
    }
    return ~c >>> 0;
  }

  async function through(data, stream) {
    return new Uint8Array(await new Response(data.stream().pipeThrough(stream)).arrayBuffer());
  }

  function paeth(a, b, c) {
    const x = Math.abs(b - c), y = Math.abs(a - c), z = Math.abs(a + b - c - c);
    return x <= y && x <= z ? a : y <= z ? b : c;
  }

  function decode(b64) {
    if (Uint8Array.fromBase64) return Uint8Array.fromBase64(b64);
    if (typeof Buffer !== 'undefined') return Buffer.from(b64, 'base64');
    const raw = atob(b64), bytes = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
    return bytes;
  }

  const be = n => Uint8Array.of(n >>> 24, n >>> 16, n >>> 8, n);

  function chunk(name, bytes) {
    const type = encode(name);
    return [be(bytes.length), type, bytes, be(crc([type, bytes]))];
  }

  function answerCount(answers) {
    if (!Array.isArray(answers) || !answers.length ||
        !answers.every(a => typeof a?.first === 'string' && a.first.trim()) ||
        new Set(answers.map(a => a.first.trim())).size !== answers.length) {
      throw new Error('Expected distinct fortunes with nonempty openings.');
    }
    return answers.length;
  }

  const row = width * 4 + 1, bank = columns * strip * 4 + 1;
  const headSize = row * height, pad = (width - strip) * 4;
  const cache = new WeakMap();

  async function source(png, w, h) {
    if (typeof png === 'string') png = decode(png);
    const view = new DataView(png.buffer, png.byteOffset, png.byteLength);
    if (view.getUint32(24) !== 0x08060000 || png[28]) throw new Error('Expected RGBA8 PNG');
    if (view.getUint32(16) !== w || view.getUint32(20) !== h) throw new Error('Bad source dimensions');
    const blocks = [];
    for (let p = 8; p < png.length;) {
      const size = view.getUint32(p);
      if (view.getUint32(p + 4) === 0x49444154) blocks.push(png.subarray(p + 8, p + 8 + size));
      p += size + 12;
    }
    const size = (4 * w + 1) * h;
    const bytes = zlib ? zlib.inflateSync(Buffer.concat(blocks), {maxOutputLength: size})
      : await through(new Blob(blocks), new DecompressionStream('deflate'));
    if (bytes.length !== size) throw new Error('Bad source dimensions');
    return bytes;
  }

  // Transparent gutters isolate the filters at strip boundaries (checked in
  // check.py). Prepare the two desktop-only cells with each PNG predictor.
  // All selected scanlines can then be copied verbatim, including their filters.
  function neutral(classic) {
    const filters = Array.from({length: 5}, () => new Uint8Array(pad * height));
    const raw = filters[0];
    for (let y = 0; y < height; y++) {
      const filter = classic[y * row];
      if (filter > 4) throw new Error('Invalid PNG filter');
      for (let x = 0; x < pad; x++) {
        const i = y * pad + x;
        const a = x < 4 ? 0 : raw[i-4], b = y ? raw[i-pad] : 0, c = x >= 4 && y ? raw[i-pad-4] : 0;
        const predict = [0, a, b, (a+b) >>> 1, paeth(a,b,c)];
        const value = raw[i] = classic[(y + 1) * row - pad + x] + predict[filter];
        for (let f = 1; f < 5; f++) filters[f][i] = value - predict[f];
      }
    }
    return filters;
  }

  // One zlib stream, split between a short variable prefix and a shared
  // independently compressed tail. Only the prefix changes the next time.
  function body(tail) {
    const compressed = zlib.deflateSync(tail, {strategy: zlib.constants.Z_RLE});
    const suffix = chunk('IDAT', compressed.subarray(2, -4));
    const sum = compressed.readUInt32BE(compressed.length - 4);
    return head => {
      const prefix = zlib.deflateSync(head, {level: 1, finishFlush: zlib.constants.Z_SYNC_FLUSH});
      let a = 1, b = 0;
      for (let i = 0; i < head.length; i++) {
        a += head[i];
        b += a;
      }
      // Combine the two Adler-32 checksums. The head fits in 1,278,160 bytes.
      b += (sum >>> 16) + ((a - 1) % 65521) * tail.length;
      a += (sum & 65535) - 1;
      return [...chunk('IDAT', prefix), ...suffix, ...chunk('IDAT', be((b % 65521) * 65536 + (a % 65521)))];
    };
  }

  async function sheet(data, pick, desktop) {
    const h = (desktop ? 11 : 9) * height;
    const groups = Math.ceil(answerCount(data.answers) / columns);
    if (pick !== null && (!Number.isInteger(pick) || pick < 0 || pick >= data.answers.length)) {
      throw new RangeError('Invalid fortune index');
    }
    let saved = cache.get(data);
    if (!saved || saved.groups !== groups || saved.atlas !== data.rows || saved.base !== data.classic) {
      saved = {groups, atlas: data.rows, base: data.classic};
      cache.set(data, saved);
    }
    const rows = pick !== null && await (saved.rows ??= source(data.rows, columns * strip, groups * height));
    const raw = await (saved.classic ??= source(data.classic, width, height * 11));
    const head = new Uint8Array(headSize);
    if (pick === null && desktop) head.set(raw.subarray(0, headSize));
    else {
      const tiles = rows || raw, stride = rows ? bank : row;
      const start = rows ? Math.floor(pick / columns) * height * bank : 0;
      const offset = rows ? (pick % columns) * strip * 4 + 1 : 1;
      if (desktop) saved.pad ??= neutral(raw);
      for (let y = 0; y < height; y++) {
        const from = start + y * stride, to = y * row;
        const filter = head[to] = tiles[from];
        if (filter > 4) throw new Error('Invalid PNG filter');
        head.set(tiles.subarray(from + offset, from + offset + 4 * strip), to + 1);
        if (desktop) head.set(saved.pad[filter].subarray(y * pad, (y + 1) * pad), to + row - pad);
      }
    }
    const tail = raw.subarray(headSize, h * row);
    const blocks = zlib ? (saved[h] ??= body(tail))(head)
      : chunk('IDAT', await through(new Blob([head, tail]), new CompressionStream('deflate')));
    return new Blob([
      Uint8Array.of(137,80,78,71,13,10,26,10),
      ...chunk('IHDR', Uint8Array.of(...be(width), ...be(h), 8, 6, 0, 0, 0)),
      ...chunk('sRGB', Uint8Array.of(0)), ...blocks,
      ...chunk('IEND', new Uint8Array())
    ], { type: 'image/png' });
  }

  // ZIP method 0 (stored). PNG is already compressed. All paths are fixed.
  async function desktopZip(manifest, png) {
    const u16 = n => Uint8Array.of(n, n >>> 8), u32 = n => be(n).reverse();
    const contents = [], directory = [];
    function add(path, bytes) {
      const name = encode(path), length = u32(bytes.length);
      // v2.0, no flags or compression, midnight on 1980-01-01.
      const fields = [u16(20), u32(0), u16(0), u16(33), u32(crc([bytes])),
                      length, length, u16(name.length), u16(0)];
      const offset = contents.reduce((n, blob) => n + blob.size, 0);
      contents.push(new Blob([u32(0x04034b50), ...fields, name, bytes]));
      directory.push(new Blob([u32(0x02014b50), u16(20), ...fields, new Uint8Array(10), u32(offset), name]));
    }
    add('eightball/pet.json', encode(manifest));
    add('eightball/spritesheet.png', new Uint8Array(await png.arrayBuffer()));
    const files = new Blob(contents), index = new Blob(directory);
    const end = [u32(0x06054b50), u32(0), u16(2), u16(2), u32(index.size), u32(files.size), u16(0)];
    return new Blob([files, index, ...end], {type: 'application/zip'});
  }

  function deck(answers, previous, randomInt = n => Math.floor(Math.random() * n)) {
    const count = answerCount(answers);
    const rare = answers.findIndex(a => a.first === 'ASK A PRO' && a.second === 'I’M A BALL');
    const ordinary = answers.map((_, i) => i).filter(i => i !== rare);
    let last = Number.isInteger(previous) && previous >= 0 && previous < count ? previous : undefined;
    let lastOrdinary = last, remaining = [];
    return () => {
      if (count === 1) return 0;
      // A rare answer never follows itself. After an ordinary one, 3/197
      // keeps the overall probability at (197/200) × (3/197) = 1.5%.
      if (rare >= 0 && last !== rare && randomInt(last === undefined ? 200 : 197) < 3) {
        last = rare;
        return rare;
      }
      if (!remaining.length) {
        remaining = ordinary.slice();
        const end = remaining.length - 1;
        for (let i = end; i > 0; i--) {
          const j = randomInt(i + 1);
          [remaining[i], remaining[j]] = [remaining[j], remaining[i]];
        }
        if (remaining[end] === lastOrdinary) remaining.reverse();
      }
      lastOrdinary = last = remaining.pop();
      return last;
    };
  }

  return {sheet, desktopZip, deck, answerCount, columns};
})();
if (typeof module !== 'undefined') module.exports = Eightball;
