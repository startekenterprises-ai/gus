#!/bin/sh
# GUS — build GUS-<version>.ipa (v0.15.0). RUNS ON A MAC.
#
#   sh hosts/ios-app/build-ipa.sh
#
# The scripted equivalent of the operator's Organizer flow
# (Archive → Distribute App → Release Testing → Export → AirDrop):
#
#   1. Verifies the toolchain (full Xcode: xcodebuild) and
#      Node >= 22 — failing loudly, by name, when something is
#      missing. Nothing is half-built silently.
#   2. Archives the iOS app (xcodebuild archive, Release
#      configuration, generic iOS destination, automatic signing
#      with provisioning updates allowed — the CLI form of the
#      Organizer's automatic-signing archive).
#   3. Exports the .ipa with xcodebuild -exportArchive against
#      the project's ExportOptions.plist (method release-testing:
#      an ad-hoc build for the operator's registered devices —
#      NOT an App Store / TestFlight upload).
#   4. Verifies the loose app icon actually rode along in the
#      exported .ipa (v0.17.0) — the file present at the bundle
#      root, a plausible size for the photographic art, and the
#      CFBundleIconFiles wiring in the bundled Info.plist —
#      failing loudly otherwise. A placeholder icon never
#      ships silently again.
#   5. Emits the deterministic pair the publish tool requires —
#      <project>/dist/GUS-<version>.ipa and its .sha256 sibling —
#      ready for github_publish_release {tag, ipaPath, shaPath}.
#
# Parameterized on purpose (the plumbing must survive the app):
# the defaults point at apps/ios, the unified R4 app (v0.15.0,
# "the front door"). The old companion (apps/companion) is
# RETIRED — do not build it. To build a different app, point the
# three variables below at its project — this script does not
# change:
#
#   GUS_IOS_PROJECT_DIR    the app project directory
#                          (default: <repo>/apps/ios)
#   GUS_IOS_PROJECT_PATH   the .xcodeproj to build
#                          (default: $GUS_IOS_PROJECT_DIR/GUS.xcodeproj)
#   GUS_IOS_SCHEME         the shared scheme to archive
#                          (default: GUS)
#   GUS_IOS_EXPORT_OPTIONS the export options plist
#                          (default: $GUS_IOS_PROJECT_DIR/ExportOptions.plist)
#   GUS_IOS_OUT_DIR        where the .ipa pair lands
#                          (default: $GUS_IOS_PROJECT_DIR/dist)
#   GUS_IOS_CONFIGURATION  build configuration (default: Release)
#
# First-run note: this script was written Nova-side and gets its
# first real run on the operator's iMac. Expected first-run
# friction, all of it loud rather than silent: the shared scheme
# (committed with v0.14.2) must be visible to xcodebuild, and
# automatic signing may ask for the signing keychain's "Always
# Allow" once. Neither is worked around here — a build that
# cannot sign says so and stops.
set -eu

fail() { echo "build-ipa: $1" >&2; exit 1; }

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd)

PROJECT_DIR="${GUS_IOS_PROJECT_DIR:-$REPO_DIR/apps/ios}"
PROJECT_PATH="${GUS_IOS_PROJECT_PATH:-$PROJECT_DIR/GUS.xcodeproj}"
SCHEME="${GUS_IOS_SCHEME:-GUS}"
EXPORT_OPTIONS="${GUS_IOS_EXPORT_OPTIONS:-$PROJECT_DIR/ExportOptions.plist}"
OUT_DIR="${GUS_IOS_OUT_DIR:-$PROJECT_DIR/dist}"
CONFIGURATION="${GUS_IOS_CONFIGURATION:-Release}"

