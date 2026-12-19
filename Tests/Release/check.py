"""Verify the public Notebook bundle before imaging, or verify its installed copy."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys

app = Path(sys.argv[1]).resolve()
source = Path(__file__).resolve().parents[2]
root = app / "Contents"
info = plistlib.loads((root / "Info.plist").read_bytes())
assert info == plistlib.loads((source / "Packaging/Info.plist").read_bytes())
assert info["CFBundleIdentifier"] == "com.shinigamiyo.shini"
assert info["LSMinimumSystemVersion"] == "15.0"
binaries = {"MacOS/Shini", "Helpers/ShiniText", "Helpers/ShiniSpeech",
            "Frameworks/libonnxruntime.dylib", "Frameworks/libsherpa-onnx-c-api.dylib"}
expected = binaries | {"Info.plist", "_CodeSignature/CodeResources"}
resources = {"Shini.icns", "LICENSE", "NOTICES", "llama.cpp-LICENSE",
             "onnxruntime-LICENSE", "sherpa-onnx-LICENSE", "NOTICE", "Shini-LICENSE",
             "THIRD_PARTY.md", "llama-notices/LICENSE-jsonhpp", "Voices/align.py",
             "Voices/Attribution.md", "Voices/FluidAudio-LICENSE",
             "Voices/fastcluster-LICENSE.md", "Voices/vbx-LICENSE.md"}
for dest, folder in [("Web","Sources/Shini/Web"), ("Lucide","Sources/Shini/Lucide"),
                     ("SpeechNotices","Packaging/Speech/Notices")]:
    for path in (source / folder).iterdir():
        assert path.is_file() and not path.name.startswith("."), path
        resources.add(dest + "/" + path.name)
        assert path.read_bytes() == (root / "Resources" / dest / path.name).read_bytes(), path
expected |= {"Resources/" + name for name in resources}
actual = set()
for path in app.rglob("*"):
    assert not path.is_symlink(), path
    if path.is_file():
        name = path.relative_to(root).as_posix()
        actual.add(name)
        data = path.read_bytes()
        assert data, name
        assert not re.search(rb"/Users/(?!runner/work/)|/private/var/folders/|/home/(?!runner/)|-----BEGIN (?:\w+ )?PRIVATE KEY-----|(?:gh[pousr]_|sk-proj-)[a-zA-Z0-9_-]{30,}", data), name
assert actual == expected, actual ^ expected

def read(*command):
    return subprocess.check_output(command, text=True)

for name in sorted(binaries):
    path = root / name
    assert read("lipo", "-archs", path).strip() == "arm64", name
    load = read("otool", "-l", path)
    minimum = re.search(r"\bminos +([\d.]+)", load).group(1)
    assert tuple(map(int, minimum.split("."))) <= (15, 0, 0), (name, minimum)
    for dependency in read("otool", "-L", path).splitlines()[1:]:
        target = dependency.strip().split(" (compatibility")[0]
        assert target.startswith(("/System/Library/", "/usr/lib/")) or (
            target.startswith("@rpath/") and "Frameworks/" + target[7:] in binaries
        ), (name, target)
    print("OK", name, "arm64 macOS", minimum)
subprocess.run(["codesign","--verify","--deep","--strict",app], check=True)
print("OK", info["CFBundleShortVersionString"], "build", info["CFBundleVersion"], len(actual), "files")
