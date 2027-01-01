# Install Eightball

Choose the Mac app if you want to shake the ball or see when Codex finishes. Choose the pet for a small animation inside Codex. You only need one.

## Mac app

**[Download Eightball.dmg](https://github.com/gotsomemotionhere/eightball/releases/download/v1.0.1/Eightball.dmg)** · Apple silicon · macOS 13 or later

1. Open the disk image and drag **Eightball** into **Applications**.
2. Eject the image. Open **Eightball** from **Applications**.
3. Look near the bottom right of your screen. Hold the ball, shake it back and forth twice, then let go. Give it a moment. Sometimes the answer changes.

The app has a local signature and no Apple notarization. If macOS blocks it, check [Apple’s first-launch guide](https://support.apple.com/en-us/102445) or [build from source](mac/BUILD.md#build-locally). Keep Gatekeeper enabled. Stop if macOS reports damage or malware.

By default, **Follow Codex** reads local task metadata and **Open and quit with Codex** registers a login item. Right-click the ball to turn either off or switch the menu between English and Russian. The ball’s answers stay in English.

**Where did it go?** If you quit the ball, open it from Applications or fully quit and relaunch Codex. If automatic launch stops after an update, open the new app once, then switch **Open and quit with Codex** off and back on.

[See the lights](docs/work.mp4?raw=1) · [See a shake](docs/shake.mp4?raw=1) · [Controls and removal](mac/BUILD.md#controls) · [Alternative ZIP](https://github.com/gotsomemotionhere/eightball/releases/download/v1.0.1/Eightball-macOS-arm64.zip)

## Codex pet

**[Download the pet ZIP](https://github.com/gotsomemotionhere/eightball/releases/download/v1.0.1/Eightball-Codex-Pet.zip)** · Mac and Windows

1. Unzip the file. Copy the **eightball** folder containing `pet.json` and `spritesheet.png` into your pets directory. Back up an existing copy first.
2. In Codex, open **Settings → Pets**, refresh, and select **Eightball**.
3. Type `/pet` if the ball is hidden.

| System | Final folder |
| --- | --- |
| Mac | `~/.codex/pets/eightball/` |
| Windows | `%USERPROFILE%\.codex\pets\eightball\` |
| Custom Codex home | `$CODEX_HOME/pets/eightball/` |

The pet loops [BAD IDEA → I’M IN](docs/pet.mp4?raw=1) while idle. Codex controls playback. To change the fortune, unzip [Shuffle](https://github.com/gotsomemotionhere/eightball/releases/download/v1.0.1/Eightball-Shuffle.zip), open **Shuffle.html** offline and save a new desktop ZIP. If you used the [Node installer](pet/README.md), use it again to reshuffle. If your web client offers **Upload pet**, choose the [web PNG](https://github.com/gotsomemotionhere/eightball/releases/download/v1.0.1/Eightball-Web.png).

## Install from source

For a local install by you or your coding agent, start with a clean checkout of the [1.0.1 source](https://github.com/gotsomemotionhere/eightball/tree/v1.0.1). Run just the command for your edition from the repository root.

| Edition | Command | Requires |
| --- | --- | --- |
| [Mac](mac/BUILD.md) | `bash mac/build.sh --install` | Apple silicon, Swift 6 |
| [Pet](pet/README.md) | `node pet/install.cjs --ensure` | Node.js 20+ |

The Mac installer leaves the app closed in `~/Applications`. The pet installer keeps an existing managed copy. Select the pet in Codex after installation.

## Verify the downloads

Compare your file’s SHA-256 with [SHA256SUMS](SHA256SUMS) for this version. On Mac, use `shasum -a 256 Eightball.dmg`. On Windows, use `Get-FileHash .\Eightball-Codex-Pet.zip` in PowerShell.

To check the entire release, put all five downloads in the `downloads` folder of this checkout and run `sh verify.sh`. This checks integrity against this checkout. It cannot establish the identity of the developer.
