#!/bin/zsh
# Records a video of a FreeCell run going through the free cells and an empty column, a card at a time, as it's dragged
# onto another column.  The app deals the game and drags the run itself (-DemoFreeCellRun), with a dot for the finger.
#
#   scripts/freecell-video.sh [output.mp4] [simulator name or UDID]
#
# Defaults to build/freecell.mp4 on an iPhone 18 Pro.
set -euo pipefail

cd "$(dirname "$0")/.."
OUT=${1:-build/freecell.mp4}
SIM_NAME=${2:-"iPhone 18 Pro"}
BUNDLE_ID=net.dseelig.SuzeSolitaire
DERIVED=build/win-video
SIM=$(xcrun simctl list devices available | grep -F "$SIM_NAME (" | head -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' || echo "$SIM_NAME")

echo "Building..."
xcodebuild -project "Suze Solitaire.xcodeproj" -scheme "Suze Solitaire" -configuration Debug \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$DERIVED" build -quiet
APP="$DERIVED/Build/Products/Debug-iphonesimulator/Suze Solitaire.app"

xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcrun simctl ui "$SIM" appearance light
xcrun simctl uninstall "$SIM" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"

mkdir -p "$(dirname "$OUT")"
raw=$(mktemp -d)/freecell.mov
xcrun simctl io "$SIM" recordVideo --codec h264 --force "$raw" >/dev/null 2>&1 &
recorder=$!
sleep 1
xcrun simctl launch "$SIM" "$BUNDLE_ID" -DemoFreeCellRun YES >/dev/null
sleep 16
kill -INT $recorder
wait $recorder || true
xcrun simctl uninstall "$SIM" "$BUNDLE_ID"
ffmpeg -v error -y -i "$raw" -vf "scale='min(720,iw)':-2" -c:v libx264 -crf 24 -pix_fmt yuv420p -movflags +faststart "$OUT"
rm -rf "$(dirname "$raw")"
echo "$OUT"
