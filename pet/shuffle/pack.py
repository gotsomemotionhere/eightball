"""Bundle Eightball's two atlases and UI into a single offline page."""
import base64
import json
from pathlib import Path
import struct
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

HERE = Path(__file__).resolve().parent
PET = HERE.parent
BUILD = PET / 'build'
COLUMNS = 4


def atlas(path, width, height):
    data = path.read_bytes()
    expected = struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)
    if not data.startswith(b'\x89PNG\r\n\x1a\n') or data[16:29] != expected:
        raise ValueError(f'Expected non-interlaced RGBA8 {width}x{height} in {path.name}')
    return base64.b64encode(data).decode('ascii')


def main():
    BUILD.mkdir(exist_ok=True)
    answers = json.loads((PET / 'answers.json').read_text('utf-8'))
    count = len(answers)
    openings = {a['first'].strip() for a in answers}
    if not count or '' in openings or len(openings) != count:
        raise ValueError('Expected distinct fortunes with nonempty openings.')
    row_count = (count + COLUMNS - 1) // COLUMNS
    manifest = (PET / 'pet.json').read_text('utf-8')
    meta = json.loads(manifest)
    if meta['id'] != 'eightball' or meta['spritesheetPath'] != 'spritesheet.png' or meta['spriteVersionNumber'] != 2:
        raise ValueError('Unexpected pet manifest')
    assets = dict(classic=atlas(PET / 'classic.png', 1536, 2288),
                  rows=atlas(PET / 'rows.png', COLUMNS * 1152, row_count * 208),
                  answers=answers, manifest=manifest)
    html = (HERE / 'index.html').read_text('utf-8')
    html = html.replace('{{count}}', str(count))
    for name in ('style.css', 'engine.js', 'app.js'):
        html = html.replace('{{' + name + '}}', (HERE / name).read_text('utf-8'))
    html = html.replace('{{data}}', json.dumps(assets, separators=(',', ':')).replace('<', r'\u003c'))
    out = BUILD / 'Shuffle.html'
    out.write_text(html, encoding='utf-8')
    downloads = PET.parent / 'downloads'
    downloads.mkdir(exist_ok=True)
    with ZipFile(downloads / 'Eightball-Shuffle.zip', 'w') as archive:
        archive.writestr(ZipInfo(out.name), out.read_bytes(), compress_type=ZIP_DEFLATED)
    print(f'{out.name} ready ({len(html.encode("utf-8")):,} bytes).')


if __name__ == '__main__':
    main()
