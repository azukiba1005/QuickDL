import SwiftUI

struct HistoryListView: View {
    @Bindable var appState: AppState
    @State private var isConfirmingClearAll = false

    var body: some View {
        @Bindable var historyStore = appState.historyStore
        VStack(alignment: .leading, spacing: 10) {
            // 検索バー & メディア種別フィルタ
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField(
                        "履歴を検索（タイトル・URL・投稿者・形式・保存先）…",
                        text: $historyStore.searchQuery
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                    if !historyStore.searchQuery.isEmpty {
                        Button {
                            historyStore.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .help("検索条件をクリア")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .adaptiveGlass(variant: .regular, shape: .rect(cornerRadius: 11), interactive: true)

                AdaptiveGlassContainer(spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(HistoryMediaFilter.allCases) { filter in
                            let isSelected = historyStore.mediaFilter == filter
                            Button {
                                historyStore.mediaFilter = filter
                            } label: {
                                Text(filter.rawValue)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .padding(.horizontal, 6)
                            }
                            .adaptiveGlassButton()
                            .tint(isSelected ? .accentColor : nil)
                            .controlSize(.small)
                        }
                    }
                }

                if !historyStore.records.isEmpty {
                    Button(role: .destructive) {
                        isConfirmingClearAll = true
                    } label: {
                        Label("全消去", systemImage: "trash")
                            .font(.caption)
                    }
                    .adaptiveGlassButton()
                    .controlSize(.small)
                    .help("保存されているダウンロード履歴をすべて消去します（保存済みファイルは削除されません）")
                }
            }

            // 履歴リスト本体
            if historyStore.filteredRecords.isEmpty {
                emptyHistoryView(isEmptyStore: historyStore.records.isEmpty)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(historyStore.filteredRecords) { record in
                            HistoryRowView(
                                record: record,
                                onRevealInFinder: {
                                    historyStore.revealInFinder(record)
                                },
                                onOpenFile: {
                                    historyStore.openFile(record)
                                },
                                onCopyURL: {
                                    appState.copyURLToClipboard(record.url)
                                },
                                onRedownload: {
                                    appState.redownloadFromHistory(record)
                                },
                                onRemove: {
                                    historyStore.remove(id: record.id)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            "ダウンロード履歴をすべて消去しますか？",
            isPresented: $isConfirmingClearAll,
            titleVisibility: .visible
        ) {
            Button("履歴をすべて消去", role: .destructive) {
                historyStore.clearAll()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("履歴一覧のみが消去されます。Macに保存済みの動画・音声ファイルは削除されません。")
        }
    }

    private func emptyHistoryView(isEmptyStore: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: isEmptyStore ? "clock.arrow.circlepath" : "magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)

            if isEmptyStore {
                Text("ダウンロード履歴はまだありません")
                    .font(.headline)
                    .foregroundStyle(.primary.opacity(0.85))
                Text("ダウンロードが完了した動画・音声は自動的にここへ記録され、\nいつでも検索・Finder表示・同じ設定での再ダウンロードが行えます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            } else {
                Text("検索条件に一致する履歴が見つかりませんでした")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .adaptiveGlass(variant: .clear, shape: .rect(cornerRadius: 16))
    }
}
