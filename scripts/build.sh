#!/usr/bin/env bash
# Runs on a Mac with Xcode 27.
#   scripts/build.sh sim          build for the simulator and run all static checks
#   scripts/build.sh test [name]  unit and UI tests; name is a simulator, default "iPad Pro 13-inch (M5)";
#                                 set SIMULATOR_OS to choose its version
#   scripts/build.sh ipa          unsigned build/Jigsaw.ipa for AltStore or SideStore
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
common=(-project Jigsaw.xcodeproj -scheme Jigsaw -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO)
quiet() { xcodebuild "$@" -quiet; }

case "${1:-sim}" in
  sim)
    quiet build-for-testing "${common[@]}" -destination 'generic/platform=iOS Simulator'
    app=build/dd/Build/Products/Debug-iphonesimulator/Jigsaw.app
    scripts/check_privacy.sh "$app"
    python3 scripts/check_strings.py build/dd/Build/Intermediates.noindex
    ;;
  test)
    device=${2:-iPad Pro 13-inch (M5)}
    only=()
    [ -n "${3:-}" ] && only=(-only-testing:"$3")
    out="build/$(echo "$device-${3:-all}" | tr -c 'A-Za-z0-9\n' '_').xcresult"
    rm -rf "$out"
    set +e
    xcodebuild test-without-building "${common[@]}" -destination "platform=iOS Simulator,name=$device${SIMULATOR_OS:+,OS=$SIMULATOR_OS}" \
      -resultBundlePath "$out" ${only[@]+"${only[@]}"} | grep --line-buffered -E '^(Test|✔|✘|◇ Test run|\*\*)|error:|failed|passed'
    status=${PIPESTATUS[0]}
    set -e
    xcrun xcresulttool get test-results summary --path "$out" | grep -E '"(result|passedTests|failedTests|skippedTests)"'
    exit "$status"
    ;;
  ipa)
    rm -rf build/Jigsaw.xcarchive build/Payload build/Jigsaw.ipa
    quiet archive "${common[@]}" -configuration Release -destination 'generic/platform=iOS' -archivePath build/Jigsaw.xcarchive
    for key in LibraryURL LibraryLargeURL; do
      found=$(/usr/libexec/PlistBuddy -c "Print :$key" build/Jigsaw.xcarchive/Products/Applications/Jigsaw.app/Info.plist)
      case "$found" in https://*/) echo "$key: $found" ;; *) echo "$key is not in the app" >&2; exit 1 ;; esac
    done
    scripts/check_privacy.sh build/Jigsaw.xcarchive/Products/Applications/Jigsaw.app
    cp -R build/Jigsaw.xcarchive/Products/Applications build/Payload
    (cd build && zip -qry Jigsaw.ipa Payload -x '*.DS_Store' && rm -rf Payload)
    ls -l build/Jigsaw.ipa
    ;;
  *) echo "Unknown command: $1" >&2; exit 2 ;;
esac
