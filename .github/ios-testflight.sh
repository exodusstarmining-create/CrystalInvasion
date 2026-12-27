#!/bin/bash
# Builds the iPhone app for the App Store, signs it through the Apple account's App Store Connect API key (kept in
# GitHub's secrets, never in the repository) and sends it to TestFlight.
# With DRY_RUN=1 it only builds that version and checks it, and sends nothing (every test run does this).
# Needs four repository secrets: APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY (the whole text of the .p8 file).
set -e
if [ "$DRY_RUN" = 1 ]; then APPLE_TEAM_ID=""; else
for v in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY; do
  if [ -z "${!v}" ]; then echo "::error title=testflight::the $v secret is missing"; exit 1; fi
done
fi
mkdir -p ios-results build
KEY="$RUNNER_TEMP/AuthKey_$ASC_KEY_ID.p8"
printf '%s\n' "$ASC_KEY" > "$KEY"
# The results go on a public branch: blank the account's IDs, any sign-in token and e-mail address in every log first.
# If that can't be done, the logs are thrown away.
clean() {
  rm -f "$KEY"
  python3 - ios-results <<'PY' || rm -rf ios-results
import os, re, sys
hide = [v for v in (os.environ.get(k, "").strip() for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY")) if v]
for folder, _, names in os.walk(sys.argv[1]):
    for name in names:
        path = os.path.join(folder, name)
        text = open(path, encoding="utf-8", errors="replace").read()
        for v in hide: text = re.sub(re.escape(v), "***", text, flags=re.I)
        text = re.sub(r"eyJ[\w-]+\.[\w-]+\.[\w-]+", "***", text)
        text = re.sub(r"-----BEGIN[\s\S]*?-----END[^-]*-----", "***", text)
        text = re.sub(r"[\w.+-]+@[\w-]+\.[\w.]+", "***", text)
        open(path, "w", encoding="utf-8").write(text)
PY
}
trap clean EXIT
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# the game as players get it: no test script
mkdir -p ios/CrystalInvasion/Game
cp -R app/src/main/assets/. ios/CrystalInvasion/Game/
rm -f ios/CrystalInvasion/Game/citest.js
[ -d ios/CrystalInvasion.xcodeproj ] || (cd ios && xcodegen generate)

BUILD=$((GITHUB_RUN_NUMBER * 10 + ${GITHUB_RUN_ATTEMPT:-1}))   # every upload needs a new, higher build number
VERSION=$(grep -oE 'MARKETING_VERSION: "[0-9.]+"' ios/project.yml | grep -oE '[0-9][0-9.]*')
echo "::notice title=testflight::Crystal Invasion $VERSION, build $BUILD"

# The archive is built unsigned: signing it for development would need a test iPhone registered with Apple and a new
# development certificate on every one of GitHub's Macs. The export below signs it for the App Store instead, with
# Apple's cloud-managed distribution certificate and an App Store profile, neither of which needs a device.
if ! xcodebuild -project ios/CrystalInvasion.xcodeproj -scheme CrystalInvasion -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/CrystalInvasion.xcarchive \
     DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD" \
     CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" archive > ios-results/archive.log 2>&1; then
  grep -E "error:" ios-results/archive.log | sort -u | head -20 | while IFS= read -r l; do echo "::error title=archive::$(echo "$l" | cut -c1-400)"; done
  tail -30 ios-results/archive.log
  exit 1
fi

# An unsigned archive carries no permissions, and the export would leave out Game Center and the age range. So the app is
# first given them with a plain local signature; the export reads them from it and signs properly with Apple's certificate.
APPDIR=build/CrystalInvasion.xcarchive/Products/Applications/CrystalInvasion.app
[ -f "$APPDIR/Game/citest.js" ] && { echo "::error title=archive::the test script is in the app"; exit 1; }
find "$APPDIR" -name '*.framework' -prune -exec codesign --force --sign - {} \;
codesign --force --sign - --entitlements ios/CrystalInvasion/CrystalInvasion.entitlements "$APPDIR"
codesign -d --entitlements - --xml "$APPDIR" 2> /dev/null | grep -q game-center || { echo "::error title=archive::the Game Center permission is missing"; exit 1; }

codesign -d --entitlements - --xml "$APPDIR" 2> /dev/null > ios-results/entitlements.xml
/usr/libexec/PlistBuddy -c Print "$APPDIR/Info.plist" | grep -E "CFBundle(Identifier|ShortVersionString|Version) |GADApp|CIBanner|MinimumOS" | tee ios-results/app-info.txt
otool -L "$APPDIR/CrystalInvasion" | grep -i "agerange" >> ios-results/app-info.txt
find "$APPDIR" -name '*.xcprivacy' >> ios-results/app-info.txt; du -sh "$APPDIR" >> ios-results/app-info.txt
grep -q "GADApplicationIdentifier = ca-app-pub-6714606471095169~5005687030" ios-results/app-info.txt && grep -q "CIBannerID = ca-app-pub-6714606471095169/5336501700" ios-results/app-info.txt || { echo "::error title=archive::the iPhone app's own ad IDs are not in the app"; exit 1; }
if [ "$DRY_RUN" = 1 ]; then
  echo "::notice title=testflight::dry run: the App Store version builds and carries its permissions; nothing was sent"
  exit 0
fi

cat > build/export.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>upload</string>
	<key>teamID</key>
	<string>$APPLE_TEAM_ID</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
PLIST

if ! xcodebuild -exportArchive -archivePath build/CrystalInvasion.xcarchive -exportOptionsPlist build/export.plist \
     -exportPath build/export "${AUTH[@]}" > ios-results/upload.log 2>&1; then
  grep -iE "error" ios-results/upload.log | sort -u | head -20 | while IFS= read -r l; do echo "::error title=upload::$(echo "$l" | cut -c1-400)"; done
  tail -40 ios-results/upload.log
  # Xcode writes the real reason into its distribution logs: keep them with the results
  for d in $(grep -oE "/[^ ]+\.xcdistributionlogs" ios-results/upload.log | sort -u); do
    for f in "$d"/IDEDistribution*.log; do
      [ -f "$f" ] || continue
      cp "$f" "ios-results/$(basename "$f")"
      grep -iE "error|fail|denied|permission|agreement|not found|no profiles" "$f" | sort -u | head -12 | while IFS= read -r l; do echo "::error title=xcode distribution log::$(echo "$l" | cut -c1-400)"; done
    done
  done
  exit 1
fi
echo "::notice title=testflight::sent to App Store Connect: TestFlight shows build $BUILD after Apple's processing (usually 10 to 30 minutes)"
