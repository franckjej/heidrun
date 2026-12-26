import AppKit
import CommonTools
import SwiftUI

/// A tinted outline symbol on a dark rounded tile, as System Settings marks its rows.
struct SettingsIcon: View {
    static let rowSize: CGFloat = 24
    static let headerSize: CGFloat = 36

    let symbol: String
    let tint: SettingsTint
    var size: CGFloat = Self.rowSize

    @Environment(\.colorScheme) private var colorScheme

    private static let tileColor = Color(light: Color(white: 0.16), dark: Color.black)

    /// Thin strokes read as milky on a small charcoal tile.
    private var isHeavy: Bool {
        colorScheme == .light && size < Self.headerSize
    }

    /// Wide symbols shrink so they never touch the tile's edge.
    private var glyphPointSize: CGFloat {
        let requested = size * 0.6
        let configuration = NSImage.SymbolConfiguration(
            pointSize: requested,
            weight: isHeavy ? .semibold : .medium
        )
        guard let measured = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)?.size else { return requested }
        let longestSide = max(measured.width, measured.height)
        let room = size * 0.74
        return longestSide > room ? requested * room / longestSide : requested
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: glyphPointSize, weight: isHeavy ? .semibold : .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint.color)
            .frame(width: size, height: size)
            .background(Self.tileColor, in: tile)
            .overlay(tile.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .accessibilityHidden(true)
    }
}
