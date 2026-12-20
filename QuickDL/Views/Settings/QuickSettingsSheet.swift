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
    @Environment(\.openWindow) private var openWindow
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        @Bindable var settings = appState.settings
        VStack(spacing: 0) {
            // 上部セグメントナビゲーション（TabViewのタブ潰れを防ぎ、十分な横幅で全タブ名を表示）
            ZStack {
                Picker("", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)

                HStack {
                    Spacer()
                    Button {
                        appState.openHelpWindow {
                            openWindow(id: "help")
                        }
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 15))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("\(AppConstants.appName) ヘルプを開く")
                }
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
                    .adaptiveGlassButton(prominent: true)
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

            Section("アップデート") {
                Toggle("起動時にアップデートを自動確認", isOn: $settings.automaticallyCheckForUpdates)

                HStack {
                    Text("現在のバージョン: v\(AppConstants.currentVersion)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Spacer()

                    if appState.isCheckingForUpdates {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Button("アップデートを確認…") {
                        Task {
                            await appState.checkForUpdates(userInitiated: true, suppressToast: true)
                        }
                    }
                    .disabled(appState.isCheckingForUpdates)
                }

                if let msg = appState.lastUpdateCheckMessage {
                    let presentation = updateStatusPresentation(for: appState.lastUpdateCheckStatus)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: presentation.systemImage)
                            .foregroundStyle(presentation.iconColor)
                        Text(msg)
                            .foregroundStyle(presentation.textColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func updateStatusPresentation(
        for status: UpdateStatus?
    ) -> (systemImage: String, iconColor: Color, textColor: Color) {
        switch status {
        case .upToDate:
            return ("checkmark.circle.fill", .green, .secondary)
        case .available:
            return ("arrow.down.circle.fill", .accentColor, .primary)
        case .noRelease:
            return ("info.circle.fill", .secondary, .secondary)
        case .rateLimited, .offline, .failed:
            return ("exclamationmark.triangle.fill", .orange, .orange)
        case nil:
            return ("info.circle", .secondary, .secondary)
        }
    }

    private func cookieTab(settings: AppSettings) -> some View {
        @Bindable var settings = settings
        let cookieStore = appState.cookieStore
        return Form {
            Section("ブラウザ Cookie 連携") {
                Picker("読み込み元", selection: $settings.cookieBrowser) {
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

            Section("同梱ブラウザ拡張ブリッジ & Cookie キャッシュ") {
                HStack {
                    Label(
                        appState.isLocalBridgeRunning
                            ? "ローカルブリッジ待受中 (127.0.0.1:\(String(AppConstants.localBridgePort)))"
                            : "ローカルブリッジ停止中",
                        systemImage: appState.isLocalBridgeRunning ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(appState.isLocalBridgeRunning ? .green : .orange)

                    Spacer()

                    if !appState.isLocalBridgeRunning {
                        Button("再起動") {
                            appState.startLocalBridgeIfNeeded()
                        }
                        .controlSize(.small)
                    }
                }

                LabeledContent("有効 Cookie キャッシュ") {
                    Text(cookieStore.validCookieCount > 0 ? "\(cookieStore.validCookieCount) 件" : "未同期（0件）")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(cookieStore.validCookieCount > 0 ? .primary : .secondary)
                }

                LabeledContent("最終同期日時") {
                    Text(cookieStore.formattedLastSyncedAt ?? "—")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !cookieStore.syncedDomains.isEmpty {
                    LabeledContent("同期済みドメイン") {
                        Text(cookieStore.syncedDomains.joined(separator: ", "))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                    }
                }

                HStack {
                    Button {
                        appState.exportBundledExtensionFromUI()
                    } label: {
                        Label("ブラウザ拡張フォルダを書き出す…", systemImage: "puzzlepiece.extension")
                    }

                    Spacer()

                    Button(role: .destructive) {
                        cookieStore.clearCache()
                        appState.showToast("拡張 Cookie キャッシュをクリアしました")
                    } label: {
                        Label("キャッシュをクリア", systemImage: "trash")
                    }
                    .disabled(cookieStore.validCookieCount == 0)
                }
            }

            Section("対応コンテンツ・対応ブラウザについて") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Vivaldi / Floorp / Chrome / Firefox / Arc / Brave / Edge でキーチェーン許可不要の拡張同期に対応", systemImage: "checkmark.circle")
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
        let installer = appState.toolInstaller
        let hasManaged = BinaryLocator.hasManagedBinaries()
        return Form {
            Section("アプリ管理バイナリ（ワンクリック導入・更新）") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Homebrew や Python 環境がなくても、公式スタンドアロン版 yt-dlp と静的ビルド版 ffmpeg をアプリ管理フォルダ（~/Library/Application Support/\(AppConstants.bundleIdentifier)/bin/）へ自動導入・更新できます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if installer.isInstalling {
                        VStack(alignment: .leading, spacing: 5) {
                            if let fraction = installer.phase.progressFraction {
                                ProgressView(value: fraction, total: 1.0)
                                    .progressViewStyle(.linear)
                            } else {
                                ProgressView()
                                    .progressViewStyle(.linear)
                            }
                            HStack {
                                Text(installer.phase.statusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("キャンセル") {
                                    installer.cancel()
                                }
                                .controlSize(.small)
                            }
                        }
                    } else {
                        if case .completed(let msg) = installer.phase {
                            Label(msg, systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        } else if case .failed(let err) = installer.phase {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        HStack {
                            Button {
                                Task {
                                    await appState.installOrUpdateManagedBinaries()
                                }
                            } label: {
                                Label(
                                    hasManaged
                                        ? "アプリ管理バイナリを最新版に更新"
                                        : "アプリ管理バイナリを最新版で取得",
                                    systemImage: "arrow.triangle.2.circlepath.circle.fill"
                                )
                            }
                            .buttonStyle(.borderedProminent)

                            Spacer()

                            Button("格納フォルダを表示") {
                                NSWorkspace.shared.open(AppConstants.managedBinDirectory)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("バックエンドツール検出状況 (yt-dlp / ffmpeg)") {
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
