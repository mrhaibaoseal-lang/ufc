import SwiftUI

extension Color {
    static let octBG = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0D / 255)
    static let octCard = Color(red: 0x1A / 255, green: 0x1A / 255, blue: 0x1F / 255)
    static let octRed = Color(red: 0xD2 / 255, green: 0x0A / 255, blue: 0x0A / 255)
    static let octBlue = Color(red: 0x1E / 255, green: 0x5B / 255, blue: 0xD8 / 255)
    static let octGold = Color(red: 0xC9 / 255, green: 0xA2 / 255, blue: 0x27 / 255)
}

extension Font {
    static func octHeavy(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.condensed)
    }
}
