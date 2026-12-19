import SwiftUI
import AppKit

/// Dark Obsidian + Neon Emerald design system inspired by modern developer studios.
public enum DataXTheme {
    // Core Obsidian Surfaces
    public static let bgDeep       = Color(red: 0.035, green: 0.043, blue: 0.039) // #090B0A
    public static let bgSurface    = Color(red: 0.067, green: 0.082, blue: 0.075) // #111513
    public static let bgElevated   = Color(red: 0.094, green: 0.114, blue: 0.102) // #181D1A
    public static let bgHover      = Color(red: 0.118, green: 0.145, blue: 0.129) // #1E2521

    // Borders
    public static let border       = Color(red: 0.145, green: 0.176, blue: 0.157) // #252D28
    public static let borderBright = Color(red: 0.20,  green: 0.25,  blue: 0.22)

    // Primary Neon Emerald Accent
    public static let emerald      = Color(red: 0.063, green: 0.949, blue: 0.529) // #10F287
    public static let emeraldMid   = Color(red: 0.086, green: 0.800, blue: 0.467) // #16CC77
    public static let emeraldSoft  = Color(red: 0.063, green: 0.949, blue: 0.529).opacity(0.14)
    public static let emeraldTextOnFill = Color(red: 0.025, green: 0.08, blue: 0.045)

    // Secondary Accents (matching syntax & badges)
    public static let amber        = Color(red: 0.95, green: 0.72, blue: 0.30)
    public static let danger       = Color(red: 0.96, green: 0.36, blue: 0.38)

    // Text Hierarchy
    public static let textPrimary   = Color(red: 0.945, green: 0.961, blue: 0.953) // #F1F5F3
    public static let textSecondary = Color(red: 0.565, green: 0.608, blue: 0.584) // #909B95
    public static let textMuted     = Color(red: 0.345, green: 0.384, blue: 0.365) // #58625D

    // NSColor equivalents for AppKit NSTableView / NSTextView
    public static let nsBgDeep     = NSColor(red: 0.035, green: 0.043, blue: 0.039, alpha: 1)
    public static let nsBgSurface  = NSColor(red: 0.067, green: 0.082, blue: 0.075, alpha: 1)
    public static let nsBgAltRow   = NSColor(red: 0.082, green: 0.098, blue: 0.090, alpha: 1)
    public static let nsBorder     = NSColor(red: 0.145, green: 0.176, blue: 0.157, alpha: 1)
    public static let nsEmerald    = NSColor(red: 0.063, green: 0.949, blue: 0.529, alpha: 1)
    public static let nsAmber      = NSColor(red: 0.95,  green: 0.72,  blue: 0.30,  alpha: 1)
    public static let nsTextPrimary   = NSColor(red: 0.945, green: 0.961, blue: 0.953, alpha: 1)
    public static let nsTextSecondary = NSColor(red: 0.565, green: 0.608, blue: 0.584, alpha: 1)
    public static let nsTextMuted     = NSColor(red: 0.345, green: 0.384, blue: 0.365, alpha: 1)
}

// MARK: - Reusable Styled Components

public struct EmeraldPrimaryButtonStyle: ButtonStyle {
    public var isDestructive: Bool = false

    public func makeBody(configuration: Configuration) -> some View {
        let fill = isDestructive ? DataXTheme.danger : DataXTheme.emerald
        let fg = isDestructive ? Color.white : DataXTheme.emeraldTextOnFill
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(fill.opacity(configuration.isPressed ? 0.82 : 1.0))
            )
            .shadow(color: fill.opacity(0.32), radius: configuration.isPressed ? 3 : 8, y: 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

public struct ObsidianGhostButtonStyle: ButtonStyle {
    public var isActive: Bool = false

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isActive ? DataXTheme.emerald : DataXTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isActive ? DataXTheme.emeraldSoft : (configuration.isPressed ? DataXTheme.bgHover : DataXTheme.bgElevated))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isActive ? DataXTheme.emerald.opacity(0.45) : DataXTheme.border, lineWidth: 1)
            )
    }
}

public struct KeycapBadge: View {
    public let label: String
    public var accent: Bool = true

    public var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(accent ? DataXTheme.emeraldTextOnFill : DataXTheme.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5)
                    .fill(accent ? DataXTheme.emerald : DataXTheme.bgElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5)
                    .stroke(accent ? DataXTheme.emerald.opacity(0.6) : DataXTheme.border, lineWidth: 1)
            )
    }
}

public struct EmeraldStatusPill: View {
    public let text: String
    public var isError: Bool = false

    public var body: some View {
        let color = isError ? DataXTheme.danger : DataXTheme.emerald
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .shadow(color: color.opacity(0.8), radius: 4)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.12), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.28), lineWidth: 1))
    }
}

public struct ObsidianCardModifier: ViewModifier {
    public var cornerRadius: CGFloat = 12
    public var highlighted: Bool = false

    public func body(content: Content) -> some View {
        content
            .background(DataXTheme.bgSurface, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(highlighted ? DataXTheme.emerald.opacity(0.45) : DataXTheme.border, lineWidth: 1)
            )
    }
}

public extension View {
    func obsidianCard(cornerRadius: CGFloat = 12, highlighted: Bool = false) -> some View {
        modifier(ObsidianCardModifier(cornerRadius: cornerRadius, highlighted: highlighted))
    }
}
