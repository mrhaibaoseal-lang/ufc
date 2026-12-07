import SwiftUI

/// 設計系統（v0.8 介面改版）：固定深色，品牌紅只給直播與主要按鈕，金色給冠軍與收藏。
extension Color {
    /// 背景 #0B0B0D
    static let octBG = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0D / 255)
    /// 卡片 #16161A
    static let octCard = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x1A / 255)
    /// 卡片內層、次要按鈕 #202026
    static let octCard2 = Color(red: 0x20 / 255, green: 0x20 / 255, blue: 0x26 / 255)
    /// 品牌紅：直播中、主要按鈕 #E10600
    static let octRed = Color(red: 0xE1 / 255, green: 0x06 / 255, blue: 0x00 / 255)
    /// 紅方 #FF5A5F
    static let cornerRed = Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x5F / 255)
    /// 藍方 #4C8DFF
    static let cornerBlue = Color(red: 0x4C / 255, green: 0x8D / 255, blue: 0xFF / 255)
    /// 舊名稱，等同藍方
    static let octBlue = cornerBlue
    /// 金：冠軍、收藏、勝方 #D4AF37
    static let octGold = Color(red: 0xD4 / 255, green: 0xAF / 255, blue: 0x37 / 255)
    /// 勝場：系統綠
    static let octWin = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    /// 文字層級：主要白、次要 64%、說明 42%；分隔線 9%
    static let ink2 = Color.white.opacity(0.64)
    static let ink3 = Color.white.opacity(0.42)
    static let hairline = Color.white.opacity(0.09)
}

extension Font {
    /// 壓縮粗體：只用在賽事名與大數字
    static func octHeavy(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.condensed)
    }
}

/// 4 點網格的間距與圓角
enum Space {
    static let screen: CGFloat = 16
    static let cardPad: CGFloat = 16
    static let gap: CGFloat = 12
    static let section: CGFloat = 28
    static let bigRadius: CGFloat = 24
    static let rowRadius: CGFloat = 16
}
