#!/usr/bin/env bash
# Fails if the app could track, pull in third-party code, or use the network other than to fetch pictures from its library.
# Usage: scripts/check_privacy.sh [path/to/Jigsaw.app]
set -euo pipefail
cd "$(dirname "$0")/.."
bad=0
fail() { echo "FAIL: $1"; bad=1; }

# The only file that may use the network, and only by these two names.
library=App/Support/PictureLibrary.swift
patterns='URLSession|URLRequest|NWConnection|NWListener|NWBrowser|import Network|CFSocket|CFStream|WKWebView|WebKit|SafariServices|AsyncImage|StoreKit|AdSupport|AppTrackingTransparency|AdServices|CloudKit|GameKit|MultipeerConnectivity|Analytics|Firebase|Data\(contentsOf: *URL\(string'
if grep -rnE "$patterns" App Packages/JigsawCore/Sources --include='*.swift' | grep -v 'cloudKitDatabase: .none' | grep -v "^$library:"; then
  fail "networking, store or tracking API in the sources"
fi
if grep -nE "$patterns|httpMethod|httpBody|upload\(" "$library" | grep -vE '^[0-9]+:.*(URLSession|URLRequest)' || grep -nE 'httpMethod|httpBody|upload' "$library"; then
  fail "the library may only fetch"
fi
if grep -rnE 'https?://' App Packages/JigsawCore/Sources --include='*.swift'; then
  fail "address in the sources; the library's address is a build setting"
fi
if grep -nE '^ *(url|github):' project.yml || grep -n '\.package(' Packages/JigsawCore/Package.swift; then
  fail "third-party package"
fi
grep -q 'NSPrivacyTracking</key>' App/PrivacyInfo.xcprivacy || fail "privacy manifest incomplete"

if [ $# -gt 0 ]; then
  app=$1
  [ -f "$app/PrivacyInfo.xcprivacy" ] || fail "privacy manifest not in the app"
  embedded=
  [ -d "$app/Frameworks" ] && embedded=$(ls "$app/Frameworks")
  case "$app" in
    *-iphonesimulator/*)
      # Xcode 26 puts Apple's test frameworks into the app it builds for testing. Never accepted in an ipa.
      embedded=$(printf '%s\n' "$embedded" | grep -vxE 'libXCTest(BundleInject|SwiftSupport)\.dylib|(Testing|XCTAutomationSupport|XCTest|XCTestCore|XCTestSupport|XCUIAutomation|XCUnit)\.framework' || true)
      ;;
  esac
  if [ -n "$embedded" ]; then echo "$embedded"; fail "embedded frameworks"; fi
  for binary in "$app/Jigsaw" "$app"/*.dylib; do
    [ -f "$binary" ] || continue
    if otool -L "$binary" | grep -E '/(Network|WebKit|SafariServices|StoreKit|AdSupport|AppTrackingTransparency|AdServices|CloudKit|GameKit|MultipeerConnectivity)\.framework'; then
      fail "$binary links a networking or store framework"
    fi
    if nm -u "$binary" 2>/dev/null | grep -E '_OBJC_CLASS_\$_NSURLConnection|_nw_connection_create|_getaddrinfo|_CFSocketCreate'; then
      fail "$binary uses networking symbols"
    fi
  done
fi
[ $bad -eq 0 ] && echo "privacy check passed"
exit $bad
