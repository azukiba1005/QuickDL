import {
  loadSettings,
  saveSettings,
  buildQuickDLSchemeUrl
} from "./shared.js";

const behaviorSelect = document.getElementById("toolbarBehaviorSelect");
const schemeInput = document.getElementById("schemeNameInput");
const saveBtn = document.getElementById("saveBtn");
const testBtn = document.getElementById("testSchemeBtn");
const statusMsg = document.getElementById("statusMessage");

function setStatus(text, isError = false) {
  statusMsg.textContent = text;
  statusMsg.className = `status-msg ${isError ? "status-err" : "status-ok"}`;
}

async function init() {
  const settings = await loadSettings();
  behaviorSelect.value = settings.toolbarBehavior;
  schemeInput.value = settings.schemeName;
}

saveBtn.addEventListener("click", async () => {
  const updated = await saveSettings({
    toolbarBehavior: behaviorSelect.value,
    schemeName: schemeInput.value
  });
  schemeInput.value = updated.schemeName;
  setStatus("設定を保存しました。");
});

testBtn.addEventListener("click", async () => {
  const updated = await saveSettings({
    toolbarBehavior: behaviorSelect.value,
    schemeName: schemeInput.value
  });
  const schemeUrl = buildQuickDLSchemeUrl({
    targetUrl: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
    schemeName: updated.schemeName,
    mode: "video"
  });
  if (schemeUrl) {
    window.location.href = schemeUrl;
    setStatus(`テストURLを送信しました: ${schemeUrl}`);
  }
});

init();
