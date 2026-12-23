#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen nie jest zainstalowany."
  echo "Zainstaluj: brew install xcodegen"
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "Nie znaleziono xcodebuild. Zainstaluj Xcode z App Store i uruchom go raz."
  exit 1
fi

echo "==> Generowanie projektu Xcode"
xcodegen generate

echo "==> Budowanie aplikacji iOS (bez podpisywania)"
rm -rf build
mkdir -p build
xcodebuild \
  -project LiteMail.xcodeproj \
  -scheme LiteMail \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="build/DerivedData/Build/Products/Release-iphoneos/LiteMail.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Nie znaleziono zbudowanego LiteMail.app"
  exit 1
fi

echo "==> Pakowanie unsigned IPA"
mkdir -p build/Payload
rm -rf build/Payload/LiteMail.app
cp -R "$APP_PATH" build/Payload/LiteMail.app
(
  cd build
  /usr/bin/zip -qry LiteMail-unsigned.ipa Payload
)

echo
echo "Gotowe: $ROOT/build/LiteMail-unsigned.ipa"
echo "Uwaga: IPA jest niepodpisane. Do instalacji na iPhonie wymagane jest podpisanie."
