import SwiftUI

struct PlaylistSelectionSheet: View {
    let metadata: PlaylistMetadata
    @State private var options: DownloadOptions
    let onConfirm: ([PlaylistEntry], DownloadOptions) -> Void
    let onCancel: () -> Void

    @State private var selectedIDs: Set<String>
    @State private var searchQuery: String = ""

    init(
        metadata: PlaylistMetadata,
        initialOptions: DownloadOptions,
        onConfirm: @escaping ([PlaylistEntry], DownloadOptions) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.metadata = metadata
        self._options = State(initialValue: initialOptions)
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self._selectedIDs = State(initialValue: Set(metadata.entries.map(\.id)))
    }

    private var filteredEntries: [PlaylistEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return metadata.entries }
        return metadata.entries.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || ($0.uploader?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private var orderedSelectedEntries: [PlaylistEntry] {
        metadata.entries.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // ヘッダー
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(metadata.title)
                            .font(.headline)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            if let uploader = metadata.uploader {
                                Text(uploader)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("全 \(metadata.entries.count) 件中 \(selectedIDs.count) 件を選択中")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.tint)
                                .monospacedDigit()
                        }
                    }

                    Spacer()

                    AdaptiveGlassContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            Button("すべて選択") {
                                for entry in filteredEntries {
                                    selectedIDs.insert(entry.id)
                                }
                            }
                            .adaptiveGlassButton()
                            .controlSize(.small)

                            Button("すべて解除") {
                                for entry in filteredEntries {
                                    selectedIDs.remove(entry.id)
                                }
                            }
                            .adaptiveGlassButton()
                            .controlSize(.small)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("動画タイトルで絞り込み…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 8))
            }
            .padding(16)

            Divider()

            // 動画リスト
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(filteredEntries) { entry in
                        playlistRow(entry)
                    }
                }
                .padding(12)
            }

            Divider()

            // フッター（保存形式クイック切替 + 確定ボタン）
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text("形式:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Picker("コンテナ", selection: $options.container) {
                        Section("動画") {
                            ForEach(ContainerFormat.videoFormats) { format in
                                Text(format.displayName).tag(format)
                            }
                        }
                        Section("音声のみ") {
                            ForEach(ContainerFormat.audioFormats) { format in
                                Text(format.displayName).tag(format)
                            }
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 95)

                    if options.mode == .video {
                        Picker("解像度", selection: $options.resolution) {
                            ForEach(VideoResolution.allCases) { res in
                                Text(res.shortBadge).tag(res)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 95)
                    }
                }

                Spacer()

                Button("キャンセル", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .adaptiveGlassButton()

                Button {
                    onConfirm(orderedSelectedEntries, options)
                } label: {
                    Label(
                        "選択した \(selectedIDs.count) 件をダウンロード",
                        systemImage: "arrow.down.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 4)
                }
                .keyboardShortcut(.defaultAction)
                .adaptiveGlassButton(prominent: true)
                .disabled(selectedIDs.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 660, height: 540)
    }

    private func playlistRow(_ entry: PlaylistEntry) -> some View {
        let isSelected = selectedIDs.contains(entry.id)
        return Button {
            if isSelected {
                selectedIDs.remove(entry.id)
            } else {
                selectedIDs.insert(entry.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)

                Text("#\(entry.index)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 30, alignment: .trailing)

                Group {
                    if let thumb = entry.thumbnailURL {
                        AsyncImage(url: thumb) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            default:
                                Color.secondary.opacity(0.15)
                            }
                        }
                    } else {
                        ZStack {
                            Color.secondary.opacity(0.14)
                            Image(systemName: "play.rectangle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 68, height: 38)
                .clipShape(.rect(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        if let duration = entry.durationString {
                            Label(duration, systemImage: "clock")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        if let uploader = entry.uploader {
                            Text(uploader)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.05))
            )
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
