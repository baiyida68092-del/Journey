"""Cross-platform release and resource checks. Run from the repository root."""
import hashlib
import json
import os
import re
import subprocess
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


project = Path("Journey.xcodeproj/project.xcproj").read_text()
version = re.search(r'"MARKETING_VERSION": "(\d+\.\d+\.\d+)"', project)
check(version, "Missing semantic version")
tag = "v" + version[1]
check("## " + version[1] + " " in Path("CHANGELOG.md").read_text(), "Missing changelog entry")
if os.getenv("GITHUB_REF_TYPE") == "tag":
    check(os.getenv("GITHUB_REF_NAME") == tag, "Tag and app version differ")

tracked = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
for name in filter(None, tracked):
    path = Path(name)
    check(not path.is_symlink(), f"Unexpected symlink: {path}")
    check(path.stat().st_size < 100 * 1024**2, f"Oversize file: {path}")
    check(not re.search(r"(^|/)(xcuserdata|\.DS_Store|\.env|DerivedData|dist)(/|$)|\.(p8|pem|p12|key|xcuserstate|mobileprovision)$", name), f"Local file: {path}")

app = Path("MyApp")
check(Path("LICENSE").read_bytes() == (app / "Journey-LICENSE.txt").read_bytes(), "License mismatch")
for file in ("RadixColors-LICENSE.txt", "DepthAnythingV2-LICENSE.txt", "GeoNames-LICENSE.txt", "ThirdPartyNotices.txt"):
    check((app / file).stat().st_size > 0, f"Empty notice: {file}")

media = app / "ExampleMedia"
photos = set()
for trip in json.loads((media / "JourneyExamples.json").read_text()):
    frames = [p for day in trip["days"] for p in day["photos"]]
    check(trip["cover"] in {p["id"] for p in frames}, f"Missing cover in {trip['id']}")
    for frame in frames:
        key = frame["id"]
        if frame.get("source", "").startswith("https://www.pexels.com/"):
            check(frame["source"] == f"https://www.pexels.com/photo/{key}/", f"Incorrect photo link: {key}")
            photos.add(media / f"journey-{key}.webp")
check(photos and photos == set(media.glob("*.webp")), "Example photos and credits differ")
for file in photos:
    check(file.read_bytes()[8:12] == b"WEBP", f"Invalid photo: {file}")

model = app / "DepthAnythingV2SmallF16P6.mlpackage"
manifest = json.loads((model / "Manifest.json").read_text())
for item in manifest["itemInfoEntries"].values():
    check((model / "Data" / item["path"]).stat().st_size > 0, "Incomplete Core ML package")
for name in ("Tools/Metal/sha256.txt", "Tools/model.sha256"):
    expected = set()
    for line in Path(name).read_text().splitlines():
        checksum, filename = line.split("  ", 1)
        file = Path(filename)
        check(digest(file) == checksum, f"Checksum mismatch: {file}")
        expected.add(file)
    if "Metal" in name:
        check(expected == set(app.glob("*.metal")) | {Path("Tools/Metal/default.metallib")}, "Metal file list changed")
    else:
        check(expected == {p for p in model.rglob("*") if p.is_file()}, "Model file list changed")
print(f"Journey {tag}: metadata, notices, {len(photos)} photos, model and Metal resources verified.")
