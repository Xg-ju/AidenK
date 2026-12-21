#!/usr/bin/env bash
# CI: unsigned IPA with the 抖音/人人视频 core linked in, published to a Release.
#   GH_TOKEN=... bash scripts/ci-build-ipa.sh
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null 2>&1 || brew install xcodegen
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "iphoneos SDK $sdk"

python3 scripts/link-core-framework.py
if [[ -d Frameworks/MyDouyinCore.xcframework ]]; then
	echo "core slices: $(/usr/libexec/PlistBuddy -c 'Print AvailableLibraries' Frameworks/MyDouyinCore.xcframework/Info.plist 2>/dev/null | wc -l | tr -d ' ')"
fi

OUT="${RUNNER_TEMP:-$(mktemp -d)}/dist"
STV_RUN_TESTS=0 STV_BUILD_SIMULATOR=0 bash scripts/package.sh "$OUT"

ipa="$(ls "$OUT"/*.ipa | head -1)"
tag="discover-$(date +%Y%m%d-%H%M)"
gh release create "$tag" "$ipa" \
	--title "发现平台版 $tag" \
	--notes "含「发现」导航页：抖音、人人视频（MyDouyin 内核）。未签名 IPA，用 AltStore / Sideloadly 自签安装。" \
	|| gh release upload "$tag" "$ipa" --clobber
echo "released $tag"
