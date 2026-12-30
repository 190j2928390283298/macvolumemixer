#!/usr/bin/env bash
# Builds, tests, signs, packages and (if credentials exist) notarises Volume Mixer.
# Runs on a hosted Mac (Codemagic or GitHub Actions). Output goes to dist/.
#
# Optional environment variables:
#   VERSION, BUNDLE_ID, ARCHS ("arm64" or "arm64 x86_64")
#   APP_CERT_P12_BASE64, INSTALLER_CERT_P12_BASE64, CERT_PASSWORD   (Developer ID signing)
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8                           (notarisation)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-2.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-${PROJECT_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}}"
BUNDLE_ID="${BUNDLE_ID:-com.example.volumemixer}"
ARCHS="${ARCHS:-arm64}"
APP_CERT_P12_BASE64="${APP_CERT_P12_BASE64:-}"
INSTALLER_CERT_P12_BASE64="${INSTALLER_CERT_P12_BASE64:-}"
CERT_PASSWORD="${CERT_PASSWORD:-}"
ASC_KEY_ID="${ASC_KEY_ID:-}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-}"
ASC_KEY_P8="${ASC_KEY_P8:-}"

WORK="$(mktemp -d)"
KEYCHAIN="$WORK/signing.keychain-db"
cleanup() {
  security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

rm -rf build dist
mkdir -p build dist

echo "== Tests"
bash scripts/test-dsp.sh
swift test --package-path Packages/MixerKit

echo "== Build"
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project VolumeMixer.xcodeproj -scheme VolumeMixer -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath build/dd \
  ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" build

mkdir -p build/root
ditto build/dd/Build/Products/Release/VolumeMixer.app build/root/VolumeMixer.app
APP=build/root/VolumeMixer.app
BINARY="$APP/Contents/MacOS/VolumeMixer"

echo "== Compatibility checks"
for arch in $ARCHS; do
  lipo "$BINARY" -verify_arch "$arch"
  minos="$(vtool -arch "$arch" -show-build "$BINARY" | awk '/minos/ {print $2; exit}')"
  echo "$arch minimum macOS: $minos"
  [ "$minos" = "14.3" ] || { echo "Expected minimum macOS 14.3"; exit 1; }
done
# Symbols from the CATapDescription Swift overlay are missing on macOS 14 and crash at launch.
if nm -mu "$BINARY" | grep -q 'CATapDescriptionC9CoreAudio'; then
  echo "Binary imports a CATapDescription Swift overlay symbol"; exit 1
fi

echo "== Signing"
APP_IDENTITY=""
INSTALLER_IDENTITY=""
if [ -n "$APP_CERT_P12_BASE64" ]; then
  KEYCHAIN_PASSWORD="$(uuidgen)"
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  security set-keychain-settings -lut 3600 "$KEYCHAIN"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  for cert in "$APP_CERT_P12_BASE64" "$INSTALLER_CERT_P12_BASE64"; do
    [ -n "$cert" ] || continue
    printf '%s' "$cert" | tr -d ' \r\n' | base64 --decode > "$WORK/cert.p12"
    security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$CERT_PASSWORD" \
      -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/productsign
    rm "$WORK/cert.p12"
  done
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
  security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
  APP_IDENTITY="$(security find-identity -v "$KEYCHAIN" | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
  INSTALLER_IDENTITY="$(security find-identity -v "$KEYCHAIN" | awk -F'"' '/Developer ID Installer/ {print $2; exit}')"
  [ -n "$APP_IDENTITY" ] || { echo "No Developer ID Application identity in the certificate"; exit 1; }
  [ -n "$INSTALLER_IDENTITY" ] || { echo "No Developer ID Installer identity in the certificate"; exit 1; }
fi

if [ -n "$APP_IDENTITY" ]; then
  codesign --force --options runtime --timestamp \
    --entitlements App/Resources/VolumeMixer.entitlements --sign "$APP_IDENTITY" "$APP"
else
  echo "No certificate supplied: using an ad-hoc signature (not notarisable)."
  codesign --force --entitlements App/Resources/VolumeMixer.entitlements --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

echo "== Installer"
chmod +x installer/scripts/preinstall
mkdir -p build/packages
pkgbuild --analyze --root build/root build/component.plist
# Without this, Installer may "upgrade" a stray copy elsewhere instead of /Applications.
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" build/component.plist
pkgbuild --root build/root --component-plist build/component.plist \
  --scripts installer/scripts --install-location /Applications \
  --identifier "$BUNDLE_ID.pkg" --version "$VERSION" build/packages/component.pkg

HOSTS="$(echo "$ARCHS" | tr ' ' ',')"
sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" -e "s/__VERSION__/$VERSION/g" -e "s/__ARCHS__/$HOSTS/g" \
  installer/distribution.xml > build/distribution.xml

PKG="dist/VolumeMixer-$VERSION.pkg"
if [ -n "$INSTALLER_IDENTITY" ]; then
  productbuild --distribution build/distribution.xml --package-path build/packages \
    --sign "$INSTALLER_IDENTITY" --timestamp "$PKG"
else
  PKG="dist/VolumeMixer-$VERSION-unsigned.pkg"
  productbuild --distribution build/distribution.xml --package-path build/packages "$PKG"
fi

if [ -n "$INSTALLER_IDENTITY" ] && [ -n "$ASC_KEY_P8" ]; then
  echo "== Notarisation"
  [ -n "$ASC_KEY_ID" ] && [ -n "$ASC_ISSUER_ID" ] || { echo "ASC_KEY_ID and ASC_ISSUER_ID are required"; exit 1; }
  printf '%s\n' "$ASC_KEY_P8" > "$WORK/key.p8"
  AUTH=(--key "$WORK/key.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
  xcrun notarytool submit "$PKG" "${AUTH[@]}" --wait --timeout 30m --output-format json | tee build/notary.json || true
  status="$(plutil -extract status raw -o - build/notary.json)"
  if [ "$status" != "Accepted" ]; then
    xcrun notarytool log "$(plutil -extract id raw -o - build/notary.json)" "${AUTH[@]}"
    exit 1
  fi
  xcrun stapler staple "$PKG"
  xcrun stapler validate "$PKG"
  spctl --assess --type install --verbose=2 "$PKG"
fi

echo "== Artifacts"
ditto -c -k --keepParent "$APP" "dist/VolumeMixer-$VERSION.app.zip"
chmod +x installer/uninstall.command
ditto -c -k installer/uninstall.command dist/Uninstall-VolumeMixer.zip
zip -qr dist/VolumeMixer-xcodeproj.zip VolumeMixer.xcodeproj
(cd dist && shasum -a 256 ./* > SHA256SUMS.txt)
ls -lh dist
