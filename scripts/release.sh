#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
output_dir="${MIDAIR_DIST_DIR:-$PWD/dist}"
derived_data="${MIDAIR_DERIVED_DATA:-$PWD/build/release}"
signing_identity="${DEVELOPER_ID_APPLICATION:-}"
notary_profile="${NOTARYTOOL_PROFILE:-}"

if [[ -n "$notary_profile" && -z "$signing_identity" ]]; then
  printf '%s\n' 'NOTARYTOOL_PROFILE requires DEVELOPER_ID_APPLICATION.' >&2
  exit 2
fi

xcodegen generate --quiet
xcodebuild -project Midair.xcodeproj -scheme Midair -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived_data" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
  "$@" build

built="$derived_data/Build/Products/Release/Midair.app"
version="$(plutil -extract CFBundleShortVersionString raw "$built/Contents/Info.plist")"
architectures=" $(lipo -archs "$built/Contents/MacOS/Midair") "
for architecture in arm64 x86_64; do
  if [[ "$architectures" != *" $architecture "* ]]; then
    printf 'Missing architecture: %s\n' "$architecture" >&2
    exit 1
  fi
done

stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/midair-release.XXXXXXXX")"
trap 'rm -rf "$stage_dir"' EXIT
app="$stage_dir/Midair.app"
ditto "$built" "$app"

variant="AdHoc"
if [[ -n "$signing_identity" ]]; then
  codesign --force --sign "$signing_identity" --options runtime --timestamp \
    --entitlements Config/Midair.entitlements "$app"
  variant="DeveloperID"
fi
codesign --verify --deep --strict "$app"

if [[ -n "$notary_profile" ]]; then
  submission="$stage_dir/Submission.zip"
  ditto -c -k --keepParent "$app" "$submission"
  xcrun notarytool submit "$submission" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  variant="Notarized"
fi

mkdir -p "$output_dir"
name="Midair-${version}-Universal-${variant}.zip"
archive="$output_dir/$name"
ditto -c -k --keepParent "$app" "$stage_dir/$name"
mv -f "$stage_dir/$name" "$archive"
(cd "$output_dir" && shasum -a 256 "$name" > "$name.sha256")
printf 'Package: %s\n' "$archive"
