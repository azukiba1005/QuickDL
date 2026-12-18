import SwiftUI

struct DownloadRowView: View {
    @Bindable var task: DownloadTaskItem
    let queueManager: DownloadQueueManager
    @State private var isShowingLogPopover = false

    var body: some View {
        HStack(spacing: 14) {
            thumbnailView

            VStack(alignment: .leading, spacing: 6) {
                // タイトル & メタ情報
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(task.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    statusBadge
                }

                metadataSubtitle

                progressSection
            }

            actionButtons
        }
        .padding(12)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14))
    }

    private var thumbnailView: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let thumbURL = task.thumbnailURL {
                    AsyncImage(url: thumbURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        default:
                            placeholderThumbnail
                        }
                    }
                } else {
                    placeholderThumbnail
                }
            }
            .frame(width: 112, height: 63)
            .clipShape(.rect(cornerRadius: 8))

            Text(task.options.container.displayName)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.72), in: .rect(cornerRadius: 4))
                .padding(4)
        }
    }

    private var placeholderThumbnail: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.secondary.opacity(0.18),
                    Color.secondary.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: task.options.mode == .audioOnly ? "waveform" : "play.rectangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
        }
    }

    private var metadataSubtitle: some View {
        HStack(spacing: 8) {
            Text(task.options.summaryBadge)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(.quaternary.opacity(0.7), in: .capsule)

            if let resolution = task.resolutionText {
                Text(resolution)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let duration = task.durationString {
                Label(duration, systemImage: "clock")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if let uploader = task.uploader {
                Text(uploader)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        switch task.status {
        case .fetchingInfo, .postProcessing:
            VStack(alignment: .leading, spacing: 3) {
                ProgressView()
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                Text(task.status == .fetchingInfo ? "動画情報を取得しています…" : "映像・音声を結合／変換しています (ffmpeg)…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .downloading, .paused, .queued:
            VStack(alignment: .leading, spacing: 3) {
                if task.status == .downloading && task.isProgressIndeterminate {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                } else {
                    ProgressView(value: task.progress, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(task.status == .paused ? .orange : .accentColor)
                        .controlSize(.small)
                }

                HStack(spacing: 10) {
                    if !task.isProgressIndeterminate {
                        Text(String(format: "%.1f%%", task.progress * 100))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                    }

                    if let bytes = task.formattedByteProgress {
                        Text(bytes)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if !task.speedText.isEmpty {
                        Label(task.speedText, systemImage: "speedometer")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if !task.etaText.isEmpty {
                        Text("残り \(task.etaText)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Spacer()
                }
            }

        case .completed:
            if let path = task.destinationFilePath {
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("ダウンロード完了")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .failed:
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.caption2)
                Text(task.errorMessage ?? "ダウンロード中にエラーが発生しました")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)

                if !task.recentLogs.isEmpty {
                    Button("詳細ログ") {
                        isShowingLogPopover = true
                    }
                    .font(.caption2)
                    .buttonStyle(.link)
                    .popover(isPresented: $isShowingLogPopover, arrowEdge: .bottom) {
                        logPopoverContent
                    }
                }
            }

        case .cancelled:
            Text("キャンセルされました")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var statusBadge: some View {
        let color: Color = switch task.status {
        case .queued: .secondary
        case .fetchingInfo, .downloading, .postProcessing: .accentColor
        case .paused: .orange
        case .completed: .green
        case .failed: .red
        case .cancelled: .secondary
        }

        return Text(task.status.displayLabel)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: .capsule)
    }

    private var actionButtons: some View {
        AdaptiveGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                switch task.status {
                case .queued, .fetchingInfo, .downloading, .postProcessing:
                    Button {
                        queueManager.pause(taskID: task.id)
                    } label: {
                        Image(systemName: "pause.fill")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("一時停止")

                    Button {
                        queueManager.cancel(taskID: task.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("キャンセル")

                case .paused:
                    Button {
                        queueManager.resume(taskID: task.id)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)
                    .help("再開")

                    Button {
                        queueManager.cancel(taskID: task.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("キャンセル")

                case .completed:
                    Button {
                        queueManager.revealInFinder(task: task)
                    } label: {
                        Label("Finderで表示", systemImage: "folder.fill")
                            .labelStyle(.iconOnly)
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)
                    .help("Finderで表示")

                    Button {
                        queueManager.openDownloadedFile(task: task)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("ファイルを開く")

                    Button {
                        queueManager.remove(taskID: task.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("リストから削除")

                case .failed, .cancelled:
                    Button {
                        queueManager.retry(taskID: task.id)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)
                    .help("再試行")

                    Button {
                        queueManager.remove(taskID: task.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("リストから削除")
                }
            }
        }
    }

    private var logPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("yt-dlp 実行ログ")
                .font(.caption.weight(.semibold))
            ScrollView {
                Text(task.recentLogs.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 460, height: 220)
        }
        .padding(12)
    }
}
