import {
  ext,
  BRIDGE_BASE_URL,
  BRIDGE_CLIENT_HEADER,
  loadSettings,
  isDownloadableHttpUrl,
  buildQuickDLSchemeUrl,
  buildWakeupSchemeUrl
} from "./shared.js";
import { extractCookiesForTarget } from "./cookies.js";

const MENU_IDS = Object.freeze({
  INSTANT_VIDEO: "quickdl-instant-video",
  INSTANT_AUDIO: "quickdl-instant-audio",
  PLAYLIST_SELECT: "quickdl-playlist-select",
  SYNC_COOKIES: "quickdl-sync-cookies"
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

  ext.contextMenus.create({
    id: MENU_IDS.SYNC_COOKIES,
    title: "このサイトのCookieだけQuickDLに同期",
    contexts: ["page"]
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
  if (isDownloadableHttpUrl(info?.linkUrl)) {
    return info.linkUrl.trim();
  }
  if (isDownloadableHttpUrl(info?.selectionText)) {
    return info.selectionText.trim();
  }
  if (isDownloadableHttpUrl(info?.pageUrl)) {
    return info.pageUrl.trim();
  }
  if (isDownloadableHttpUrl(tab?.url)) {
    return tab.url.trim();
  }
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

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function fetchWithTimeout(url, options, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, {
      ...options,
      cache: "no-store",
      signal: controller.signal
    });
  } finally {
    clearTimeout(timer);
  }
}

async function pingLocalBridge(timeoutMs = 400) {
  try {
    const res = await fetchWithTimeout(
      `${BRIDGE_BASE_URL}/ping`,
      {
        method: "GET",
        headers: {
          "X-QuickDL-Client": BRIDGE_CLIENT_HEADER
        }
      },
      timeoutMs
    );
    if (!res.ok) return { ok: false };
    const data = await res.json();
    if (data?.ok) {
      return {
        ok: true,
        app: data.app || "QuickDL",
        version: data.version || ""
      };
    }
    return { ok: false };
  } catch {
    return { ok: false };
  }
}

async function triggerCustomScheme(schemeUrl, tab, { showSuccessBadge = false } = {}) {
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
      if (showSuccessBadge) {
        await flashBadge(tab.id, "✓", "#10B981");
      }
      return true;
    } catch {
      // スクリプト注入不可ページはランチャータブへフォールバック
    }
  }

  const launcherUrl = ext.runtime.getURL(
    `launcher.html?scheme=${encodeURIComponent(schemeUrl)}`
  );
  await ext.tabs.create({ url: launcherUrl, active: true });
  return true;
}

/**
 * ローカル HTTP ブリッジ (127.0.0.1:49275) の疎通を確認し、未起動なら quickdl://wakeup で起動して最大約 3.5 秒待機する
 */
async function ensureLocalBridgeReady(tab, schemeName) {
  const initial = await pingLocalBridge(400);
  if (initial.ok) {
    return true;
  }

  const wakeupUrl = buildWakeupSchemeUrl(schemeName);
  await triggerCustomScheme(wakeupUrl, tab, { showSuccessBadge: false });

  const deadline = Date.now() + 3500;
  while (Date.now() < deadline) {
    await sleep(320);
    const retry = await pingLocalBridge(400);
    if (retry.ok) {
      return true;
    }
  }

  return false;
}

