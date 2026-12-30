#!/usr/bin/env python3
"""Check the built bundle and rejection paths, optionally using a local pack."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

app = Path(__file__).resolve().parents[1] / "build-emu/Emu Cursor.app"
exe = app / "Contents/MacOS/EmuCursor"
resources = app / "Contents/Resources"
effects = {"fall", "purr", "roll", "tap", "tap2"}
effects.update("voice-" + s for s in ("bear", "bunny", "cat", "dog", "fox", "picture"))
allowed = {"Sounds/" + s + ".wav" for s in effects} | {"Cat.icns"}
files = {p.relative_to(resources).as_posix() for p in resources.rglob("*") if p.is_file()}
translations = {"Languages/" + p.name for p in resources.glob("Languages/*.json")}
if files != allowed | translations or "Languages/en.json" not in translations:
    raise SystemExit(f"Unexpected app resources: {files ^ (allowed | translations)}")


def write(path, data):
    path.write_text(json.dumps(data), encoding="utf-8")


def check(folder, expected, text):
    result = subprocess.run([exe, "--check-pack"], text=True, capture_output=True,
                            env=dict(os.environ, CATCURSOR_PACK=str(folder), CATCURSOR_DIR=str(folder.parent)))
    log = result.stdout + result.stderr
    if result.returncode != expected or text not in log:
        raise SystemExit(f"Expected {expected} and {text!r}, got {result.returncode} and {log!r}")
    print("PASS", text)


with tempfile.TemporaryDirectory() as tmp:
    pack = Path(tmp) / "test pack"
    pack.mkdir()
    check(pack, 2, "Missing")
    write(pack / "pack.json", {})
    check(pack, 2, "keyNotFound")
    role = dict(id=1, english="Test", chinese="Test", japanese="Test",
                color="112233", groups={"en": "Group"}, unitSearchNames=[])
    meta = dict(format=1, featured=1, cheer={"en": "Hi"}, characters=[role, role])
    write(pack / "pack.json", meta)
    check(pack, 2, "duplicate character IDs")
    meta["characters"] = [role]
    write(pack / "pack.json", meta)
    (pack / "Models/1").mkdir(parents=True)
    voices = pack / "Voices"
    voices.mkdir()
    index = voices / "voices.json"
    write(index, [])
    check(pack, 2, "at least one solo")
    line = dict(number=1, partner=0, key="test", frames=4410, lead=4410, reply=0, mouth=[5, 2, 5])
    write(index, [line, line])
    check(pack, 2, "Duplicate voice keys")
    for bad in (dict(key="../invalid"), dict(key="random"), dict(partner=2), dict(frames=-1),
                dict(mouth=[20, 0, 1]), dict(mouth=[]), dict(reply=1)):
        write(index, [{**line, **bad}])
        check(pack, 2, "Invalid character, key or timing")

    if len(sys.argv) == 2:
        source = Path(sys.argv[1]).expanduser().resolve(strict=True)
        check(source, 0, "Pack OK")
        # Build a one-character subset using copies. Never write into the source pack.
        meta = json.loads((source / "pack.json").read_text())
        number = meta["featured"]
        role = next(c for c in meta["characters"] if c["id"] == number)
        role.pop("preferredPartner", None)
        meta["characters"] = [role]
        write(pack / "pack.json", meta)
        model = Path("Models") / str(number)
        shutil.copytree(source / model, pack / model, dirs_exist_ok=True)
        lines = json.loads((source / "Voices/voices.json").read_text())
        line = next(v for v in lines if v["number"] == number and v["partner"] == 0)
        write(index, [line])
        name = f"voice-sekai-{number}-0-{line['key']}.wav"
        wav = voices / name
        shutil.copyfile(source / "Voices" / name, wav)
        check(pack, 0, "characters=1, solos=1, duets=0")
        wav.write_bytes(b"invalid audio")
        check(pack, 2, "Cannot read")
        shutil.copyfile(source / "Voices" / name, wav)
        mesh = pack / model / "mesh.bin"
        data = mesh.read_bytes()
        mesh.write_bytes(data[:48] + b"\xff" * 4 + data[52:])
        check(pack, 2, "Invalid joint index")
        mesh.write_bytes(data[:-1])
        check(pack, 2, "Truncated mesh")
