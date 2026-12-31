#!/bin/zsh
# Makes the builds that leave this Mac. Signing uses the developer account signed in to Xcode
# (team UYU5FM4LQ4), so no distribution certificate has to be in the keychain.
#   scripts/release.sh archive      build a universal release archive, for the commands below
#   scripts/release.sh notarize     send the newest archive to Apple to be notarized (Developer ID)
#   scripts/release.sh dmg          once notarized: export the app, check it, make dist/*.dmg
#   scripts/release.sh testflight   make the signed App Store package in dist/, without sending it
#   scripts/release.sh upload       check that package with Apple and send it, for TestFlight
# Uploading uses the App Store Connect API key in ~/.appstoreconnect (private_keys and issuer_id),
# because Xcode's own upload can't look up this account ("Actor/relationships/providerId").
# Before each upload, raise CFBundleVersion in Config/Info.plist: Apple takes each number once.
set -euo pipefail
cd "${0:A:h}/.."
name=AOK-DaysThere
root=~/Library/Developer/Xcode/Archives
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

run() {   # run <log name> <command…>: quiet unless it fails
  local log="$scratch/$1.log"; shift
  "$@" >"$log" 2>&1 || { grep -E "error|Error" "$log" >&2 || tail -30 "$log" >&2; exit 1; }
}
newest() {
  archive=$(ls -td $root/*/$name*.xcarchive(N) | head -1)
  [[ -n $archive ]] || { print -u2 "No archive yet. Run scripts/release.sh archive first."; exit 1; }
  version=$(/usr/libexec/PlistBuddy -c "Print ApplicationProperties:CFBundleShortVersionString" "$archive/Info.plist")
  build=$(/usr/libexec/PlistBuddy -c "Print ApplicationProperties:CFBundleVersion" "$archive/Info.plist")
  print "Using ${archive:t}, version $version ($build)"
}
export_archive() {   # export_archive <method> <export|upload> <folder>
  cat > "$scratch/options.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>$1</string>
<key>destination</key><string>$2</string>
<key>teamID</key><string>UYU5FM4LQ4</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
P
  run export xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$scratch/options.plist" \
    -exportPath "$3" -allowProvisioningUpdates
}

case ${1:-} in
archive)
  version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Config/Info.plist)
  archive=$root/$(date +%Y-%m-%d)/"$name $version $(date +%H.%M.%S).xcarchive"
  run archive xcodebuild -project Xcode/$name.xcodeproj -scheme $name -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$archive" -allowProvisioningUpdates archive
  print "Archived: $archive" ;;
notarize)
  newest
  export_archive developer-id upload "$scratch/export"
  print "Sent to Apple. In a few minutes, run scripts/release.sh dmg." ;;
dmg)
  newest
  xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$scratch/app" >"$scratch/n.log" 2>&1 || {
    # Xcode says "processing" even when the last upload never reached Apple, so look at that too.
    if /usr/libexec/PlistBuddy -c "Print Distributions:0:uploadEvent:state" "$archive/Info.plist" 2>/dev/null | grep -q errors; then
      print -u2 "The last upload failed. Run scripts/release.sh notarize again."; exit 1
    fi
    print -u2 "Not notarized yet:"; grep -iE "error" "$scratch/n.log" >&2; exit 1; }
  app="$scratch/app/$name.app"
  codesign --verify --strict --deep "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose "$app"
  mkdir -p dist "$scratch/disk"
  ditto "$app" "$scratch/disk/$name.app"
  ln -s /Applications "$scratch/disk/Applications"
  run dmg hdiutil create -volname "$name $version" -srcfolder "$scratch/disk" -format UDZO -ov "dist/$name-$version.dmg"
  print "dist/$name-$version.dmg" ;;
testflight)
  newest
  export_archive app-store-connect export "$scratch/export"
  mkdir -p dist
  cp "$scratch/export/$name.pkg" "dist/$name-$version-$build.pkg"
  pkgutil --check-signature "dist/$name-$version-$build.pkg" | head -4
  print "dist/$name-$version-$build.pkg" ;;
upload)
  newest
  pkg="dist/$name-$version-$build.pkg"
  [[ -f $pkg ]] || { print -u2 "No $pkg yet. Run scripts/release.sh testflight first."; exit 1; }
  keys=(~/.appstoreconnect/private_keys/AuthKey_*.p8(N))
  (( $#keys )) || { print -u2 "No API key in ~/.appstoreconnect/private_keys."; exit 1; }
  key=${${keys[1]:t:r}#AuthKey_}
  auth=(--apiKey "$key" --apiIssuer "$(<~/.appstoreconnect/issuer_id)")
  run validate xcrun altool --validate-app -f "$pkg" -t macos $auth
  print "Apple's check passed. Uploading…"
  run upload xcrun altool --upload-app -f "$pkg" -t macos $auth
  id=$(grep -o "Delivery UUID: .*" "$scratch/upload.log" | cut -d" " -f3)
  print "Uploaded. To see when Apple has processed it (BUILD-STATUS: VALID):"
  print "xcrun altool --build-status --delivery-id $id --apiKey $key --apiIssuer \"\$(cat ~/.appstoreconnect/issuer_id)\"" ;;
*) sed -n '2,11p' "$0"; exit 2 ;;
esac
