import SwiftUI

struct URLInputBarView: View {
    @Bindable var appState: AppState
    @FocusState private var isURLFieldFocused: Bool

    var body: some View {
        @Bindable var settings = appState.settings
        VStack(alignment: .leading, spacing: 10) {
            // メインURL入力バー (Liquid Glass)
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)

                TextField(
                    "動画・音声・プレイリストのURLをペーストして Enter で即ダウンロード…",
                    text: $appState.urlInput
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($isURLFieldFocused)
                .onSubmit {
                    appState.submitPrimaryEnterAction()
                }
                .onChange(of: appState.urlInput) { _, _ in
                    if appState.validationMessage != nil {
                        appState.validationMessage = nil
                    }
                }

                if appState.isFetchingPlaylist {
                    ProgressView()
                        .controlSize(.small)
                        .help("プレイリスト情報を取得中…")
                }

                if !appState.urlInput.isEmpty {
                    Button {
                        appState.urlInput = ""
                        appState.validationMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("入力をクリア")
                }

                Button {
                    appState.pasteFromClipboard()
                    isURLFieldFocused = true
                } label: {
                    Label("ペースト", systemImage: "doc.on.clipboard")
                        .font(.caption.weight(.medium))
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("クリップボードからURLを貼り付け")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14), interactive: true)

            if let validationMessage = appState.validationMessage {
                Label(validationMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
            }

            // プレイリストURL検知時のワンクリック選択バー
            if appState.currentInputPlaylistKind.isPlaylistRelated {
                HStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .foregroundStyle(.tint)
                        .font(.caption.weight(.semibold))

                    Text(
                        appState.currentInputPlaylistKind == .purePlaylist
                            ? "プレイリストURLを検知しました。含まれる動画を選択して一括ダウンロードできます。"
                            : "プレイリスト付き動画URLです（Enterで単体即DL、または一覧から複数選択できます）。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        Task {
                            await appState.openPlaylistSelector()
                        }
                    } label: {
                        Label(
                            appState.isFetchingPlaylist ? "取得中…" : "動画を選択…",
                            systemImage: "checklist"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.small)
                    .disabled(appState.isFetchingPlaylist)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 11), tint: .accentColor.opacity(0.08))
            }

            // クイックアクション行 + 詳細オプショントグル
            HStack(spacing: 10) {
                AdaptiveGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            appState.submitQuickVideo()
                        } label: {
                            Label("動画 (MP4 4K)", systemImage: "film.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 4)
                        }
                        .adaptiveGlassButton(prominent: true)
                        .controlSize(.large)
                        .help("デフォルト設定（MP4 / 4K優先・最高画質フォールバック）で即ダウンロード")

                        Button {
                            appState.submitQuickAudio()
                        } label: {
                            Label(
                                "音声 (\(settings.quickAudioFormat.displayName))",
                                systemImage: "waveform"
                            )
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 4)
                        }
                        .adaptiveGlassButton()
                        .controlSize(.large)
                        .help("音声のみを最高音質 (\(settings.quickAudioFormat.displayName)) で抽出ダウンロード")

                        Menu {
                            Picker("クイック音声形式", selection: $settings.quickAudioFormat) {
                                ForEach(ContainerFormat.quickAudioFormats) { format in
                                    Text(format.displayName).tag(format)
                                }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .frame(width: 22, height: 22)
                        }
                        .menuIndicator(.hidden)
                        .adaptiveGlassButton()
                        .controlSize(.regular)
                        .help("クイック音声ダウンロードの形式 (M4A / MP3) を切り替え")

                        Button {
                            withAnimation(.snappy(duration: 0.24)) {
                                appState.isAdvancedOptionsExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.horizontal.3")
                                Text("詳細オプション")
                                    .font(.system(size: 12.5, weight: .medium))
                                if appState.advancedOptions.isCustomizedFromDefault && !appState.isAdvancedOptionsExpanded {
                                    Circle()
                                        .fill(Color.accentColor)
                                        .frame(width: 6, height: 6)
                                }
                                Image(systemName: appState.isAdvancedOptionsExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.semibold))
                            }
                            .padding(.horizontal, 4)
                        }
                        .adaptiveGlassButton()
                        .tint(appState.isAdvancedOptionsExpanded ? .accentColor : nil)
                        .controlSize(.large)
                        .help("画質・コーデック・時間切り抜き・字幕・プレイリスト選択を展開")
                    }
                }

                Spacer()

                // Cookie連携バッジ（有効時のみ表示）
                if let cookieBadge = settings.cookieBrowser.shortBadge {
                    Button {
                        appState.isShowingSettingsSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "key.fill")
                                .font(.caption2)
                            Text(cookieBadge)
                                .font(.caption)
                        }
                        .foregroundStyle(.tint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("ブラウザCookie連携が有効です（クリックで設定）")
                }

                // 保存先ステータスバッジ
                Button {
                    appState.chooseDownloadDirectory()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.caption)
                        Text(settings.displayDownloadDirectory)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 160)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
                .help("クリックして保存先フォルダを変更")
            }

            // 折りたたみ式 詳細オプションパネル
            if appState.isAdvancedOptionsExpanded {
                AdvancedOptionsView(appState: appState)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            requestURLFieldFocus()
        }
        .onChange(of: appState.urlInputFocusRequestID) { _, _ in
            requestURLFieldFocus()
        }
    }

    private func requestURLFieldFocus() {
        isURLFieldFocused = false
        Task { @MainActor in
            await Task.yield()
            isURLFieldFocused = true
            try? await Task.sleep(for: .milliseconds(40))
            if !isURLFieldFocused {
                isURLFieldFocused = true
            }
        }
    }
}
