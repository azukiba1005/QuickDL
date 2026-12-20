import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var isDropTargeted = false

    var body: some View {
        ZStack(alignment: .bottom) {
            ambientBackground

            VStack(spacing: 12) {
                if (!appState.isCheckingBinaries && !appState.binaryStatus.isReady)
                    || (appState.toolInstaller.isInstalling && appState.toolInstaller.isInitialAutoSetup) {
                    DependencyBannerView(appState: appState)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                URLInputBarView(appState: appState)

                if let detectedURL = appState.clipboardMonitor.detectedURL {
                    ClipboardBannerView(
                        detectedURL: detectedURL,
                        audioFormatName: appState.settings.quickAudioFormat.displayName,
                        onDownloadVideo: {
                            appState.submitQuickVideo(urlOverride: detectedURL)
                        },
                        onDownloadAudio: {
                            appState.submitQuickAudio(urlOverride: detectedURL)
                        },
                        onFillInput: {
                            appState.urlInput = detectedURL
                            appState.clipboardMonitor.markConsumed(detectedURL)
                        },
                        onDismiss: {
                            appState.clipboardMonitor.dismissCurrent()
                        }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                workspaceSectionSwitcher

                Group {
                    switch appState.activeSection {
                    case .queue:
                        DownloadQueueListView(appState: appState)
                    case .history:
                        HistoryListView(appState: appState)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .animation(.snappy(duration: 0.25), value: appState.clipboardMonitor.detectedURL)
            .animation(.snappy(duration: 0.25), value: appState.binaryStatus.isReady)

            if let toast = appState.transientToastMessage, !appState.isShowingSettingsSheet {
                toastOverlay(message: toast)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if isDropTargeted {
                dropOverlay
            }
        }
        .animation(.snappy(duration: 0.22), value: appState.transientToastMessage)
        .animation(.snappy(duration: 0.22), value: appState.isShowingSettingsSheet)
        .frame(minWidth: 720, minHeight: 500)
        .adaptiveWindowContainerBackground()
        .onAppear {
            appState.requestOpenMainWindow = {
                openWindow(id: "main")
            }
            appState.requestOpenHelpWindow = {
                openWindow(id: "help")
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                statusToolbarBadge

                Button {
                    appState.settings.clipboardAutoDetect.toggle()
                } label: {
                    Label(
                        appState.settings.clipboardAutoDetect ? "自動検知 ON" : "自動検知 OFF",
                        systemImage: appState.settings.clipboardAutoDetect ? "doc.on.clipboard.fill" : "doc.on.clipboard"
                    )
                }
                .help("クリップボードのURL自動検知を切り替え")

                Button {
                    appState.openDownloadDirectoryInFinder()
                } label: {
                    Label("保存先を開く", systemImage: "folder")
                }
                .help("保存先フォルダ (\(appState.settings.displayDownloadDirectory)) をFinderで開く")

                Button {
                    appState.isShowingSettingsSheet = true
                } label: {
                    Label("設定", systemImage: "gearshape")
                }
                .help("設定を開く")

                Button {
                    appState.openHelpWindow {
                        openWindow(id: "help")
                    }
                } label: {
                    Label("ヘルプ", systemImage: "questionmark.circle")
                }
                .help("\(AppConstants.appName) ヘルプを開く (⌘?)")
            }
        }
        .sheet(isPresented: $appState.isShowingSettingsSheet) {
            QuickSettingsSheet(appState: appState, isStandaloneWindow: false)
        }
        .sheet(item: $appState.activePlaylistMetadata) { metadata in
            PlaylistSelectionSheet(
                metadata: metadata,
                initialOptions: appState.playlistInitialOptions,
                onConfirm: { selectedEntries, chosenOptions in
                    appState.confirmPlaylistDownload(selectedEntries: selectedEntries, options: chosenOptions)
                },
                onCancel: {
                    appState.activePlaylistMetadata = nil
                }
            )
        }
        .sheet(item: $appState.activeUpdateRelease) { release in
            UpdatePromptSheet(appState: appState, release: release)
        }
        .onDrop(of: [.url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var workspaceSectionSwitcher: some View {
        HStack(spacing: 10) {
            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(MainWorkspaceSection.allCases) { section in
                        let isSelected = appState.activeSection == section
                        let count = badgeCount(for: section)
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                appState.activeSection = section
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: section.systemImage)
                                    .font(.caption.weight(.semibold))
                                Text(section.rawValue)
                                    .font(.caption.weight(isSelected ? .bold : .medium))
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: .capsule)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                        }
                        .adaptiveGlassButton()
                        .tint(isSelected ? .accentColor : nil)
                        .controlSize(.regular)
                    }
                }
            }

            Spacer()
        }
    }

    private func badgeCount(for section: MainWorkspaceSection) -> Int {
        switch section {
        case .queue:
            return appState.queueManager.tasks.count
        case .history:
            return appState.historyStore.records.count
        }
    }

    private func toastOverlay(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.circle.fill")
                .foregroundStyle(.tint)
            Text(message)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .adaptiveGlass(variant: .regular, shape: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .allowsHitTesting(false)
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
                .fill(Color.accentColor.opacity(0.09))
                .frame(width: 360, height: 360)
                .blur(radius: 90)
                .offset(x: -200, y: -160)

            Circle()
                .fill(Color.teal.opacity(0.07))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: 220, y: 150)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var statusToolbarBadge: some View {
        let active = appState.queueManager.activeDownloadCount
        let queued = appState.queueManager.queuedCount
        if active > 0 || queued > 0 {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.tint)
                    .symbolEffect(.pulse, isActive: active > 0)
                Text(queued > 0 ? "\(active)件DL中 • \(queued)件待機" : "\(active)件DL中")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .adaptiveGlass(variant: .regular, shape: .capsule)
        }
    }

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.tint)
                    Text("URLをドロップして即ダウンロード (MP4 / 4K優先)")
                        .font(.headline)
                }
            }
            .padding(16)
            .allowsHitTesting(false)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                let extracted: String?
                if let url = item as? URL {
                    extracted = url.absoluteString
                } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    extracted = url.absoluteString
                } else {
                    extracted = nil
                }
                if let extracted {
                    Task { @MainActor in
                        appState.submitQuickVideo(urlOverride: extracted)
                    }
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                let extracted: String?
                if let str = item as? String {
                    extracted = str
                } else if let data = item as? Data {
                    extracted = String(data: data, encoding: .utf8)
                } else {
                    extracted = nil
                }
                if let extracted {
                    Task { @MainActor in
                        appState.submitQuickVideo(urlOverride: extracted)
                    }
                }
            }
            return true
        }

        return false
    }
}
