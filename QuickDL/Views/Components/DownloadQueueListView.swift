import SwiftUI

struct DownloadQueueListView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if appState.queueManager.filteredTasks.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(appState.queueManager.filteredTasks) { task in
                            DownloadRowView(
                                task: task,
                                queueManager: appState.queueManager
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(QueueFilter.allCases) { filter in
                        let isSelected = appState.queueManager.activeFilter == filter
                        Button {
                            appState.queueManager.activeFilter = filter
                        } label: {
                            HStack(spacing: 4) {
                                Text(filter.rawValue)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                if let count = count(for: filter), count > 0 {
                                    Text("\(count)")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: .capsule)
                                }
                            }
                            .padding(.horizontal, 6)
                        }
                        .adaptiveGlassButton()
                        .tint(isSelected ? .accentColor : nil)
                        .controlSize(.small)
                    }
                }
            }

            Spacer()

            Text("同時DL上限: \(appState.settings.maxConcurrentDownloads)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if appState.queueManager.tasks.contains(where: { $0.status == .completed || $0.status == .cancelled }) {
                Button {
                    appState.queueManager.clearCompleted()
                } label: {
                    Label("完了をクリア", systemImage: "trash")
                        .font(.caption)
                }
                .adaptiveGlassButton()
                .controlSize(.small)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "arrow.down.circle.dotted")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.secondary)

            if appState.queueManager.tasks.isEmpty {
                Text("ダウンロードキューは空です")
                    .font(.headline)
                    .foregroundStyle(.primary.opacity(0.85))
                Text("上のバーにURLをペーストして Enter を押すか、ブラウザからURLをドラッグ＆ドロップすると\nデフォルト設定（MP4 / 4K優先）で即座にダウンロードが開始されます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            } else {
                Text("「\(appState.queueManager.activeFilter.rawValue)」に該当する項目はありません")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .adaptiveGlass(variant: .clear, shape: .rect(cornerRadius: 16))
    }

    private func count(for filter: QueueFilter) -> Int? {
        switch filter {
        case .all:
            return appState.queueManager.tasks.count
        case .active:
            return appState.queueManager.tasks.filter {
                $0.status.isActive || $0.status == .queued || $0.status == .paused
            }.count
        case .completed:
            return appState.queueManager.tasks.filter { $0.status == .completed }.count
        case .failed:
            return appState.queueManager.tasks.filter { $0.status == .failed || $0.status == .cancelled }.count
        }
    }
}
