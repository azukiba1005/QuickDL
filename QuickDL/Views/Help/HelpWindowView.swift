import AppKit
import SwiftUI

struct HelpWindowView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    @State private var searchQuery: String = ""
    @State private var scrollTargetSectionID: String?
    @State private var showAllSectionsDuringSearch = false
    @State private var copiedSampleID: String?
    @State private var copyResetTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool

    private var topics: [HelpTopic] {
        HelpTopic.allTopics
    }

    private var isSearching: Bool {
        !HelpTopic.tokenizeQuery(searchQuery).isEmpty
    }

    private var searchResults: [HelpSearchResult] {
        HelpTopic.search(query: searchQuery, in: topics)
    }

    private var activeResult: HelpSearchResult? {
        if let exact = searchResults.first(where: { $0.id == appState.selectedHelpTopicID }) {
            return exact
        }
        return searchResults.first
    }

    var body: some View {
        ZStack {
            ambientBackground

            HStack(spacing: 0) {
                sidebarPane
                    .frame(width: 256)

                Divider()
                    .opacity(0.45)

                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 680, minHeight: 460)
        .adaptiveWindowContainerBackground()
        .task {
            await appState.bootstrap()
        }
        .onAppear {
            appState.requestOpenHelpWindow = {
                openWindow(id: "help")
            }
            if !topics.contains(where: { $0.id == appState.selectedHelpTopicID }),
               let first = topics.first {
                appState.selectedHelpTopicID = first.id
            }
        }
        .onChange(of: searchQuery) { _, _ in
            showAllSectionsDuringSearch = false
            if let firstMatch = searchResults.first,
               !searchResults.contains(where: { $0.id == appState.selectedHelpTopicID }) {
                appState.selectedHelpTopicID = firstMatch.id
            }
        }
        .onChange(of: appState.selectedHelpTopicID) { _, newTopicID in
            if isSearching && !searchResults.contains(where: { $0.id == newTopicID }) {
                searchQuery = ""
            }
            scrollTargetSectionID = "topic-top-\(newTopicID)"
        }
    }

    // MARK: - Left Sidebar

    private var sidebarPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 検索バー
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField("キーワードで検索…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isSearchFieldFocused)

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("検索をクリア")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 10), interactive: true)

            if isSearching {
                HStack {
                    Text("\(searchResults.count) トピックが一致")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("クリア") {
                        searchQuery = ""
                    }
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
                .padding(.horizontal, 4)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(searchResults) { result in
                        sidebarTopicItem(result)
                    }
                }
                .padding(.vertical, 2)
            }

            Divider()
                .opacity(0.4)

            // サイドバー下部ステータス・外部リンク
            HStack(spacing: 8) {
                Text("\(AppConstants.appName) v\(AppConstants.currentVersion)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    NSWorkspace.shared.open(AppConstants.githubRepositoryURL)
                } label: {
                    Image(systemName: "safari")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("GitHub リポジトリを開く")

                Button {
                    NSWorkspace.shared.open(AppConstants.githubIssuesURL)
                } label: {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("GitHub Issues で不具合・要望を報告")
            }
            .padding(.horizontal, 4)
        }
        .padding(12)
    }

    private func sidebarTopicItem(_ result: HelpSearchResult) -> some View {
        let isSelected = activeResult?.id == result.id

        return VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    appState.selectedHelpTopicID = result.id
                    showAllSectionsDuringSearch = false
                    scrollTargetSectionID = "topic-top-\(result.id)"
                }
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: result.topic.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                        )

                    Text(result.topic.title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    Spacer(minLength: 0)

                    if isSearching && !result.matchedSections.isEmpty {
                        Text("\(result.matchedSections.count)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07))
                            )
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 8)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.13) : Color.clear)
                }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.38), lineWidth: 1)
                    }
                }
            }
            .buttonStyle(.plain)

            // 検索中の一致セクションへのダイレクトジャンプ
            if isSearching && !result.matchedSections.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(result.matchedSections) { section in
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                appState.selectedHelpTopicID = result.id
                                scrollTargetSectionID = section.id
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tint)
                                Text(section.heading)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 22)
                            .padding(.trailing, 8)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        if let activeResult {
            let sectionsToShow: [HelpSection] =
                (isSearching && !showAllSectionsDuringSearch)
                ? activeResult.visibleSections
                : activeResult.topic.sections

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        topicHeaderCard(result: activeResult, displayedCount: sectionsToShow.count)
                            .id("topic-top-\(activeResult.id)")

                        ForEach(sectionsToShow) { section in
                            sectionCard(
                                section,
                                isHighlightedMatch: isSearching && activeResult.isSectionMatched(section.id)
                            )
                            .id(section.id)
                        }
                    }
                    .padding(20)
                }
                .onChange(of: scrollTargetSectionID) { _, targetID in
                    guard let targetID else { return }
                    withAnimation(.snappy(duration: 0.24)) {
                        proxy.scrollTo(targetID, anchor: .top)
                    }
                    scrollTargetSectionID = nil
                }
            }
        } else {
            emptySearchState
        }
    }

    private func topicHeaderCard(result: HelpSearchResult, displayedCount: Int) -> some View {
        let topic = result.topic
        let totalCount = topic.sections.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: topic.systemImage)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.accentColor.opacity(0.15))
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(topic.title)
                        .font(.title3.weight(.bold))
                    Text(topic.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            if isSearching && displayedCount < totalCount {
                HStack(spacing: 8) {
                    Label(
                        "検索に一致した \(displayedCount) / \(totalCount) セクションを表示中",
                        systemImage: "line.3.horizontal.decrease.circle.fill"
                    )
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tint)

                    Spacer()

                    Button("このトピックの全セクションを表示") {
                        withAnimation(.snappy(duration: 0.2)) {
                            showAllSectionsDuringSearch = true
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .adaptiveGlass(
            variant: .regular,
            shape: .rect(cornerRadius: 14),
            tint: Color.accentColor.opacity(0.06)
        )
    }

    private func sectionCard(_ section: HelpSection, isHighlightedMatch: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: section.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)

                Text(section.heading)
                    .font(.headline)

                Spacer()

                if isHighlightedMatch {
                    Text("一致")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.14))
                        )
                }
            }

            Text(section.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if let widget = section.widget {
                widgetView(for: widget)
            }

            if !section.numberedSteps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(section.numberedSteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 9) {
                            Text("\(index + 1)")
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 20, height: 20)
                                .background(
                                    Circle()
                                        .fill(Color.accentColor.opacity(0.15))
                                )

                            Text(step)
                                .font(.callout)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.top, 2)
            }

            if !section.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(section.bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor.opacity(0.85))
                                .padding(.top, 2)

                            Text(bullet)
                                .font(.callout)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.top, 2)
            }

            if !section.codeSamples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(section.codeSamples) { sample in
                        codeSampleRow(sample)
                    }
                }
                .padding(.top, 2)
            }

            if let callout = section.callout {
                calloutBanner(callout)
            }
        }
        .padding(16)
        .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 14))
        .overlay {
            if isHighlightedMatch {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.32), lineWidth: 1)
            }
        }
    }

    private func codeSampleRow(_ sample: HelpCodeSample) -> some View {
        let isCopied = copiedSampleID == sample.id

        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(sample.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    copySampleCode(sample)
                } label: {
                    Label(
                        isCopied ? "コピー済み" : "コピー",
                        systemImage: isCopied ? "checkmark" : "doc.on.doc"
                    )
                    .font(.caption2.weight(.semibold))
                }
                .adaptiveGlassButton()
                .tint(isCopied ? .green : nil)
                .controlSize(.small)
            }

            Text(sample.code)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                )

            if let note = sample.note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func calloutBanner(_ callout: HelpCallout) -> some View {
        let styleInfo: (icon: String, color: Color) = switch callout.style {
        case .tip:
            ("lightbulb.fill", .accentColor)
        case .security:
            ("checkmark.shield.fill", .green)
        case .warning:
            ("exclamationmark.triangle.fill", .orange)
        }

        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: styleInfo.icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(styleInfo.color)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(callout.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(callout.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(styleInfo.color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(styleInfo.color.opacity(0.22), lineWidth: 0.75)
        )
    }

    // MARK: - Interactive Widgets

    @ViewBuilder
    private func widgetView(for kind: HelpWidgetKind) -> some View {
        switch kind {
        case .extensionBridgeStatus:
            extensionBridgeWidget
        case .managedToolsUpdater:
            managedToolsWidget
        case .appUpdateAndSupport:
            appUpdateAndSupportWidget
        }
    }

    private var extensionBridgeWidget: some View {
        let isRunning = appState.isLocalBridgeRunning
        let cookieStore = appState.cookieStore

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isRunning ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(isRunning ? .green : .orange)

                Text(
                    isRunning
                        ? "ローカルブリッジ稼働中 (127.0.0.1:\(String(AppConstants.localBridgePort)))"
                        : "ローカルブリッジ停止中 (127.0.0.1:\(String(AppConstants.localBridgePort)))"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(isRunning ? .green : .orange)

                Spacer()

                if !isRunning {
                    Button("ブリッジを再起動") {
                        appState.startLocalBridgeIfNeeded()
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                }
            }

            HStack(spacing: 12) {
                Label(
                    cookieStore.validCookieCount > 0
                        ? "同期済み Cookie: \(cookieStore.validCookieCount) 件"
                        : "Cookie キャッシュ: 未同期（0件）",
                    systemImage: "key.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                if !cookieStore.syncedDomains.isEmpty {
                    Text("(\(cookieStore.syncedDomains.prefix(3).joined(separator: ", "))\(cookieStore.syncedDomains.count > 3 ? " ほか" : ""))")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()
            }

            AdaptiveGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        appState.exportBundledExtensionFromUI()
                    } label: {
                        Label("ブラウザ拡張フォルダを書き出す…", systemImage: "puzzlepiece.extension")
                            .font(.caption.weight(.semibold))
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.regular)

                    Spacer()
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    private var managedToolsWidget: some View {
        let installer = appState.toolInstaller
        let status = appState.binaryStatus

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                toolVersionRow(
                    name: "yt-dlp",
                    isFound: status.isYtDlpFound,
                    version: status.ytDlpVersion,
                    path: status.ytDlpPath
                )
                toolVersionRow(
                    name: "ffmpeg",
                    isFound: status.isFfmpegFound,
                    version: status.ffmpegVersion,
                    path: status.ffmpegPath
                )
            }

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
                        .foregroundStyle(.orange)
                }

                AdaptiveGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await appState.installOrUpdateManagedBinaries()
                            }
                        } label: {
                            Label(
                                "yt-dlp / ffmpeg を最新版に更新",
                                systemImage: "arrow.triangle.2.circlepath.circle.fill"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .adaptiveGlassButton(prominent: true)
                        .controlSize(.regular)

                        Button {
                            NSWorkspace.shared.open(AppConstants.managedBinDirectory)
                        } label: {
                            Label("保存フォルダを表示", systemImage: "folder")
                                .font(.caption)
                        }
                        .adaptiveGlassButton()
                        .controlSize(.regular)

                        Spacer()
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    private func toolVersionRow(name: String, isFound: Bool, version: String?, path: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isFound ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(isFound ? .green : .orange)

            Text(name)
                .font(.caption.weight(.semibold))
                .frame(width: 52, alignment: .leading)

            Text(version ?? (isFound ? "検出済み" : "未検出"))
                .font(.caption2.monospaced())
                .foregroundStyle(isFound ? Color.secondary : Color.orange)
                .lineLimit(1)

            Spacer()

            if let path {
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 180, alignment: .trailing)
            }
        }
    }

    private var appUpdateAndSupportWidget: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("現在のアプリバージョン: \(AppConstants.appName) v\(AppConstants.currentVersion)")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer()

                if appState.isCheckingForUpdates {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let msg = appState.lastUpdateCheckMessage {
                let isWarning: Bool = switch appState.lastUpdateCheckStatus {
                case .rateLimited, .offline, .failed:
                    true
                default:
                    false
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isWarning ? .orange : .green)
                    Text(msg)
                        .foregroundStyle(isWarning ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
            }

            AdaptiveGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        Task {
                            await appState.checkForUpdates(userInitiated: true, suppressToast: true)
                        }
                    } label: {
                        Label("アップデートを確認…", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                    }
                    .adaptiveGlassButton(prominent: true)
                    .controlSize(.regular)
                    .disabled(appState.isCheckingForUpdates)

                    Button {
                        NSWorkspace.shared.open(AppConstants.githubIssuesURL)
                    } label: {
                        Label("GitHub Issues で報告…", systemImage: "exclamationmark.bubble")
                            .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.regular)

                    Button {
                        NSWorkspace.shared.open(AppConstants.githubRepositoryURL)
                    } label: {
                        Label("GitHub リポジトリ", systemImage: "arrow.up.right.square")
                            .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.regular)

                    Spacer()
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    private var emptySearchState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.secondary)

            Text("「\(searchQuery)」に一致するヘルプが見つかりませんでした")
                .font(.headline)

            Text("Vivaldi・Floorp・Cookie・4K・切り抜き・\(AppConstants.urlScheme)://・yt-dlp などのキーワードをお試しください。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            Button("検索をクリア") {
                searchQuery = ""
            }
            .adaptiveGlassButton(prominent: true)
            .controlSize(.regular)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var ambientBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.08),
                    Color.cyan.opacity(0.04),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.accentColor.opacity(0.08))
                .frame(width: 320, height: 320)
                .blur(radius: 85)
                .offset(x: -180, y: -140)

            Circle()
                .fill(Color.teal.opacity(0.06))
                .frame(width: 280, height: 280)
                .blur(radius: 85)
                .offset(x: 200, y: 140)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func copySampleCode(_ sample: HelpCodeSample) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sample.code, forType: .string)

        copyResetTask?.cancel()
        withAnimation(.snappy(duration: 0.18)) {
            copiedSampleID = sample.id
        }
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.18)) {
                if copiedSampleID == sample.id {
                    copiedSampleID = nil
                }
            }
        }
    }
}
