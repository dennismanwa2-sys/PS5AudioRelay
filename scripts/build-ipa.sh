#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/fetch-dependencies.py
swift scripts/make-icon.swift
cc -std=c11 -Wall -Wextra -Werror -IApp/Audio App/Audio/RelayPCM.c tests/pcm_test.c -o /tmp/relay-pcm-test
/tmp/relay-pcm-test
bash scripts/build-core.sh iphoneos
python3 scripts/prepare-notices.py
xcodegen generate
xcodebuild -project PS5AudioRelay.xcodeproj -scheme PS5AudioRelay -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath .build/xcode \
  CODE_SIGNING_ALLOWED=NO build
mkdir -p dist/Payload
ditto .build/xcode/Build/Products/Release-iphoneos/PS5AudioRelay.app dist/Payload/PS5AudioRelay.app
(cd dist && zip -qr PS5AudioRelay-unsigned.ipa Payload)
shasum -a 256 dist/PS5AudioRelay-unsigned.ipa > dist/SHA256SUMS.txt
echo 'Unsigned IPA ready for personal signing with SideStore or AltStore.'
