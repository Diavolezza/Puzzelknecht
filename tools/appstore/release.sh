#!/bin/bash
# Archives Puzzleknecht (Release) and uploads it to App Store Connect, signed automatically with the
# team given as first argument (Xcode must be signed in to that developer account: Settings › Accounts).
# The build number is set from the clock (YYMMDD.HHMM), so every upload gets a new, increasing one;
# the version (MARKETING_VERSION) comes from the project.
# Usage (from the repository root):
#   tools/appstore/release.sh                 team H2TPCP2Q8W, archive and upload
#   tools/appstore/release.sh TEAMID          another team
#   tools/appstore/release.sh TEAMID --no-upload   archive and export the .ipa only
set -euo pipefail
TEAM="${1:-H2TPCP2Q8W}"
MODE="${2:-}"
BUILD=$(date +%y%m%d.%H%M)
ARCHIVE=build/release/Puzzleknecht.xcarchive
rm -rf build/release build/last-build; mkdir -p build/release
cat > build/release/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$([ "$MODE" = "--no-upload" ] && echo export || echo upload)</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
echo "▸ archiving (build $BUILD)"
xcodebuild -project Puzzleknecht.xcodeproj -scheme Puzzleknecht -configuration Release \
  -destination generic/platform=iOS -archivePath "$ARCHIVE" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM" CURRENT_PROJECT_VERSION="$BUILD" archive 2>&1 \
  | grep -E "error:|warning: .*(sign|provision)|ARCHIVE" || true
[ -d "$ARCHIVE" ] || { echo "** archive failed **"; exit 1; }
plutil -p "$ARCHIVE/Info.plist" | grep -E "CFBundleShortVersionString|CFBundleVersion|SigningIdentity|Team" || true
echo "▸ exporting$([ "$MODE" = "--no-upload" ] && echo "" || echo " and uploading to App Store Connect")"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath build/release/export \
  -exportOptionsPlist build/release/ExportOptions.plist -allowProvisioningUpdates > build/release/export.log 2>&1 || true
grep -E "error|Error|Upload|uploaded|EXPORT|FAILED" build/release/export.log | tail -15 || true
grep -q "EXPORT SUCCEEDED" build/release/export.log || { echo "** export or upload failed – see build/release/export.log **"; exit 1; }
echo "$BUILD" > build/last-build
echo "▸ build $BUILD – App Store Connect needs 5–30 minutes to process it."
echo "  Then: python3 tools/appstore/appstore.py --build last"
