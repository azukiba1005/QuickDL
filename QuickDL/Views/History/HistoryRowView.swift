import AppKit
import SwiftUI

struct HistoryRowView: View {
    let record: HistoryRecord
    let onRevealInFinder: () -> Void
    let onOpenFile: () -> Void
    let onCopyURL: () -> Void
    let onRedownload: () -> Void
    let onRemove: () -> Void

    @State private var didCopyURL = false

    var body: some View {
        HStack(spacing: 14) {
            thumbnailView

            VStack(alignment: .leading, spacing: 5) {
                // タイトル & 完了日時
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(record.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    Text(record.formattedCompletedAt)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                // 形式バッジ・ファイルサイズ・投稿者
                HStack(spacing: 8) {
                    Text(record.formatSummary)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(.quaternary.opacity(0.75), in: .capsule)

                    if let size = record.formattedFileSize {
                        Text(size)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let duration = record.durationString {
                        Label(duration, systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let uploader = record.uploader {
                        Text(uploader)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                // 保存先パス & URL
                HStack(spacing: 8) {
                    Image(systemName: record.fileExistsOnDisk ? "doc.fill" : "exclamationmark.folder")
                        .font(.caption2)
                        .foregroundStyle(record.fileExistsOnDisk ? Color.secondary : Color.orange)

                    Text(record.displaySavedPath)
                        .font(.caption2)
                        .foregroundStyle(record.fileExistsOnDisk ? Color.secondary : Color.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(record.savedFilePath)

                    if !record.fileExistsOnDisk {
                        Text("移動/削除済み")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: .capsule)
                    }

                    Spacer(minLength: 4)

                    Text(record.url)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 180, alignment: .trailing)
                        .help(record.url)
                }
            }

            // アクションボタン群
            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: onRevealInFinder) {
                        Label("Finderで表示", systemImage: "folder.fill")
                            .font(.caption.weight(.medium))
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)
                    .help("保存先ファイルをFinderで表示")

                    Button {
                        onCopyURL()
                        didCopyURL = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.6))
                            didCopyURL = false
                        }
                    } label: {
                        Label(
                            didCopyURL ? "コピー済" : "URLコピー",
                            systemImage: didCopyURL ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("元の動画URLをクリップボードにコピー")

                    Button(action: onRedownload) {
                        Label("再DL", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("同じ設定 (\(record.formatSummary)) で再ダウンロード")

                    Button(action: onRemove) {
                        Image(systemName: "xmark")
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("履歴から削除（保存済みファイルは残ります）")
                }
            }
        }
        .padding(12)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14))
        .contextMenu {
            Button("Finderで表示", systemImage: "folder", action: onRevealInFinder)
            if record.fileExistsOnDisk {
                Button("ファイルを開く", systemImage: "play.circle", action: onOpenFile)
            }
            Divider()
            Button("同じ設定で再ダウンロード", systemImage: "arrow.clockwise", action: onRedownload)
            Button("URLをコピー", systemImage: "doc.on.doc", action: onCopyURL)
            if let browserURL = URL(string: record.url) {
                Button("ブラウザで元ページを開く", systemImage: "safari") {
                    NSWorkspace.shared.open(browserURL)
                }
            }
            Divider()
            Button("履歴から削除", systemImage: "trash", role: .destructive, action: onRemove)
        }
    }

    private var thumbnailView: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let thumbURL = record.thumbnailURL {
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

            Text(record.options.container.displayName)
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
            Image(systemName: record.options.mode == .audioOnly ? "waveform" : "play.rectangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
        }
    }
}
