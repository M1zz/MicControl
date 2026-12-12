#!/bin/sh
# 배포 전 게이트 — 여기서 실패하면 DeployBar 가 아카이브를 만들지 않는다.
#
# 서명까지 포함한 Release 빌드가 깨지지 않는지 본다.
# 핵심 기능은 docs/core-features.json 의 test 를 DeployBar 가 따로 돌린다.
# 그 테스트는 실제 USB 마이크(직접 모니터가 있는 것, 예: Blue Yeti)가 꽂혀 있어야 통과한다.
set -e
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

echo "🔨 Release 빌드 (MicControl)"
xcodebuild build \
  -project MicControl.xcodeproj \
  -scheme MicControl \
  -configuration Release \
  -destination 'platform=macOS' \
  -quiet

echo ""
echo "✅ 게이트 통과 — 배포 가능"
