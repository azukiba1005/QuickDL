import Foundation

enum HelpWidgetKind: String, Sendable, Equatable {
    case extensionBridgeStatus
    case managedToolsUpdater
    case appUpdateAndSupport
}

struct HelpCodeSample: Identifiable, Sendable, Equatable {
    let id: String
    let label: String
    let code: String
    let note: String?

    init(id: String, label: String, code: String, note: String? = nil) {
        self.id = id
        self.label = label
        self.code = code
        self.note = note
    }
}

struct HelpCallout: Sendable, Equatable {
    enum Style: String, Sendable, Equatable {
        case tip
        case security
        case warning
    }

    let style: Style
    let title: String
    let message: String
}

struct HelpSection: Identifiable, Sendable, Equatable {
    let id: String
    let heading: String
    let systemImage: String
    let summary: String
    let bullets: [String]
    let numberedSteps: [String]
    let codeSamples: [HelpCodeSample]
    let callout: HelpCallout?
    let widget: HelpWidgetKind?
    let keywords: [String]

    init(
        id: String,
        heading: String,
        systemImage: String,
        summary: String,
        bullets: [String] = [],
        numberedSteps: [String] = [],
        codeSamples: [HelpCodeSample] = [],
        callout: HelpCallout? = nil,
        widget: HelpWidgetKind? = nil,
        keywords: [String] = []
    ) {
        self.id = id
        self.heading = heading
        self.systemImage = systemImage
        self.summary = summary
        self.bullets = bullets
        self.numberedSteps = numberedSteps
        self.codeSamples = codeSamples
        self.callout = callout
        self.widget = widget
        self.keywords = keywords
    }

    var searchableText: String {
        var parts: [String] = [heading, summary]
        parts.append(contentsOf: bullets)
        parts.append(contentsOf: numberedSteps)
        for sample in codeSamples {
            parts.append(sample.label)
            parts.append(sample.code)
            if let note = sample.note {
                parts.append(note)
            }
        }
        if let callout {
            parts.append(callout.title)
            parts.append(callout.message)
        }
        parts.append(contentsOf: keywords)
        return parts.joined(separator: "\n")
    }
}

struct HelpSearchResult: Identifiable, Sendable, Equatable {
    var id: String { topic.id }
    let topic: HelpTopic
    let matchedSections: [HelpSection]
    let isTopicMetadataMatch: Bool

    /// 検索中に詳細ペインへ優先表示するセクション一覧
    var visibleSections: [HelpSection] {
        matchedSections.isEmpty ? topic.sections : matchedSections
    }

    func isSectionMatched(_ sectionID: String) -> Bool {
        matchedSections.contains(where: { $0.id == sectionID })
    }
}

struct HelpTopic: Identifiable, Sendable, Equatable {
    static let quickStartID = "quick-start"
    static let browserExtensionID = "browser-extension"
    static let formatsAndPlaylistsID = "formats-and-playlists"
    static let urlSchemeID = "url-scheme"
    static let troubleshootingID = "troubleshooting"

    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let keywords: [String]
    let sections: [HelpSection]

    var metadataSearchableText: String {
        ([title, subtitle] + keywords).joined(separator: "\n")
    }

    /// 現在の `AppConstants` 設定値を動的に反映した全ヘルプトピック
    static var allTopics: [HelpTopic] {
        makeTopics(
            appName: AppConstants.appName,
            urlScheme: AppConstants.urlScheme,
            bridgePort: AppConstants.localBridgePort,
            bundleIdentifier: AppConstants.bundleIdentifier
        )
    }

