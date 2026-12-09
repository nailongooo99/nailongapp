#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
variant="${1:-full}"
case "$variant" in full) spec=project.yml;; lite) spec=project-lite.yml;; *) exit 2;; esac
: "${APPLE_TEAM_ID:?Set Apple Team ID}"
: "${APPLE_CERTIFICATE_BASE64:?Set base64 PKCS12 certificate}"
: "${APPLE_CERTIFICATE_PASSWORD:?Set certificate password}"
: "${APPLE_APP_PROFILE_BASE64:?Set app provisioning profile}"
: "${NAILONG_BUNDLE_ID:?Set explicit registered bundle identifier}"
: "${NAILONG_APP_GROUP:?Set registered App Group (full) or placeholder (lite)}"
work="$(mktemp -d)"
keychain="$work/signing.keychain-db"
pass="$(openssl rand -hex 24)"
profiles=()
cleanup(){
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  for f in "${profiles[@]}"; do rm -f "$f"; done
  rm -rf "$work"
}
trap cleanup EXIT
printf '%s' "$APPLE_CERTIFICATE_BASE64" | base64 -D > "$work/signing.p12"
security create-keychain -p "$pass" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$pass" "$keychain"
security import "$work/signing.p12" -P "$APPLE_CERTIFICATE_PASSWORD" -A -t cert -f pkcs12 -k "$keychain"
security list-keychains -d user -s "$keychain"
security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$keychain" >/dev/null
install_profile(){
  local tag="$1" encoded="$2" expected="$3"
  printf '%s' "$encoded" | base64 -D > "$work/$tag.mobileprovision"
  security cms -D -i "$work/$tag.mobileprovision" > "$work/$tag.plist"
  local uuid name
  uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/$tag.plist")
  name=$(/usr/libexec/PlistBuddy -c 'Print :Name' "$work/$tag.plist")
  python3 - "$work/$tag.plist" "$APPLE_TEAM_ID" "$expected" "$variant" "$NAILONG_APP_GROUP" <<'PY'
import plistlib,sys,datetime
p=plistlib.load(open(sys.argv[1],"rb"));team,bundle,variant,group=sys.argv[2:]
ent=p["Entitlements"]
assert team in p["TeamIdentifier"],"Profile team mismatch"
assert ent["application-identifier"] == team+"."+bundle, "Explicit bundle identifier mismatch"
assert p["ExpirationDate"]>datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),"Expired profile"
assert p.get("ProvisionedDevices"),"Ad Hoc profile must include registered devices"
assert not ent.get("get-task-allow",False),"Release Testing requires distribution profile"
if variant=="full":
    assert group in ent.get("com.apple.security.application-groups",[]),"Missing App Group entitlement"
PY
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    mkdir -p "$dir"; cp "$work/$tag.mobileprovision" "$dir/$uuid.mobileprovision"
    profiles+=("$dir/$uuid.mobileprovision")
  done
  printf '%s' "$name" > "$work/$tag.name"
}
install_profile app "$APPLE_APP_PROFILE_BASE64" "$NAILONG_BUNDLE_ID"
app_profile="$(cat "$work/app.name")"
widget_profile="";share_profile=""
if [[ "$variant" == full ]]; then
  : "${APPLE_WIDGET_PROFILE_BASE64:?Full build requires widget profile}"
  : "${APPLE_SHARE_PROFILE_BASE64:?Full build requires share profile}"
  install_profile widget "$APPLE_WIDGET_PROFILE_BASE64" "$NAILONG_BUNDLE_ID.widgets"
  install_profile share "$APPLE_SHARE_PROFILE_BASE64" "$NAILONG_BUNDLE_ID.share"
  widget_profile="$(cat "$work/widget.name")";share_profile="$(cat "$work/share.name")"
fi
xcodegen generate --spec "$spec"
archive="$work/nailong.xcarchive"
identity="${APPLE_SIGNING_IDENTITY:-Apple Distribution}"
xcodebuild -project nailong.xcodeproj -scheme nailong -configuration Release \
 -destination 'generic/platform=iOS' -archivePath "$archive" \
 CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_IDENTITY="$identity" \
 NAILONG_BUNDLE_ID="$NAILONG_BUNDLE_ID" NAILONG_APP_GROUP="$NAILONG_APP_GROUP" \
 NAILONG_APP_PROFILE="$app_profile" NAILONG_WIDGET_PROFILE="$widget_profile" NAILONG_SHARE_PROFILE="$share_profile" \
 archive
python3 - "$work/export.plist" "$APPLE_TEAM_ID" "$NAILONG_BUNDLE_ID" "$app_profile" "$widget_profile" "$share_profile" "$identity" <<'PY'
import plistlib,sys
path,team,bundle,app,widget,share,identity=sys.argv[1:]
profiles={bundle:app}
if widget: profiles[bundle+".widgets"]=widget
if share: profiles[bundle+".share"]=share
with open(path,"wb") as out: plistlib.dump({"method":"release-testing","signingStyle":"manual","teamID":team,
    "signingCertificate":identity,"provisioningProfiles":profiles,"destination":"export"},out)
PY
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/export.plist" -exportPath "$work/export"
mkdir -p dist
ipa="$(find "$work/export" -maxdepth 1 -name '*.ipa' -print -quit)"
test -n "$ipa"
output="nailong-v1.0.0-${variant}-signed.ipa"
cp "$ipa" "dist/$output"
unzip -tq "dist/$output"
(cd dist && shasum -a 256 "$output" > "$output.sha256")
echo "Created dist/$output (only for devices registered in the supplied Ad Hoc profiles)."
