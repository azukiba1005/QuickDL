import { ext, isDownloadableHttpUrl, loadSettings, saveSettings } from "./shared.js";

const urlInput = document.getElementById("targetUrlInput");
const titleHint = document.getElementById("pageTitleHint");
const statusMsg = document.getElementById("statusMessage");
const bridgeBadge = document.getElementById("bridgeStatusBadge");
const videoBtn = document.getElementById("downloadVideoBtn");
const audioBtn = document.getElementById("downloadAudioBtn");
const playlistBtn = document.getElementById("selectPlaylistBtn");
const autoCookieToggle = document.getElementById("autoSendCookiesToggle");
const syncCookiesBtn = document.getElementById("syncCookiesBtn");
const openOptionsBtn = document.getElementById("openOptionsBtn");

function setStatus(text, isError = false) {
  statusMsg.textContent = text;
  statusMsg.className = `status-msg ${isError ? "status-err" : "status-ok"}`;
}

async function refreshBridgeStatus() {
  try {
    const res = await ext.runtime.sendMessage({ type: "QUICKDL_PING" });
    if (res?.ok) {
      const ver = res.version ? ` v${res.version}` : "";
      bridgeBadge.textContent = `接続中${ver}`;
      bridgeBadge.className = "conn-badge conn-online";
    } else {
      bridgeBadge.textContent = "未起動（自動起動可）";
      bridgeBadge.className = "conn-badge conn-idle";
    }
  } catch {
    bridgeBadge.textContent = "待機中";
    bridgeBadge.className = "conn-badge conn-idle";
  }
}

async function initPopup() {
  const [settings, tabs] = await Promise.all([
    loadSettings(),
    ext.tabs.query({ active: true, currentWindow: true })
  ]);
  autoCookieToggle.checked = settings.autoSendCookies;

  const tab = tabs?.[0];
  if (tab?.url && isDownloadableHttpUrl(tab.url)) {
    urlInput.value = tab.url;
    titleHint.textContent = tab.title || "";
  } else {
    titleHint.textContent = "動画・音声ページのURLを入力または開いた状態で実行してください。";
  }

  await refreshBridgeStatus();
}

async function dispatch({ mode, playlistSelect = false }) {
  const targetUrl = urlInput.value.trim();
  if (!isDownloadableHttpUrl(targetUrl)) {
    setStatus("有効な http:// または https:// のURLを指定してください。", true);
    return;
  }

  setStatus("QuickDL へ送信しています…");
  const response = await ext.runtime.sendMessage({
    type: "QUICKDL_DISPATCH",
    targetUrl,
    mode,
    playlistSelect
  });

  if (response?.ok) {
    const cookieNote =
      response.importedCookies > 0 ? `（Cookie ${response.importedCookies}件同期）` : "";
    setStatus(`Macアプリへ送信しました！${cookieNote}`);
    await refreshBridgeStatus();
    setTimeout(() => window.close(), 500);
  } else {
    setStatus(response?.error || "送信に失敗しました。", true);
  }
}

videoBtn.addEventListener("click", () => dispatch({ mode: "video" }));
audioBtn.addEventListener("click", () => dispatch({ mode: "audio" }));
playlistBtn.addEventListener("click", () => dispatch({ mode: "video", playlistSelect: true }));

autoCookieToggle.addEventListener("change", async () => {
  await saveSettings({ autoSendCookies: autoCookieToggle.checked });
  setStatus(
    autoCookieToggle.checked
      ? "Cookieの自動送信をONにしました。"
      : "Cookieの自動送信をOFFにしました。"
  );
});

syncCookiesBtn.addEventListener("click", async () => {
  const targetUrl = urlInput.value.trim();
  setStatus("Cookie を同期中…");
  const res = await ext.runtime.sendMessage({
    type: "QUICKDL_SYNC_COOKIES",
    targetUrl
  });
  if (res?.ok) {
    const domain = res.sourceDomain ? ` (${res.sourceDomain})` : "";
    setStatus(`Cookie を ${res.importedCookies} 件同期しました${domain}`);
    await refreshBridgeStatus();
  } else {
    setStatus(res?.error || "Cookieの同期に失敗しました。", true);
  }
});

urlInput.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    dispatch({ mode: "video" });
  }
});

openOptionsBtn.addEventListener("click", () => {
  ext.runtime.openOptionsPage();
});

initPopup();
