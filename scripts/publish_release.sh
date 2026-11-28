#!/bin/bash
# Run after committing the version, changelog, and tested source to main.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -n "$(git status --porcelain)" ]; then
    echo "请先提交源代码、版本号和 CHANGELOG，再发布。" >&2
    exit 1
fi
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' CCFDDLReminder/Info.plist)
REPO=$(/usr/libexec/PlistBuddy -c 'Print GitHubRepository' CCFDDLReminder/Info.plist)
TAG="v${VERSION}"
gh auth status
swiftc Shared/SharedModels.swift Shared/CCFDDLParser.swift tests/main.swift -o /tmp/ccfddl-tests
/tmp/ccfddl-tests
if command -v node >/dev/null 2>&1; then
    node windows/tests/test.js
fi
bash scripts/make_app.sh
python3 scripts/package_release.py
# Explicitly push only the version being released.
git push origin HEAD:main
if ! git rev-parse "$TAG" >/dev/null 2>&1; then git tag -a "$TAG" -m "CCFDDLReminder ${VERSION}"; fi
git push origin "$TAG"
gh release create "$TAG" \
    "releases/CCFDDLReminder-${VERSION}-macOS-AppleSilicon.zip" \
    "releases/CCFDDLReminder-${VERSION}-macOS-AppleSilicon.zip.sha256" \
    --repo "$REPO" --verify-tag --title "CCFDDLReminder ${VERSION}" --generate-notes