async function postToBridge(endpointPath, payload, timeoutMs = 2500) {
  try {
    const res = await fetchWithTimeout(
      `${BRIDGE_BASE_URL}${endpointPath}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-QuickDL-Client": BRIDGE_CLIENT_HEADER
        },
        body: JSON.stringify(payload)
      },
      timeoutMs
    );
    if (!res.ok) {
      return { ok: false, status: res.status };
    }
    const json = await res.json();
    return { ok: Boolean(json?.ok), ...json };
  } catch {
    return { ok: false };
  }
}

async function handleSendRequest({
  targetUrl,
  mode = "video",
  playlistSelect = false,
  format = null,
  resolution = null,
  tab = null
}) {
  const cleanTarget = (targetUrl ?? "").trim();
  const settings = await loadSettings();
  const schemeUrl = buildQuickDLSchemeUrl({
    targetUrl: cleanTarget,
    schemeName: settings.schemeName,
    mode,
    playlistSelect
  });

  if (!schemeUrl) {
    await flashBadge(tab?.id, "!", "#EF4444");
    return { ok: false, error: "このページのURLはダウンロード対象外です（http/httpsのみ対応）。" };
  }

  // 1. Cookie 抽出（設定が ON の場合）
  let cookiesTxt = null;
  let sourceDomain = null;
  if (settings.autoSendCookies) {
    const extracted = await extractCookiesForTarget(cleanTarget, tab);
    if (extracted.count > 0 && extracted.cookiesTxt) {
      cookiesTxt = extracted.cookiesTxt;
    }
    sourceDomain = extracted.sourceDomain;
  }

  // 2. ローカルブリッジ経由での送信（確認ダイアログ不要 & Cookie 自動受け渡し）
  const bridgeReady = await ensureLocalBridgeReady(tab, settings.schemeName);
  if (bridgeReady) {
    const bridgeRes = await postToBridge("/dispatch", {
      url: cleanTarget,
      mode,
      playlistSelect,
      format,
      resolution,
      cookiesTxt,
      sourceDomain
    });

    if (bridgeRes.ok) {
      await flashBadge(tab?.id, "✓", "#10B981");
      return {
        ok: true,
        via: "bridge",
        importedCookies: bridgeRes.importedCookies ?? 0
      };
    }
  }

  // 3. 万一ローカルブリッジへ接続できなかった場合のみ従来の URL スキームへフォールバック
  await triggerCustomScheme(schemeUrl, tab, { showSuccessBadge: true });
  return { ok: true, via: "scheme", schemeUrl };
}

async function handleSyncCookiesOnly({ targetUrl, tab = null }) {
  const cleanTarget = (targetUrl ?? tab?.url ?? "").trim();
  if (!isDownloadableHttpUrl(cleanTarget)) {
    await flashBadge(tab?.id, "!", "#EF4444");
    return { ok: false, error: "Cookieを同期できるWebページ（http/https）を開いて実行してください。" };
  }

  const extracted = await extractCookiesForTarget(cleanTarget, tab);
  if (extracted.count === 0 || !extracted.cookiesTxt) {
    return {
      ok: false,
      error: `${extracted.sourceDomain || "このサイト"} の送信可能なCookieが見つかりませんでした。`
    };
  }

  const settings = await loadSettings();
  const bridgeReady = await ensureLocalBridgeReady(tab, settings.schemeName);
  if (!bridgeReady) {
    await flashBadge(tab?.id, "!", "#EF4444");
    return {
      ok: false,
      error: "Macアプリ QuickDL のローカルブリッジに接続できませんでした。アプリを起動して再度お試しください。"
    };
  }

  const res = await postToBridge("/sync-cookies", {
    cookiesTxt: extracted.cookiesTxt,
    sourceDomain: extracted.sourceDomain,
    url: cleanTarget
  });

  if (res.ok) {
    await flashBadge(tab?.id, "✓", "#10B981");
    return {
      ok: true,
      importedCookies: res.importedCookies ?? extracted.count,
      totalCookies: res.totalCookies ?? extracted.count,
      sourceDomain: extracted.sourceDomain
    };
  }

  return { ok: false, error: "Cookie の同期リクエストに失敗しました。" };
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
  } else if (info.menuItemId === MENU_IDS.SYNC_COOKIES) {
    await handleSyncCookiesOnly({ targetUrl: tab?.url || targetUrl, tab });
  }
});

// 3. ポップアップ・設定画面からのメッセージ受信
ext.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type === "QUICKDL_PING") {
    (async () => {
      const status = await pingLocalBridge(500);
      sendResponse(status);
    })();
    return true;
  }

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

  if (message?.type === "QUICKDL_SYNC_COOKIES") {
    (async () => {
      const [activeTab] = await ext.tabs.query({ active: true, currentWindow: true });
      const result = await handleSyncCookiesOnly({
        targetUrl: message.targetUrl || activeTab?.url,
        tab: activeTab || null
      });
      sendResponse(result);
    })();
    return true;
  }

  return false;
});
