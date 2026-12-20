import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var quickURLText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // ヘッダー
            HStack {
                Label(AppConstants.appName, systemImage: "arrow.down.circle.fill")
                    .font(.subheadline.weight(.bold))

                Spacer()

                if let cookieBadge = appState.settings.cookieBrowser.shortBadge {
                    Text("Cookie: \(cookieBadge)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: .capsule)
                }
            }

            // クイックURL入力 & ペースト即DL
            HStack(spacing: 6) {
                TextField("URLをペーストして Enter…", text: $quickURLText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit {
                        triggerQuickDownload(audioOnly: false)
                    }

                Button {
                    if let str = NSPasteboard.general.string(forType: .string)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !str.isEmpty {
                        quickURLText = str
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("クリップボードから貼り付け")
            }

            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        triggerQuickDownload(audioOnly: false)
                    } label: {
                        Label("動画 (MP4 4K)", systemImage: "film.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)

                    Button {
                        triggerQuickDownload(audioOnly: true)
                    } label: {
                        Label("音声 (\(appState.settings.quickAudioFormat.displayName))", systemImage: "waveform")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                }
            }

            Divider()

            // 進行中・直近のタスク（最大4件）
            if appState.queueManager.tasks.isEmpty {
                Text("現在ダウンロード中の項目はありません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.queueManager.tasks.prefix(4)) { task in
                        miniTaskRow(task)
                    }
                }
            }

            Divider()

            // フッターメニュー
            HStack(spacing: 6) {
                Button {
                    appState.activeSection = .queue
                    openMainWindow()
                } label: {
                    Label("メイン画面", systemImage: "macwindow")
                        .font(.caption.weight(.medium))
                }
                .adaptiveGlassButton()
                .controlSize(.small)

                Button {
                    appState.activeSection = .history
                    openMainWindow()
                } label: {
                    Label("履歴", systemImage: "clock.arrow.circlepath")
                        .font(.caption)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("ダウンロード履歴を開く")

                Button {
                    appState.openDownloadDirectoryInFinder()
                } label: {
                    Image(systemName: "folder")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("保存先フォルダを開く")

                Button {
                    Task {
                        await appState.checkForUpdates(userInitiated: true)
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(appState.isCheckingForUpdates)
                .help("アップデートを確認…")

                Button {
                    appState.openHelpWindow {
                        openWindow(id: "help")
                    }
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("\(AppConstants.appName) ヘルプを開く")

                Spacer()

                Button("終了") {
                    NSApplication.shared.terminate(nil)
                }
                .font(.caption)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            appState.requestOpenMainWindow = {
                openWindow(id: "main")
            }
            appState.requestOpenHelpWindow = {
                openWindow(id: "help")
            }
        }
    }

    private func triggerQuickDownload(audioOnly: Bool) {
        var target = quickURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.isEmpty,
           let clip = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           DownloadQueueManager.isValidSupportedURL(clip) {
            target = clip
        }
        guard DownloadQueueManager.isValidSupportedURL(target) else { return }

        if PlaylistService.classifyURL(target) == .purePlaylist {
            openMainWindow()
            appState.urlInput = target
            Task {
                await appState.openPlaylistSelector(
                    urlOverride: target,
                    preferredOptions: audioOnly ? .quickAudio(format: appState.settings.quickAudioFormat) : .defaultVideo4K
                )
            }
            quickURLText = ""
            return
        }

        if audioOnly {
            appState.submitQuickAudio(urlOverride: target)
        } else {
            appState.submitQuickVideo(urlOverride: target)
        }
        quickURLText = ""
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func miniTaskRow(_ task: DownloadTaskItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(task.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer()
                if task.status == .completed {
                    Button {
                        appState.queueManager.revealInFinder(task: task)
                    } label: {
                        Image(systemName: "folder.fill")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .help("Finderで表示")
                } else {
                    Text(task.status.displayLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if task.status == .downloading || task.status == .fetchingInfo || task.status == .postProcessing {
                ProgressView(value: task.progress, total: 1.0)
                    .progressViewStyle(.linear)
                    .controlSize(.mini)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
    }
}
