import AppKit
import SwiftUI

struct UpdatePromptSheet: View {
    @Bindable var appState: AppState
    let release: UpdateRelease

    @Environment(\.dismiss) private var dismiss
    @State private var phase: UpdatePhase = .idle
    @State private var updater: AppUpdater?
    @State private var updateTask: Task<Void, Never>?
    @State private var isConfirmingInterruptActiveDownloads = false

    private var currentVersionText: String {
        UpdateChecker.normalizedVersion(AppConstants.currentVersion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // ヘッダー
            HStack(alignment: .center, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .clipShape(.rect(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 5) {
                    Text("\(AppConstants.appName) の新しいバージョンが利用可能です")
                        .font(.headline)

                    HStack(spacing: 6) {
                        Text("v\(currentVersionText)")
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: .capsule)

                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)

                        Text("v\(release.version)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: .capsule)

                        Spacer()

                        Link("GitHub で表示", destination: release.pageURL)
                            .font(.caption)
                    }
                }
            }

            // リリースノート
            VStack(alignment: .leading, spacing: 6) {
                Text("リリースノート")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    releaseNotesContent
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 10))
            }

            statusBanner

            Divider()

            // フッターボタン
            HStack(spacing: 10) {
                Button("このバージョンをスキップ") {
                    appState.settings.skippedUpdateVersion = UpdateChecker.normalizedVersion(release.version)
                    closeSheet()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .disabled(phase.isBusy)

                Spacer()

                switch phase {
                case .downloading:
                    Button("キャンセル") {
                        cancelActiveUpdate()
                    }
                    .adaptiveGlassButton()

                case .extractingAndVerifying, .installing:
                    EmptyView()

                case .missingDmg:
                    Button("閉じる") {
                        closeSheet()
                    }
                    .adaptiveGlassButton()

                    Button("リリースページを開く") {
                        NSWorkspace.shared.open(release.pageURL)
                        closeSheet()
                    }
                    .adaptiveGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)

                case .permissionFallback(let stagedPath, _):
                    Button("Finderで再表示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: stagedPath)])
                    }
                    .adaptiveGlassButton()

                    Button("閉じる") {
                        closeSheet()
                    }
                    .adaptiveGlassButton(prominent: true)

                case .idle, .failed:
                    Button("後で") {
                        closeSheet()
                    }
                    .keyboardShortcut(.cancelAction)
                    .adaptiveGlassButton()

                    Button {
                        requestStartUpdate()
                    } label: {
                        Label("今すぐアップデート", systemImage: "arrow.down.circle.fill")
                            .padding(.horizontal, 4)
                    }
                    .keyboardShortcut(.defaultAction)
                    .adaptiveGlassButton(prominent: true)
                }
            }
        }
        .padding(18)
        .frame(width: 540, height: 440)
        .onDisappear {
            cancelActiveUpdate()
        }
        .alert(
            "進行中のダウンロードがあります",
            isPresented: $isConfirmingInterruptActiveDownloads
        ) {
            Button("中断して今すぐアップデート", role: .destructive) {
                beginUpdateNow()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("現在 \(appState.queueManager.activeDownloadCount) 件のダウンロードが進行中です。アップデートを実行するとアプリが再起動され、進行中のタスクは中断されます。")
        }
    }

    @ViewBuilder
    private var releaseNotesContent: some View {
        let raw = release.releaseNotes ?? "変更内容の詳細は GitHub リリースページをご確認ください。"
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(raw.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    Spacer().frame(height: 2)
                } else if trimmed.hasPrefix("### ") {
                    inlineMarkdownText(String(trimmed.dropFirst(4)))
                        .font(.subheadline.weight(.bold))
                        .padding(.top, 2)
                } else if trimmed.hasPrefix("## ") {
                    inlineMarkdownText(String(trimmed.dropFirst(3)))
                        .font(.headline)
                        .padding(.top, 4)
                } else if trimmed.hasPrefix("# ") {
                    inlineMarkdownText(String(trimmed.dropFirst(2)))
                        .font(.title3.weight(.bold))
                        .padding(.top, 4)
                } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                            .foregroundStyle(.tint)
                        inlineMarkdownText(String(trimmed.dropFirst(2)))
                            .font(.callout)
                    }
                } else {
                    inlineMarkdownText(line)
                        .font(.callout)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inlineMarkdownText(_ text: String) -> Text {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: text, options: opts) {
            return Text(attributed)
        }
        return Text(text)
    }

    @ViewBuilder
    private var statusBanner: some View {
        switch phase {
        case .idle:
            EmptyView()

        case .downloading(let progress, let received, let expected):
            VStack(alignment: .leading, spacing: 5) {
                if expected > 0 {
                    ProgressView(value: progress, total: 1.0)
                        .progressViewStyle(.linear)
                    Text("DMG をダウンロード中… \(Int((progress * 100).rounded()))% (\(DownloadTaskItem.formatByteCount(received)) / \(DownloadTaskItem.formatByteCount(expected)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                    Text("DMG をダウンロード中… (\(DownloadTaskItem.formatByteCount(received)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

        case .extractingAndVerifying:
            VStack(alignment: .leading, spacing: 5) {
                ProgressView()
                    .progressViewStyle(.linear)
                Text("DMG を検証・展開しています…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .installing:
            VStack(alignment: .leading, spacing: 5) {
                ProgressView()
                    .progressViewStyle(.linear)
                Text("新しいバージョンへ置き換えて再起動しています…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .missingDmg:
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("このリリースには .dmg アセットが含まれていません。GitHub リリースページから手動でダウンロードしてください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 8))

        case .permissionFallback(_, let message):
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.questionmark")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 8))

        case .failed(let detail):
            HStack(spacing: 8) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                Text("アップデート失敗: \(detail)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                Spacer()
                Button("GitHubを開く") {
                    NSWorkspace.shared.open(release.pageURL)
                }
                .controlSize(.small)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.10), in: .rect(cornerRadius: 8))
        }
    }

    private func requestStartUpdate() {
        guard !phase.isBusy else { return }
        if release.dmgURL == nil {
            phase = .missingDmg
            return
        }
        if appState.queueManager.activeDownloadCount > 0 {
            isConfirmingInterruptActiveDownloads = true
        } else {
            beginUpdateNow()
        }
    }

    private func beginUpdateNow() {
        guard !phase.isBusy else { return }
        let runner = AppUpdater()
        self.updater = runner
        self.updateTask = Task {
            await runner.performUpdate(
                release: release,
                onPhase: { nextPhase in
                    Task { @MainActor in
                        self.phase = nextPhase
                    }
                },
                onReadyToTerminate: { [appState] in
                    self.phase = .installing
                    appState.executeUpdateTermination()
                }
            )
            await MainActor.run {
                guard !appState.isTerminatingForUpdate else { return }
                self.updater = nil
                self.updateTask = nil
            }
        }
    }

    private func cancelActiveUpdate() {
        guard !appState.isTerminatingForUpdate, phase != .installing else {
            return
        }
        updater?.cancel()
        updateTask?.cancel()
        updater = nil
        updateTask = nil
        if phase.isBusy {
            phase = .idle
        }
    }

    private func closeSheet() {
        cancelActiveUpdate()
        appState.activeUpdateRelease = nil
        dismiss()
    }
}
