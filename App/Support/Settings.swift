import SwiftUI

enum SettingKey {
    static let sounds = "sounds"
    /// Whatever the system asks for: the game is dull without them.
    static let animations = "animations"
    static let showTimer = "showTimer"
    static let table = "table"
    static let pieceCount = "pieceCount"
    static let cutStyle = "cutStyle"
    static let rotates = "rotates"
    static let daily = "daily"
    static let recent = "recentPictures"
    static let hidesFinished = "hidesFinished"
}

/// Table surface behind the puzzle.
enum TableStyle: String, CaseIterable, Identifiable {
    case slate, felt, navy, plum, oak, linen
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .slate: "Slate"
        case .felt: "Green Felt"
        case .navy: "Navy"
        case .plum: "Plum"
        case .oak: "Oak"
        case .linen: "Linen"
        }
    }

    var uiColor: UIColor {
        switch self {
        case .slate: UIColor(red: 0.25, green: 0.27, blue: 0.30, alpha: 1)
        case .felt: UIColor(red: 0.13, green: 0.33, blue: 0.24, alpha: 1)
        case .navy: UIColor(red: 0.11, green: 0.17, blue: 0.31, alpha: 1)
        case .plum: UIColor(red: 0.28, green: 0.16, blue: 0.29, alpha: 1)
        case .oak: UIColor(red: 0.53, green: 0.38, blue: 0.24, alpha: 1)
        case .linen: UIColor(red: 0.83, green: 0.79, blue: 0.71, alpha: 1)
        }
    }

    var color: Color { Color(uiColor: uiColor) }
}

enum TimeText {
    /// 4:05 or 1:02:03.
    static func clock(_ seconds: Double) -> String {
        let whole = Duration.seconds(Int(seconds))
        return seconds >= 3600
            ? whole.formatted(.time(pattern: .hourMinuteSecond))
            : whole.formatted(.time(pattern: .minuteSecond))
    }
}
