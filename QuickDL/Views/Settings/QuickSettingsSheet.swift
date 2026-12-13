import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "一般"
    case cookie = "Cookie"
    case tools = "ツール"

    var id: String { rawValue }
}

struct QuickSettingsSheet: View {
    @Bindable var appState: AppState
    let isStandaloneWindow: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        @Bindable var settings = appState.settings
        VStack(spacing: 0) {
            // 上部セグメントナビゲーション（TabViewのタブ潰れを防ぎ、十分な横幅で全タブ名を表示）
            HStack {
                Spacer()
                Picker("", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            Group {
                switch selectedTab {
                case .general:
                    generalTab(settings: settings)
                case .cookie:
                    cookieTab(settings: settings)
                case .tools:
                    toolsTab(settings: settings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !isStandaloneWindow {
                Divider()
                HStack {
                    Spacer()
                    Button("完了") {
                        Task {
                            await appState.refreshBinaries()
                        }
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                }
                .padding(14)
            }
        }
        .frame(
            minWidth: 620,
            idealWidth: 640,
            minHeight: 490,
            idealHeight: isStandaloneWindow ? 500 : 540
        )
    }

    private func generalTab(settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return Form {
            Section("保存先・ファイル名テンプレート") {
                HStack {
                    TextField("保存先フォルダ", text: $settings.downloadDirectoryPath)
                        .textFieldStyle(.roundedBorder)
                    Button("選択…") {
                        appState.chooseDownloadDirectory()
                    }
                    Button {
                        appState.openDownloadDirectoryInFinder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("Finderで開く")
                }

                HStack {
                    TextField("ファイル名テンプレート", text: $settings.filenameTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))

                    Menu("プリセット") {
                        ForEach(AppSettings.templatePresets, id: \.template) { preset in
                            Button("\(preset.label)  (\(preset.template))") {
                                settings.filenameTemplate = preset.template
                            }
                        }
                    }
                    .fixedSize()
                }

                Text("使用可能な変数例: %(title)s, %(uploader)s, %(upload_date)s, %(id)s, %(ext)s")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("ダウンロード動作・常駐") {
                Stepper(
                    "同時ダウンロード数の上限: \(settings.maxConcurrentDownloads)",
                    value: $settings.maxConcurrentDownloads,
                    in: 1...8
                )
                .onChange(of: settings.maxConcurrentDownloads) { _, _ in
                    appState.queueManager.scheduleNextIfNeeded()
                }

                Picker("クイック音声形式", selection: $settings.quickAudioFormat) {
                    ForEach(ContainerFormat.quickAudioFormats) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Toggle("クリップボードのURLを自動検知", isOn: $settings.clipboardAutoDetect)

                Toggle("メニューバーにアイコンを表示（常駐）", isOn: $settings.showMenuBarIcon)
            }
        }
        .formStyle(.grouped)
    }

    private func cookieTab(settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return Form {
            Section("ブラウザ Cookie 連携 (--cookies-from-browser)") {
                Picker("読み込み元ブラウザ", selection: $settings.cookieBrowser) {
                    ForEach(CookieBrowser.allCases) { browser in
                        Text(browser.displayName).tag(browser)
                    }
                }

                if settings.cookieBrowser == .customFile {
                    HStack {
                        TextField("cookies.txt のパス", text: $settings.customCookiesFilePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())

                        Button("選択…") {
                            chooseCookiesFile(binding: $settings.customCookiesFilePath)
                        }
                    }
                }

                if let note = settings.cookieBrowser.guidanceNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("対応コンテンツについて") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("YouTube メンバー限定動画・年齢制限動画", systemImage: "checkmark.circle")
                    Label("ニコニコ動画 ログイン必須・プレミアム高画質動画", systemImage: "checkmark.circle")
                    Label("X (Twitter) ログイン限定ポスト・センシティブ設定動画", systemImage: "checkmark.circle")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func toolsTab(settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return Form {
            Section("バックエンドツール (yt-dlp / ffmpeg)") {
                binaryRow(
                    title: "yt-dlp",
                    resolvedPath: appState.binaryStatus.ytDlpPath,
                    version: appState.binaryStatus.ytDlpVersion,
                    customPath: $settings.customYtDlpPath
                )

                binaryRow(
                    title: "ffmpeg",
                    resolvedPath: appState.binaryStatus.ffmpegPath,
                    version: appState.binaryStatus.ffmpegVersion,
                    customPath: $settings.customFfmpegPath
                )

                HStack {
                    Button("バイナリを再検出") {
                        Task {
                            await appState.refreshBinaries()
                        }
                    }

                    Spacer()

                    Button("Homebrewコマンドをコピー") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(AppConstants.homebrewInstallCommand, forType: .string)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binaryRow(
        title: String,
        resolvedPath: String?,
        version: String?,
        customPath: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: resolvedPath != nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(resolvedPath != nil ? .green : .red)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let resolvedPath {
                    Text(resolvedPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                } else {
                    Text("未検出")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if let version {
                Text(version)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack {
                TextField("カスタムパス（空欄で自動検出）", text: customPath)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                Button("参照…") {
                    chooseBinary(for: title, binding: customPath)
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private func chooseBinary(for name: String, binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.title = "\(name) 実行ファイルを選択"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")

        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
            Task {
                await appState.refreshBinaries()
            }
        }
    }

    private func chooseCookiesFile(binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.title = "Netscape形式の cookies.txt を選択"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText, .data]

        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
    }
}
