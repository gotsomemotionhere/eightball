# Eightball for Mac

[Download the ready-to-use disk image and read the first-launch notes](../INSTALL.md#mac-app) if you only want to run the app.

## Build locally

Requires Apple Silicon and macOS 13 or later. Use a native arm64 Terminal and Apple’s Command Line Tools with Swift 6 to build from source. The standalone app uses system frameworks only.

To build and install in your own Applications folder, run this from a clean checkout.

```sh
bash mac/build.sh --install
```

Open **~/Applications/Eightball.app** when ready. The installer leaves the app closed and stops if Eightball already exists in the user or system Applications folder. It does not require administrator privileges.

To build the ZIP alone, run

```sh
bash mac/build.sh
```

The script runs isolated checks, signs the app ad hoc and verifies a fresh extraction of `mac/build/Eightball-macOS-arm64.zip`. It checks the Metal renderer when a GPU is available. Tests use synthetic SQLite fixtures and never connect to your Codex session.

Unzip the archive, drag **Eightball.app** to Applications and open it. The app floats near the lower right corner of your screen without a Dock icon. The build is locally signed and has no Apple notarization. If [Gatekeeper](https://support.apple.com/en-us/102445) blocks the download, keep your security settings intact and build the reviewed source locally.

## Open and quit with Codex

Move `Eightball.app` to Applications and open it once. On first launch, Eightball registers **Eightball Launcher** automatically as a login item. If macOS requests approval, allow it in **System Settings → General → Login Items**. Building, copying the app and checking its status leave login items alone.

The built-in **Eightball Launcher** starts at login and listens for the Codex desktop app to launch. It also checks once for Codex if it was already open at login. The helper does not poll or access Codex data. It opens only the copy of Eightball containing it. Quitting the last Codex desktop process (⌘Q) closes the orb too. Minimizing or closing just a window keeps it open. The launcher waits for the next Codex start. If you quit the orb, switching windows will not bring it back. Launch Codex again or open Eightball manually.

To keep the orb independent of Codex launches and quits, right-click the orb and uncheck **Open and quit with Codex**. This leaves **Follow Codex** unchanged. Eightball remembers that setup is complete and respects later changes in System Settings. You can also replace `status` with `enable` or `disable` below. Using `disable` before opening the app skips automatic setup.

```sh
"$HOME/Applications/Eightball.app/Contents/MacOS/Eightball" --launch-with-codex status
```

When upgrading a locally signed copy, quit Eightball and keep a backup of the old app. Open the new app in Finder before checking the login item. If macOS still has the old registration, turn **Open and quit with Codex** off and back on in the new app. Keep macOS security settings intact.

## Controls

- Click once for an English prediction. Wait a few seconds to see if the orb changes its mind. Click again to end the prediction.
- Hold the orb and shake it back and forth twice, then let go. Three quick reversals trigger one fresh Route 60 reading. The old lettering sinks as the water swirls. The orb glides back, pauses for a moment, then the answer slowly surfaces. Allow about 2.4 seconds from release to full clarity. Horizontal, vertical and diagonal gestures work in both answer styles. Reduce Motion returns the orb immediately and keeps the pause and text fade.
- Drag to move. Right-click for **Size**, **Speed**, **Pause** or **Quit Eightball**. Choose **Language → English** or **Язык → Русский**. The menu starts in English and remembers the choice immediately. The text on the ball stays in English.
- **Answers → Route 60** shuffles 18 two-part predictions and 12 single answers. **ASK A PRO → I’M A BALL** appears in 1.5% of draws on average. No two consecutive draws are the same. **Classic** uses 12 shorter answers when idle. **Show hints when idle** controls automatic predictions.
- **Preview reactions → Play all** demonstrates the nine reactions without running tasks.
- **Follow Codex** reacts to tasks by default. **Pause** pauses motion. Turn off **Follow Codex** to stop reading status.

## Codex status

**Follow Codex** is on by default. If you turned it off, that choice survives updates. When enabled and a compatible desktop client is running, Eightball opens three local SQLite indexes in read-only mode under `CODEX_HOME` or `~/.codex`. It queries chat and task IDs, source and archive flags, ordering, timestamps, task statuses and event types. The queries omit messages, answers, command lines and paths. The app sends no data over the network.

By default the latest active desktop task takes priority. Use **Pin current chat** during a task to follow that chat across turns. Pinning stores its ID in the app’s preferences until you unpin. Turning off **Follow Codex** stops the reader and keeps the pin for next time.

The index layout is internal to Codex and can change. If the app shows **OFF LINE**, open Codex or turn off **Follow Codex**. When there is no specific recent action, the orb cycles through eight working captions. After 90 seconds of work it uses sixteen long-task captions, starting with **LET ME COOK**. The menu still shows the underlying status.

A faint amber flame rises and fades inside the glass every 5.4 seconds at normal speed. The rhythm continues across edits and tool calls. In **Long task**, the flame stays bright and bubbles rise through the water. Specific actions like searches temporarily take over the glass, even after 90 seconds. Shaking the orb dims the fire to make room for the prediction.

Sustained tool calls and edits alternate the action with working captions. At normal speed a new caption surfaces about every eight seconds during uninterrupted work. The orb changes the lettering on the hidden side of a turn. Reduce Motion uses a fade instead. Enabling it during a spin gently returns the glass to the front along the shorter arc. Each set shuffles separately and keeps its place across tool calls. Some lines travel together, so **TAKE I-60** leads to **NO SUCH ROAD** on the next turn. The reaction preview shows the standard caption for each activity.

A successful task brings up **READ ON**, **ALL DONE**, **IT’S READY** or **TAKE A LOOK**. Three blue waves travel out from the window when the words are readable. Reduce Motion hides the flame and bubbles and replaces the waves with a single gentle glow. An idle **READ ON** never triggers this signal. If a task finishes during a deliberate prediction, the alert waits for the reading to end. Returning to an older task lets all three waves finish. A new task, failure or interruption takes priority. The local indexes do not reliably identify requests for input, so the app never guesses from inactivity.

To remove the app, turn off **Open and quit with Codex**, unpin the chat if needed, quit Eightball and move Eightball.app to the Trash.

## Package the disk image

This optional step is for maintainers. It uses `dmgbuild` 1.6.5 with the two Finder background sizes in `mac/dmg`. From a clean checkout, run `bash mac/build.sh` first. With `dmgbuild` on your PATH, run the following from the repository root.

```sh
(
  set -e
  stage=$(mktemp -d)
  trap 'rm -rf "$stage"' EXIT
  cp mac/dmg/* "$stage/"
  ditto -x -k mac/build/Eightball-macOS-arm64.zip "$stage"
  (cd "$stage" && dmgbuild -s layout.py 'Eightball' Eightball.dmg)
  hdiutil verify "$stage/Eightball.dmg"
  cp "$stage/Eightball.dmg" mac/build/
)
```

The disk image contains the same locally signed app as the ZIP. Packaging does not change its signing or notarization status.