# --- 1. toolchain -------------------------------------------------
[ "$(uname)" = "Darwin" ] || fail "this script builds an iOS app and must run on a Mac (this is $(uname)). The .ipa is built in the install sitting."
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild was not found. Install Xcode (the full app — the Command Line Tools alone cannot archive an iOS app)."
[ -d "$PROJECT_PATH" ] || fail "the Xcode project was not found at $PROJECT_PATH — set GUS_IOS_PROJECT_PATH if the app has moved."
[ -f "$EXPORT_OPTIONS" ] || fail "the export options plist was not found at $EXPORT_OPTIONS — set GUS_IOS_EXPORT_OPTIONS if it has moved."
NODE_BIN=$(command -v node || true)
[ -n "$NODE_BIN" ] || fail "Node.js >= 22 is required to read the release version and was not found on PATH."
NODE_MAJOR=$(node -p 'process.versions.node.split(".")[0]')
[ "$NODE_MAJOR" -ge 22 ] || fail "Node.js >= 22 is required (found $(node --version))."

VERSION=$(node -p "require('$REPO_DIR/package.json').version")
BUILD=$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || date +%Y%m%d)
echo "build-ipa: GUS $VERSION (build $BUILD) — scheme $SCHEME, $CONFIGURATION"

# v0.40.0: preserve this attempt's archive log per version. The
# build command redirects this script's output to
# /tmp/gus-archive.log, and the NEXT attempt truncates that file
# on launch — which destroyed the v0.38.1 attempt's final error
# before it could be read. On exit (success or fail — the EXIT
# trap below runs either way, fail() included), copy the log to
# /tmp/gus-archive-$VERSION.log so each version's latest attempt
# survives later attempts. Best-effort and silent: the copy emits
# nothing and a failed copy changes nothing about the build.
ARCHIVE_LOG=/tmp/gus-archive.log
preserve_archive_log() {
  [ -f "$ARCHIVE_LOG" ] && cp "$ARCHIVE_LOG" "/tmp/gus-archive-$VERSION.log" 2>/dev/null || true
}

# v0.41.0: prune the preserved per-version logs — keep only
# the newest 6 gus-archive-<version>.log files in /tmp and
# delete the older ones, so a long run of build attempts
# doesn't grow an archive of archives. Newest by modification
# time (ls -t, newest first; tail -n +7 skips the six to
# keep). The preserve above runs first in the same EXIT trap,
# so this attempt's own log was just refreshed and is never
# the one pruned. The glob requires the -<version> segment,
# so the live /tmp/gus-archive.log itself never matches.
# Best-effort and silent, like the copy: a failed prune
# changes nothing about the build.
prune_archive_logs() {
  ls -t /tmp/gus-archive-*.log 2>/dev/null | tail -n +7 | while IFS= read -r old_log; do
    rm -f "$old_log" 2>/dev/null || true
  done || true
}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"; preserve_archive_log; prune_archive_logs' EXIT
ARCHIVE="$WORK/$SCHEME.xcarchive"
EXPORT_DIR="$WORK/export"

# --- 1.5 app icon (v0.14.5; loose files since v0.17.0) ------------------
# The icon master rides the repo as base64 text (the push path is
# text-only — the same pattern as the Mac app's .b64 assets).
# Decode it once, here. The asset catalog still gets its
# AppIcon-1024.png (its Contents.json names the file and actool
# fails without it, and the Avatar imageset needs the catalog),
# but the icon the PHONE renders no longer comes from the
# catalog: the catalog-compiled icon shipped as the system
# placeholder on the operator's phone even though the master,
# the Info.plist CFBundleIconName, and the rendition names all
# checked out (v0.16.3 — the root cause inside actool was not
# worth more time). Instead the app ships loose icon PNGs, the
# classic pre-catalog wiring and the same shape as the Mac's
# .icns path: the app Info.plist (apps/ios/Info.plist) names them in CFBundleIconFiles,
# the synchronized App group copies them to the bundle root,
# and section 4 below verifies they landed in the .ipa.
# Every decoded/generated PNG is a build artifact (gitignored),
# never a source.
ICON_B64="$PROJECT_DIR/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"
if [ -f "$ICON_B64" ]; then
  ICON_MASTER="$WORK/icon-1024.png"
  base64 -d < "$ICON_B64" > "$ICON_MASTER" \
    || fail "decoding the app icon from $ICON_B64 failed."
  cp "$ICON_MASTER" "$PROJECT_DIR/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" \
    || fail "staging the catalog icon from the decoded master failed."
  for spec in "180:AppIcon60x60@3x.png" "120:AppIcon60x60@2x.png" "167:AppIcon83.5x83.5@2x.png" "152:AppIcon76x76@2x.png"; do
    px="${spec%%:*}"; name="${spec##*:}"
    sips -z "$px" "$px" "$ICON_MASTER" --out "$PROJECT_DIR/App/$name" >/dev/null \
      || fail "sips failed building the loose icon $name"
  done
  cp "$ICON_MASTER" "$PROJECT_DIR/App/AppIcon1024.png" \
    || fail "staging the loose AppIcon1024.png failed."
