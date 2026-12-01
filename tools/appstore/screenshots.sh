#!/bin/bash
# App Store screenshots on the 6.9" iPhone simulator (1320 × 2868), in English and German.
# Builds the app for the simulator (Debug, which contains the screenshot mode), installs it fresh per language
# and starts it with launch arguments for each scene (see Puzzleknecht/Model/Screenshots.swift).
# Usage (from the repository root):
#   tools/appstore/screenshots.sh [en|de|"en de"] [scene-number …]
# Output: build/appstore/<language>/iphone/NN-<name>.png
set -u
BUNDLE=de.wanner-it.puzzleknecht
APP=build/DerivedData/Build/Products/Debug-iphonesimulator/Puzzleknecht.app
languages="${1:-en de}"; only="${*:2}"

# Scenes: number, name, seconds to wait, launch arguments
scenes=(
  "01|result|25|-pkScene result -pkPiece 1"
  "02|turn|25|-pkScene result -pkPiece 2"
  "03|puzzle|8|-pkScene detail"
  "04|list|6|-pkScene list"
)

find_sim() {  # newest available simulator whose name contains $1
  xcrun simctl list devices available | awk -v kind="$1" '
    /^-- iOS/ { ios = 1; next } /^--/ { ios = 0; next }
    ios && index($0, kind) { match($0, /[0-9A-F-]{36}/); last = substr($0, RSTART, RLENGTH) }
    END { print last }'
}

sim=$(find_sim "Pro Max")
[ -n "$sim" ] || { echo "** no iPhone Pro Max simulator – add one in Xcode › Window › Devices and Simulators **"; exit 1; }
echo "▸ $(xcrun simctl list devices | grep "$sim" | sed -E 's/ *\(.*//; s/^ *//')"

echo "▸ building for the simulator"
xcodebuild -project Puzzleknecht.xcodeproj -scheme Puzzleknecht -configuration Debug \
  -destination "platform=iOS Simulator,id=$sim" -derivedDataPath build/DerivedData build 2>&1 \
  | grep -E "error:|BUILD" | tail -5
[ -d "$APP" ] || { echo "** build failed **"; exit 1; }

xcrun simctl shutdown all >/dev/null 2>&1
xcrun simctl boot "$sim"; xcrun simctl bootstatus "$sim" >/dev/null
xcrun simctl ui "$sim" appearance light
xcrun simctl status_bar "$sim" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName "" >/dev/null 2>&1

for lang in $languages; do
  out="build/appstore/$lang/iphone"; mkdir -p "$out"
  locale=$([ "$lang" = de ] && echo de_DE || echo en_US)
  xcrun simctl uninstall "$sim" "$BUNDLE" >/dev/null 2>&1
  xcrun simctl install "$sim" "$APP"
  # the two extra motifs for the list
  docs="$(xcrun simctl get_app_container "$sim" "$BUNDLE" data)/Documents"
  mkdir -p "$docs"; cp tools/sample/screenshot-motifs/*.jpg "$docs/"
  for scene in "${scenes[@]}"; do
    IFS='|' read -r num name wait args <<< "$scene"
    [ -n "$only" ] && [[ " $only " != *" $num "* ]] && continue
    xcrun simctl terminate "$sim" "$BUNDLE" >/dev/null 2>&1
    # shellcheck disable=SC2086
    xcrun simctl launch "$sim" "$BUNDLE" -pkScreenshots YES $args -hintMode exact -onboardingShown YES \
      -AppleLanguages "($lang)" -AppleLocale "$locale" >/dev/null
    sleep "$wait"
    xcrun simctl io "$sim" screenshot "$out/$num-$name.png" >/dev/null 2>&1 && echo "  ✓ $lang $num $name"
  done
done
xcrun simctl terminate "$sim" "$BUNDLE" >/dev/null 2>&1
xcrun simctl status_bar "$sim" clear >/dev/null 2>&1
echo "▸ sizes:"; for f in build/appstore/*/iphone/01-*.png; do
  echo "  $f $(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/ {printf "%s ", $2}')"; done
