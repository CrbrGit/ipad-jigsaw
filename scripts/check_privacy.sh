#!/usr/bin/env bash
# Fails if the app could talk to a network, track, or pull in third-party code.
# Usage: scripts/check_privacy.sh [path/to/Jigsaw.app]
set -euo pipefail
cd "$(dirname "$0")/.."
bad=0
fail() { echo "FAIL: $1"; bad=1; }

patterns='URLSession|URLRequest|NWConnection|NWListener|NWBrowser|import Network|CFSocket|CFStream|WKWebView|WebKit|SafariServices|AsyncImage|StoreKit|AdSupport|AppTrackingTransparency|AdServices|CloudKit|GameKit|MultipeerConnectivity|Analytics|Firebase|Data\(contentsOf: *URL\(string'
if grep -rnE "$patterns" App Packages/JigsawCore/Sources --include='*.swift' | grep -v 'cloudKitDatabase: .none'; then
  fail "networking, store or tracking API in the sources"
fi
if grep -nE '^ *(url|github):' project.yml || grep -n '\.package(' Packages/JigsawCore/Package.swift; then
  fail "third-party package"
fi
grep -q 'NSPrivacyTracking</key>' App/PrivacyInfo.xcprivacy || fail "privacy manifest incomplete"

if [ $# -gt 0 ]; then
  app=$1
  [ -f "$app/PrivacyInfo.xcprivacy" ] || fail "privacy manifest not in the app"
  if [ -d "$app/Frameworks" ] && [ -n "$(ls "$app/Frameworks")" ]; then ls "$app/Frameworks"; fail "embedded frameworks"; fi
  for binary in "$app/Jigsaw" "$app"/*.dylib; do
    [ -f "$binary" ] || continue
    if otool -L "$binary" | grep -E '/(Network|CFNetwork|WebKit|SafariServices|StoreKit|AdSupport|AppTrackingTransparency|AdServices|CloudKit|GameKit|MultipeerConnectivity)\.framework'; then
      fail "$binary links a networking or store framework"
    fi
    if nm -u "$binary" 2>/dev/null | grep -E '_OBJC_CLASS_\$_NSURL(Session|Connection|Request)|_nw_connection_create|_getaddrinfo|_CFSocketCreate'; then
      fail "$binary uses networking symbols"
    fi
  done
fi
[ $bad -eq 0 ] && echo "privacy check passed"
exit $bad
