import AppKit
import SwiftUI

struct DependencyBannerView: View {
    @Bindable var appState: AppState
    @State private var didCopyCommand = false

    private var installer: ManagedToolInstaller {
        appState.toolInstaller
    }

    var body: some View {
        if installer.isInstalling {
            installingBanner
        } else {
            missingOrFailedBanner
        }
    }

    private var installingBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ProgressView()
                    .controlSize(.small)

                VStack(alignment: .leading, spacing: 4) {
                    Text(installer.phase.statusText)
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 12) {
                        statusChip(name: "yt-dlp", found: appState.binaryStatus.isYtDlpFound)
                        statusChip(name: "ffmpeg", found: appState.binaryStatus.isFfmpegFound)
                    }
                }

                Spacer()

                Button("キャンセル") {
                    installer.cancel()
                }
                .adaptiveGlassButton()
                .controlSize(.small)
            }

            if let fraction = installer.phase.progressFraction {
                ProgressView(value: fraction, total: 1.0)
                    .progressViewStyle(.linear)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }

            Text("Python や Homebrew の事前導入は不要です。アプリ専用フォルダへスタンドアロン版を自動配置しています。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14), tint: .accentColor.opacity(0.10))
    }

    private var missingOrFailedBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text("必要なコマンドラインツールが未セットアップです")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 12) {
                        statusChip(name: "yt-dlp", found: appState.binaryStatus.isYtDlpFound)
                        statusChip(name: "ffmpeg", found: appState.binaryStatus.isFfmpegFound)
                    }

                    if case .failed(let errorMessage) = installer.phase {
                        Text("自動取得エラー: \(errorMessage)")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else {
                        Text("「自動セットアップを再試行」をクリックするか、設定画面からバイナリのパスを指定してください。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            HStack(spacing: 8) {
                Button {
                    Task {
                        await appState.autoInstallMissingBinaries()
                    }
                } label: {
                    Label("自動セットアップを再試行", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                }
                .adaptiveGlassButton(prominent: true)
                .controlSize(.small)

                Button {
                    appState.isShowingSettingsSheet = true
                } label: {
                    Label("手動でパスを指定…", systemImage: "folder.badge.gearshape")
                        .font(.caption.weight(.medium))
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Button {
                    Task {
                        await appState.refreshBinaries()
                    }
                } label: {
                    Label("再検出", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Spacer()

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
                        didCopyCommand ? "コピー済" : "brewコマンド",
                        systemImage: didCopyCommand ? "checkmark" : "terminal"
                    )
                    .font(.caption)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help(AppConstants.homebrewInstallCommand)
            }
        }
        .padding(14)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14), tint: .orange.opacity(0.15))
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
