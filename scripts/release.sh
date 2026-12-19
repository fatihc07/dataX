#!/usr/bin/env bash
set -euo pipefail

# Usage: ./scripts/release.sh <version> "<release_title>" "<release_notes_markdown>"
# Example: ./scripts/release.sh 1.2.1 "Hata Düzeltmeleri" "- Yeni özellikler..."

if [ $# -lt 3 ]; then
    echo "Kullanım: $0 <version> <title> <notes>"
    exit 1
fi

VERSION="$1"
TITLE="$2"
NOTES="$3"
TAG="v${VERSION}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "🔨 Release build alınıyor ($TAG)..."
./scripts/build_app.sh

ZIP_PATH="/tmp/dataX-${TAG}-macOS-arm64.zip"
rm -f "$ZIP_PATH"
echo "📦 dataX.app arşivleniyor -> $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/dataX.app" "$ZIP_PATH"

echo "📤 Git commit & push..."
git add -A
if ! git diff --cached --quiet; then
    git commit -m "release(${TAG}): ${TITLE}"
fi
git push origin main

echo "🚀 GitHub Release yayınlanıyor: $TAG"
if gh release view "$TAG" >/dev/null 2>&1; then
    gh release edit "$TAG" --title "${TAG} — ${TITLE}" --notes "$NOTES"
    gh release upload "$TAG" "$ZIP_PATH" --clobber
else
    gh release create "$TAG" "$ZIP_PATH" --title "${TAG} — ${TITLE}" --notes "$NOTES"
fi

rm -f "$ZIP_PATH"
echo "✅ ${TAG} GitHub üzerinde yayınlandı!"
