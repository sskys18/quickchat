#!/bin/bash
# Builds build/QuickChat.app. Compiler scratch and temp files stay inside this repository.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/tmp
export TMPDIR="$PWD/.build/tmp"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
swift build -c release --scratch-path .build
APP=build/QuickChat.app
mkdir -p "$APP/Contents/MacOS"
cp .build/release/QuickChat "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
# A stable identity keeps the keychain grant for WebKit's "QuickChat WebCrypto Master Key" across rebuilds;
# ad-hoc signing changes the code identity every build and re-prompts for the login keychain password.
codesign --force --sign "Apple Development: jcs25822@gmail.com (598HZWGAXK)" "$APP"
echo "built $APP"
