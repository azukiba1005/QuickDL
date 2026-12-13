import { sanitizeSchemeName, DEFAULT_SETTINGS } from "./shared.js";

const params = new URLSearchParams(window.location.search);
const rawSchemeUrl = params.get("scheme") || "";
const manualBtn = document.getElementById("manualLaunchBtn");

function isSafeCustomSchemeUrl(candidate) {
  try {
    const parsed = new URL(candidate);
    const scheme = parsed.protocol.replace(":", "").toLowerCase();
    // http/https/javascript/data/file ではなくカスタムスキームのみ許可
    const blocked = new Set(["http", "https", "javascript", "data", "file", "about", "chrome"]);
    return Boolean(sanitizeSchemeName(scheme)) && !blocked.has(scheme);
  } catch {
    return candidate.startsWith(`${DEFAULT_SETTINGS.schemeName}://`);
  }
}

function triggerLaunch() {
  if (!isSafeCustomSchemeUrl(rawSchemeUrl)) return;
  window.location.href = rawSchemeUrl;
}

manualBtn.addEventListener("click", () => {
  triggerLaunch();
});

triggerLaunch();
setTimeout(() => {
  window.close();
}, 1800);
