# Local character packs

The macOS pack build reads one directory per launch. Keep it outside the checkout. No pack is fetched, copied into the app or uploaded. A pack is data for the renderer's specific humanoid rig and face atlases. It contains no scripts.

## Select and check a pack

1. Build with `./build.sh --emu`.
2. Quit any previous instance. Open `build-emu/Emu Cursor.app` and choose a folder. A previously chosen folder is remembered. When there is no saved selection, the app looks for `~/Library/Application Support/Emu Cursor/Packs/active.cursorpack` before opening the picker.
3. To change the selection later, run `"build-emu/Emu Cursor.app/Contents/MacOS/EmuCursor" --choose-pack`. To override it for one launch, set `CATCURSOR_PACK` to an absolute directory path.
4. Use the check below to inspect the structure and audio files without playing anything. Invalid packs produce a diagnostic and exit status 2. A missing file or bad index must be repaired in the pack.

```sh
bin="build-emu/Emu Cursor.app/Contents/MacOS/EmuCursor"
CATCURSOR_PACK="/absolute/path/to/your-pack" "$bin" --check-pack
```

The app references files in place and caches the current and previous models. Quit before changing the files. Keep IDs and the featured slot stable across revisions to retain saved styles and voice choices.

## Directory format v1

```text
your-pack/
  pack.json
  Models/
    1/
      rig.json
      mesh.bin
      body.png
      eye.png
      eye_mask.png
      mouth.png
      portrait.png
      thumb.png
  Voices/
    voices.json
    voice-sekai-1-0-hello.wav
```

The layout above illustrates a pack with one character. All files must be local, regular files. Do not symlink directories into the pack.

### Manifest

```json
{
  "format": 1,
  "featured": 1,
  "cheer": { "en": "Hello!" },
  "characters": [
    {
      "id": 1,
      "english": "Pip",
      "chinese": "皮皮",
      "japanese": "ピピ",
      "color": "4389D0",
      "groups": { "en": "Friends" },
      "unitSearchNames": ["Friends"]
    }
  ]
}
```

Use 1 to 256 characters, with unique integer IDs from 1 to 999999. The featured ID must be in the list. The roster order controls the picker. Use six hexadecimal digits for colors. Optional character fields include `preferredPartner` (an existing outgoing duet), `portraitSide` and `portraitTop` (crop in the 240 × 220 canvas), and `fur`, `fur2` and `accent` for style colors. The manifest can supply localized `reactions` and `shortcut` strings. Include the `{keys}` placeholder in shortcut text.

### Models

Each character has a directory named after its ID. The app expects a prepared rig and indexed mesh. It does not parse FBX or GLB directly.

- `rig.json` contains `number`, `vertices`, three triangle index counts in `counts`, parent-first `joints` with `name`, `parent` and a three-number `pivot`, a list of `hair` indices and a `tracks` map. Root parent is -1. The first 46 joints follow the hierarchy checked by [EmuRig](../Sources/EmuMotion.swift). Additional chains follow their parents.
- Each of `idle`, `walk`, `run`, `pose`, `surprise` and `joy` has at least two samples. Each sample has floating-point fields `sway`, `height`, `leftY`, `leftZ`, `rightY`, `rightZ`, `nod`, `turn`, `leftArm` and `rightArm`.
- `mesh.bin` starts with 64 bytes per vertex in little-endian order. Store four Float32 values for position XYZ and U, four for normal XYZ and V, four for skin weights and four UInt32 joint indices. Append three consecutive UInt16 index arrays for body, eyes and mouth. All four joint indices must be valid even when a weight is zero.
- The eyes and matching mask use a 4 × 8 atlas. The mouth uses 4 × 4. UVs address the first tile. `portrait.png` and `thumb.png` are picker and gallery images. Image dimensions must be between 1 and 4096 pixels on each axis.

### Voices

`Voices/voices.json` holds an array. This example describes a 100 ms solo.

```json
[
  {
    "number": 1, "partner": 0, "key": "hello",
    "frames": 4410, "lead": 4410, "reply": 0,
    "mouth": [5, 3, 5],
    "titles": { "en": "Greeting" }
  }
]
```

Each character needs a solo. A featured character defaults to its first solo. Other characters shuffle by default. Keys are 1–48 ASCII letters, digits or underscores. The key `random` is reserved. The combination of number, partner and key must be unique. Optional `titles` and `captions` are language-to-text maps.

Audio is mono at 44.1 kHz. The filename stem is `voice-sekai-<number>-<partner>-<key>`.

- Solo WAVs use partner 0, `lead == frames` and `reply == 0`.
- Duet M4As contain the full exchange in one file. Use a different roster ID for the partner. The first speaker ends at `lead` and the partner starts at `reply == lead + 4410`, before the final frame.
- `mouth` contains one tile from 0 to 15 per 1,470 sample frames, rounded up. A solo may instead use an empty `mouth` and a `motion` object with a jump `start` in seconds, an `offsetFrames` time shift for mouth cues, increasing `until` boundaries in seconds and one more `tiles` entry than boundaries.

## Tests

```sh
python3 Languages/check.py
python3 Tests/pack_smoke.py
python3 Tests/pack_smoke.py "/absolute/path/to/your-pack"
```

The smoke test checks the bundle contents and malformed inputs. With a local pack it also checks audio, a one-character subset and corrupted copies in a temporary folder. The original pack stays untouched. The additional `--emutest`, `--casttest` and pack-build `--logictest` suites target a specific private reference cast. They are separate from the general `--check-pack` command.

Keep packs, rendered previews, test output and compiled apps out of Git and CI artifacts.
