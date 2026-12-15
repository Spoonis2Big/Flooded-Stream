#!/bin/bash
# Builds the unsigned iPhone/iPad app on a Mac: ios/dist/FloodedStream-ios-unsigned.ipa
# For sideloading with Sideloadly or AltStore (see ios/README.md). Needs Xcode.
#
#   ios/tools/make-ipa.sh
set -euo pipefail
cd "$(dirname "$0")/.."

rm -rf build dist
xcodebuild -project FloodedStream.xcodeproj -scheme FloodedStream -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet build

mkdir -p dist/Payload
cp -R build/Build/Products/Release-iphoneos/FloodedStream.app dist/Payload/
(cd dist && zip -qry FloodedStream-ios-unsigned.ipa Payload && rm -rf Payload)
echo "Built $(pwd)/dist/FloodedStream-ios-unsigned.ipa"
echo "Add it to the GitHub Release: open the release, click the pencil (Edit), drag the file in, Update release."
