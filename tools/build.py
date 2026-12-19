#!/usr/bin/env python3
import argparse
from hashlib import sha256
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PORTS = ROOT / "adapter" / "Ports"
APP = PORTS / "BalatroDual"
def members():
    files = {}
    for p in sorted(PORTS.rglob("*")):
        if p.is_symlink():
            raise ValueError(f"Unexpected symlink {p}")
        if not p.is_file():
            continue
        name = p.relative_to(PORTS).as_posix()
        if name.endswith("CHECKSUMS.sha256"):
            continue
        if name != "Balatro.sh" and not name.startswith("BalatroDual/"):
            raise ValueError(f"Unexpected member {name}")
        parts = name.lower().split("/")
        if any(x in parts for x in ("cache", "saves", "logs")) or name.lower().endswith((".exe", ".love", ".jkr", ".zip")):
            raise ValueError(f"Game files or local data are not allowed: {name}")
        if "gamedata" in parts and name != "BalatroDual/gamedata/PUT_Balatro.exe_HERE.txt":
            raise ValueError(f"Unexpected data {name}")
        files["roms/ports/"+name] = p.read_bytes()
    for path, data in files.items():
        if "/payload/" in path:
            assert path.rsplit("/",1)[1] == sha256(data).hexdigest()+".bin", path
    font = APP/"installer/banana_extra/Galmuri9.ttf"
    assert sha256(font.read_bytes()).hexdigest() == "e84e821b18be15b9e3a907ceb83cfba25fabf51c80b7edf0d2921cf8f8e1a11d"
    assert b"SIL OPEN FONT LICENSE" in (APP/"licenses/Galmuri-OFL.txt").read_bytes()
    recipe = (APP/"installer"/"recipe.lua").read_text()
    assert len([p for p in files if "/payload/" in p]) == len(set(re.findall(r'"payload/[a-f0-9]{64}\.bin"', recipe)))
    assert "localization/ko.lua" in recipe and "resources/fonts/NotoSansKR-Bold.ttf" in recipe
    files["roms/ports/BalatroDual/README.md"] = (ROOT/"README.md").read_bytes()
    digest = "".join(f"{sha256(data).hexdigest()}  {path.removeprefix('roms/ports/')}\n" for path,data in sorted(files.items()))
    files["roms/ports/BalatroDual/CHECKSUMS.sha256"] = digest.encode()
    return files

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", nargs="?", default="Balatro-for-BananaOS-test3.zip")
    args = parser.parse_args()
    with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED) as z:
        for path, data in sorted(members().items()):
            info = zipfile.ZipInfo(path)
            info.create_system = 3
            info.external_attr = (0o100755 if path.endswith((".sh","love.aarch64")) else 0o100644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info,data)