    /// 検索クエリで全トピック・セクションをリアルタイム絞り込みする
    static func search(
        query: String,
        in topics: [HelpTopic] = allTopics
    ) -> [HelpSearchResult] {
        let tokens = tokenizeQuery(query)
        guard !tokens.isEmpty else {
            return topics.map { topic in
                HelpSearchResult(
                    topic: topic,
                    matchedSections: topic.sections,
                    isTopicMetadataMatch: true
                )
            }
        }

        var results: [HelpSearchResult] = []
        for topic in topics {
            let normalizedTopicMeta = normalizeSearchText(topic.metadataSearchableText)
            let topicMetaMatchesAll = tokens.allSatisfy { normalizedTopicMeta.contains($0) }

            if topicMetaMatchesAll {
                let directMatchedSections = topic.sections.filter { section in
                    let normalizedSection = normalizeSearchText(section.searchableText)
                    return tokens.allSatisfy { normalizedSection.contains($0) }
                }
                results.append(
                    HelpSearchResult(
                        topic: topic,
                        matchedSections: directMatchedSections,
                        isTopicMetadataMatch: true
                    )
                )
            } else {
                let combinedMatchedSections = topic.sections.filter { section in
                    let normalizedCombined = normalizedTopicMeta + "\n" + normalizeSearchText(section.searchableText)
                    return tokens.allSatisfy { normalizedCombined.contains($0) }
                }
                if !combinedMatchedSections.isEmpty {
                    results.append(
                        HelpSearchResult(
                            topic: topic,
                            matchedSections: combinedMatchedSections,
                            isTopicMetadataMatch: false
                        )
                    )
                }
            }
        }

        return results
    }

