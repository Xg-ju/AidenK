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
asset="$(basename "$ipa")"
ver="$(awk -F'"' '/MARKETING_VERSION/{print $2; exit}' project.yml)"
build="$(awk -F'"' '/CURRENT_PROJECT_VERSION/{print $2; exit}' project.yml)"
# 标签按「版本 + build」固定，不再用时间戳：同一次构建重复 dispatch 只会覆盖同一个 Release，
# 不会像以前那样一条包挂出好几个 Release（b38、b48 都出现过重复）。
tag="aidenk-${ver}b${build}"
title="AidenK ${ver} (build ${build})"

if gh release view "$tag" >/dev/null 2>&1; then
	echo "release $tag exists, replacing asset"
	gh release upload "$tag" "$ipa" --clobber
else
	gh release create "$tag" "$ipa" \
		--title "$title" \
		--notes "iDuanJu / AidenK ${ver} build ${build}。含「发现」导航页：抖音、人人视频（MyDouyin 内核）。未签名 IPA，用 AltStore / Sideloadly 自签安装。"
fi

# 旧的时间戳标签里如果有同名资产，删掉重复的，只留这次发布的。
for stale in $(gh release list --limit 60 --json tagName,assets \
	--jq ".[] | select(.assets[].name == \"$asset\") | .tagName" 2>/dev/null || true); do
	[[ "$stale" == "$tag" ]] && continue
	echo "pruning duplicate release $stale ($asset)"
	gh release delete "$stale" --yes --cleanup-tag || true
done

echo "released $tag"