fi

# --- 1.6 call-screen avatar (v0.15.5) ----------------------------------
# The animated avatar on the call screen is the same master art
# as the icon, riding the repo the same way: its own .b64 in its
# own imageset, decoded by the same step into the PNG the asset
# catalog compiles. Same rule: the decoded PNG is a build
# artifact (gitignored), never a source.
AVATAR_B64="$PROJECT_DIR/App/Assets.xcassets/Avatar.imageset/Avatar.png.b64"
if [ -f "$AVATAR_B64" ]; then
  base64 -d < "$AVATAR_B64" > "$PROJECT_DIR/App/Assets.xcassets/Avatar.imageset/Avatar.png" \
    || fail "decoding the call-screen avatar from $AVATAR_B64 failed."
fi
# v0.20.0: the second stock avatar (the girl) rides the same
# way, in her own imageset — Settings picks between the pair
# (gus.avatar.stock); the boy above is the default.
AVATAR_GIRL_B64="$PROJECT_DIR/App/Assets.xcassets/AvatarGirl.imageset/AvatarGirl.png.b64"
if [ -f "$AVATAR_GIRL_B64" ]; then
  base64 -d < "$AVATAR_GIRL_B64" > "$PROJECT_DIR/App/Assets.xcassets/AvatarGirl.imageset/AvatarGirl.png" \
    || fail "decoding the second call-screen avatar from $AVATAR_GIRL_B64 failed."
fi
# v0.31.0: the per-persona portraits ride the same way, each in
# its own imageset (PersonaFace in LocalBrain.swift names them:
# the active persona's face is what the call screen and the
# picker show). One loop, the established pattern per face.
# v0.32.0: the roster consolidated — the Email and Shield faces
# retired with their starters (folded into the one Gus persona,
# who wears the stock boy above); five persona portraits remain.
# v0.46.0: a NEW Shield face joins them — the restored Agent
# Shield persona's own portrait (not the retired v0.31.0 art).
for PERSONA_FACE in Priest Devil Therapist Debbie Doctor Shield Nicole Santa; do
  PERSONA_B64="$PROJECT_DIR/App/Assets.xcassets/Avatar$PERSONA_FACE.imageset/Avatar$PERSONA_FACE.png.b64"
  if [ -f "$PERSONA_B64" ]; then
    base64 -d < "$PERSONA_B64" > "$PROJECT_DIR/App/Assets.xcassets/Avatar$PERSONA_FACE.imageset/Avatar$PERSONA_FACE.png" \
      || fail "decoding the $PERSONA_FACE persona avatar from $PERSONA_B64 failed."
  fi
