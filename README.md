# Jigsaw

A jigsaw puzzle app for iPad (iPadOS 26 or later), in English and French. No ads, no purchases, no tracking. The pictures come from a library on your own server; after the first launch the app also works offline.

- 12 to 500 pieces, classic or irregular cut, optional piece rotation
- Pictures from your server, a puzzle of the day, and puzzles from your own photos
- Hints, edges-only filter, reference picture, autosave
- Gallery of finished puzzles, best times and milestones

| ![A puzzle just begun](docs/puzzle.jpg) | ![A finished puzzle](docs/finished.jpg) |
|---|---|

The pictures here are samples drawn for the automated tests.

See also the [web version](https://github.com/CrbrGit/ipad-jigsaw-web), which also makes the picture library, and its sister, a [colouring app](https://github.com/CrbrGit/ipad-coloring-web).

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

The app itself contains none. Set `LIBRARY_URL` when building the ipa, for example `LIBRARY_URL=https://example.org/puzzle/library/ scripts/build.sh ipa`; the GitHub workflow `App`, started with `ipa`, takes it from the secret of that name and puts the ipa into a draft release, since the address can be read from it. The library is the folder made by the web version's `library/` program. The app looks for new pictures when it is opened, keeps all small ones and the large ones likely to be played next, and simply goes on without when the server is down. **Without an address the app never uses the network and offers only the player's own photos.**

## Adding a language

Add it to `shared/Localizable.xcstrings` and to `CFBundleLocalizations` in `project.yml`.

## Picture credits

Author, source and licence of a picture come from the library and are shown in the app before a puzzle starts, under "About this picture".

## Licence

The code is under the [MIT licence](LICENSE). Pictures are not part of it: each keeps its own licence, shown in the app.
