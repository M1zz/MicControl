#!/bin/sh
# 배포 전 게이트 — 여기서 실패하면 DeployBar 가 아카이브를 만들지 않는다.
#
# MicDial 의 핵심 기능은 모두 실제 USB 마이크(하드웨어)가 있어야 확인된다.
# 그래서 테스트 대신 서명까지 포함한 Release 빌드가 깨지지 않는지만 본다.
# 기능 확인은 docs/core-features.json 의 단계를 사람이 DeployBar 카드에서 체크한다.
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
