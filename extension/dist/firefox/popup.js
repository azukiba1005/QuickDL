import { ext, isDownloadableHttpUrl } from "./shared.js";

const urlInput = document.getElementById("targetUrlInput");
const titleHint = document.getElementById("pageTitleHint");
const statusMsg = document.getElementById("statusMessage");
const videoBtn = document.getElementById("downloadVideoBtn");
const audioBtn = document.getElementById("downloadAudioBtn");
const playlistBtn = document.getElementById("selectPlaylistBtn");
const openOptionsBtn = document.getElementById("openOptionsBtn");

function setStatus(text, isError = false) {
  statusMsg.textContent = text;
  statusMsg.className = `status-msg ${isError ? "status-err" : "status-ok"}`;
}

async function initPopup() {
  const [tab] = await ext.tabs.query({ active: true, currentWindow: true });
  if (tab?.url && isDownloadableHttpUrl(tab.url)) {
    urlInput.value = tab.url;
    titleHint.textContent = tab.title || "";
  } else {
    titleHint.textContent = "動画・音声ページのURLを入力または開いた状態で実行してください。";
  }
}

async function dispatch({ mode, playlistSelect = false }) {
  const targetUrl = urlInput.value.trim();
  if (!isDownloadableHttpUrl(targetUrl)) {
    setStatus("有効な http:// または https:// のURLを指定してください。", true);
    return;
  }

  const response = await ext.runtime.sendMessage({
    type: "QUICKDL_DISPATCH",
    targetUrl,
    mode,
    playlistSelect
  });

  if (response?.ok) {
    setStatus("Macアプリへ送信しました！");
    setTimeout(() => window.close(), 450);
  } else {
    setStatus(response?.error || "送信に失敗しました。", true);
  }
}

videoBtn.addEventListener("click", () => dispatch({ mode: "video" }));
audioBtn.addEventListener("click", () => dispatch({ mode: "audio" }));
playlistBtn.addEventListener("click", () => dispatch({ mode: "video", playlistSelect: true }));

urlInput.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    dispatch({ mode: "video" });
  }
});

openOptionsBtn.addEventListener("click", () => {
  ext.runtime.openOptionsPage();
});

initPopup();
