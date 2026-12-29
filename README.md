# Jigsaw

A jigsaw puzzle app for iPad (iPadOS 26 or later), in English and French. No ads, no purchases, no tracking, no internet connection.

- 12 to 500 pieces, classic or irregular cut, optional piece rotation
- 67 bundled pictures, a puzzle of the day, and puzzles from your own photos
- Hints, sorting trays, edges-only filter, reference picture, autosave
- Gallery of finished puzzles, best times and milestones

## Layout

| Path | Contents |
|---|---|
| `Packages/JigsawCore` | Rules and piece shapes, in plain Swift with no UI |
| `App` | The iPad app: SwiftUI screens, SpriteKit board |
| `shared` | Reusable by other versions, such as a web app: engine spec and test vectors, pictures, translations |
| `scripts` | Build, checks and asset tools |

## Building

Needs a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

    scripts/build.sh sim     # build, then check privacy and translations
    scripts/build.sh test    # unit and UI tests in the simulator
    scripts/build.sh ipa     # unsigned build/Jigsaw.ipa for AltStore or SideStore

`scripts/mac.sh '<command>'` syncs the project to a remote Mac and runs a command there.
Engine tests need only the Swift toolchain: `swift test --package-path Packages/JigsawCore`.

## Adding a picture

    scripts/import_pictures.py --add photo.jpg --id lake-dawn --category nature \
        --en "Lake at Dawn" --fr "Lac à l'aube" --author "Your Name" --license "CC0"

## Adding a language

Add it to `shared/Localizable.xcstrings`, to `CFBundleLocalizations` in `project.yml`, and to the titles in `shared/picture-sources.json`.

## Picture credits

Every picture's author, source and licence is in `shared/catalog.json` and shown in the app under Settings.
Photos and artworks are CC0. NASA pictures follow NASA's media guidelines and are not covered by the code's licence.
