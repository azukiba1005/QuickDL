import {
  ext,
  loadSettings,
  saveSettings,
  buildWakeupSchemeUrl
} from "./shared.js";

const behaviorSelect = document.getElementById("toolbarBehaviorSelect");
const autoSendCookiesCheckbox = document.getElementById("autoSendCookiesCheckbox");
const schemeInput = document.getElementById("schemeNameInput");
const bridgeBadge = document.getElementById("bridgeStatusBadge");
const saveBtn = document.getElementById("saveBtn");
const testBtn = document.getElementById("testBridgeBtn");
const statusMsg = document.getElementById("statusMessage");

function setStatus(text, isError = false) {
  statusMsg.textContent = text;
  statusMsg.className = `status-msg ${isError ? "status-err" : "status-ok"}`;
}

async function refreshBridgeStatus() {
  try {
    const res = await ext.runtime.sendMessage({ type: "QUICKDL_PING" });
    if (res?.ok) {
      const ver = res.version ? ` v${res.version}` : "";
      bridgeBadge.textContent = `接続中 (${res.app || "QuickDL"}${ver})`;
      bridgeBadge.className = "conn-badge conn-online";
      return res;
    }
  } catch {
    // ignore
  }
  bridgeBadge.textContent = "アプリ未起動";
  bridgeBadge.className = "conn-badge conn-idle";
  return { ok: false };
}

async function init() {
  const settings = await loadSettings();
  behaviorSelect.value = settings.toolbarBehavior;
  autoSendCookiesCheckbox.checked = settings.autoSendCookies;
  schemeInput.value = settings.schemeName;
  await refreshBridgeStatus();
}

saveBtn.addEventListener("click", async () => {
  const updated = await saveSettings({
    toolbarBehavior: behaviorSelect.value,
    autoSendCookies: autoSendCookiesCheckbox.checked,
    schemeName: schemeInput.value
  });
  schemeInput.value = updated.schemeName;
  setStatus("設定を保存しました。");
});

testBtn.addEventListener("click", async () => {
  const updated = await saveSettings({
    toolbarBehavior: behaviorSelect.value,
    autoSendCookies: autoSendCookiesCheckbox.checked,
    schemeName: schemeInput.value
  });

  const ping = await refreshBridgeStatus();
  if (ping.ok) {
    setStatus(`ローカルブリッジ接続OK: ${ping.app} v${ping.version} (127.0.0.1:49275)`);
    return;
  }

  const wakeupUrl = buildWakeupSchemeUrl(updated.schemeName);
  window.location.href = wakeupUrl;
  setStatus("QuickDL のバックグラウンド起動をリクエストしました。数秒後に再確認します…");
  setTimeout(async () => {
    const retry = await refreshBridgeStatus();
    if (retry.ok) {
      setStatus(`QuickDL が起動し接続できました: ${retry.app} v${retry.version}`);
    } else {
      setStatus("QuickDL アプリが起動しているか確認してください。", true);
    }
  }, 1800);
});

init();
