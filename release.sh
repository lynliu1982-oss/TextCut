#!/bin/bash
set -euo pipefail
umask 077
for key in ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY CERT PROFILE; do
  test -n "${!key}" || { echo "Missing $key"; exit 1; }
done
tmp=$(mktemp -d)
chain="$tmp/build.keychain-db"
trap 'security delete-keychain "$chain" 2>/dev/null || true; rm -rf "$tmp"' EXIT
printf %s "$PROFILE" | base64 -D > "$tmp/profile.mobileprovision"
security cms -D -i "$tmp/profile.mobileprovision" > "$tmp/profile.plist"
readfield() { /usr/libexec/PlistBuddy -c "Print :$1" "$tmp/profile.plist"; }
team=$(readfield TeamIdentifier:0)
uuid=$(readfield UUID)
test "$(readfield Entitlements:application-identifier)" = "$team.com.lennywang1331.textcut" || { echo 'Incorrect profile for TextCut'; exit 1; }
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
cp "$tmp/profile.mobileprovision" "$profiles/$uuid.mobileprovision"
pw=$(openssl rand -hex 24)
security create-keychain -p "$pw" "$chain"
security unlock-keychain -p "$pw" "$chain"
security list-keychains -d user -s "$chain"
printf %s "$CERT" | base64 -D > "$tmp/cert.p12"
security import "$tmp/cert.p12" -k "$chain" -P "$PASS" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$chain" >/dev/null
mkdir -p "$HOME/.appstoreconnect/private_keys"
keyfile="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
if [[ "$ASC_PRIVATE_KEY" == *'PRIVATE KEY'* ]]; then
  printf '%s\n' "$ASC_PRIVATE_KEY" > "$keyfile"
else
  printf %s "$ASC_PRIVATE_KEY" | base64 -D > "$keyfile"
fi
unset PROFILE CERT PASS ASC_PRIVATE_KEY
xcodebuild -project TextCut.xcodeproj -scheme TextCut -configuration Release -destination 'generic/platform=iOS' -archivePath "$tmp/TextCut.xcarchive" DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' PROVISIONING_PROFILE_SPECIFIER="$uuid" CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT" archive
cat > "$tmp/export.plist" <<EOF
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>teamID</key><string>$team</string>
<key>signingStyle</key><string>manual</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>provisioningProfiles</key><dict><key>com.lennywang1331.textcut</key><string>$uuid</string></dict>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$tmp/TextCut.xcarchive" -exportOptionsPlist "$tmp/export.plist" -exportPath "$tmp/out"
xcrun altool --upload-app -f "$tmp/out/TextCut.ipa" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
rm -f "$keyfile"
