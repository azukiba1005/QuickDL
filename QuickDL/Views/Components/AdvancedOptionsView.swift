import SwiftUI

struct AdvancedOptionsView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. コンテナ選択（動画 / 音声）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Label("フォーマット", systemImage: "film.stack")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(appState.advancedOptions.mode.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                }

                HStack(spacing: 6) {
                    Text("動画")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    ForEach(ContainerFormat.videoFormats) { format in
                        containerButton(format)
                    }

                    Divider()
                        .frame(height: 16)
                        .padding(.horizontal, 4)

                    Text("音声")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    ForEach(ContainerFormat.audioFormats) { format in
                        containerButton(format)
                    }

                    Spacer()
                }
            }

            // 2. 解像度・映像コーデック（動画選択時のみ表示）
            if appState.advancedOptions.mode == .video {
                Divider().opacity(0.4)

                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Label("解像度", systemImage: "sparkles.tv")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Picker("解像度", selection: $appState.advancedOptions.resolution) {
                            ForEach(VideoResolution.allCases) { res in
                                Text(res.displayName).tag(res)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 155)
                    }

                    HStack(spacing: 6) {
                        Label("映像コーデック", systemImage: "cpu")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Picker("映像コーデック", selection: $appState.advancedOptions.videoCodec) {
                            ForEach(VideoCodecPreference.allCases) { codec in
                                Text(codec.displayName).tag(codec)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(minWidth: 235)
                        .fixedSize()
                    }

                    Spacer()
                }
            }

            Divider().opacity(0.4)

            // 3. 時間指定切り抜き
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Toggle(isOn: $appState.advancedOptions.isTimeRangeEnabled) {
                        Label("時間指定切り抜き", systemImage: "scissors")
                            .font(.caption.weight(.semibold))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    if appState.advancedOptions.isTimeRangeEnabled {
                        HStack(spacing: 6) {
                            TextField("開始 (例: 00:01:00)", text: $appState.advancedOptions.startTime)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospacedDigit())
                                .frame(width: 130)

                            Text("〜")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            TextField("終了 (例: 00:02:30 / 空欄で最後まで)", text: $appState.advancedOptions.endTime)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospacedDigit())
                                .frame(width: 195)

                            Toggle("フレーム精度カット", isOn: $appState.advancedOptions.forceKeyframesAtCuts)
                                .font(.caption2)
                                .controlSize(.small)
                                .help("ONにするとカット境界を再エンコードして正確に切り抜きます（処理時間は長くなります）")
                        }
                    }

                    Spacer()
                }

                if appState.advancedOptions.hasInvalidTimeRange {
                    Text("※ 時刻は 00:01:00、01:30、または秒数 (90) の形式で入力してください。")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }

            Divider().opacity(0.4)

            // 4. メタデータ・字幕設定
            HStack(spacing: 16) {
                Toggle("サムネイル埋め込み", isOn: $appState.advancedOptions.embedThumbnail)
                    .font(.caption)
                    .controlSize(.small)
                    .disabled(!appState.advancedOptions.container.supportsEmbeddedThumbnail)
                    .help(
                        appState.advancedOptions.container.supportsEmbeddedThumbnail
                            ? "動画・音声ファイルにカバーアートを埋め込みます"
                            : "\(appState.advancedOptions.container.displayName) コンテナはサムネイル埋め込み非対応です"
                    )

                Toggle("チャプター埋め込み", isOn: $appState.advancedOptions.embedChapters)
                    .font(.caption)
                    .controlSize(.small)

                Divider()
                    .frame(height: 16)

                Toggle("字幕DL", isOn: $appState.advancedOptions.downloadSubtitles)
                    .font(.caption)
                    .controlSize(.small)

                if appState.advancedOptions.downloadSubtitles {
                    Picker("字幕言語", selection: $appState.advancedOptions.subtitleLanguage) {
                        ForEach(SubtitleLanguageOption.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 120)

                    if appState.advancedOptions.mode == .video && appState.advancedOptions.container.supportsEmbeddedSubtitles {
                        Toggle("動画内に埋め込む", isOn: $appState.advancedOptions.embedSubtitles)
                            .font(.caption)
                            .controlSize(.small)
                            .help("OFFの場合は .srt 字幕ファイルを別ファイルとして保存します")
                    }
                }

                Spacer()
            }

            Divider().opacity(0.4)

            // 5. 詳細オプション アクションフッター
            HStack(spacing: 10) {
                Label(appState.advancedOptions.summaryBadge, systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    Task {
                        await appState.openPlaylistSelector(preferredOptions: appState.advancedOptions)
                    }
                } label: {
                    Label(
                        appState.isFetchingPlaylist ? "取得中…" : "プレイリスト一覧を取得…",
                        systemImage: "checklist"
                    )
                    .font(.caption.weight(.medium))
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .disabled(appState.isFetchingPlaylist)
                .help("URLに含まれる複数動画を取得し、チェックボックスで個別選択します")

                if appState.advancedOptions.isCustomizedFromDefault {
                    Button {
                        appState.resetAdvancedOptions()
                    } label: {
                        Text("リセット")
                            .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                }

                Button {
                    appState.submitWithAdvancedOptions()
                } label: {
                    Label("この設定でダウンロード", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 4)
                }
                .adaptiveGlassButton(prominent: true)
                .controlSize(.regular)
            }
        }
        .padding(14)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14))
    }

    private func containerButton(_ format: ContainerFormat) -> some View {
        let isSelected = appState.advancedOptions.container == format
        return Button {
            appState.advancedOptions.container = format
        } label: {
            Text(format.displayName)
                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .rounded))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .adaptiveGlassButton()
        .tint(isSelected ? .accentColor : nil)
        .controlSize(.small)
    }
}