done
# v0.73.0: the mouth patches (the avatar panel's option B) ride
# the same way — six viseme patches per portrait, each in its
# own imageset named <Portrait>Mouth<Viseme>, decoded by the
# same step. MouthPatchSet (MouthPatches.swift) names them;
# the player composites the current viseme's patch over the
# locked base portrait.
for MOUTH_PORTRAIT in Avatar AvatarGirl AvatarPriest AvatarDevil AvatarTherapist AvatarDebbie AvatarDoctor AvatarShield AvatarNicole AvatarSanta; do
  for MOUTH_VISEME in Closed Open Wide Round Teeth Small; do
    MOUTH_NAME="${MOUTH_PORTRAIT}Mouth${MOUTH_VISEME}"
    MOUTH_B64="$PROJECT_DIR/App/Assets.xcassets/$MOUTH_NAME.imageset/$MOUTH_NAME.png.b64"
    if [ -f "$MOUTH_B64" ]; then
      base64 -d < "$MOUTH_B64" > "$PROJECT_DIR/App/Assets.xcassets/$MOUTH_NAME.imageset/$MOUTH_NAME.png" \
        || fail "decoding the $MOUTH_NAME mouth patch from $MOUTH_B64 failed."
    fi
  done
done

# The VRM stage's model (v0.76.0): one sample character
# (pixiv's VRM1 sample, VRM Public License 1.0), riding
# the repo as text like every binary asset and decoded
# here into the stage folder the app bundles — the web
# stage loads it by relative path beside its page.
VRM_MODEL_B64="$PROJECT_DIR/VRMStageAssets/model.vrm.b64"
if [ -f "$VRM_MODEL_B64" ]; then
  base64 -d < "$VRM_MODEL_B64" > "$PROJECT_DIR/App/VRMStage/model.vrm" \
    || fail "decoding the VRM stage model from $VRM_MODEL_B64 failed."
fi

# v0.78.0: the second stage model — Seed-san (VirtualCast,
# VRM Public License 1.0, credit in Settings), the male
# half of the shared pair: male personas stand in as
# Seed-san, female personas as the pixiv sample above.
VRM_SEED_B64="$PROJECT_DIR/VRMStageAssets/seed.vrm.b64"
if [ -f "$VRM_SEED_B64" ]; then
  base64 -d < "$VRM_SEED_B64" > "$PROJECT_DIR/App/VRMStage/seed.vrm" \
    || fail "decoding the VRM stage Seed-san model from $VRM_SEED_B64 failed."
fi

# v0.91.9: the watch face pack — four Photos-face
# wallpapers (Gus, Shield & spear, Didone G, Dog
# Companion), each in its own imageset, riding the repo
# as base64 text like every binary asset and decoded
# here into the JPG the asset catalog compiles.
# WatchFaceView.swift names them; Settings saves the
# chosen one to Photos.
for WATCH_FACE in Gus Shield G Dog; do
  FACE_B64="$PROJECT_DIR/App/Assets.xcassets/WatchFace$WATCH_FACE.imageset/WatchFace$WATCH_FACE.jpg.b64"
  if [ -f "$FACE_B64" ]; then
    base64 -d < "$FACE_B64" > "$PROJECT_DIR/App/Assets.xcassets/WatchFace$WATCH_FACE.imageset/WatchFace$WATCH_FACE.jpg" \
      || fail "decoding the WatchFace$WATCH_FACE watch face failed."
  fi
done

