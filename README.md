# Jigsaw

A jigsaw puzzle app for iPad (iPadOS 26 or later), in English and French. No ads, no purchases, no tracking. The pictures come from a library on GitHub; after the first launch the app also works offline.

- 12 to 500 pieces, classic or irregular cut, optional piece rotation
- Thousands of free pictures, a puzzle of the day, and puzzles from your own photos
- Hints, edges-only filter, reference picture, autosave
- Gallery of finished puzzles, best times and milestones

| ![A puzzle just begun](docs/puzzle.jpg) | ![A finished puzzle](docs/finished.jpg) |
|---|---|

The pictures here are samples drawn for the automated tests.

See also the [web version](https://github.com/CrbrGit/ipad-jigsaw-web) and its sister, a [colouring app](https://github.com/CrbrGit/ipad-coloring-web).

## Layout

| Path | Contents |
|---|---|
| `Packages/JigsawCore` | Rules and piece shapes, in plain Swift with no UI |
| `App` | The iPad app: SwiftUI screens, SpriteKit board |
| `shared` | Reusable by other versions, such as a web app: engine spec and test vectors, translations |
| `scripts` | Build, checks and asset tools |

## Building

Needs a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

    scripts/build.sh sim     # build, then check privacy and translations
    scripts/build.sh test    # unit and UI tests in the simulator
    scripts/build.sh ipa     # unsigned build/Jigsaw.ipa for AltStore or SideStore

`scripts/mac.sh '<command>'` syncs the project to a remote Mac and runs a command there.
Engine tests need only the Swift toolchain: `swift test --package-path Packages/JigsawCore`.

## Pictures

The app itself contains none. They come from [ipad-jigsaw-pictures](https://github.com/CrbrGit/ipad-jigsaw-pictures), more than 4,000 of them. The two addresses are fixed in `project.yml`, so that only a new version of the app can change them. Debug builds have none: they never use the network and offer only the player's own photos.

The app looks for new pictures when it is opened. It keeps the large ones likely to be played next, fetches small ones when they come into view, and simply goes on without when there is no connection. It takes no file larger than expected and follows no redirects.

## Adding a language

Add it to `shared/Localizable.xcstrings` and to `CFBundleLocalizations` in `project.yml`.

## Picture credits

Author, source and licence of a picture come from the library and are shown in the app before a puzzle starts, under "About this picture".

## Licence

The code is under the [MIT licence](LICENSE). Pictures are not part of it: each keeps its own licence, shown in the app.
