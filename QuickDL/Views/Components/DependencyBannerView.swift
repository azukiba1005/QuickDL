import AppKit
import SwiftUI

struct DependencyBannerView: View {
    @Bindable var appState: AppState
    @State private var didCopyCommand = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text("必要なコマンドラインツールが見つかりません")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 12) {
                        statusChip(name: "yt-dlp", found: appState.binaryStatus.isYtDlpFound)
                        statusChip(name: "ffmpeg", found: appState.binaryStatus.isFfmpegFound)
                    }

                    Text("Homebrew でインストールするか、設定画面からバイナリのパスを指定してください。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            HStack(spacing: 8) {
                Text(AppConstants.homebrewInstallCommand)
                    .font(.system(.caption, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AppConstants.homebrewInstallCommand, forType: .string)
                    didCopyCommand = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        didCopyCommand = false
                    }
                } label: {
                    Label(
                        didCopyCommand ? "コピーしました" : "コマンドをコピー",
                        systemImage: didCopyCommand ? "checkmark" : "doc.on.doc"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)

                Spacer()

                Button {
                    Task {
                        await appState.refreshBinaries()
                    }
                } label: {
                    Label("再検出", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)

                Button {
                    appState.isShowingSettingsSheet = true
                } label: {
                    Label("パスを指定…", systemImage: "folder.badge.gearshape")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .glassEffect(.regular.tint(.orange.opacity(0.15)), in: .rect(cornerRadius: 14))
    }

    private func statusChip(name: String, found: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: found ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(found ? .green : .red)
            Text("\(name): \(found ? "検出済み" : "未検出")")
        }
        .font(.caption.weight(.medium))
    }
}
