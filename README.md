# Cat Cursor · Local character packs

An unofficial macOS fork of [Cat Cursor by brocketdesign](https://github.com/brocketdesign/cat-cursor). Move the pointer to guide a 3D character, then double-click to play a solo or a conversation. Choose a character, a partner and a voice in the settings window.

**Source only.** This fork adds Swift and Metal code for local packs. It ships no extra character models, recordings, game data or downloadable builds. The original animal presets, effects and project history come from upstream. This fork does not grant a new license for upstream work.

## Build on macOS

Use macOS 14 or newer, a Metal-capable Mac and Xcode Command Line Tools. Build from the repository root.

```sh
./build.sh --emu
open "build-emu/Emu Cursor.app"
```

Building needs no character pack. The first launch asks you to select a compatible local folder if none is configured. The folder stays where you put it. Keep it available while the app runs. Use only content you have permission to use.

To validate a pack without starting the cursor or changing your saved selection, set the path for one command.

```sh
bin="build-emu/Emu Cursor.app/Contents/MacOS/EmuCursor"
CATCURSOR_PACK="/absolute/path/to/your-pack" "$bin" --check-pack
```

Use `"$bin" --choose-pack` after quitting the app to select another pack. The [pack format and checks](docs/character-packs.md) describe the required files and the test commands. A normal folder of arbitrary models or recordings needs conversion to this format.

To try the original animal presets without a pack, run `./build.sh --no-install` and open `build/Cat Cursor.app`. The Windows code remains the upstream animal version. See the [original documentation](https://github.com/brocketdesign/cat-cursor/blob/320436985a25f86e9e4518ab54f4dce4d7f83117/README.md) for the upstream controls, settings and credits.

## Code map

| File | Responsibility |
|---|---|
| `Sources/CharacterPack.swift` | Choose and validate an external pack |
| `Sources/CharacterPicker.swift` | Search the roster and switch characters |
| `Sources/EmuMotion.swift` | Validate the rig, sample animation tracks and solve poses |
| `Sources/EmuRenderer.swift` | Skin the mesh and render the face and outline in Metal |
| `Sources/SekaiVoice.swift` | Index local recordings, mouth shapes and speech timing |
| `Sources/Model.swift` | Store styles and per-character voice preferences |

Based on [brocketdesign/cat-cursor](https://github.com/brocketdesign/cat-cursor). The original project credits the [Cat cursor concept by bitan paul](https://x.com/bitan_builds/status/2136065279038029899).