    static func normalizeSearchText(_ raw: String) -> String {
        raw.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "ja_JP")
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func tokenizeQuery(_ raw: String) -> [String] {
        normalizeSearchText(raw)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    // MARK: - Topic Factory

    static func makeTopics(
        appName: String,
        urlScheme: String,
        bridgePort: UInt16,
        bundleIdentifier: String
    ) -> [HelpTopic] {
        let portString = String(bridgePort)
        let appSupportPath = "~/Library/Application Support/\(bundleIdentifier)"

        return [
            // 1. クイックスタート
            HelpTopic(
                id: quickStartID,
                title: "クイックスタート（基本の使い方）",
                subtitle: "URLペースト＋Enterでの即保存から、ドラッグ＆ドロップ・自動検知・メニューバー常駐まで",
                systemImage: "bolt.fill",
                keywords: ["入門", "基本", "使い方", "ペースト", "Enter", "音声抽出", "ドラッグ", "ドロップ", "クリップボード", "常駐", "メニューバー"],
                sections: [
                    HelpSection(
                        id: "quickstart-instant-dl",
                        heading: "URL ペースト ＋ Enter で即ダウンロード",
                        systemImage: "play.rectangle.fill",
                        summary: "\(appName) は最小限の操作で最高画質・高互換のメディアを保存できるよう設計されています。",
                        bullets: [
                            "動画の即保存：上部の URL 入力欄に動画ページの URL をペーストして Enter を押す（または「動画 (MP4 4K)」をクリックする）と、MP4 / 4K (2160p) 優先・QuickTime 互換 (H.264/AAC優先) で即座にキューへ追加されます。",
                            "ワンクリック音声抽出：「音声 (M4A)」または「音声 (MP3)」ボタンを押すと、最高音質の音声ストリームを抽出し、サムネイル（カバーアート）とチャプター情報を自動埋め込みして保存します（右隣の「▾」から既定形式を M4A / MP3 に切替可能）。",
                            "保存先と完了後の操作：ダウンロード完了後は各タスク行のフォルダアイコンで Finder 表示、再生アイコンで既定プレーヤー再生がすぐに行えます。"
                        ],
                        callout: HelpCallout(
                            style: .tip,
                            title: "詳細オプション展開中の Enter 動作",
                            message: "入力バー下の「詳細オプション」を開いている状態で Enter を押すと、現在選択中の詳細オプション（MKV や時間切り抜き等）がそのまま適用されます。"
                        ),
                        keywords: ["MP4", "4K", "QuickTime", "M4A", "MP3", "音声のみ", "カバーアート", "Enter"]
                    ),
                    HelpSection(
                        id: "quickstart-drag-and-drop",
                        heading: "ブラウザや Finder からの URL ドラッグ＆ドロップ",
                        systemImage: "arrow.down.doc.fill",
                        summary: "コピー＆ペーストを使わずに、マウス操作だけで直接ダウンロードを開始できます。",
                        bullets: [
                            "ブラウザのアドレスバーの URL、Web ページ上の動画リンク、または Finder / メモ帳上の URL テキストを \(appName) のメインウインドウへ直接ドラッグ＆ドロップしてください。",
                            "ドロップした瞬間にデフォルト動画設定（MP4 / 4K優先）でダウンロードキューへ登録されます。"
                        ],
                        keywords: ["ドラッグ", "ドロップ", "Drag", "Drop", "Finder", "リンク"]
                    ),
                    HelpSection(
                        id: "quickstart-clipboard-banner",
                        heading: "クリップボード URL 自動検知バナーと ON/OFF 切替",
                        systemImage: "doc.on.clipboard.fill",
                        summary: "ブラウザ等で http:// または https:// の URL をコピーすると、メイン画面上部にワンクリック検知バナーが自動表示されます。",
                        bullets: [
                            "バナー内のボタンから、URL を貼り付ける手間なく「動画でDL」「音声でDL」「入力欄にセット」をワンクリックで実行できます。",
                            "すでにキューに存在する URL やアプリ内でコピーした URL は自動的に除外され、不要なときは「×」で閉じられます。",
                            "自動検知の ON / OFF は、メインウインドウ右上ツールバーのクリップボードアイコン、または「設定 > 一般 > クリップボードのURLを自動検知」からいつでも切り替えられます。"
                        ],
                        keywords: ["クリップボード", "自動検知", "バナー", "コピー", "ON/OFF", "ツールバー"]
                    ),
                    HelpSection(
                        id: "quickstart-menubar-resident",
                        heading: "メニューバー常駐モード（バックグラウンド待機）",
                        systemImage: "menubar.rectangle",
                        summary: "「設定 > 一般 > メニューバーにアイコンを表示（常駐）」が ON（初期設定）のとき、メインウインドウを閉じてもアプリは終了せずメニューバーに常駐します。",
                        bullets: [
                            "メニューバーの \(appName) アイコンをクリックすると、ミニポップオーバーから URL の即時投入（動画 / 音声）や進行中タスクの進捗確認・Finder 表示が行えます。",
                            "メインウインドウを閉じた状態でもローカル拡張ブリッジ（127.0.0.1:\(portString)）と \(urlScheme):// スキーム受信は稼働し続けるため、ブラウザ拡張のワンクリック送信をいつでもバックグラウンドで受け付けられます。"
                        ],
                        keywords: ["メニューバー", "常駐", "バックグラウンド", "ウインドウを閉じる", "ポップオーバー"]
                    )
                ]
            ),

            // 2. ブラウザ拡張 & Cookie 自動同期
            HelpTopic(
                id: browserExtensionID,
                title: "ブラウザ拡張 & Cookie 自動同期（Vivaldi / Floorp / Chrome / Firefox）",
                subtitle: "キーチェーン許可ダイアログ不要でログイン済みサイトの動画をワンクリック保存",
                systemImage: "puzzlepiece.extension.fill",
                keywords: ["ブラウザ拡張", "拡張機能", "Cookie", "Vivaldi", "Floorp", "Chrome", "Firefox", "Arc", "Brave", "Edge", "ローカルブリッジ", portString, "コンテナ", "キーチェーン"],
                sections: [
                    HelpSection(
                        id: "ext-bridge-and-export",
                        heading: "ローカルブリッジ稼働状態と拡張フォルダの書き出し",
                        systemImage: "network",
                        summary: "同梱のブラウザ拡張機能を導入すると、視聴中のページからワンクリックでダウンロードを送れるほか、メンバー限定・年齢制限動画に必要な Cookie がローカルブリッジ（127.0.0.1:\(portString)）経由で自動同期されます。",
                        widget: .extensionBridgeStatus,
                        keywords: ["127.0.0.1", portString, "ローカルブリッジ", "書き出し", "エクスポート", "QuickDL-Extension", "\(appName)-Extension"]
                    ),
                    HelpSection(
                        id: "ext-install-chromium",
                        heading: "Chrome / Vivaldi / Arc / Brave / Edge への導入手順",
                        systemImage: "globe",
                        summary: "Chromium 系ブラウザでは、書き出した拡張フォルダ内の chrome フォルダをデベロッパーモードで読み込みます。",
                        numberedSteps: [
                            "上の「ブラウザ拡張フォルダを書き出す…」をクリックし、ダウンロードフォルダ等のわかりやすい場所へ「\(appName)-Extension」フォルダを書き出します。",
                            "お使いのブラウザのアドレスバーに「chrome://extensions」と入力して拡張機能管理画面を開きます（Vivaldi / Arc / Brave / Edge でも共通で開けます）。",
                            "画面右上の「デベロッパー モード」スイッチを ON にします。",
                            "左上に現れる「パッケージ化されていない拡張機能を読み込む」をクリックし、書き出した「\(appName)-Extension/chrome」フォルダを選択します。",
                            "ブラウザ右上の拡張機能メニューから \(appName) アイコンをツールバーへピン留めすると、ワンクリックで即ダウンロードできます。"
                        ],
                        keywords: ["Chrome", "Vivaldi", "Arc", "Brave", "Edge", "デベロッパーモード", "chrome://extensions", "パッケージ化されていない拡張機能"]
                    ),
                    HelpSection(
                        id: "ext-install-firefox",
                        heading: "Firefox / Floorp への導入手順（コンテナタブ対応）",
                        systemImage: "flame.fill",
                        summary: "Firefox および Floorp では about:debugging からアドオンを読み込め、コンテナタブごとの独立したログイン状態にも完全対応しています。",
                        bullets: [
                            "コンテナタブの Cookie 対応：Firefox Multi-Account Containers や Floorp のワークスペース／コンテナタブ機能を使っている場合でも、拡張機能がアクティブなタブの cookieStoreId を自動判別し、そのコンテナ内のログイン Cookie を正確に同期します。"
                        ],
                        numberedSteps: [
                            "上のボタンから「\(appName)-Extension」フォルダを書き出します。",
                            "Firefox または Floorp のアドレスバーに「about:debugging#/runtime/this-firefox」と入力して開きます。",
                            "「一時的なアドオンを読み込む…」をクリックし、書き出したフォルダ内の「firefox/manifest.json」または「quickdl-firefox.zip」を選択します。"
                        ],
                        keywords: ["Firefox", "Floorp", "about:debugging", "一時的なアドオン", "quickdl-firefox.zip", "コンテナタブ", "Multi-Account Containers", "cookieStoreId"]
                    ),
                    HelpSection(
                        id: "ext-cookie-security",
                        heading: "キーチェーン許可不要の自動同期と 0600 保護キャッシュの仕組み",
                        systemImage: "lock.shield.fill",
                        summary: "ブラウザが保持する暗号化 Cookie DB を外部から直接復号しないため、macOS キーチェーンのパスワード入力・許可ダイアログは一切表示されません。",
                        bullets: [
                            "拡張機能からダウンロード送信（または右クリック「このサイトのCookieだけ\(appName)に同期」）を行うと、対象サイトと関連認証ドメイン（例: YouTube なら youtube.com + google.com）の Cookie だけがループバック通信（127.0.0.1:\(portString)）でアプリへ渡されます。",
                            "同期された Cookie は「\(appSupportPath)/Cookies/」配下にディレクトリ権限 0700・ファイル権限 0600（本人のみ読み書き可）でドメイン単位にマージ保存されます。",
                            "一度拡張機能から同期しておけば、次回以降 \(appName) 本体の URL 入力欄へ直接 URL をペーストしてダウンロードする際にも、保存済みの有効な Cookie キャッシュが自動的に再利用されます。"
                        ],
                        callout: HelpCallout(
                            style: .security,
                            title: "ローカルブリッジのセキュリティ保護",
                            message: "待受ポート（127.0.0.1:\(portString)）は外部ネットワークから到達できないループバック限定で動作し、一般 Web ページからの Origin 付きリクエストや専用ヘッダのない通信はすべて 403 Forbidden で拒否されます。"
                        ),
                        keywords: ["キーチェーン", "0600", "0700", "キャッシュ", "再利用", "セキュリティ", "403", "自動同期"]
                    )
                ]
            ),

            // 3. 画質・形式・切り抜き・プレイリスト
            HelpTopic(
                id: formatsAndPlaylistsID,
                title: "画質・形式・切り抜き・プレイリスト",
                subtitle: "コンテナ形式・コーデック選択、秒単位の部分切り抜き、字幕埋め込み、プレイリスト一括選択と履歴再DL",
                systemImage: "slider.horizontal.3",
                keywords: ["画質", "解像度", "形式", "フォーマット", "コーデック", "切り抜き", "カット", "字幕", "チャプター", "サムネイル", "プレイリスト", "履歴", "再ダウンロード"],
                sections: [
                    HelpSection(
                        id: "fmt-containers-and-codecs",
                        heading: "詳細オプション（動画・音声形式、解像度上限、映像コーデック）",
                        systemImage: "film.stack",
                        summary: "URL 入力バー下の「詳細オプション」を展開すると、用途に合わせて保存コンテナ・最大解像度・コーデック優先度を細かく指定できます。",
                        bullets: [
                            "動画コンテナ形式：MP4（汎用・QuickTime/iPhone親和性◎）、MKV（多トラック・全コーデック格納に最適）、WEBM（VP9/AV1 そのまま保存）から選択できます。",
                            "音声コンテナ形式：M4A（AAC 高効率・カバーアート対応）、MP3（幅広い機器互換）、WAV（非圧縮 PCM）、FLAC（可逆圧縮ロスレス・カバーアート対応）に対応しています。",
                            "解像度上限：4K (2160p) / 1440p (WQHD) / 1080p (FHD) / 720p (HD) / Best (上限なし) から上限を指定できます。",
                            "映像コーデック優先度：既定の「QuickTime互換 (H.264/AAC優先)」は macOS 標準プレーヤーでの再生互換性を最優先します。YouTube 等で 4K 映像（主に VP9 / AV1 で配信）を最高解像度で保存したい場合は、「解像度最優先 (VP9/AV1含む)」または「AV1 優先」「VP9 優先」「HEVC 優先」を選択してください。"
                        ],
                        keywords: ["MP4", "MKV", "WEBM", "M4A", "MP3", "WAV", "FLAC", "4K", "2160p", "1440p", "1080p", "720p", "H.264", "HEVC", "H.265", "VP9", "AV1", "QuickTime"]
                    ),
                    HelpSection(
                        id: "fmt-time-range-clip",
                        heading: "開始〜終了時刻を指定した部分切り抜きダウンロード",
                        systemImage: "scissors",
                        summary: "長尺の配信アーカイブや動画から、必要なシーンだけを指定してダウンロードできます（--download-sections 連携）。",
                        bullets: [
                            "「時間指定で切り抜き」を ON にし、「00:01:00」〜「00:02:30」（または「1:00」〜「2:30」）のように開始・終了時刻を入力します（開始のみ指定で最後まで、終了のみ指定で冒頭から切り抜き可能）。",
                            "「カット境界を再エンコード（フレーム精度）」を OFF にするとキーフレーム単位の高速コピーで素早く保存し、ON（--force-keyframes-at-cuts）にすると境界を再エンコードしてフレーム単位で正確に切り抜きます。"
                        ],
                        keywords: ["切り抜き", "部分", "時間指定", "開始", "終了", "フレーム精度", "再エンコード", "download-sections", "アーカイブ"]
                    ),
                    HelpSection(
                        id: "fmt-metadata-and-subtitles",
                        heading: "字幕・チャプター・サムネイル埋め込み",
                        systemImage: "captions.bubble.fill",
                        summary: "再生時の利便性を高めるメタデータや字幕トラックをファイルへ一緒に保存できます。",
                        bullets: [
                            "チャプター埋め込み：動画に設定された目次（チャプター）をコンテナに自動埋め込みします（初期値 ON）。",
                            "サムネイル埋め込み：動画ファイルのサムネイルや音声ファイル（M4A / MP3 / FLAC）のアートワークを埋め込みます（WEBM / WAV は形式仕様上対象外）。",
                            "字幕の取得・埋め込み：「字幕を取得」を ON にすると「日本語」「英語」「日本語 + 英語」「すべて（ライブチャット除外）」から字幕・自動生成字幕を取得でき、さらに「動画に字幕を埋め込む」で動画コンテナ内へ統合できます。"
                        ],
                        keywords: ["字幕", "日本語", "英語", "チャプター", "サムネイル", "カバーアート", "埋め込み", "メタデータ"]
                    ),
                    HelpSection(
                        id: "fmt-playlist-and-history",
                        heading: "プレイリスト個別選択シート & 履歴からの同設定再DL",
                        systemImage: "music.note.list",
                        summary: "複数動画のまとめ取りや、過去に保存した設定での再取得もワンクリックで行えます。",
                        bullets: [
                            "プレイリスト動画選択：プレイリスト専用 URL を入力すると自動で動画一覧シートが開きます（単体動画＋list付き URL の場合も検知バーの「動画を選択…」またはブラウザ拡張の右クリックから呼び出し可能）。シート内でタイトル・投稿者名で絞り込み、欲しい動画だけにチェックを入れて保存形式を選び一括キュー登録できます。",
                            "履歴タブからの「当時と同じオプションで再DL」：「履歴」タブでは過去の完了アイテムをタイトル・投稿者・URL・形式で検索でき、各行の再ダウンロードボタンから保存当時の詳細オプション（形式・解像度・切り抜き・字幕設定など）をそのまま再現して再ダウンロードできます。"
                        ],
                        keywords: ["プレイリスト", "一括", "選択シート", "履歴", "再DL", "再ダウンロード", "同じオプション"]
                    )
                ]
            ),

            // 4. URLスキーム外部連携
            HelpTopic(
                id: urlSchemeID,
                title: "\(urlScheme):// URLスキーム外部連携",
                subtitle: "Raycast / Alfred / Apple ショートカット / CLI スクリプトからの自動呼び出し仕様",
                systemImage: "link.badge.plus",
                keywords: ["URLスキーム", urlScheme, "外部連携", "Raycast", "Alfred", "ショートカット", "Shortcuts", "CLI", "ターミナル", "自動化", "wakeup"],
                sections: [
                    HelpSection(
                        id: "scheme-overview",
                        heading: "外部ランチャー・ショートカット・CLI との連携仕様",
                        systemImage: "terminal.fill",
                        summary: "\(appName) はカスタム URL スキーム「\(urlScheme)://」をシステムに登録しています。Raycast、Alfred、Apple ショートカット、シェルスクリプト（open コマンド）などあらゆる外部ツールから直接ダウンロードを投入できます。",
                        bullets: [
                            "url=<encoded_url>（必須：wakeup 以外）：対象の動画・プレイリスト URL。クエリ文字列を含む URL を渡す際はパーセントエンコードを推奨します。",
                            "mode=video | audio：動画または音声モードを指定します（format 指定時は format が優先されます）。",
                            "format=mp4 | mkv | webm | m4a | mp3 | wav | flac：保存コンテナ形式を明示指定します。",
                            "resolution=2160 | 1440 | 1080 | 720 | best：動画ダウンロード時の解像度上限を指定します。",
                            "playlist=select | 1 | true：download エンドポイントでも強制的にプレイリスト動画選択シートを開きます。"
                        ],
                        keywords: ["パラメータ", "クエリ", "Raycast", "Alfred", "Apple ショートカット", "format", "resolution", "mode", "playlist"]
                    ),
                    HelpSection(
                        id: "scheme-samples",
                        heading: "URL スキーム サンプル一覧（ワンクリックコピー）",
                        systemImage: "doc.on.doc.fill",
                        summary: "用途別の呼び出しテンプレートです。右側の「コピー」ボタンからそのままスクリプトやランチャー設定へ貼り付けられます。",
                        codeSamples: [
                            HelpCodeSample(
                                id: "sample-video",
                                label: "動画の即DL（デフォルト MP4 / 4K優先）",
                                code: "\(urlScheme)://download?url=<encoded_url>"
                            ),
                            HelpCodeSample(
                                id: "sample-audio",
                                label: "音声の即DL（設定中のクイック音声形式 M4A / MP3）",
                                code: "\(urlScheme)://download?url=<encoded_url>&mode=audio"
                            ),
                            HelpCodeSample(
                                id: "sample-format-res",
                                label: "形式・解像度を指定して即DL（例: MKV / 1080p）",
                                code: "\(urlScheme)://download?url=<encoded_url>&format=mkv&resolution=1080"
                            ),
                            HelpCodeSample(
                                id: "sample-playlist",
                                label: "プレイリスト動画選択シートを開く",
                                code: "\(urlScheme)://playlist?url=<encoded_url>"
                            ),
                            HelpCodeSample(
                                id: "sample-wakeup",
                                label: "バックグラウンド起動・ローカルブリッジ待受準備",
                                code: "\(urlScheme)://wakeup",
                                note: "ダウンロードを追加せず \(appName) と拡張ブリッジのみを起動します"
                            ),
                            HelpCodeSample(
                                id: "sample-cli-open",
                                label: "ターミナル（macOS open コマンド）からの実行例",
                                code: "open \"\(urlScheme)://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=mp4&resolution=2160\""
                            )
                        ],
                        keywords: ["サンプル", "コピー", "\(urlScheme)://download", "\(urlScheme)://playlist", "\(urlScheme)://wakeup", "open"]
                    )
                ]
            ),

            // 5. ツール管理・アップデート・トラブルシューティング
            HelpTopic(
                id: troubleshootingID,
                title: "ツール管理・アップデート・トラブルシューティング",
                subtitle: "yt-dlp / ffmpeg の自動管理・ワンクリック更新、限定動画のチェックリスト、本体アップデート",
                systemImage: "wrench.and.screwdriver.fill",
                keywords: ["トラブルシューティング", "エラー", "失敗", "ダウンロードできない", "yt-dlp", "ffmpeg", "更新", "アップデート", "メンバー限定", "年齢制限", "ログイン", "バイナリ", "Issues", "不具合"],
                sections: [
                    HelpSection(
                        id: "trouble-managed-tools",
                        heading: "yt-dlp / ffmpeg の最新化（仕様変更エラーへの対処）",
                        systemImage: "arrow.triangle.2.circlepath.circle.fill",
                        summary: "YouTube 等の動画サイト側の仕様変更により、昨日まで落とせていた動画で急にエラーやダウンロード失敗が出るようになった場合は、まず下のボタンから yt-dlp / ffmpeg を最新版へ更新してください。",
                        bullets: [
                            "ほとんどのサイト仕様変更エラーは yt-dlp を最新リリースに更新するだけで即座に解消します。",
                            "失敗したタスク行の「詳細ログ」ボタンを押すと、yt-dlp が出力したエラー全文を確認・コピーできます。"
                        ],
                        widget: .managedToolsUpdater,
                        keywords: ["yt-dlp", "ffmpeg", "最新版に更新", "仕様変更", "エラー", "失敗", "YouTube", "詳細ログ"]
                    ),
                    HelpSection(
                        id: "trouble-auto-setup-location",
                        heading: "初回起動時の自動セットアップとバイナリ保存場所",
                        systemImage: "folder.badge.gearshape",
                        summary: "\(appName) は初回起動時に yt-dlp / ffmpeg が未検出の場合、公式スタンドアロンバイナリを自動的にダウンロード＆配置するため、Homebrew や Python 環境の構築は不要です。",
                        bullets: [
                            "アプリ管理バイナリの保存場所：\(appSupportPath)/bin/",
                            "バイナリの探索優先順位：①「設定 > ツール」で指定したカスタムパス → ②アプリ管理フォルダ（bin/） → ③アプリ同梱バイナリ → ④Homebrew 等のシステムパス（/opt/homebrew/bin など）の順に自動解決されます。"
                        ],
                        keywords: ["初回起動", "自動セットアップ", "保存場所", "Application Support", "bin", "Homebrew", "カスタムパス"]
                    ),
                    HelpSection(
                        id: "trouble-auth-checklist",
                        heading: "メンバー限定・年齢制限・ログイン必須動画が落とせないときのチェックリスト",
                        systemImage: "checklist.checked",
                        summary: "YouTube メンバー限定・年齢制限動画、ニコニコ動画のログイン限定・プレミアム高画質、X (Twitter) のログイン必須ポスト等で認証エラーが出る場合は、以下を順に確認してください。",
                        numberedSteps: [
                            "「設定 > Cookie > 読み込み元」が「ブラウザ拡張から自動同期（推奨）」になっているか確認します。",
                            "ブラウザ側でそのサイトにログインした状態でページを開き、拡張機能のポップアップまたは右クリックメニューから「このサイトのCookieだけ\(appName)に同期」（または拡張からの即ダウンロード）を実行します。",
                            "「設定 > Cookie」タブで「ローカルブリッジ待受中 (127.0.0.1:\(portString))」が緑色で、有効 Cookie キャッシュ件数と同期済みドメインに対象サイトが含まれているか確認します。",
                            "拡張機能を使わず「ブラウザから直接読み込む」モードを選んでいる場合は、Chrome 系では macOS キーチェーンの許可、Safari では「システム設定 > プライバシーとセキュリティ > フルディスクアクセス」での \(appName) 許可が必要です。"
                        ],
                        keywords: ["メンバー限定", "年齢制限", "ログイン必須", "認証", "ニコニコ", "Twitter", "X", "Safari", "フルディスクアクセス", "チェックリスト"]
                    ),
                    HelpSection(
                        id: "trouble-app-update-and-issues",
                        heading: "アプリ本体のアップデート確認と不具合・要望の報告",
                        systemImage: "sparkles",
                        summary: "\(appName) 本体の最新リリース確認や、解決しない不具合・機能リクエストの報告はこちらから行えます。",
                        widget: .appUpdateAndSupport,
                        keywords: ["アップデート", "新バージョン", "GitHub", "Issues", "不具合", "バグ", "要望", "フィードバック"]
                    )
                ]
            )
        ]
    }
}
