import {
  ext,
  loadSettings,
  isDownloadableHttpUrl,
  buildQuickDLSchemeUrl
} from "./shared.js";

const MENU_IDS = Object.freeze({
  INSTANT_VIDEO: "quickdl-instant-video",
  INSTANT_AUDIO: "quickdl-instant-audio",
  PLAYLIST_SELECT: "quickdl-playlist-select"
});

async function setupContextMenus() {
  try {
    await ext.contextMenus.removeAll();
  } catch {
    // ignore
  }

  ext.contextMenus.create({
    id: MENU_IDS.INSTANT_VIDEO,
    title: "QuickDLで即ダウンロード",
    contexts: ["page", "link", "video", "audio", "selection"]
  });

  ext.contextMenus.create({
    id: MENU_IDS.INSTANT_AUDIO,
    title: "QuickDLで音声ダウンロード (M4A/MP3)",
    contexts: ["page", "link", "video", "audio"]
  });

  ext.contextMenus.create({
    id: MENU_IDS.PLAYLIST_SELECT,
    title: "QuickDLでプレイリスト動画を選択…",
    contexts: ["page", "link"]
  });
}

async function syncToolbarActionBehavior() {
  const settings = await loadSettings();
  if (settings.toolbarBehavior === "popup") {
    await ext.action.setPopup({ popup: "popup.html" });
    await ext.action.setTitle({ title: "QuickDL メニューを開く" });
  } else if (settings.toolbarBehavior === "instant_audio") {
    await ext.action.setPopup({ popup: "" });
    await ext.action.setTitle({ title: "QuickDLで即音声ダウンロード (M4A/MP3)" });
  } else {
    await ext.action.setPopup({ popup: "" });
    await ext.action.setTitle({ title: "QuickDLで即ダウンロード (MP4 / 4K優先)" });
  }
}

function resolveTargetUrlFromContext(info, tab) {
  // 1. リンク上の右クリックならリンク先URLを最優先
  if (isDownloadableHttpUrl(info?.linkUrl)) {
    return info.linkUrl.trim();
  }

  // 2. テキスト選択中のURLがあればそれを使用
  if (isDownloadableHttpUrl(info?.selectionText)) {
    return info.selectionText.trim();
  }

  // 3. 視聴ページ自体のURL（YouTube/X/TikTok等の <video src="blob:..."> 回避のため pageUrl/tab.url を優先）
  if (isDownloadableHttpUrl(info?.pageUrl)) {
    return info.pageUrl.trim();
  }
  if (isDownloadableHttpUrl(tab?.url)) {
    return tab.url.trim();
  }

  // 4. 直接メディアファイルが開かれている場合の srcUrl フォールバック
  if (isDownloadableHttpUrl(info?.srcUrl)) {
    return info.srcUrl.trim();
  }

  return null;
}

async function flashBadge(tabId, text, color) {
  try {
    await ext.action.setBadgeBackgroundColor({ color, ...(tabId ? { tabId } : {}) });
    await ext.action.setBadgeText({ text, ...(tabId ? { tabId } : {}) });
    setTimeout(() => {
      ext.action.setBadgeText({ text: "", ...(tabId ? { tabId } : {}) }).catch(() => {});
    }, 2200);
  } catch {
    // ignore badge errors on closed tabs
  }
}

async function dispatchSchemeToMacApp(schemeUrl, tab) {
  if (!schemeUrl) return false;

  // 通常ページ上では再生中の動画を止めず空タブも残さないよう、ページ内アンカークリックでカスタムスキームを起動
  if (tab?.id && isDownloadableHttpUrl(tab.url) && ext.scripting?.executeScript) {
    try {
      await ext.scripting.executeScript({
        target: { tabId: tab.id },
        func: (targetSchemeUrl) => {
          const anchor = document.createElement("a");
          anchor.href = targetSchemeUrl;
          anchor.style.display = "none";
          (document.body || document.documentElement).appendChild(anchor);
          anchor.click();
          setTimeout(() => anchor.remove(), 150);
        },
        args: [schemeUrl]
      });
      await flashBadge(tab.id, "✓", "#10B981");
      return true;
    } catch {
      // スクリプト注入不可ページ（ブラウザ内部ページやWebストア等）はランチャータブへフォールバック
    }
  }

  const launcherUrl = ext.runtime.getURL(
    `launcher.html?scheme=${encodeURIComponent(schemeUrl)}`
  );
  await ext.tabs.create({ url: launcherUrl, active: true });
  return true;
}

async function handleSendRequest({ targetUrl, mode = "video", playlistSelect = false, tab = null }) {
  const settings = await loadSettings();
  const schemeUrl = buildQuickDLSchemeUrl({
    targetUrl,
    schemeName: settings.schemeName,
    mode,
    playlistSelect
  });

  if (!schemeUrl) {
    await flashBadge(tab?.id, "!", "#EF4444");
    return { ok: false, error: "このページのURLはダウンロード対象外です（http/httpsのみ対応）。" };
  }

  await dispatchSchemeToMacApp(schemeUrl, tab);
  return { ok: true, schemeUrl };
}

// 初期化フック
ext.runtime.onInstalled.addListener(() => {
  setupContextMenus();
  syncToolbarActionBehavior();
});

ext.runtime.onStartup?.addListener(() => {
  setupContextMenus();
  syncToolbarActionBehavior();
});

ext.storage.onChanged.addListener((changes, area) => {
  if (area === "local" && changes.toolbarBehavior) {
    syncToolbarActionBehavior();
  }
});

// サービスワーカー起動時にも念のため同期
setupContextMenus();
syncToolbarActionBehavior();

// 1. ツールバーアイコンクリック時（デフォルト: ワンクリック即DL）
ext.action.onClicked.addListener(async (tab) => {
  const settings = await loadSettings();
  const mode = settings.toolbarBehavior === "instant_audio" ? "audio" : "video";
  await handleSendRequest({
    targetUrl: tab?.url,
    mode,
    playlistSelect: false,
    tab
  });
});

// 2. 右クリックメニュー選択時
ext.contextMenus.onClicked.addListener(async (info, tab) => {
  const targetUrl = resolveTargetUrlFromContext(info, tab);
  if (info.menuItemId === MENU_IDS.INSTANT_VIDEO) {
    await handleSendRequest({ targetUrl, mode: "video", playlistSelect: false, tab });
  } else if (info.menuItemId === MENU_IDS.INSTANT_AUDIO) {
    await handleSendRequest({ targetUrl, mode: "audio", playlistSelect: false, tab });
  } else if (info.menuItemId === MENU_IDS.PLAYLIST_SELECT) {
    await handleSendRequest({ targetUrl, mode: "video", playlistSelect: true, tab });
  }
});

// 3. ポップアップ画面からの送信メッセージ受信
ext.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type === "QUICKDL_DISPATCH") {
    (async () => {
      const [activeTab] = await ext.tabs.query({ active: true, currentWindow: true });
      const result = await handleSendRequest({
        targetUrl: message.targetUrl || activeTab?.url,
        mode: message.mode || "video",
        playlistSelect: Boolean(message.playlistSelect),
        tab: activeTab || null
      });
      sendResponse(result);
    })();
    return true;
  }
  return false;
});
