"""Run python3 scripts/version.py 2.5.0 or check tracked manifests with --check."""
import argparse
import json
import plistlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
targets = [root / name / "Info.plist" for name in ("CCFDDLReminder", "CCFDDLWidget")]
package = root / "windows/package.json"
cli = argparse.ArgumentParser(description=__doc__)
action = cli.add_mutually_exclusive_group(required=True)
action.add_argument("version", nargs="?")
action.add_argument("--check", action="store_true")
args = cli.parse_args()
app = plistlib.loads(targets[0].read_bytes())
current = app["CFBundleShortVersionString"]
version = args.version or current
if not re.fullmatch(r"(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)", version):
    cli.error("expected MAJOR.MINOR.PATCH")
build = str(int(app["CFBundleVersion"]) + int(current != version))

def update(path, text):
    if path.read_text() != text:
        if args.check:
            cli.error(f"{path.name} differs from app version {version}, build {build}")
        path.write_text(text)

for plist in targets:
    text = plist.read_text()
    for key, value in (("CFBundleShortVersionString", version), ("CFBundleVersion", build)):
        text, count = re.subn(rf"(<key>{key}</key>\s*<string>)[^<]+", rf"\g<1>{value}", text)
        if count != 1:
            cli.error(f"missing {key} in {plist}")
    update(plist, text)

text = package.read_text()
old = json.loads(text)["version"]
update(package, text.replace(f'"version": "{old}"', f'"version": "{version}"', 1))
if json.loads(package.read_text())["version"] != version:
    cli.error("cannot update Windows version")
lock = package.with_name("package-lock.json")
if lock.exists():
    contents = lock.read_text()
    parsed = json.loads(contents)
    for old_version in (parsed["version"], parsed["packages"][""]["version"]):
        if old_version != version:
            contents = contents.replace(f'"version": "{old_version}"', f'"version": "{version}"', 1)
    update(lock, contents)
    manifest = json.loads(lock.read_text())
    if manifest["version"] != version or manifest["packages"][""]["version"] != version:
        cli.error("cannot update lockfile version")

print(f"CCFDDLReminder {version} ({build})")
