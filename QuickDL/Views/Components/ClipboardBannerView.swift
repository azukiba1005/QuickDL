import SwiftUI

struct ClipboardBannerView: View {
    let detectedURL: String
    let audioFormatName: String
    let onDownloadVideo: () -> Void
    let onDownloadAudio: () -> Void
    let onFillInput: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.tint)
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 1) {
                Text("クリップボードのURLを検知")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(detectedURL)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: onDownloadVideo) {
                        Label("動画で即DL", systemImage: "film.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)

                    Button(action: onDownloadAudio) {
                        Label(audioFormatName, systemImage: "waveform")
                            .font(.caption.weight(.medium))
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)

                    Button(action: onFillInput) {
                        Text("入力欄へ")
                            .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                }
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("閉じる")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 12), tint: .accentColor.opacity(0.08))
    }
}
