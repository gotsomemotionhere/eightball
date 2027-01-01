# Eightball for Codex

[Install without a terminal](../INSTALL.md#codex-pet) or use the optional installer below. Choose one installation method. The pet folder contains only a manifest and a transparent sprite sheet.

## Install or shuffle from a checkout

With Node.js 20 or newer, run this from the repository root. No external packages are needed.

```sh
node pet/install.cjs --ensure
```

The first run draws a random fortune. Repeating this command checks the saved file hashes and keeps your existing fortune. Open **Settings → Pets → Refresh → Eightball**, then enter `/pet` if hidden. The chosen sequence repeats while idle. The other animations keep their normal status messages. The installer exits after writing the files.

- `node pet/install.cjs` shuffles the installed pet. A reshuffle avoids the current fortune.
- `node pet/install.cjs --classic` restores the original WHAT IF animation.
- `node pet/install.cjs --legacy` creates a nine-row sheet for clients without look directions. Keep using that flag on each reshuffle for those clients.

The installer uses `$CODEX_HOME` or `~/.codex`. It writes `pets/eightball/` and a small `.eightball-install.json` receipt. It refuses to replace unmanaged or edited files. If you already copied a ZIP by hand, move that folder aside before using the installer. To uninstall, choose another pet, then remove the `eightball` folder and the matching receipt if present.

## How the two formats work

The [desktop format](https://github.com/openai/skills/blob/main/skills/.curated/hatch-pet/references/codex-pet-contract.md) uses eight 192 × 208 cells per row. The extended sheet adds two rows with 16 gaze directions. The [web upload](https://learn.chatgpt.com/docs/pets) uses the first nine rows with an empty neutral slot. Client playback controls the frame rate and which reaction plays.

`classic.png` supplies the standard poses. The Mac renderer creates one strip in `rows.png` for each of 18 two-part fortunes and 12 short answers. Each strip replaces only the first six idle frames. Frames 5 and 0 match across the loop boundary. The offline shuffle page cycles through the 29 regular fortunes. A rare **ASK A PRO → I’M A BALL** can appear between them with an overall probability of 1.5%. The Node installer uses the same rare odds and avoids consecutive repeats. All processing happens locally.

The running animation makes a full turn. A soft amber glow comes into view behind the glass and fades as the orb turns away. Codex repeats the same six frames for jobs of any duration. Only the Mac app can brighten the flame for long tasks. The pet’s review animation sends two blue ripples through the glass. Codex controls playback and can repeat a reaction. The Mac app can detect individual completions and plays its three waves once.

## Build and test

The pre-rendered assets are checked in. Only regenerating them requires an Apple Silicon Mac, Metal and Swift 6. Run `bash pet/render.sh` after changing [Wishes.swift](../mac/Wishes.swift) or the shader.

Run from the repository root. Python 3 and Node.js 20+ are sufficient to package the files. The export test also needs Pillow.

```sh
node pet/package.cjs
python3 pet/shuffle/pack.py
node --test pet/install.test.cjs
python3 pet/shuffle/check.py
```

The browser page is written to `pet/build/Shuffle.html`. The shuffler ZIP, desktop ZIP and web PNG go in `downloads/`. The standard desktop ZIP opens with BAD IDEA → I’M IN.
