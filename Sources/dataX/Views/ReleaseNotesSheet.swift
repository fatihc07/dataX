import SwiftUI

public struct ReleaseNotesSheet: View {
    @Environment(\.dismiss) var dismiss

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(DataXTheme.emerald)
                        .frame(width: 28, height: 28)
                        .shadow(color: DataXTheme.emerald.opacity(0.5), radius: 8)
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DataXTheme.emeraldTextOnFill)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("dataX SQL Studio — Sürüm Notları")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(DataXTheme.textPrimary)
                    Text("Aktif Sürüm: v\(AppRelease.currentVersion) (Build \(AppRelease.buildNumber))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)
                }

                Spacer()

                Button("Kapat") { dismiss() }
                    .buttonStyle(ObsidianGhostButtonStyle())
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(AppRelease.history) { entry in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("v\(entry.version)")
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(DataXTheme.emeraldTextOnFill)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(DataXTheme.emerald, in: Capsule())

                                Text(entry.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(DataXTheme.textPrimary)

                                Spacer()

                                Text(entry.date)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(DataXTheme.textMuted)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(entry.highlights, id: \.self) { bullet in
                                    HStack(alignment: .top, spacing: 8) {
                                        Circle()
                                            .fill(DataXTheme.emerald)
                                            .frame(width: 5, height: 5)
                                            .padding(.top, 6)
                                        Text(bullet)
                                            .font(.system(size: 12))
                                            .foregroundStyle(DataXTheme.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .obsidianCard(cornerRadius: 11, highlighted: entry.version == AppRelease.currentVersion)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 600, height: 470)
        .background(DataXTheme.bgDeep)
    }
}
