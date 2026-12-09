#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
variant="${1:-full}"
case "$variant" in
  full) spec=project.yml ;;
  lite) spec=project-lite.yml ;;
  *) echo "Usage: $0 full|lite"; exit 2 ;;
esac
command -v xcodegen >/dev/null || { echo "Install XcodeGen first."; exit 1; }
xcodegen generate --spec "$spec"
mkdir -p "build/$variant" dist
# Build for physical iOS devices. A signing tool must sign app AND extensions afterward.
xcodebuild -project nailong.xcodeproj -scheme nailong -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$PWD/build/$variant/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build
app="$PWD/build/$variant/DerivedData/Build/Products/Release-iphoneos/nailong.app"
test -f "$app/nailong"
test -f "$app/Info.plist"
if [ "$variant" = full ]; then
  test -f "$app/PlugIns/nailongWidgets.appex/Info.plist"
  test -f "$app/PlugIns/nailongWidgets.appex/nailongWidgets"
  test -f "$app/PlugIns/nailongShare.appex/Info.plist"
  test -f "$app/PlugIns/nailongShare.appex/nailongShare"
else
  test ! -d "$app/PlugIns/nailongWidgets.appex"
  test ! -d "$app/PlugIns/nailongShare.appex"
fi
file "$app/nailong"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")
minimum=$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$app/Info.plist")
test "$minimum" = "16.0"
test "$version" = "1.0.0"
staging="$PWD/build/$variant/package"
rm -rf "$staging"
mkdir -p "$staging/Payload"
ditto "$app" "$staging/Payload/nailong.app"
output="$PWD/dist/nailong-v${version}-${variant}-unsigned.ipa"
rm -f "$output"
(cd "$staging" && /usr/bin/zip -qry "$output" Payload)
unzip -tq "$output"
shasum -a 256 "$output" > "$output.sha256.tmp"
# Portable digest file (filename only, not the runner's absolute path).
(cd dist && shasum -a 256 "$(basename "$output")" > "$(basename "$output").sha256")
rm -f "$output.sha256.tmp"
echo "Created $output"