# v0.92.1: the Watch app icon (Didone G, same master as
# the iPhone icon) — every watch size rides as base64
# text in WatchIconMasters/ (outside the appiconset —
# .b64 files inside it read as unassigned children in
# Xcode) and decodes here into the PNGs actool compiles.
# The Watch target's run-script phase does the same for
# GUI builds. Without this the
# wrist showed the gray placeholder target.
for WATCH_ICON_B64 in "$PROJECT_DIR"/WatchIconMasters/*.png.b64; do
  [ -f "$WATCH_ICON_B64" ] || continue
  base64 -d < "$WATCH_ICON_B64" > "$PROJECT_DIR/Watch/Assets.xcassets/AppIcon.appiconset/$(basename "${WATCH_ICON_B64%.b64}")" \
    || fail "decoding the Watch app icon ($WATCH_ICON_B64) failed."
done

# v0.92.2: the wrist communicator's persona portraits —
# downscaled copies of the phone's portraits in the Watch
# target's asset catalog, riding as base64 text and
# decoded here into the JPGs actool compiles.
for WATCH_PORTRAIT_B64 in "$PROJECT_DIR"/Watch/Assets.xcassets/Avatar*.imageset/*.jpg.b64; do
  [ -f "$WATCH_PORTRAIT_B64" ] || continue
  base64 -d < "$WATCH_PORTRAIT_B64" > "${WATCH_PORTRAIT_B64%.b64}" \
    || fail "decoding the Watch portrait ($WATCH_PORTRAIT_B64) failed."
done

# v0.92.19: watch icon entries need role (+ subtype) or
# actool calls every file an "unassigned child" and
# compiles an icon-less catalog while the build stays
# green — Glenn's placeholder target, three builds running.
# Demand the assignments before archiving.
WATCH_ICON_ROLES=$(grep -c '"role"' "$PROJECT_DIR/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json" || true)
[ "$WATCH_ICON_ROLES" -ge 15 ] || fail "the Watch AppIcon Contents.json has $WATCH_ICON_ROLES role assignments (want 15) — actool would compile an icon-less catalog and the wrist would show the placeholder. Refusing to archive."

# --- 2. archive -----------------------------------------------------
echo "build-ipa: archiving $SCHEME ($CONFIGURATION)…"
# -skipMacroValidation: LLM.swift ships a swift-syntax macro target
# (LLMMacrosImplementation). Xcode's macro trust gate refuses CLI
# builds with "Macro … must be enabled before it can be used" unless
# the plugin was enabled once in the GUI; this flag is Apple's CLI
# bypass (first hit 2026-11-19, chunk 2's first archive).
xcodebuild archive \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  -skipMacroValidation \
  || fail "xcodebuild archive failed — the output above names the failing step; nothing was exported."
[ -d "$ARCHIVE" ] || fail "xcodebuild reported success but no archive exists at $ARCHIVE — refusing to export air."

# --- 3. export --------------------------------------------------------
echo "build-ipa: exporting the .ipa (release-testing)…"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$EXPORT_OPTIONS" \
  -allowProvisioningUpdates \
  || fail "xcodebuild -exportArchive failed — the output above names the failing step; nothing was emitted."
set -- "$EXPORT_DIR"/*.ipa
[ -f "$1" ] || fail "the export produced no .ipa in $EXPORT_DIR — refusing to emit an empty pair."
[ "$#" -eq 1 ] || fail "the export produced $# .ipa files — expected exactly one; refusing to guess which is the release."

# --- 4. verify the loose icon rode along (v0.17.0) -----------------------
# The failure this guards against is silent: a build that
# compiles, signs, and installs — with a placeholder where the
# icon belongs. Unzip the exported .ipa and demand the phone's
# icon file at a plausible size for photographic art, plus the
# CFBundleIconFiles wiring in the bundled Info.plist. Anything
# less fails the build here, by name, before the pair is
# emitted — a bad build leaves nothing publishable behind.
VERIFY_DIR="$WORK/verify"
mkdir -p "$VERIFY_DIR"
unzip -o -q "$1" -d "$VERIFY_DIR" \
  || fail "could not unzip the exported .ipa to verify the icon — refusing to emit an unverified pair."
APP_IN_IPA="$VERIFY_DIR/Payload/$SCHEME.app"
ICON_IN_IPA="$APP_IN_IPA/AppIcon60x60@3x.png"
[ -f "$ICON_IN_IPA" ] || fail "the exported app has no AppIcon60x60@3x.png at its root — the loose-icon wiring (Info.plist CFBundleIconFiles + the PNGs generated in step 1.5) did not reach the bundle. Refusing to ship a placeholder icon."
ICON_BYTES=$(stat -f %z "$ICON_IN_IPA")
# v0.93.8: byte size alone is the wrong placeholder test —
# flat/satin icon art compresses legitimately small (the
# v0.93.8 satin G exported at 14,642 bytes and this guard
# false-positived after a successful archive). Demand the
# real properties instead: exact 180x180 dimensions (sips,
# already used in step 1.5), a low sanity byte floor, and
# actual pixel variety (a placeholder is blank/single-color;
# decode via sips to BMP and count distinct colors in node,
# also already required). Real art has thousands.
ICON_W=$(sips -g pixelWidth "$ICON_IN_IPA" 2>/dev/null | awk '/pixelWidth/{print $2}')
ICON_H=$(sips -g pixelHeight "$ICON_IN_IPA" 2>/dev/null | awk '/pixelHeight/{print $2}')
[ "$ICON_W" = "180" ] && [ "$ICON_H" = "180" ] || fail "AppIcon60x60@3x.png in the exported app is ${ICON_W}x${ICON_H}, expected 180x180 — refusing to ship a wrong-size/placeholder icon."
[ "$ICON_BYTES" -ge 4096 ] || fail "AppIcon60x60@3x.png in the exported app is $ICON_BYTES bytes — below the sanity floor for real icon art; refusing to ship it."
sips -s format bmp "$ICON_IN_IPA" --out "$WORK/icon-verify.bmp" >/dev/null 2>&1 || fail "could not decode AppIcon60x60@3x.png to verify its pixels — refusing to ship an unverified icon."
ICON_COLORS=$(node -e 'const fs=require("fs");const b=fs.readFileSync(process.argv[1]);const off=b.readUInt32LE(10),bpp=b.readUInt16LE(28);const seen=new Set();for(let i=off;i+2<b.length;i+=Math.max(3,bpp/8)){seen.add(b[i]<<16|b[i+1]<<8|b[i+2]);if(seen.size>=4096)break}console.log(seen.size)' "$WORK/icon-verify.bmp")
[ "$ICON_COLORS" -ge 32 ] || fail "AppIcon60x60@3x.png in the exported app has only $ICON_COLORS distinct colors — that is a blank/placeholder icon; refusing to ship it."
plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconFiles xml1 -o - "$APP_IN_IPA/Info.plist" 2>/dev/null | grep -q "AppIcon60x60" \
  || fail "the exported app's Info.plist does not name AppIcon60x60 in CFBundleIconFiles — the physical Info.plist wiring did not reach the bundle."
echo "build-ipa: icon verified in the exported .ipa — AppIcon60x60@3x.png (180x180, $ICON_BYTES bytes, $ICON_COLORS+ distinct colors) + CFBundleIconFiles wiring."
# v0.92.11: the same loud gate for the Watch icon — the wrist
# showed the placeholder target while every wiring check on
# paper passed (the set also lacked the 41/45/49mm home sizes,
# 46/51/54pt, now added). The watch app must carry a compiled
# catalog and name its icon, or the build refuses to ship.
WATCH_IN_IPA="$APP_IN_IPA/Watch/GUSWatch.app"
[ -f "$WATCH_IN_IPA/Assets.car" ] || fail "the exported Watch app has no Assets.car — the Watch asset catalog (Didone G icon + portraits) did not reach the bundle. Refusing to ship a placeholder watch icon."
WATCH_CAR_BYTES=$(stat -f %z "$WATCH_IN_IPA/Assets.car")
[ "$WATCH_CAR_BYTES" -ge 102400 ] || fail "the Watch Assets.car is $WATCH_CAR_BYTES bytes — implausibly small for the icon set plus portraits; refusing to ship a placeholder watch icon."
plutil -extract CFBundleIconName raw -o - "$WATCH_IN_IPA/Info.plist" 2>/dev/null | grep -qx "AppIcon" \
  || fail "the exported Watch app's Info.plist does not name AppIcon in CFBundleIconName — the icon wiring did not reach the bundle."
# v0.92.19: Assets.car existing is not enough — demand
# actual AppIcon renditions inside it. assetutil lists
# every rendition; an icon-less catalog (unassigned
# children) has none and fails here by name.
xcrun assetutil --info "$WATCH_IN_IPA/Assets.car" 2>/dev/null | grep -q '"Name" : "AppIcon"' \
  || fail "the exported Watch Assets.car carries no AppIcon renditions — actool compiled the catalog without the icon (unassigned children). Refusing to ship a placeholder watch icon."
echo "build-ipa: watch icon verified in the exported .ipa — Assets.car ($WATCH_CAR_BYTES bytes) with AppIcon renditions + CFBundleIconName=AppIcon."

# v0.96.5: watch installability gate — Glenn field report
# 2026-12-20: GUS would not install on the watch and the
# complications vanished from the face editor. Source audit
# found catalog/embed/entitlements sound but
# CURRENT_PROJECT_VERSION frozen at 69 since v0.92.1, so
# watchOS saw no new build. Verify in the EXPORTED ipa:
# complication appex embedded in the Watch app, companion
# bundle id, and version+build parity phone/watch/complication.
COMPLICATIONS_IN_IPA="$WATCH_IN_IPA/PlugIns/GUSComplications.appex"
[ -d "$COMPLICATIONS_IN_IPA" ] || fail "the exported Watch app has no PlugIns/GUSComplications.appex — complications cannot appear in the face editor. Refusing to ship."
plutil -extract WKCompanionAppBundleIdentifier raw -o - "$WATCH_IN_IPA/Info.plist" 2>/dev/null | grep -qx "com.startekenterprises.gus" \
  || fail "the exported Watch app's WKCompanionAppBundleIdentifier is not com.startekenterprises.gus — watchOS will not pair it with the iPhone app. Refusing to ship."
for BUNDLE_PLIST in "$APP_IN_IPA/Info.plist" "$WATCH_IN_IPA/Info.plist" "$COMPLICATIONS_IN_IPA/Info.plist"; do
  BUNDLE_SHORT=$(plutil -extract CFBundleShortVersionString raw -o - "$BUNDLE_PLIST" 2>/dev/null || true)
  BUNDLE_BUILD=$(plutil -extract CFBundleVersion raw -o - "$BUNDLE_PLIST" 2>/dev/null || true)
  [ "$BUNDLE_SHORT" = "$VERSION" ] || fail "$BUNDLE_PLIST version $BUNDLE_SHORT != $VERSION — version mismatch blocks watch install. Refusing to ship."
  [ -n "$BUNDLE_BUILD" ] && [ "$BUNDLE_BUILD" != "69" ] || fail "$BUNDLE_PLIST build $BUNDLE_BUILD is the frozen pre-v0.96.5 build — watchOS sees no new build to install. Refusing to ship."
done
echo "build-ipa: watch installability verified — complications appex embedded, companion id, version/build parity ($VERSION)."

# --- 5. emit the pair ---------------------------------------------------
mkdir -p "$OUT_DIR"
IPA="$OUT_DIR/GUS-$VERSION.ipa"
cp "$1" "$IPA"

echo
# The publish tool requires the .ipa's sha256 as a sibling asset
# (any name ending .ipa.sha256; it reads the first token and the
# file it names) — the same pair discipline as the Mac DMG.
shasum -a 256 "$IPA" > "$IPA.sha256"
echo "build-ipa: done — $IPA"
echo "build-ipa: checksum — $IPA.sha256 (attach BOTH files to the GitHub release — github_publish_release {ipaPath, shaPath} does exactly that)"
echo "build-ipa: this is a release-testing (ad-hoc) build for registered devices: AirDrop it to the phone and install. It is not an App Store or TestFlight upload."
